// Fixed-slot screen, not a general-purpose path. Reconstruct only the
// actual bit patterns of uniforms that are invariant over this plan.
// Reject a draw if any of those slots differs, including signed zero.
import Foundation

enum UniformStudy {
    static let stamps = [
        "base":ClearShafts.input,
        "bounds":"06af2395827eb0068041efd8ec7a8ab5d9e4e0da0d6c6b94e20ad84fec7fd2b6",
        "surface":"23ddec40e721b75fdbe511f47c7bfa9b920f9dc8709761bc812d6f9ede636d7d",
        "flow":"7c02702a727d602614ea0556b5c8a8ad9b749c15994945560c6521d4ed22ecee",
        "energy":"0d946fb67438ca796097c8ff9b2ec3164ca6b4d96f58178dfd8c548126c251a6",
        "scene":"5a8b98d0cfbcfcd1924e1747203146abb176057525b8b2b9cb1684aa5c90ba4b",
        "shape":"4c828ffbbc27103a6cf24f4a324b4b5bd43ae8a92faf967b659a33f63a51a814"
    ]
    private static let initial: [SIMD4<Float>] = {
        var schedule=FrameSchedule()
        let p=Probe.plan, first=p.frames[0]
        let f=schedule.step(first.scene,first.camera,SIMD2(p.width,p.height),DrawOptions(quality:0,accumulate:false))
        // Geometry offset is intentionally unknown here and never frozen.
        return f.uniforms(offset:.zero,seconds:first.time)
    }()
    private static let lighting:[Slot]=[.zenith,.horizon,.below,.sky,.bounce,.direct,.scattering,.rays,.haze,.halo]
    private static let motion:[Slot]=[.flow]
    private static let energy:[Slot]=[.erosion,.extinction]
    private static let box:[Slot]=[.origin,.span]
    private static let all=lighting+motion+energy

    static func slots(_ mode:String)->[Slot] {
        switch mode {
        case "surface": return lighting
        case "flow": return motion
        case "energy": return energy
        case "scene": return all
        case "shape": return all+box
        default: return []
        }
    }
    static func matches(_ args:[SIMD4<Float>],_ mode:String) -> Bool {
        guard args.count==initial.count,stamps[mode] != nil else { return false }
        for slot in slots(mode) {
            let i=slot.rawValue
            for j in 0..<4 where args[i][j].bitPattern != initial[i][j].bitPattern { return false }
        }
        return true
    }
    private static func scalar(_ f:Float)->String {
        "as_type<float>(0x"+String(f.bitPattern,radix:16)+"u)"
    }
    static func adjusted(_ entry:String,_ mode:String) -> String? {
        guard stamps[mode] != nil,Probe.digest(Data(entry.utf8))==ClearShafts.input else { return nil }
        if mode=="base" { return entry }
        guard let main=ShaftStudy.adjusted(entry,"bounds"),
              let a=main.range(of:"inline float3 traceFrame_skyLight(")?.lowerBound,
              let b=main.range(of:"inline float3 traceFrame_labBackground(",range:a..<main.endIndex)?.lowerBound else { return nil }
        var trace=String(main[a..<b])
        for key in slots(mode) {
            let value=initial[key.rawValue]
            let v3:[Slot]=[.zenith,.horizon,.below,.sky,.bounce,.direct,.flow,.origin,.span]
            let vector=v3.contains(key)
            let name="clParams."+String(describing:key)+(vector ? ".xyz" : ".x")
            let literal=vector ? "float3("+[value.x,value.y,value.z].map(scalar).joined(separator:",")+")" : scalar(value.x)
            guard trace.contains(name) else { return nil }
            trace=trace.replacingOccurrences(of:name,with:literal)
        }
        var output=String(main[..<a])
        output+=trace
        output+=main[b...]
        return output
    }
}
