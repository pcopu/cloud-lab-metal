// Single fragment, same march samples. Specialization is only reachable
// after production's exact box, quality, noise and coordinate guards.
import Foundation

private enum PhaseStudy {
    static let stamps = [
        "base":SaturatedEnvelope.output,
        "prefix":"c05617c1bee33acba7c250e0c0472652397dfbc4d73662384333f53e10408f0b",
        "range":"b1c60dc77a3ff14a1f8a69412435113be729928c12a81f1aa2d2d254f60943ef",
        "stride":"3509a30eaefa66b2cb132258f53cd9963cb0c8bf3e65a36b69a8f1a34d9950ef",
        "hot":"e4cd0815933b5a84e6141e98a20398918ddd9cbe00555282922b96a52b85a750",
        "shape":"3826ad9c63f17b9c0b56cc7aea4c59132d0ed349956612f874c4fd91f4438c20",
        "clock":"9631f195007f8785edcd13afeb3f091290284af3924edf86e9f98e35cd7fca8e",
        "fused":"45cc000403b232db7ab66509a6278978590232a77045884534cfd5b4133a89d1"
    ]

    static func adjusted(_ input: String, _ mode: String) -> String? {
        guard stamps[mode] != nil, Probe.digest(Data(input.utf8)) == stamps["base"] else { return nil }
        if mode == "base" { return input }
        var code = input
        if mode == "clock" || mode == "fused" {
            guard let hoisted = precompute(code) else { return nil }
            code = hoisted
        }
        if mode == "shape" || mode == "fused" {
            // TraceEnvelope.padding requires both exact float3 values. Do
            // not specialize integration controls or the other kernels.
            guard let a = code.range(of:"inline float3 traceFrame_coord(")?.lowerBound,
                  let b = code.range(of:"inline float3 traceFrame_labBackground(")?.lowerBound,
                  a < b else { return nil }
            let fixed = String(code[a..<b])
                .replacingOccurrences(of:"clParams.origin.xyz",with:"float3(0.f,2.f,0.f)")
                .replacingOccurrences(of:"clParams.span.xyz",with:"float3(11.6f,7.5f,11.6f)")
            code.replaceSubrange(a..<b,with:fixed)
        }
        let peel = ["prefix","hot","fused"].contains(mode)
        let wet = ["range","hot","fused"].contains(mode)
        let ramp = mode == "stride"
        if !peel && !wet && !ramp { return code }

        guard let a = code.range(of:"inline float3 traceFrame_integrate(")?.lowerBound,
              let loop = code.range(of:"for(int i=0;i<1024;++i){",range:a..<code.endIndex),
              let stop = code.range(of:"\n  }\n  T*=",range:loop.upperBound..<code.endIndex),
              let reject = code.range(of:"if (t+jitter*ds < envelope.x)",range:loop.upperBound..<stop.lowerBound),
              let p = code.range(of:"float3 p=traceFrame_",range:reject.upperBound..<stop.lowerBound)?.lowerBound
        else { return nil }
        let step = String(code[loop.upperBound..<reject.lowerBound])
        var body = String(code[loop.upperBound..<stop.lowerBound])
        var replacement = "{\n  int i=0;\n"
        if peel {
            // t is nonnegative, ds positive and nondecreasing, and jitter
            // in [0,1). Keep the original recurrence; no logarithmic jump,
            // float inversion or handoff between GPU stages. Do not advance
            // or count the first sample whose position passes the guard.
            replacement += "  for(;i<1024;++i){"+step
                + "if (!(t+jitter*ds < envelope.x)) break;\n    t+=ds;\n  }\n"
            body = step + code[p..<stop.lowerBound]
        }
        if wet || ramp {
            let cut = wet ? "1.4f" : ".72f"
            replacement += "  for(;i<1024 && t<"+cut+";++i){"+body+"\n  }\n"
            // The second loop never sees the falling side of the wet
            // branch or the rising side of the step-size smoothstep.
            if wet {
                guard let a = body.range(of:"if(t<1.4f){")?.lowerBound,
                      let b = body.range(of:"float w=T*(",range:a..<body.endIndex)?.lowerBound,
                      !body[a..<b].contains("continue") else { return nil }
                body.removeSubrange(a..<b)
            }
            let term = "smoothstep(.0f,.72f,t)"
            guard body.components(separatedBy:term).count == 2 else { return nil }
            body = body.replacingOccurrences(of:term,with:"1.f")
        }
        replacement += "  for(;i<1024;++i){"+body+"\n  }"
        code.replaceSubrange(loop.lowerBound..<stop.lowerBound,with:replacement)
        return code
    }

    // Lift the existing scalar expressions verbatim. The same position-
    // dependent rotation, billow, trilinear footprint and wetness remain.
    private static func precompute(_ text: String) -> String? {
        guard let a = text.range(of:"inline float3 traceFrame_advect(")?.lowerBound,
              let b = text.range(of:"inline float traceFrame_cell(",range:a..<text.endIndex)?.lowerBound,
              let c = text.range(of:"inline float3 traceFrame_integrate(",range:b..<text.endIndex)?.lowerBound,
              let d = text.range(of:"inline float3 traceFrame_labBackground(",range:c..<text.endIndex)?.lowerBound
        else { return nil }
        let original = String(text[a..<b])
        var helper = original
        var march = String(text[c..<d])
        let call = "traceFrame_advect("
        let timed = "traceFrame_advectTimed("
        guard helper.components(separatedBy:call).count == 2,
              march.components(separatedBy:call).count == 3,
              let t = helper.range(of:"float t=")?.lowerBound,
              let end = helper.range(of:";\n",range:t..<helper.endIndex)?.upperBound else { return nil }
        let clock = String(helper[t..<end])
        let factors = ["sin(t)*.84f","sin(t*.86f)",".22f*sin(t*1.67f)","sin(.68f*t)"]
        for (i,f) in factors.enumerated() {
            guard helper.components(separatedBy:f).count == 2 else { return nil }
            helper = helper.replacingOccurrences(of:f,with:"osc[\(i)]")
        }
        helper = helper.replacingOccurrences(of:call,with:timed+"float4 osc, ")
        march = march.replacingOccurrences(of:call,with:timed+"osc, ")
        guard let start = march.range(of:"float2 bounds=")?.lowerBound else { return nil }
        let initTime = "float4 osc;\n  { "+clock+"    osc = float4("+factors.joined(separator:",")+");\n  }\n  "
        march.insert(contentsOf:initTime,at:start)
        var code = text
        code.replaceSubrange(c..<d,with:march)
        code.insert(contentsOf:helper,at:b)
        return code
    }
}
