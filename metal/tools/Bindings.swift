import Foundation
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
for specPath in CommandLine.arguments.dropFirst(2) {
    let input = try Replay.load(URL(fileURLWithPath: specPath))
    var schedule = FrameSchedule()
    var geometry: Form?
    var values: [[[String: [UInt32]]]] = []
    for item in input.frames {
        var rows: [[String: [UInt32]]] = []
        for i in 0..<max(1, item.samples) {
            let candidate = schedule.step(item.state,item.camera,SIMD2(item.width,item.height),
                                         item.samples > 0 ? .still(sample:i) : item.options)
            if candidate.formDirty { geometry = buildForm(candidate.state.cloud, candidate.state.seed) }
            let args = candidate.uniforms(offset:geometry!.offset,seconds:item.seconds)
            var fields: [String: [UInt32]] = [:]
            for slot in Slot.allCases {
                let v = args[slot.rawValue]
                fields[String(describing:slot)] = [v.x.bitPattern,v.y.bitPattern,v.z.bitPattern,v.w.bitPattern]
            }
            rows.append(fields)
        }
        values.append(rows)
    }
    try JSONEncoder().encode(values).write(to:out.appendingPathComponent(input.group + ".swift.json"))
}
