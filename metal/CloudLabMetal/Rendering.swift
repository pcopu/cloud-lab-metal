#if canImport(Metal)
import Foundation
import Metal

/// One instance per ordered frame stream. Call from a single serial context.
/// The destination remains caller-owned and must outlive submission.
public final class CloudRenderer {
    var resources: Resources?

    public init(device: MTLDevice, queue: MTLCommandQueue? = nil) throws {
        resources = try Resources(device,queue:queue)
    }

    /// Repeated disposal is harmless. Submitted commands retain their own resources.
    public func dispose() { resources = nil }

    /// Offers explicit completion without a pixel readback. Ordinary draws stay asynchronous.
    public func waitForCompletion() throws {
        if let pending = resources?.last { try wait(pending) }
    }

    @_spi(Parity) public var counts: BuildCounts { resources?.schedule.counts ?? BuildCounts() }
    @_spi(Parity) public var lastDraws: [DrawRecord] { resources?.draws ?? [] }

    @discardableResult
    public func draw(_ state: Scene = defaults, camera: View? = nil, time: Double = 0,
                     options: DrawOptions = DrawOptions(), into destination: MTLTexture) throws -> MTLTexture {
        guard let resources else { throw CloudError("Renderer has been disposed.") }
        try resources.submit(state,camera,time,options,destination)
        return destination
    }

    /// Queue work on the frame's command buffer just before submission. A client
    /// may attach timing handlers or present a drawable; it must not commit this
    /// buffer. Encoding, cache ownership and command submission stay here.
    @discardableResult
    public func draw(_ state: Scene = defaults, camera: View? = nil, time: Double = 0,
                     options: DrawOptions = DrawOptions(), into destination: MTLTexture,
                     beforeCommit: @escaping (MTLCommandBuffer) -> Void) throws -> MTLTexture {
        guard let resources else { throw CloudError("Renderer has been disposed.") }
        try resources.submit(state,camera,time,options,destination,beforeCommit:beforeCommit)
        return destination
    }

    @discardableResult
    public func still(_ state: Scene = defaults, camera: View? = nil, time: Double = 0, samples: Int = 8,
                      into destination: MTLTexture) throws -> MTLTexture {
        guard let resources else { throw CloudError("Renderer has been disposed.") }
        var records: [DrawRecord] = []
        for i in 0..<max(0,samples) {
            try resources.submit(state,camera,time,.still(sample:i),destination)
            records.append(contentsOf:resources.draws)
        }
        resources.draws = records
        return destination
    }
}

public func createCloudRenderer(device: MTLDevice, queue: MTLCommandQueue? = nil) throws -> CloudRenderer {
    try CloudRenderer(device:device,queue:queue)
}

extension Resources {
    func encoder(_ command: MTLCommandBuffer, _ target: MTLTexture, clear: Bool = false) throws -> MTLRenderCommandEncoder {
        let pass = MTLRenderPassDescriptor()
        let color = pass.colorAttachments[0]!
        color.texture = target
        color.loadAction = clear ? .clear : .dontCare
        color.clearColor = MTLClearColorMake(0,0,0,0)
        color.storeAction = .store
        return try required(command.makeRenderCommandEncoder(descriptor:pass),"render encoder")
    }

    func bind(_ render: MTLRenderCommandEncoder, _ args: [SIMD4<Float>]) {
        args.withUnsafeBytes { render.setFragmentBytes($0.baseAddress!,length:$0.count,index:0) }
    }

    private func bake(_ command: MTLCommandBuffer, _ args: [SIMD4<Float>], _ sampler: MTLSamplerState,
                      lighting: Bool) throws {
        let target = lighting ? light : field
        let pipeline = lighting ? programs.light : programs.field
        let compute = try required(command.makeComputeCommandEncoder(),"volume kernel")
        compute.label = target.label
        compute.setComputePipelineState(pipeline)
        args.withUnsafeBytes { compute.setBytes($0.baseAddress!,length:$0.count,index:0) }
        if lighting {
            compute.setTexture(field,index:2)
            compute.setSamplerState(sampler,index:0)
        } else {
            compute.setTexture(cells,index:0)
            compute.setTexture(form,index:1)
        }
        compute.setTexture(target,index:5)
        let width = min(pipeline.threadExecutionWidth,16)
        let height = min(8,max(1,pipeline.maxTotalThreadsPerThreadgroup / width))
        let groups = MTLSize(width:(target.width+width-1)/width,height:(target.height+height-1)/height,depth:target.depth)
        compute.dispatchThreadgroups(groups,threadsPerThreadgroup:MTLSize(width:width,height:height,depth:1))
        compute.endEncoding()
        try mipmaps(target,command)
    }

