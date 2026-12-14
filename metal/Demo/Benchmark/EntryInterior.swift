import Foundation

/// Removes only the certified identity wall mix from primary Entry advection.
/// Compare with the existing Entry arm before allowing this in production.
enum EntryInterior {
    static let input = "9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c"

    static func source(_ entry: String, digest: (Data) -> String) -> String? {
        guard digest(Data(entry.utf8)) == input else { return nil }
        var code = entry
        func once(_ before: String, _ after: String) -> Bool {
            guard let key = code.range(of: before),
                  code.range(of: before, range: key.upperBound..<code.endIndex) == nil else { return false }
            code.replaceSubrange(key, with: after)
            return true
        }
        let signature = "texture2d<float> history, float3 p) {\n\n  float h=traceFrame_coord("
        let wall = "  float3 edge=abs(traceFrame_coord("
        let start = "  bounds.y = min(bounds.y, envelope.y);\n  float t=bounds.x;"
        let call = "clParams.eye.xyz+(t+jitter*ds)*rd);"
        guard once(signature, "texture2d<float> history, float3 p, bool innerOnly = false) {\n\n  float h=traceFrame_coord("),
              once(wall, "  if(innerOnly) return q;\n" + wall),
              once(start, start + """

                  // FlightTrace guarantees an inside-box cumulus with bounded
                  // spans. t<18.1, ds<.107, and jitter is in [0,1).
                  // Prefix peeling already establishes the jittered lower t.
                  // The active line segment is convex; 0.0005 normalized slack
                  // covers the coordinate and camera-path FP rounding.
                  float lowerT = max(t,max(0.f,envelope.x-.0001f));
                  float upperT = bounds.y+.11f;
                  float3 a = clParams.eye.xyz + lowerT*rd - clParams.origin.xyz;
                  float3 b = clParams.eye.xyz + upperT*rd - clParams.origin.xyz;
                  bool valid = t>=0.f && envelope.x>=0.f && bounds.y>t && lowerT<=upperT;
                  bool interior = valid && all(max(abs(a),abs(b)) <= .3955f*clParams.span.xyz);
                  bool innerOnly = simd_all(interior);
                """),
              once(call, "clParams.eye.xyz+(t+jitter*ds)*rd,innerOnly);")
        else { return nil }
        return code
    }
}
