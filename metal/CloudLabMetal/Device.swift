#if canImport(Metal)
import Foundation
import Metal
import CryptoKit

public struct CloudError: LocalizedError {
    public let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func required<T>(_ resource: T?, _ name: String) throws -> T {
    guard let resource else { throw CloudError("Metal could not allocate \(name).") }
    return resource
}

func wait(_ command: MTLCommandBuffer) throws {
    command.waitUntilCompleted()
    if let error = command.error { throw error }
    guard command.status == .completed else { throw CloudError("Metal submission did not finish.") }
}

final class Programs {
    let field, light: MTLComputePipelineState
    let trace, points, lens, probe: MTLRenderPipelineState
    private let flightTrace: MTLRenderPipelineState?
    typealias EmptyRange = (trace: MTLRenderPipelineState, bins: EnvelopePrograms)
    let envelope: EmptyRange?
    let otherFlight: MTLRenderPipelineState?
    let bounded, mirrored: MTLSamplerState
    private let library: MTLLibrary
    private var blueFirst: MTLRenderPipelineState?

    init(_ device: MTLDevice, noise: Data) throws {
        let source = try CloudResource.data("CloudLab.metal.txt")
        let options = MTLCompileOptions()
        // ANGLE's Metal backend uses fast intrinsics for programs without isnan/isinf.
        #if compiler(>=6.0)
        if #available(macOS 15.0, iOS 18.0, *) {
            options.mathMode = .fast
            options.mathFloatingPointFunctions = .fast
        } else {
            options.fastMathEnabled = true
        }
        #else
        options.fastMathEnabled = true
        #endif
        options.languageVersion = .version2_4
        let lib = try device.makeLibrary(source:String(decoding:source,as:UTF8.self),options:options)
        library = lib
        func kernel(_ name: String) throws -> MTLComputePipelineState {
            let fn = try required(lib.makeFunction(name:name),name)
            return try device.makeComputePipelineState(function:fn)
        }
        func sampler(_ decks: Bool) throws -> MTLSamplerState {
            let d = MTLSamplerDescriptor()
            d.normalizedCoordinates = true
            d.minFilter = .linear
            d.magFilter = .linear
            d.mipFilter = .linear
            d.sAddressMode = decks ? .mirrorRepeat : .clampToEdge
            d.tAddressMode = .clampToEdge
            d.rAddressMode = d.sAddressMode
            return try required(device.makeSamplerState(descriptor:d),"volume sampler")
        }
        field = try kernel("bakeField")
        light = try kernel("bakeLight")
        trace = try Self.render(lib,"traceFrame")
        flightTrace = Self.makeFlightTrace(source,device,options)
        // Noise extrema are part of the bounds proof. A custom or
        // modified volume must use the unbounded flight instead.
        let supported = noise.count == 3_538_944 &&
            SHA256.hash(data:noise).map { String(format:"%02x",$0) }.joined() ==
            "1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf"
        envelope = !supported || flightTrace == nil ? nil : Self.makeEnvelope(source,device,options)
        if envelope != nil,
           let code = MovingEnvelope.source(source,digest:{ input in
               SHA256.hash(data:input).map { String(format:"%02x",$0) }.joined()
           }),
           let shared = try? device.makeLibrary(source:code,options:options) {
            otherFlight = try? Self.render(shared,"traceFrame")
        } else { otherFlight = nil }
        points = try Self.render(lib,"pointFragment",points:true)
        lens = try Self.render(lib,"finishFrame")
        probe = try Self.render(lib,"sampleProfile")
        bounded = try sampler(false)
        mirrored = try sampler(true)
    }

    // Compile once at setup, never in response to a camera or mode change.
    // A device that cannot compile this optional path keeps the full shader.
    private static func makeFlightTrace(_ source: Data, _ device: MTLDevice,
                                        _ options: MTLCompileOptions) -> MTLRenderPipelineState? {
        let digest = SHA256.hash(data:source).map { String(format:"%02x",$0) }.joined()
        guard let code = FlightTrace.source(source,digest:digest),
              let specialized = try? device.makeLibrary(source:code,options:options) else { return nil }
        return try? render(specialized,"traceFrame")
    }

    // Keep the single-step path as a fallback, including for devices where
    // the extra compute pipeline is unavailable. Never compile during a draw.
    private static func makeEnvelope(_ source: Data, _ device: MTLDevice,
                                     _ options: MTLCompileOptions) -> EmptyRange? {
        func digest(_ bytes: Data) -> String {
            SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
        }
        guard device.supportsFamily(.apple8),
              let flight = FlightTrace.source(source,digest:digest(source)),
              let code = SaturatedEnvelope.source(flight,digest:digest),
              let lib = try? device.makeLibrary(source:code,options:options),
              let trace = try? render(lib,"traceFrame"),
              let bins = try? EnvelopePrograms(lib) else { return nil }
        return (trace,bins)
    }

    func tracePipeline(_ args: [SIMD4<Float>]) -> MTLRenderPipelineState {
        if let flightTrace, FlightTrace.matches(args) { return flightTrace }
        return trace
    }