    private func trace(_ command: MTLCommandBuffer, _ frame: Frame, _ args: [SIMD4<Float>],
                       _ sampler: MTLSamplerState, _ images: [MTLTexture], _ lobes: MTLBuffer) throws -> Bool {
        let target = images[frame.writeIndex]
        // A bounded draw can follow a field edit made during a diagnostic,
        // still, or unbounded view. Never reuse an earlier field's prefix.
        let base = FlightTrace.matches(args)
        let pipeline = base ? programs.envelope?.trace : programs.otherFlight
        let ranges = try? programs.envelope?.bins.encode(on:command,args:args,field:field,cells:cells,
                                                        rebuild:frame.fieldDirty || !envelopeCurrent,
                                                        expand:pipeline != nil)
        let render = try encoder(command,target)
        render.label = "Trace + construction"
        if let ranges, let pipeline {
            render.setRenderPipelineState(pipeline)
            render.setFragmentBuffer(ranges,offset:0,index:1)
        } else {
            render.setRenderPipelineState(programs.tracePipeline(args))
        }
        bind(render,args)
        render.setFragmentSamplerState(sampler,index:0)
        for (index,texture) in [cells,form,field,light,images[1-frame.writeIndex]].enumerated() {
            render.setFragmentTexture(texture,index:index)
        }
        render.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        if frame.state.pass >= 5 {
            render.setRenderPipelineState(programs.points)
            args.withUnsafeBytes { render.setVertexBytes($0.baseAddress!,length:$0.count,index:0) }
            render.setVertexBuffer(lobes,offset:0,index:1)
            render.setVertexSamplerState(sampler,index:0)
            render.setVertexTexture(field,index:2)
            render.setVertexTexture(light,index:3)
            let rings = frame.state.pass == 5
            render.drawPrimitives(type:.point,vertexStart:0,
                                  vertexCount:rings ? 14*160 : field.width*field.height*field.depth,
                                  instanceCount:rings ? lobes.length / Form.stride : 1)
        }
        render.endEncoding()
        try mipmaps(target,command)
        return ranges != nil
    }

    func submit(_ input: Scene, _ camera: View?, _ time: Double, _ options: DrawOptions,
                _ destination: MTLTexture, beforeCommit: ((MTLCommandBuffer) -> Void)? = nil) throws {
        guard destination.device.registryID == device.registryID,
              destination.textureType == .type2D, destination.sampleCount == 1,
              destination.usage == .unknown || destination.usage.contains(.renderTarget)
        else { throw CloudError("Expected a 2D render target on this Metal device.") }
        if let error = last?.error { throw error }
        let finish = try programs.finalPipeline(destination.pixelFormat)
        let size = SIMD2(destination.width,destination.height)
        let view = camera ?? frame(input.cloud,Double(size.x)/Double(size.y))
        var next = schedule
        let frame = next.step(input,view,size,options)
        let command = try makeCommand("Cloud Lab")
        let sampler = frame.decks ? programs.mirrored : programs.bounded

        var geometry = shape, buffer = records
        if frame.formDirty {
            let fresh = buildForm(frame.state.cloud,frame.state.seed)
            try fresh.data.withUnsafeBytes { try upload($0,channels:1,to:form,on:command) }
            buffer = try fresh.lobes.withUnsafeBytes {
                try required(device.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared),"lobes")
            }
            geometry = fresh
        }
        guard let geometry, let buffer else { throw CloudError("Missing initial geometry.") }
        let args = frame.uniforms(offset:geometry.offset,seconds:time)
        if frame.fieldDirty { try bake(command,args,sampler,lighting:false) }
        if frame.lightDirty { try bake(command,args,sampler,lighting:true) }

        var images = history
        if images.first?.width != size.x || images.first?.height != size.y {
            images = try (0..<2).map { try surface(size.x,size.y,mips:true,label:"History \($0)") }
            let read = images[1-frame.writeIndex]
            try encoder(command,read,clear:true).endEncoding()
        }
        let accelerated = try trace(command,frame,args,sampler,images,buffer)
        let lens = try encoder(command,destination)
        lens.label = "Lens"
        lens.setRenderPipelineState(finish)
        bind(lens,args)
        lens.setFragmentTexture(images[frame.writeIndex],index:4)
        lens.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        lens.endEncoding()
        beforeCommit?(command)
        command.commit()

        // Publish this cache generation only after every encoder was created.
        last = command
        usedEnvelope = accelerated
        envelopeCurrent = accelerated || (envelopeCurrent && !frame.fieldDirty)
        schedule = next
        shape = geometry
        records = buffer
        decks = frame.decks
        arguments = args
        history = images
        written = frame.writeIndex
        draws = [frame.record]
    }
}
#endif
