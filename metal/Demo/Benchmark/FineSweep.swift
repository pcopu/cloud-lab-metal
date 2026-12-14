// A parity-only route, never used by the viewer or standard speed test.
// Keep each still and accumulation sequence in order in both arms.
private enum EngineSweep {
    struct Draw {
        let family: Int
        let label: String
        let state: Scene
        let camera: View
        let seconds: Double
        let options: DrawOptions
        let size: SIMD2<Int>
        var name: String { "f-\(family)-" + label }
        var step: Step { Step(scene:state,camera:camera,time:seconds) }
        var expected: Bool? { family != 5 && family != 7 && label != "diagnostic" && label != "unguarded" }
    }
    // The schedule seal identifies the ordered resets and sample requests.
    // The independent host seal additionally covers every packed Float32
    // word (including camera, motion, quality, subpixel, blend and offset).
    static func request(_ stream: [Draw]) -> Data {
        let stamps: [String] = stream.map { item in
            let q = item.options
            return [item.name,String(item.size.x),String(item.size.y),String(q.quality),
                    q.accumulate ? "1" : "0",String(q.history.bitPattern,radix:16),
                    String(item.seconds.bitPattern,radix:16)].joined(separator:"\t")
        }
        return Data(stamps.joined(separator:"\n").utf8)
    }

    static func draws() -> [Draw] {
        let small = SIMD2(192,117), full = SIMD2(1283,779)
        var rows = [Draw]()
        for family in 0..<8 {
            let player = Playback(width:1120,height:680,scale:2,reducedMotion:true)
            player.selectCloud(Playback.families[family])
            player.tick(milliseconds:0)
            precondition(player.options.quality == 2 && !player.options.accumulate)
            var scene = player.state
            func add(_ label: String, _ options: DrawOptions, _ t: Double = 0,
                     _ size: SIMD2<Int> = SIMD2(192,117)) {
                rows.append(Draw(family:family,label:label,state:scene,camera:player.camera.view,
                                 seconds:t,options:options,size:size))
            }
            let repeats = family == 5 || family == 7
            add("home",player.options,0,repeats ? small : full)
            player.camera.rotate(0.1,-0.05)
            add("scrub",player.options,1.25)
            for i in 0..<8 { add("still-\(i)",.still(sample:i),2.75) }
            for i in 0..<4 { add("default-\(i)",DrawOptions(),2.75+Double(i)*0.1) }
            for i in 0..<3 { add("motion-\(i)",DrawOptions(quality:0,accumulate:i>0),Double(i)*0.1) }
            scene.pass = 3
            add("diagnostic",player.options)
            scene.pass = 0
            add("return",DrawOptions(),0)
            scene.shear = 1.05
            add("unguarded",DrawOptions(),0)
            scene = player.state
            if family == 0 || family == 6 {
                for i in 0..<3 { add("full-still-\(i)",.still(sample:i),0.5,full) }
                for i in 0..<2 { add("full-standard-\(i)",DrawOptions(),0.5,full) }
            }
        }
        return rows
    }
}
