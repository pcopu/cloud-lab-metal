import Foundation

// Isolate composition effects from the separately measured studies.
// Some composition controls retain the exact inner body for close checks.
private enum BoostStudy {
    static let stamps = [
        "base":SaturatedEnvelope.output,
        "prefix":PhaseStudy.stamps["prefix"]!,
        "fused":PhaseStudy.stamps["fused"]!,
        "bits":SignalStudy.stamps["bits"]!,
        "trim":SignalStudy.stamps["trim"]!,
        "entry":"9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c",
        "near":"9832db53795000d7afb42a9ee43ffaa7d640ddf175c9a4782fa7479b3656b5bd",
        "tail":"32da90ae190db46e0ce806bca8813f745d4c25215875b63907e0499f28f8df52",
        "tight":"5f91159981f4e64a3c919b845c46d3455ce4d246ce77b227c04da92a0bbc35da",
        "both":"9b24f67ca94494a24c81b72b0663b709231b64562754ce247f4c6d26c12cc233"
    ]

    static func mask(_ mode: String) -> Bool {
        !["base","prefix","fused"].contains(mode)
    }
    static func trimmed(_ mode: String) -> Bool { ["trim","entry","tight"].contains(mode) }

    static func adjusted(_ input: String, _ mode: String) -> String? {
        guard stamps[mode] != nil, Probe.digest(Data(input.utf8)) == stamps["base"] else { return nil }
        if mode == "base" { return input }
        if mode == "trim" || mode == "bits" { return SignalStudy.adjusted(input,mode) }
        let phase = ["prefix","entry","near"].contains(mode) ? "prefix" : (mode == "tail" ? "hot" : "fused")
        guard var code = PhaseStudy.adjusted(input,phase),
              Probe.digest(Data(code.utf8)) == PhaseStudy.stamps[phase] else { return nil }
        if !mask(mode) { return code }
        if trimmed(mode) {
            guard let controls = SignalStudy.adjusted(input,"trim"),controls.hasPrefix(input) else { return nil }
            return code+controls.dropFirst(input.count)
        }

        // Delegate all bit setup and original helper signatures to the
        // pinned study. Only add the test after the original near prologue.
        guard let original = SignalStudy.adjusted(input,"bits"),
              Probe.digest(Data(original.utf8)) == SignalStudy.stamps["bits"],
              let build = original.range(of:"kernel void buildLocalRayMask(")?.lowerBound else { return nil }
        let start = "inline float3 traceFrame_integrate("
        guard let a = code.range(of:start)?.lowerBound,
              let b = code.range(of:"\n  T*=smoothstep(",range:a..<code.endIndex)?.lowerBound,
              let p = original.range(of:"uint relativeBand =")?.lowerBound,
              let q = original.range(of:"float3 p=traceFrame_advect(",range:p..<build)?.lowerBound else { return nil }
        let body = String(code[a..<b])
        let marker = "float3 p=traceFrame_advect"
        guard body.components(separatedBy:marker).count == (phase == "prefix" ? 2 : 3) else { return nil }
        let patched = body.replacingOccurrences(of:marker,with:String(original[p..<q])+marker)
        code.replaceSubrange(a..<b,with:patched)
        for (key,until) in [(start,"float2 envelope"),("fragment float4 traceFrame(","device const float2* raysByTile"),("traceFrame_integrate(","raysByTile[")] {
            guard let r = original.range(of:key,options:.backwards,range:original.startIndex..<build),
                  let end = original.range(of:until,range:r.upperBound..<build)?.lowerBound,
                  let old = code.range(of:key+until) else { return nil }
            code.replaceSubrange(old,with:original[r.lowerBound..<end]+until)
        }
        return code+"\n"+original[build...]
    }
}
