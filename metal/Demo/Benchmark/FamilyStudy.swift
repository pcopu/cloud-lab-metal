// Private benchmark adapter, not linked to the app. The ordinary moving
// preset is unchanged. Try literal substitutions for the seven other kinds.
private enum FamilyStudy {
    static let pinned = [
        "e20b04019dfdeea8ef35ecf86679c049da5c9bc3c59077be47df567bc40b17b5",
        "71933cdede197baf770fa0687e7bb4d00edbffc9f9999b18f7dc9dd190bede96",
        "367b3eeef48bbbf420fbcca8c1b2423c313dc3a00f0ce4e39989c633e3ef761c",
        "3ba8be850a6273e6619dd0e815f2c28d73c634fc670e94f54a82909aa4054231",
        "304d9d9316f98fe31bc3f135dba244013564e3d9a16d2bd9781eb98e48a62ca4",
        "26dc7542c0a84626267085e93f16cb71061dd8077fd7c903e0480ca864d0efbf",
        "effb3588f0399e7a40225b02c2b17cf0c935f5ff308ebb79d2013efdcf510fc8",
        "1cf79914ef8cb414a73e7564a0863ea25900ea117f9757480214ba94d0d58913"
    ]

    static func kind(_ args: [SIMD4<Float>]) -> Int? {
        guard args.count == Slot.allCases.count, args[Slot.quality.rawValue].x.bitPattern == 0,
              args[Slot.diagnostic.rawValue].x.bitPattern == 0,
              args[Slot.blend.rawValue].x.bitPattern == 0,
              let value = Int(exactly:args[Slot.kind.rawValue].x), (1...7).contains(value)
            else { return nil }
        return value
    }

    static func source(_ bytes: Data, kind: Int, digest: (Data)->String) -> String? {
        guard (1...7).contains(kind), digest(bytes) == FlightTrace.pin else { return nil }
        var source = String(decoding:bytes,as:UTF8.self)
        guard let a = source.range(of:"inline float4 traceFrame_noise3(")?.lowerBound,
              let b = source.range(of:"inline float3 finishFrame_")?.lowerBound, a < b else { return nil }
        var stage = String(source[a..<b])
        for (expression,value) in [("int(clParams.kind.x)",String(kind)),("int(clParams.quality.x)","0"),
                                    ("int(clParams.diagnostic.x)","0"),("clParams.blend.x","0.f")] {
            guard stage.contains(expression) else { return nil }
            stage = stage.replacingOccurrences(of:expression,with:value)
        }
        source.replaceSubrange(a..<b,with:stage)
        return digest(Data(source.utf8)) == pinned[kind] ? source : nil
    }

    // Swift runtimes can differ in the last Double bit of sin/cos. Check
    // both an exact local plan identity and all portable Float32 draw data.
    // Do not run the shape builder inside the timed interval: the shape
    // seed is included separately and its deterministic offset zeroed here.
    static func contract(_ plan: Plan) -> Data {
        var scheduler = FrameSchedule()
        var bytes = Data()
        for item in plan.frames {
            let record = scheduler.step(item.scene,item.camera,SIMD2(plan.width,plan.height),
                                        DrawOptions(quality:0,accumulate:false))
            var seed = item.scene.seed.littleEndian
            withUnsafeBytes(of:&seed) { bytes.append(contentsOf:$0) }
            record.uniforms(offset:.zero,seconds:item.time).withUnsafeBytes {
                bytes.append(contentsOf:$0)
            }
        }
        return bytes
    }

    static func steps() -> [Step] {
        let starting = Passage(width:1120,height:680,scale:2)
        let sorted = clouds.keys.sorted { clouds[$0]!.kind < clouds[$1]!.kind }
        precondition(sorted.map { clouds[$0]!.kind } == Array(0...7))
        var result = [Step]()
        for id in sorted {
            var state = starting.scene
            state.cloud = id
            // First use Home with live animation, exactly as on selecting a
            // cloud. Then fly the family's own guide, not the default guide.
            let camera = Camera(id,1120.0/680.0)
            for i in 0..<16 {
                result.append(Step(scene:state,camera:camera.view,time:Double(i)/60))
            }
            camera.setMode(.fly)
            for i in 0..<12 {
                let t = 8.0 + Double(i)/60
                camera.seek(t)
                result.append(Step(scene:state,camera:camera.view,time:t))
            }
        }
        return result
    }

