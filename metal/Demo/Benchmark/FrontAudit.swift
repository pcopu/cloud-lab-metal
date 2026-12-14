// Fully fence and hash both complete images for every timing pose. A second
// sequence stresses history, controls and switching the field under a fallback.
// The timed command never includes capture, hashing or any of this audit work.
import Foundation

private enum Probe {
    static let plan = Plan()
    static let expanded = CommandLine.arguments.last == "front"
    static let moving = DrawOptions(quality:0,accumulate:false)
    struct Draw {
        let id: String
        let size: SIMD2<Int>
        let step: Step
        let options: DrawOptions
    }

    static func draws() -> [Draw] {
        let full = SIMD2(plan.width,plan.height)
        let small = SIMD2(192,117)
        var result = plan.frames.enumerated().map { i,f in
            Draw(id:"timeline-\(i)",size:full,step:f,options:moving)
        }
        for family in 0..<8 {
            let home = plan.frames[family*28]
            var scene = home.scene
            var view = home.camera
            func add(_ name: String, _ options: DrawOptions = moving, _ t: Double = 0,
                     _ size: SIMD2<Int> = SIMD2(192,117)) {
                result.append(Draw(id:"\(family)-"+name,size:size,
                                   step:Step(scene:scene,camera:view,time:t),options:options))
            }
            add("reset")
            add("history",DrawOptions(quality:0,accumulate:true))
            add("normal",DrawOptions())
            add("still",.still(sample:0))
            // Force the next eligible draw to rebuild the prefix, even
            // though its own form, field and light should already be cached.
            scene.seed &+= 1
            scene.pass = 1
            add("seed")
            scene.pass = 0
            add("after-seed")
            scene.elevation += 8
            add("light")
            view.roll = 0.65
            scene.shear = -1
            scene.lift = 1
            scene.swirl = -1
            add("wind",moving,-21.5,SIMD2(201,349))
            add("span",moving,42.5)
            add("long",moving,99.0 / scene.wind)
            add("tiny",moving,0,SIMD2(63,67))
            view.yaw = 3.141
            add("angle",moving,5.25)
            view = home.camera
            scene.erosion = 1.46
            add("erosion-out")
            scene.erosion = 1.45
            add("erosion-in")
            scene.shear = 1.1
            add("flow-out")
            scene.shear = 0
            add("return",moving,11.25,small)
        }
        return result
    }

    // Independent frame scheduling. The control is the current Cumulus
    // interior path, not an artificial all-generic renderer.
    static func expected() -> [[String:Any]] {
        var scheduler = FrameSchedule()
        var current = false
        return draws().map { draw in
            let f = draw.step
            let frame = scheduler.step(f.scene,f.camera,draw.size,draw.options)
            let args = frame.uniforms(offset:.zero,seconds:f.time)
            let primary = TraceEnvelope.padding(args) != nil
            let extended = expanded && !primary && MovingEnvelope.padding(args) != nil
            current = primary || extended || (current && !frame.fieldDirty)
            let counts = scheduler.counts
            return ["id":draw.id,"pixels":draw.size.x*draw.size.y,
                    "primary":primary,"extra":extended,"current":current,"write":frame.writeIndex,
                    "cache":[counts.form,counts.field,counts.light]]
        }
    }

    static func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(plan)
    }

    #if canImport(Metal)
    static func digest(_ data: Data) -> String {
        SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }

    static func report(_ device: MTLDevice, _ records: [[String:Any]], ready: Double? = nil) throws {
        var object: [String:Any] = ["plan":digest(try encode()),"contract":digest(FamilyStudy.contract(plan)),
                                   "device":device.name,"mode":expanded ? "front" : "base",
                                   "program":expanded ? MovingEnvelope.output : FlightTrace.pin,
                                   "records":records]
        if let ready { object["ready"] = ready }
        let body = try JSONSerialization.data(withJSONObject:object,options:[.sortedKeys])
        try FileHandle.standardOutput.write(contentsOf:body)
    }

    static func audit(_ device: MTLDevice) throws {
        let renderer = try createCloudRenderer(device:device)
        defer { renderer.dispose() }
        guard let r = renderer.resources, r.programs.envelope != nil,
              (r.programs.otherFlight != nil) == expanded else { fail("Missing selected pipeline.") }
        let items = draws()
        let truth = expected()
        var rows: [[String:Any]] = []
        var target: MTLTexture?
        var size = SIMD2<Int>.zero
        for (i,item) in items.enumerated() {
            try autoreleasepool {
                if size != item.size {
                    size = item.size
                    target = try r.surface(size.x,size.y,mips:false,label:"Frame \(i)")
                }
                guard let target else { fail("Missing frame target.") }
                let f = item.step
                try renderer.draw(f.scene,camera:f.camera,time:f.time,options:item.options,into:target)
                let captured = try renderer.capture(target,slices:false)
                let counts = renderer.counts
                var row = truth[i]
                guard let primary = row["primary"] as? Bool, let extra = row["extra"] as? Bool,
                      r.usedEnvelope == (primary || extra), row["current"] as? Bool == r.envelopeCurrent,
                      row["write"] as? Int == r.written,
                      row["cache"] as? [Int] == [counts.form,counts.field,counts.light],
                      let image = captured["final"], let history = captured["history"],
                      image.count == size.x*size.y*4, history.count == image.count
                else { fail("Unexpected coverage or schedule: "+item.id) }
                row["args"] = r.arguments.withUnsafeBytes { digest(Data($0)) }
                row["final"] = digest(image)
                row["history"] = digest(history)
                rows.append(row)
            }
        }
        try report(device,rows)
    }

    static func fail(_ reason: String) -> Never {
        FileHandle.standardError.write(Data((reason+"\n").utf8))
        exit(1)
    }
    static func clock() -> Double { CACurrentMediaTime()*1000 }

    // INSERT_SERIAL

    #endif
}

@main private struct Run {
    static func main() throws {
        #if canImport(Metal)
        guard CommandLine.arguments.count == 3,
              ["audit","timing"].contains(CommandLine.arguments[1]),
              ["base","front"].contains(CommandLine.arguments[2]),
              let device = MTLCreateSystemDefaultDevice() else {
            Probe.fail("Expected audit|timing base|front on an Apple GPU.")
        }
        if CommandLine.arguments[1] == "audit" { try Probe.audit(device) }
        else { try Probe.metal(device) }
        #else
        let rows = Probe.expected()
        let bytes = try JSONSerialization.data(withJSONObject:rows,options:[.sortedKeys])
        try FileHandle.standardOutput.write(contentsOf:bytes)
        #endif
    }
}
