#if canImport(Metal)
import Foundation
import Metal

/// Benchmark-only adapter; the caller owns normal cache bookkeeping and uses
/// the original trace if this optional pass cannot be prepared.
final class TileTracePass {
    private let march, finish: MTLRenderPipelineState
    private var scratch: (sum: MTLTexture, travel: MTLTexture)?
    private let device: MTLDevice

    init?(_ lib: MTLLibrary) {
        let device = lib.device
        guard device.supportsFamily(.apple8), device.areRasterOrderGroupsSupported,
              let vertex = lib.makeFunction(name:"screenVertex") else { return nil }
        func pipeline(_ name: String, recording: Bool) -> MTLRenderPipelineState? {
            let desc = MTLRenderPipelineDescriptor()
            desc.label = name
            desc.vertexFunction = vertex
            guard let shader = lib.makeFunction(name:name) else { return nil }
            desc.fragmentFunction = shader
            desc.colorAttachments[0].pixelFormat = .rgba8Unorm
            desc.colorAttachments[1].pixelFormat = .rgba32Uint
            desc.colorAttachments[2].pixelFormat = .r32Uint
            for i in 0..<3 {
                desc.colorAttachments[i].isBlendingEnabled = false
                if recording == (i == 0) { desc.colorAttachments[i].writeMask = [] }
            }
            do { return try device.makeRenderPipelineState(descriptor:desc) }
            catch { Probe.fail(error.localizedDescription) }
        }
        guard let m = pipeline("tileTraceMarch",recording:true),
              let f = pipeline("tileTraceFinish",recording:false) else { return nil }
        self.device = device
        march = m
        finish = f
    }

    /// False means nothing was encoded, so the original render can still run.
    /// Only call when the normal envelope pointer and exact args are valid.
    func encode(_ command: MTLCommandBuffer, into target: MTLTexture, ranges: MTLBuffer,
                args: [SIMD4<Float>], sampler: MTLSamplerState, textures: [MTLTexture]) -> Bool {
        guard target.pixelFormat == .rgba8Unorm, target.sampleCount == 1,
              textures.count == 5, TraceEnvelope.padding(args) != nil else { return false }
        if scratch?.sum.width != target.width || scratch?.sum.height != target.height {
            func allocate(_ format: MTLPixelFormat) -> MTLTexture? {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:target.width,
                                                                  height:target.height,mipmapped:false)
                d.storageMode = .memoryless
                d.usage = .renderTarget
                return device.makeTexture(descriptor:d)
            }
            guard let sum = allocate(.rgba32Uint), let travel = allocate(.r32Uint) else { return false }
            scratch = (sum,travel)
        }
        guard let scratch else { return false }
        let pass = MTLRenderPassDescriptor()
        for (i,image) in [target,scratch.sum,scratch.travel].enumerated() {
            let a = pass.colorAttachments[i]!
            a.texture = image
            a.loadAction = .dontCare
            a.storeAction = i == 0 ? .store : .dontCare
        }
        guard let encoder = command.makeRenderCommandEncoder(descriptor:pass) else { return false }
        encoder.label = "Trace: tile-local two draws"
        args.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!,length:$0.count,index:0) }
        encoder.setFragmentSamplerState(sampler,index:0)
        for (i,image) in textures.enumerated() { encoder.setFragmentTexture(image,index:i) }
        encoder.setFragmentBuffer(ranges,offset:0,index:1)
        encoder.setRenderPipelineState(march)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        encoder.setRenderPipelineState(finish)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        encoder.endEncoding()
        return true
    }
}
#endif