    #if canImport(Metal)
    static func compare(_ device: MTLDevice) throws {
        let a = try createCloudRenderer(device:device)
        Probe.specializing = true
        let b = try createCloudRenderer(device:device)
        defer { a.dispose(); b.dispose() }
        guard let base = a.resources, let test = b.resources,
              base.programs.families.isEmpty, test.programs.families.count == 7,
              base.programs.envelope != nil, test.programs.envelope != nil else {
            Probe.fail("Missing independent program sets.")
        }
        var rows = [[String:Any]]()
        let large = [try base.surface(Probe.plan.width,Probe.plan.height,mips:false,label:"Family A"),
                     try test.surface(Probe.plan.width,Probe.plan.height,mips:false,label:"Family B")]
        let small = [try base.surface(192,117,mips:false,label:"Guard A"),
                     try test.surface(192,117,mips:false,label:"Guard B")]
        let move = DrawOptions(quality:0,accumulate:false)
        func draw(_ index: Int, _ label: String, _ targets: [MTLTexture], _ options: DrawOptions,
                  _ eligible: Bool, pass: Int = 0) throws {
            try autoreleasepool {
                let f = Probe.plan.frames[index]
                var state = f.scene
                state.pass = pass
                let before = test.programs.families.hits
                var captures = [[String:Data]]()
                for (j,r) in [a,b].enumerated() {
                    try r.draw(state,camera:f.camera,time:f.time,options:options,into:targets[j])
                    captures.append(try r.capture(targets[j],slices:false))
                }
                let kind = index/28
                var expected = before
                if eligible && kind != 0 { expected[kind] += 1 }
                let l = a.counts, r = b.counts
                guard base.arguments == test.arguments, base.written == test.written,
                      base.usedEnvelope == test.usedEnvelope, l.form == r.form,
                      l.field == r.field, l.light == r.light,
                      test.programs.families.hits == expected,
                      label != "blend" || test.arguments[Slot.blend.rawValue].x > 0 else {
                    Probe.fail("Changed dispatch, schedule or draw arguments: " + label)
                }
                var result: [String:Any] = ["kind":kind,"frame":index,"view":label,
                    "active":expected != before,"pixels":targets[0].width*targets[0].height]
                for part in ["final","history"] {
                    guard let lhs = captures[0][part], let rhs = captures[1][part],
                          lhs.count == targets[0].width*targets[0].height*4, lhs.count == rhs.count
                    else { Probe.fail("Missing " + part) }
                    result[part] = difference(lhs,rhs)
                    result[part+"SHA"] = [Probe.digest(lhs),Probe.digest(rhs)]
                }
                rows.append(result)
            }
        }
        for i in stride(from:0,to:224,by:28) {
            try draw(i,"home",large,move,true)
            try draw(i+16,"guide",large,move,true)
            try draw(i+27,"later",large,move,true)
            try draw(i,"restart",small,move,true)
            try draw(i,"blend",small,DrawOptions(quality:0,accumulate:true),false)
            try draw(i,"normal",small,DrawOptions(quality:1,accumulate:false),false)
            try draw(i,"still",small,.still(sample:0),false)
            try draw(i,"inspection",small,move,false,pass:1)
        }
        let evidence: [String:Any] = ["plan":Probe.digest(try Probe.encode()),"device":device.name,
                                     "contract":Probe.digest(contract(Probe.plan)),
                                     "hits":test.programs.families.hits,"records":rows]
        try FileHandle.standardOutput.write(contentsOf:JSONSerialization.data(withJSONObject:evidence,options:[.sortedKeys]))
    }

    static func difference(_ a: Data, _ b: Data) -> [Int] {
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
    #endif
}

#if canImport(Metal)
final class FamilyPipelines {
    private var warm = [Int:MTLRenderPipelineState]()
    private(set) var hits = [Int](repeating:0,count:8)
    var count: Int { warm.count }
    var isEmpty: Bool { warm.isEmpty }

    init(_ device: MTLDevice, _ bytes: Data, _ options: MTLCompileOptions,
         render: (MTLLibrary)throws->MTLRenderPipelineState) throws {
        guard Probe.variant == "special" || (Probe.variant == "pixels" && Probe.specializing) else { return }
        for i in 1...7 {
            guard let code = FamilyStudy.source(bytes,kind:i,digest:Probe.digest) else {
                Probe.fail("Family program is not pinned.")
            }
            warm[i] = try render(device.makeLibrary(source:code,options:options))
        }
    }
    func select(_ args: [SIMD4<Float>]) -> MTLRenderPipelineState? {
        guard !warm.isEmpty, let i = FamilyStudy.kind(args), let result = warm[i] else { return nil }
        hits[i] += 1
        return result
    }
}
#endif