    private static func render(_ lib: MTLLibrary, _ fragment: String, points: Bool = false,
                               format: MTLPixelFormat = .rgba8Unorm) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor()
        d.label = fragment
        d.vertexFunction = try required(lib.makeFunction(name:points ? "pointVertex" : "screenVertex"),"vertex stage")
        d.fragmentFunction = try required(lib.makeFunction(name:fragment),fragment)
        let color = d.colorAttachments[0]!
        color.pixelFormat = format
        if points {
            color.isBlendingEnabled = true
            color.rgbBlendOperation = .add
            color.alphaBlendOperation = .add
            color.sourceRGBBlendFactor = .sourceAlpha
            color.sourceAlphaBlendFactor = .sourceAlpha
            color.destinationRGBBlendFactor = .one
            color.destinationAlphaBlendFactor = .one
        }
        return try lib.device.makeRenderPipelineState(descriptor:d)
    }

    func finalPipeline(_ format: MTLPixelFormat) throws -> MTLRenderPipelineState {
        switch format {
        case .rgba8Unorm: return lens
        case .bgra8Unorm:
            if let blueFirst { return blueFirst }
            let pipeline = try Self.render(library,"finishFrame",format:format)
            blueFirst = pipeline
            return pipeline
        default: throw CloudError("Use a linear 8-bit RGBA or BGRA destination; the lens already encodes the image.")
        }
    }
}

final class Resources {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let programs: Programs
    let cells, form, field, light: MTLTexture
    var history: [MTLTexture] = []
    var records: MTLBuffer?
    var shape: Form?
    var schedule = FrameSchedule()
    var arguments: [SIMD4<Float>] = []
    var decks = false
    var last: MTLCommandBuffer?
    var draws: [DrawRecord] = []
    var written = 0
    var envelopeCurrent = false
    var usedEnvelope = false
    var volumeSampler: MTLSamplerState { decks ? programs.mirrored : programs.bounded }

    init(_ device: MTLDevice, queue: MTLCommandQueue?) throws {
        self.device = device
        self.queue = try required(queue ?? device.makeCommandQueue(),"command queue")
        guard self.queue.device.registryID == device.registryID else { throw CloudError("Queue and device must match.") }
        let noise = try CloudResource.noise()
        programs = try Programs(device,noise:noise)
        cells = try Self.volume(device, SIMD3(96,96,96), .rgba8Unorm, mips:false, label:"Noise")
        form = try Self.volume(device, Form.dimensions, .r8Unorm, mips:false, label:"Scaffold")
        field = try Self.volume(device, SIMD3(160,112,160), .rg8Unorm, mips:true, label:"Field")
        light = try Self.volume(device, SIMD3(96,72,96), .rgba8Unorm, mips:true, label:"Lighting")
        let command = try makeCommand("Upload noise")
        try noise.withUnsafeBytes { try upload($0,channels:4,to:cells,on:command) }
        command.commit()
        try wait(command)
    }

    private static func volume(_ device: MTLDevice, _ size: SIMD3<Int>, _ format: MTLPixelFormat,
                               mips: Bool, label: String) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = format
        d.width = size.x
        d.height = size.y
        d.depth = size.z
        if mips { d.mipmapLevelCount = 1 + Int(log2(Double(max(size.x,size.y,size.z)))) }
        d.usage = mips ? [.shaderRead,.shaderWrite] : [.shaderRead]
        d.storageMode = .private
        let texture = try required(device.makeTexture(descriptor:d),label)
        texture.label = label
        return texture
    }

    func surface(_ w: Int, _ h: Int, mips: Bool, label: String) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:w,height:h,mipmapped:mips)
        d.usage = [.renderTarget,.shaderRead]
        d.storageMode = .private
        let texture = try required(device.makeTexture(descriptor:d),label)
        texture.label = label
        return texture
    }

    func makeCommand(_ name: String) throws -> MTLCommandBuffer {
        let command = try required(queue.makeCommandBuffer(),name)
        command.label = name
        return command
    }

    // Private textures use queue-ordered uploads. Changing the seed cannot
    // overwrite a texture still in use by the previous GPU submission.
    func upload(_ data: UnsafeRawBufferPointer, channels: Int, to texture: MTLTexture,
                on command: MTLCommandBuffer) throws {
        let row = texture.width * channels
        let pitch = (row + 255) & ~255
        let rows = texture.height * texture.depth
        guard data.count == row * rows, let start = data.baseAddress else { throw CloudError("Volume byte count mismatch.") }
        let buffer = try required(device.makeBuffer(length:pitch*rows,options:.storageModeShared),"volume upload")
        let bytes = buffer.contents()
        for y in 0..<rows {
            bytes.advanced(by:y*pitch).copyMemory(from:start.advanced(by:y*row),byteCount:row)
        }
        let blit = try required(command.makeBlitCommandEncoder(),"volume transfer")
        blit.copy(from:buffer,sourceOffset:0,sourceBytesPerRow:pitch,sourceBytesPerImage:pitch*texture.height,
                  sourceSize:MTLSize(width:texture.width,height:texture.height,depth:texture.depth),
                  to:texture,destinationSlice:0,destinationLevel:0,destinationOrigin:MTLOrigin(x:0,y:0,z:0))
        blit.endEncoding()
    }

    func mipmaps(_ texture: MTLTexture, _ command: MTLCommandBuffer) throws {
        guard texture.mipmapLevelCount > 1 else { return }
        let encoder = try required(command.makeBlitCommandEncoder(),"mipmap generator")
        encoder.generateMipmaps(for:texture)
        encoder.endEncoding()
    }
}
#endif
