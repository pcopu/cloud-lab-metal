// Stage-only diagnostics. Keep the command sequence and shader math intact.
// Each frame owns 10 distinct slots; resolve only after the final GPU fence.
final class CloudStageTimer {
    private let device: MTLDevice
    private let frames: Int
    private var samples: MTLCounterSampleBuffer?
    private var reason = ""
    private var cpuStart: UInt64 = 0, gpuStart: UInt64 = 0
    private var elapsedStart: Double = 0
    private var base = -10
    init(device: MTLDevice, frames: Int) {
        self.device = device
        self.frames = frames
        guard device.supportsCounterSampling(.atStageBoundary) else {
            reason = "No stage-boundary sampling"; return
        }
        guard let set = device.counterSets?.first(where: { $0.name == MTLCommonCounterSet.timestamp.rawValue }),
              set.counters.contains(where: { $0.name == MTLCommonCounter.timestamp.rawValue }) else {
            reason = "No timestamp counter set"; return
        }
        let descriptor = MTLCounterSampleBufferDescriptor()
        descriptor.counterSet = set
        descriptor.storageMode = .shared
        descriptor.sampleCount = frames*10
        do { samples = try device.makeCounterSampleBuffer(descriptor: descriptor) }
        catch { reason = "Counter allocation failed: " + error.localizedDescription; return }
        elapsedStart = CACurrentMediaTime()*1000
        let start = device.sampleTimestamps()
        cpuStart = start.cpu
        gpuStart = start.gpu
    }

    func mark(_ pass: MTLRenderPassDescriptor, lens: Bool) {
        guard let samples, reason.isEmpty else { return }
        if !lens { base += 10 }
        guard base >= 0, base < frames*10, let a = pass.sampleBufferAttachments[0] else {
            reason = "Render mark unavailable"; return
        }
        let index = base + (lens ? 6 : 0)
        a.sampleBuffer = samples
        a.startOfVertexSampleIndex = index
        a.endOfVertexSampleIndex = index+1
        a.startOfFragmentSampleIndex = index+2
        a.endOfFragmentSampleIndex = index+3
    }

    func historyPass() -> MTLBlitPassDescriptor? {
        guard let samples, reason.isEmpty else { return nil }
        let pass = MTLBlitPassDescriptor()
        guard base >= 0, base < frames*10, let a = pass.sampleBufferAttachments[0] else {
            reason = "History mark unavailable"; return nil
        }
        a.sampleBuffer = samples
        a.startOfEncoderSampleIndex = base+4
        a.endOfEncoderSampleIndex = base+5
        return pass
    }

    func report() -> [String:Any] {
        guard let samples, reason.isEmpty else { return ["unsupported":reason] }
        let stop = device.sampleTimestamps()
        let elapsed = CACurrentMediaTime()*1000 - elapsedStart
        guard base == (frames-1)*10, stop.gpu > gpuStart, stop.cpu > cpuStart else {
            return ["unsupported":"Incomplete capture or nonmonotonic reference clocks"]
        }
        let spanMS = Double(stop.cpu-cpuStart)*1e-6
        guard elapsed > 0, abs(spanMS-elapsed) < max(2,elapsed*0.02) else {
            return ["unsupported":"CPU clock does not match elapsed time","cpuSpanMS":spanMS,"elapsedMS":elapsed]
        }
        let scale = spanMS / Double(stop.gpu-gpuStart)
        let stride = MemoryLayout<MTLCounterResultTimestamp>.stride
        guard let data = try? samples.resolveCounterRange(0..<(frames*10)), data.count == frames*10*stride else {
            return ["unsupported":"Timestamp resolution failed or truncated"]
        }
        let ticks: [UInt64] = data.withUnsafeBytes { bytes in
            (0..<(frames*10)).map { bytes.loadUnaligned(fromByteOffset: stride*$0, as: MTLCounterResultTimestamp.self).timestamp }
        }
        let names = ["traceVertex","traceFragment","historyMip","lensVertex","lensFragment"]
        var rows = [[String:Any]]()
        var missing = [String:Int]()
        for frame in 0..<frames {
            var row = [String:Any]()
            for (pair,name) in names.enumerated() {
                let slot = frame*10 + pair*2, start = ticks[slot], end = ticks[slot+1]
                guard start != MTLCounterErrorValue, end != MTLCounterErrorValue,
                      start != 0, start >= gpuStart, end <= stop.gpu, end > start else {
                    missing[name,default:0] += 1; continue
                }
                // Export both ends, not just sums: some GPU stages overlap.
                row[name] = [Double(start-gpuStart)*scale, Double(end-gpuStart)*scale]
            }
            rows.append(row)
        }
        return ["intervalMS":rows, "missing":missing, "cpuSpanMS":spanMS,
                "elapsedMS":elapsed, "msPerTick":scale]
    }
}
