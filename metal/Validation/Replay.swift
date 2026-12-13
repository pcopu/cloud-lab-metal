@_spi(Parity) import CloudLabMetal
import Foundation

struct Replay: Decodable {
    struct Request: Decodable {
        let id: String
        let state: Scene
        let camera: View
        let width, height: Int
        let seconds: Double
        let samples, quality: Int
        let accumulate, slices: Bool
        let history: Double
        var options: DrawOptions { DrawOptions(quality:quality,accumulate:accumulate,history:history) }
    }

    struct Metadata: Encodable {
        let id: String
        let draws: [DrawRecord]
        let counters: BuildCounts
    }

    struct Completion: Encodable {
        let group: String
        let frames: Int
    }

    let revision, group: String
    let frames: [Request]

    static func load(_ input: URL) throws -> Replay {
        let result = try JSONDecoder().decode(Self.self,from:Data(contentsOf:input))
        guard result.revision == sourceRevision, !result.frames.isEmpty,
              Set(result.frames.map(\.id)).count == result.frames.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for f in result.frames {
            guard f.id.range(of:"^[a-zA-Z0-9][a-zA-Z0-9.-]*$",options:.regularExpression) != nil,
                  (1...1920).contains(f.width), (1...1920).contains(f.height), (0...8).contains(f.samples),
                  clouds[f.state.cloud] != nil, lighting[f.state.lighting] != nil else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        return result
    }
}

public enum ScheduleCheck {
    public static func run(output: URL, input: URL) throws {
        let spec = try Replay.load(input)
        var schedule = FrameSchedule()
        let entries = spec.frames.map { frame -> Replay.Metadata in
            let draws = (0..<max(1,frame.samples)).map { sample in
                schedule.observe(frame.state, camera:frame.camera,width:frame.width,height:frame.height,
                                 options:frame.samples > 0 ? .still(sample:sample) : frame.options)
            }
            return Replay.Metadata(id:frame.id,draws:draws,counters:schedule.counts)
        }
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        try JSONEncoder().encode(entries).write(to:output.appendingPathComponent("schedule.json"),options:.atomic)
    }
}
