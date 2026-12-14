// Offline cost screen only. These transformations are never loaded by the app.
import Foundation

private enum MarchStudy {
    // A fixed dictionary of named transformations, not arbitrary substitutions.
    static let stamps = [
        "base":TraceEnvelope.output,
        "rim":"26da6c72da5cac3675a6737d106d4102bf3b87a33e8f820208a901b651c64c83",
        "beam":"adab274517f9745421419f9dda7673391224ff3ff96e83340170d52dbec85de0",
        "sky":"49d348d3d7087f4e6356fd2f20243e7f541aee497e06291851b38fda908d5e79",
        "joint":"dc1b2430d564b922a0d969dc8b689741c33f8cf003787dfac321090fca68c2f6"
    ]

    static func adjusted(_ shader: String, _ mode: String) -> String? {
        guard stamps[mode] != nil else { return nil }
        var code = shader
        func once(_ key: String, _ new: String) -> Bool {
            guard let r = code.range(of:key),
                  code.range(of:key,range:r.upperBound..<code.endIndex) == nil else { return false }
            code.replaceSubrange(r,with:new)
            return true
        }

        if mode == "rim" || mode == "joint" {
            // The second trilinear lookup contributes [-.04656,.04944]
            // before erosion. Return a sentinel only when the NEXT operation,
            // smoothstep, must saturate either way. Never reuse the rounded
            // prefix for uncertain samples. Keep fine/inspection code intact.
            guard let a = code.range(of:"float ripple=")?.upperBound,
                  let b = code.range(of:"+.096f*traceFrame_cell",range:a..<code.endIndex)?.lowerBound,
                  !code[a..<b].contains(";") else { return nil }
            let marker = "float4 b=traceFrame_noise3("
            let clipped = """
            if (!fine) {
                float prefix = \(code[a..<b]);
                float erosion = clParams.erosion.x;
                if (d + erosion*(prefix + 0.0496f) < -0.0185f) return -0.5f;
                if (d + erosion*(prefix - 0.0467f) >  0.1815f) return  0.5f;
              }
            """
            guard once(marker,clipped+"\n  "+marker) else { return nil }
        }
        if mode == "beam" || mode == "joint" {
            // When q is strictly inside its physical box, the ray starts
            // at zero with a positive exit; neither depth nor attenuation
            // changes. A margin, all exterior points and walls use the old path.
            let marker = "float2 interval=traceFrame_intersect("
            let inside = """
            bool interior = all(abs(q-clParams.origin.xyz) < 0.5f*clParams.span.xyz-0.0001f);
                  float2 interval=interior ? float2(0.0f,1.0f) : traceFrame_intersect(
            """
            guard once(marker,inside) else { return nil }
        }
        if mode == "sky" || mode == "joint" {
            // The two sky vectors have no consumers inside the march. Move
            // the original call, not a numerical approximation of it.
            guard let a = code.range(of:"  float3 air;\n  float3 bg=traceFrame_skyLight(")?.lowerBound,
                  let call = code.range(of:"float3 bg=traceFrame_skyLight(",range:a..<code.endIndex)?.upperBound,
                  let b = code.range(of:";\n",range:call..<code.endIndex)?.upperBound
                else { return nil }
            let sky = String(code[a..<b])
            let marker = "  float fog=1.f-exp("
            guard once(sky,""),once("float3 background,float3 air,",""),
                  once("bg,air,transmittance","transmittance"),
                  once(marker,sky.replacingOccurrences(of:"float3 bg=",with:"float3 background=")+marker)
                else { return nil }
        }
        return code
    }
}

#if canImport(Metal)
private enum ScreenLog {
    static var pipelines: [String] = []
    static var draws = 0
    static var mode: String {
        if Probe.variant == "pixels" {
            guard CommandLine.arguments.count == 3 else { Probe.fail("Choose a shader for pixels.") }
            return Probe.specializing ? CommandLine.arguments[2] : "base"
        }
        return Probe.variant
    }
    static func compileInput(_ s: String) -> String? {
        guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,
              let code = MarchStudy.adjusted(s,mode),
              let stamp = MarchStudy.stamps[mode],
              Probe.digest(Data(code.utf8)) == stamp else { return nil }
        pipelines.append(stamp)
        return code
    }
    static func validate() {
        let web = Probe.variant == "web", pixels = Probe.variant == "pixels"
        let arms = web ? [] : (pixels ? ["base",mode] : [mode])
        let expected = arms.compactMap { MarchStudy.stamps[$0] }
        guard expected.count == arms.count, expected == pipelines,
              draws == (web ? 0 : (pixels ? 22 : Probe.plan.frames.count)) else {
            Probe.fail("Requested study pipelines did not render every draw.")
        }
    }
}
#endif
