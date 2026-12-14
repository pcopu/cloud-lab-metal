import Foundation

/// Experimental: bound adaptive ray bands by the occupied field's box
/// instead of the full containing volume. Does not change trace source.
enum SupportEnvelope {
    static let output = "3d515f773cf58f7582b4e037cc77cf90edeb1f02edeea0480270be9b2fc7229c"
    static let elements = 81*57*81 + 6

    static func source(_ baseline: String, digest: (Data) -> String) -> String? {
        guard digest(Data(baseline.utf8)) == MarchStudy.stamps["rim"],
              let start = baseline.range(of:"kernel void envelopeTile(")?.lowerBound,
              let clip = baseline.range(of:"    // Farthest box corner",range:start..<baseline.endIndex)?.lowerBound,
              let clipEnd = baseline.range(of:"    float3 center = ",range:clip..<baseline.endIndex)?.lowerBound
        else { return nil }
        var candidate = baseline
        candidate.replaceSubrange(clip..<clipEnd,with:bandGeometry)
        return candidate + "\n" + findBox
    }

    static func checked(_ base: String, digest: (Data) -> String) -> String? {
        guard let s = source(base,digest:digest), digest(Data(s.utf8)) == output else { return nil }
        return s
    }

    private static let findBox = """
    kernel void envelopeSupport(device uint* table [[buffer(1)]],
                                uint lane [[thread_position_in_grid]]) {
        const uint end = 81u*57u*81u - 1u;
        if (lane >= 6u) return;
        uint total = table[end];
        uint axis = lane % 3u;
        uint units = axis == 1u ? 56u : 80u;
        uint stride = axis == 0u ? 1u : axis == 1u ? 81u : 81u*57u;
        uint lower = 0u, upper = units;
        // Find the first inclusive prefix that sees any (lower bound)
        // or all (upper bound) occupied bricks. Convert to box edges.
        uint atLeast = lane < 3u ? 1u : total;
        while (lower < upper) {
            uint j = (lower + upper) >> 1u;
            if (table[end - (units-j)*stride] < atLeast) lower = j+1u;
            else upper = j;
        }
        table[end+1u+lane] = lane < 3u ? (lower == 0u ? 0u : lower-1u) : lower;
    }
    """

    private static let bandGeometry = """
        const uint top = 81u*57u*81u - 1u;
        if (table[top] == 0u) {
            if (lane == 0) result[tile.y*((uint(clParams.resolution.x)+15u)>>4u)+tile.x] = float2(20.f,0.f);
            return;
        }
        float3 dims(80.f,56.f,80.f);
        float3 center0 = clParams.origin.xyz;
        float3 span0 = clParams.span.xyz;
        float3 eye = clParams.eye.xyz;
        float3 clipPad = pad.xyz + .004f;
        float3 lowerBrick(table[top+1u],table[top+2u],table[top+3u]);
        float3 upperBrick(table[top+4u],table[top+5u],table[top+6u]);
        float3 lower = (lowerBrick/dims-.5f)*span0+center0-clipPad;
        float3 upper = (upperBrick/dims-.5f)*span0+center0+clipPad;
        // An occupied edge texel could be seen by clamp-to-edge even
        // beyond this box. Treat those axes as extending indefinitely.
        lower = select(lower,float3(-100.f),lowerBrick==0.f);
        upper = select(upper,float3(100.f),upperBrick==dims);
        // Tile-cone necessary constraints for raw t >= 0:
        // (rd-eps)t <= upper-eye, (-rd-eps)t <= eye-lower.
        // Ignoring near-zero slopes is conservative. Flooring the near
        // endpoint and ceiling the far endpoint preserve bin boundaries.
        float nearT=0.f, farT=length(abs(eye-center0)+span0*.5f)+.25f;
        for (int dim=0; dim<3; ++dim) {
            float slope1 = rd[dim]-pad.w;
            float slope2 = -rd[dim]-pad.w;
            if (slope1 < -.00001f) nearT=max(nearT,(upper[dim]-eye[dim])/slope1);
            if (slope2 < -.00001f) nearT=max(nearT,(eye[dim]-lower[dim])/slope2);
            if (slope1 > .00001f) farT=min(farT,(upper[dim]-eye[dim])/slope1);
            if (slope2 > .00001f) farT=min(farT,(eye[dim]-lower[dim])/slope2);
        }
        if (farT < nearT - .004f) {
            if (lane == 0) result[tile.y*((uint(clParams.resolution.x)+15u)>>4u)+tile.x] = float2(20.f,0.f);
            return;
        }
        nearT = max(0.f,floor((nearT-.002f)*256.f)/256.f);
        farT = ceil((farT+.002f)*256.f)/256.f;
        float bin = max(1.f,ceil((farT-nearT)*8.f))/256.f;
        float lo = nearT + float(lane)*bin;
        float hi = lo + bin;

    """
}
