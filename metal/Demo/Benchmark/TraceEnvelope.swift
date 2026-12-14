import Foundation

/// Non-shipping variant: advance the empty prefix in one lane of the
/// tile kernel rather than in every fragment. The reference expressions
/// and all remaining occupied steps stay in their original order.
enum NearEnvelope {
    static let input = TraceEnvelope.input
    static let output = "b0cf2181b0e185efab90926572ae677472ea6909869d6a91b7d8b76bbd712213"

    static func source(_ flight: String, digest: (Data) -> String) -> String? {
        guard let base = TraceEnvelope.source(flight,digest:digest),
              let integrator = flight.range(of:"inline float3 traceFrame_integrate(")?.lowerBound,
              let exit = flight.range(of:"  T*=smoothstep(",range:integrator..<flight.endIndex)?.lowerBound,
              let size = flight.range(of:"float stepSize=",range:integrator..<exit)?.lowerBound,
              let sizeEnd = flight.range(of:";",range:size..<exit)?.upperBound,
              let delta = flight.range(of:"float ds=stepSize*",range:sizeEnd..<exit)?.lowerBound,
              let deltaEnd = flight.range(of:";",range:delta..<exit)?.upperBound else { return nil }
        let result = base
            .replacingOccurrences(of:"    if (t+jitter*ds < envelope.x) { t+=ds; continue; }\n",with:"")
            .replacingOccurrences(of:"bounds.y, envelope.y);\n  float t=bounds.x;",
                                  with:"bounds.y, envelope.y);\n  float t=envelope.x;")
            .replacingOccurrences(of:store,with:advanceStore)
            .replacingOccurrences(of:"/*SIZE*/",with:String(flight[size..<sizeEnd]))
            .replacingOccurrences(of:"/*DELTA*/",with:String(flight[delta..<deltaEnd]))
        return digest(Data(result.utf8)) == output ? result : nil
    }

    private static let store = """
        if (lane == 0) result[tile.y * ((uint(clParams.resolution.x) + 15u) >> 4u) + tile.x] = float2(start,stop);
    """
    private static let advanceStore = """
        if (lane == 0) {
            // Every eligible eye starts inside, so all rays start at zero.
            // Advance once per tile using the original step expressions.
            // Retain the entire interval straddling start for pixel jitter.
            float t = 0.f;
            if (start > 0.f && stop > 0.f) {
                /*SIZE*/
                for (int i = 0; i < 1024; ++i) {
                    /*DELTA*/
                    if (t+ds >= start) break;
                    t+=ds;
                }
            }
            result[tile.y * ((uint(clParams.resolution.x) + 15u) >> 4u) + tile.x] = float2(t,stop);
        }
    """
}
