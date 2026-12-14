// Local audit CLI. Compiled in the same file as the pinned moving study,
// replacing only its entry point. No renderer or display is started.
@main private enum MotionBindings {
    struct Input: Encodable {
        let id: String
        let width, height, quality: Int
        let accumulate: Bool
        let history, seconds: Double
        let state: Scene
        let camera: View
        // Each item here represents a single explicit draw, including the
        // still control. No extra jitter sequence should be synthesized.
        let samples = 0
    }
    struct Request: Encodable { let frames: [Input] }

    static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let group = CommandLine.arguments[2]
        var schedule = FrameSchedule()
        var shape: Form?
        var inputs: [Input] = []
        var packed: [[[String: [UInt32]]]] = []
        for d in Probe.draws() {
            let step = d.step, options = d.options
            let frame = schedule.step(step.scene, step.camera, d.size, options)
            if frame.formDirty { shape = buildForm(frame.state.cloud, frame.state.seed) }
            let args = frame.uniforms(offset: shape!.offset, seconds: step.time)
            var fields: [String: [UInt32]] = [:]
            for slot in Slot.allCases {
                let v = args[slot.rawValue]
                fields[String(describing: slot)] = [v.x.bitPattern,v.y.bitPattern,v.z.bitPattern,v.w.bitPattern]
            }
            packed.append([fields])
            inputs.append(Input(id:d.id, width:d.size.x, height:d.size.y, quality:options.quality,
                                accumulate:options.accumulate, history:options.history, seconds:step.time,
                                state:step.scene, camera:step.camera))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func write(_ bytes: Data, _ ext: String) throws {
            try bytes.write(to:out.appendingPathComponent(group + ext), options:.withoutOverwriting)
        }
        // Do not bridge through JSONSerialization. The Vortex starting yaw
        // can be -0, which must survive unchanged through the GL upload.
        try write(encoder.encode(Request(frames:inputs)), ".json")
        try write(encoder.encode(packed), ".swift.json")
        try write(FamilyStudy.contract(Probe.plan), ".contract")
        try write(JSONSerialization.data(withJSONObject:Probe.expected(), options:[.sortedKeys]), ".schedule")
    }
}
