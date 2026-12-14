import Foundation

/// Cost experiment for the strictly inside, quality-zero cumulus shader.
enum StepLadder {
    static let input = "26da6c72da5cac3675a6737d106d4102bf3b87a33e8f820208a901b651c64c83"
    static let output = "f6fb4db7d032ec7bb236b153d55e58f59f085c233851f7ecce004f4333881122"
    static let count = 1024
    static let index = 2

    static func source(_ text: String, digest: (Data) -> String) -> String? {
        guard digest(Data(text.utf8)) == input,
              let code = generate(text),
              digest(Data(code.utf8)) == output else { return nil }
        return code
    }

    private static func generate(_ text: String) -> String? {
        guard let marchStart = text.range(of:"inline float3 traceFrame_integrate(")?.lowerBound,
              let marchEnd = text.range(of:"  T*=smoothstep(",range:marchStart..<text.endIndex)?.lowerBound,
              let screen = text.range(of:"fragment float4 traceFrame(")?.lowerBound,
              let step = text.range(of:"    float ds=stepSize*",range:marchStart..<marchEnd)?.lowerBound,
              let stepEnd = text.range(of:";",range:step..<marchEnd)?.upperBound,
              let length = text.range(of:"  float stepSize=",range:marchStart..<step)?.lowerBound,
              let lengthEnd = text.range(of:";",range:length..<step)?.upperBound,
              let skip = text.range(of:"if (t+jitter*ds < envelope.x)",range:stepEnd..<marchEnd)?.lowerBound,
              let advance = text.range(of:"    t+=ds;\n",range:skip..<marchEnd)?.lowerBound,
              advance < marchEnd, marchEnd < screen
        else { return nil }

        let recur = text[step..<stepEnd]
        let stepLength = text[length..<lengthEnd]
        let march = String(text[marchStart..<marchEnd])
        let entry = String(text[screen...])
        guard march.components(separatedBy:"t+=ds;").count == 4,
              march.contains("  float t=bounds.x;\n"),
              march.contains("i<1024"), count == 1024
        else { return nil }

        func apply(_ content: String, _ pairs: [(String,String)]) -> String? {
            var code = content
            for (mark,replacement) in pairs {
                guard let hit = code.range(of:mark),
                      code.range(of:mark,range:hit.upperBound..<code.endIndex) == nil else { return nil }
                code.replaceSubrange(hit,with:replacement)
            }
            return code
        }

        // Identical t ladder for every eligible ray. Keep all early outs,
        // sample addresses, contribution order, and attenuation unchanged.
        // The address space is constant, and active SIMD lanes share i.
        guard let steppedMarch = apply(march,[
            ("traceFrame_integrate(", "traceFrame_integrate(constant float2* marchSteps, "),
            (String(stepLength)+"\n", ""),
            ("  float t=bounds.x;\n", ""),
            ("    if(t>=bounds.y", "    float t=marchSteps[i].x;\n    if(t>=bounds.y"),
            (String(recur), "    float ds=marchSteps[i].y;"),
            ("    if (t+jitter*ds < envelope.x) { t+=ds; continue; }",
             "    if (t+jitter*ds < envelope.x) continue;"),
            ("      t+=ds;\n", ""),
            ("    t+=ds;\n", "")
        ]),
        let steppedFrame = apply(entry,[
            ("fragment float4 traceFrame(", "fragment float4 traceFrame(constant float2* marchSteps [[buffer(2)]], "),
            ("traceFrame_integrate(", "traceFrame_integrate(marchSteps, ")
        ]),
        !steppedMarch.contains("t+=ds;")
        else { return nil }

        // Initialize once on the same Apple GPU with the same exact step
        // expression and addition, not a CPU table or closed form.
        let build = """
        kernel void buildMarchSteps(device float2* result [[buffer(0)]],
                                    uint lane [[thread_position_in_grid]]) {
            if (lane != 0) return;
            float t=0.f;
        \(stepLength)
            for (uint i=0;i<\(count);++i) {
        \(recur)
                result[i]=float2(t,ds);
                t+=ds;
            }
        }
        """
        return String(text[..<marchStart]) + steppedMarch + String(text[marchEnd..<screen]) + steppedFrame + "\n" + build
    }
}
