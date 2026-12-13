import Foundation
#if canImport(Metal)
import Metal
@_spi(Parity) import CloudLabMetal
#endif

public enum MetalCheck {
    public static func run(output: URL, input: URL) throws {
        #if canImport(Metal)
        let spec = try Replay.load(input)
        let capture = try Capture(output)
        let save = capture.emit
        let shader = try CloudResource.shaderSource()
        guard Capture.hash(shader) == CaptureBuild.metal,
              Capture.hash(try CloudResource.noise()) == CaptureBuild.noise else {
            throw CloudErrorForCheck("Metal resources differ from the prepared revision.")
        }
        guard let device = MTLCreateSystemDefaultDevice() else { throw CloudErrorForCheck("No system Metal device.") }
        let info = [
            "gpu":device.name, "system":ProcessInfo.processInfo.operatingSystemVersionString,
            "compiler":"Metal runtime, MSL 2.4, fast mode + fast functions", "revision":sourceRevision
        ]
        if capture.directory != nil { print("Rendering \(spec.frames.count) frames on \(device.name)") }
        try save("request.json",Data(contentsOf:input))
        try save("environment.json",JSONEncoder().encode(info))
        let engine = try createCloudRenderer(device:device)
        guard try engine.profile() == nil else { throw CloudErrorForCheck("Pre-draw profile must be empty.") }
        for frame in spec.frames {
            try autoreleasepool {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:frame.width,
                                                                 height:frame.height,mipmapped:false)
                d.storageMode = .private
                d.usage = [.renderTarget,.shaderRead]
                guard let target = device.makeTexture(descriptor:d) else { throw CloudErrorForCheck("Missing destination.") }
                if frame.samples > 0 {
                    try engine.still(frame.state,camera:frame.camera,time:frame.seconds,samples:frame.samples,into:target)
                } else {
                    try engine.draw(frame.state,camera:frame.camera,time:frame.seconds,options:frame.options,into:target)
                }
                let captures = try engine.capture(target,slices:frame.slices)
                for (part,data) in captures { try save(frame.id+"."+part,data) }
                guard let profile = try engine.profile(), profile.values.count == 1024 else {
                    throw CloudErrorForCheck("Missing 256-sample profile.")
                }
                try save(frame.id+".probe",Data(profile.values))
                try save(frame.id+".lobes",profile.lobes.withUnsafeBytes { Data($0) })
                let metadata = Replay.Metadata(id:frame.id,draws:engine.lastDraws,counters:engine.counts)
                try save(frame.id+".json",JSONEncoder().encode(metadata))
                if capture.directory != nil { print(frame.id,engine.counts) }
            }
        }
        engine.dispose()
        engine.dispose()
        let second = try createCloudRenderer(device:device)
        guard try second.profile() == nil else { throw CloudErrorForCheck("Stale profile on reinitialization.") }
        second.dispose()
        let complete = Replay.Completion(group:spec.group,frames:spec.frames.count)
        try save("complete.json",JSONEncoder().encode(complete))
        try capture.seal(backend:"Metal",source:shader)
        #else
        throw CloudErrorForCheck("No Metal framework on this host. Run the host and schedule replays here instead.")
        #endif
    }
}

private struct CloudErrorForCheck: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
