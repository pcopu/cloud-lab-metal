// Real end-to-end draws. This is separate from all timing measurements.
// The first instance has the optional pipeline unavailable. The second
// loads the current production path, including its actual fallback logic.
private enum EngineSweep {
    struct Draw {
        let name: String
        let step: Step
        let size: SIMD2<Int>
        let options: DrawOptions
        let expected: Bool?
    }

    static func draws(moving: Bool = false) -> [Draw] {
        let plan = Probe.plan
        let full = SIMD2(plan.width,plan.height)
        let small = SIMD2(199,117)
        let options = DrawOptions(quality:0,accumulate:false)
        let start = plan.frames[0]
        var list = plan.frames.enumerated().map { i,f in
            Draw(name:"gate-\(i)",step:f,size:full,options:options,expected:true)
        }
        func add(_ name: String, _ s: Scene, _ active: Bool?, view: View? = nil,
                 size: SIMD2<Int>? = nil, time: Double = 0, mode: DrawOptions? = nil) {
            let step = Step(scene:s,camera:view ?? start.camera,time:time)
            list.append(Draw(name:name,step:step,size:size ?? small,options:mode ?? options,expected:active))
        }

        // The first eligible draw after a nonaccelerated field rebuild must
        // not reuse the old prefix. Deliberately keep the same seed on return.
        var s = start.scene
        for pass in 1...6 {
            s.seed &+= 1
            s.pass = pass
            add("inspect-\(pass)",s,false)
            s.pass = 0
            add("return-\(pass)",s,true)
        }
        let accumulate = DrawOptions(quality:0,accumulate:true)
        s.exposure += 0.1
        add("history-reset",s,true,mode:accumulate)
        add("history-blend",s,false,mode:accumulate)
        add("quality-one",s,false,mode:DrawOptions())
        add("still",s,false,mode:.still(sample:0))
        s.erosion = 1.46
        add("erosion-excluded",s,false)
        s.erosion = 1.45
        add("erosion-boundary",s,true)
        add("undersize",s,false,size:SIMD2(63,67))
        add("portrait",s,true,size:SIMD2(101,181))
        add("large-time",s,false,time:1001 / s.wind)
        var eye = start.camera
        eye.position.z = -5.8
        add("at-wall",s,moving,view:eye)
        eye.position.z = -5.78
        eye.roll = -1.35
        s.lift = -1
        s.shear = 1
        s.swirl = -1
        add("inside-wall",s,true,view:eye,time:-14)
        s.shear = 1.1
        add("flow-excluded",s,false,view:eye,time:-14)
        s = start.scene
        for key in lighting.keys.sorted() {
            s.lighting = key
            s.bearing = lighting[key]!.bearing
            s.elevation = lighting[key]!.elevation
            add("light-"+key,s,true,time:12)
        }
        for id in clouds.keys.sorted() {
            s.cloud = id
            let eligible = moving ? !["stratocumulus","sea"].contains(id) : id == start.scene.cloud
            add("family-"+id,s,eligible)
        }
        for id in experiences.keys.sorted() {
            let state = recipe(id)
            let camera = Camera(state.cloud,Double(small.x)/Double(small.y))
            camera.setMode(.fly,route:id)
            for second in [0,8,18,33,49] {
                camera.seek(Double(second))
                add("route-\(id)-\(second)",state,nil,view:camera.view,time:Double(second))
            }
        }
        return list
    }

    #if canImport(Metal)
    private static func compare(_ a: Data, _ b: Data) -> [Int] {
        if a == b { return [0,0,0,0,0] }
        var answer = [0,0,0,0,0]
        for i in stride(from:0,to:a.count,by:4) {
            var changed = false
            for k in 0..<4 {
                let delta = abs(Int(a[i+k])-Int(b[i+k]))
                if delta != 0 { changed = true }
                answer[k+1] = max(answer[k+1],delta)
            }
            if changed { answer[0] += 1 }
        }
        return answer
    }

    static func run(_ device: MTLDevice, moving: String? = nil) throws {
        let control = try createCloudRenderer(device:device)
        Probe.specializing = true
        let engine = try createCloudRenderer(device:device)
        guard let original = control.resources, let current = engine.resources,
              original.programs.envelope == nil, current.programs.envelope != nil else {
            Probe.fail("Missing independent pipeline selection.")
        }
        var images: [MTLTexture] = []
        var rows: [[String:Any]] = []
        var previous = SIMD2<Int>.zero
        for item in draws(moving:moving != nil) {
            try autoreleasepool {
                if previous != item.size {
                    images = try [original,current].map {
                        try $0.surface(item.size.x,item.size.y,mips:false,label:"Comparison")
                    }
                    previous = item.size
                }
                let step = item.step
                var captures = [[String:Data]]()
                for (index,renderer) in [control,engine].enumerated() {
                    try renderer.draw(step.scene,camera:step.camera,time:step.time,
                                      options:item.options,into:images[index])
                    captures.append(try renderer.capture(images[index],slices:false))
                }
                let a = control.counts, b = engine.counts
                guard !original.usedEnvelope,
                      item.expected.map({ $0 == current.usedEnvelope }) ?? true,
                      original.arguments == current.arguments, original.written == current.written,
                      a.form == b.form, a.field == b.field, a.light == b.light else {
                    Probe.fail("Unexpected dispatch or state for " + item.name)
                }
                var row: [String:Any] = ["name":item.name,"width":item.size.x,"height":item.size.y,
                    "active":current.usedEnvelope,"current":current.envelopeCurrent,
                    "caches":[a.form,a.field,a.light]]
                for part in ["final","history"] {
                    guard let lhs = captures[0][part], let rhs = captures[1][part],
                          lhs.count == item.size.x*item.size.y*4, lhs.count == rhs.count else {
                        Probe.fail("Missing complete " + part)
                    }
                    row[part] = compare(lhs,rhs)
                    row[part+"SHA"] = [Probe.digest(lhs),Probe.digest(rhs)]
                }
                rows.append(row)
            }
        }
        var report: [String:Any] = ["plan":Probe.digest(try Probe.encode()),"device":device.name,
            "pipelines":FlightTrial.pipelines,"records":rows]
        if let moving { report["moving"] = moving }
        let data = try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys])
        try FileHandle.standardOutput.write(contentsOf:data)
    }
    #endif
}
