#if canImport(Metal)
import Metal

/// Optional benchmark resource. Nothing changes until the supported pipeline
/// and immutable table are BOTH ready. Render code still owns the envelope.
final class StepLadderBuffer {
    let steps: MTLBuffer

    init?(_ lib: MTLLibrary, on queue: MTLCommandQueue) {
        let device = lib.device
        guard device.registryID == queue.device.registryID, device.supportsFamily(.apple8),
              let kernel = lib.makeFunction(name:"buildMarchSteps"),
              let pipe = try? device.makeComputePipelineState(function:kernel),
              let steps = device.makeBuffer(length:StepLadder.count * MemoryLayout<SIMD2<Float>>.stride,
                                            options:.storageModePrivate),
              let command = queue.makeCommandBuffer(),
              let compute = command.makeComputeCommandEncoder() else { return nil }
        command.label = "Initialize exact march steps"
        steps.label = "Immutable quality-zero ray steps"
        compute.setComputePipelineState(pipe)
        compute.setBuffer(steps,offset:0,index:0)
        let one = MTLSize(width:1,height:1,depth:1)
        compute.dispatchThreadgroups(one,threadsPerThreadgroup:one)
        compute.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed, command.error == nil else { return nil }
        self.steps = steps
    }

    func bind(_ encoder: MTLRenderCommandEncoder) {
        encoder.setFragmentBuffer(steps,offset:0,index:StepLadder.index)
    }
}
#endif
