import Foundation

/// An isolated experiment: replace only the occupancy query in the
/// measured 16x16 tile prepass. Never alter the primary march.
enum AnalyticEnvelope {
    static let expected = [
        16:"47e731cdfa76a9fea84d53cbe2ffbbab7625adae17b8c5b756ac3b5d2b09ae59",
        32:"c40c648380dcd1795ae81b09aa6fd8285f2e79c38c520ce0f88ce0b7f532aed4"
    ]

    /// coeff.xyzw = signed horizontal drift, signed twist, signed lift,
    /// absolute billow amplitude. extras.xy = noise radius, ripple phase.
    /// Calculated outside the slab loop; the shader still uses its actual
    /// original advection for every sample that can touch density.
    static func parameters(_ args: [SIMD4<Float>]) -> [SIMD4<Float>] {
        let flow = args[Slot.flow.rawValue]
        let sec = Double(args[Slot.seconds.rawValue].x)
        let u = 0.018 * sec
        return [
            SIMD4(Float(0.84 * Double(flow.x) * sin(u)),Float(0.23 * Double(flow.z) * sin(0.86*u)),
                  Float(0.22 * Double(flow.y) * sin(1.67*u)),Float(abs(0.284 * Double(flow.y) * sin(0.635*u)))),
            SIMD4(Float(0.5 * abs(0.174 + 0.21 * Double(flow.z) * sin(0.68*u))),Float(0.017*sec),0,0)
        ]
    }

    static func source(_ base: String, tile: Int, digest: (Data) -> String) -> String? {
        guard expected[tile] != nil, digest(Data(base.utf8)) == TraceEnvelope.output,
              let begin = base.range(of:"kernel void envelopeTile(")?.lowerBound,
              let start = base.range(of:"    float3 radius = ",range:begin..<base.endIndex)?.lowerBound,
              let end = base.range(of:"    a.y *= 81u;",range:start..<base.endIndex)?.lowerBound else { return nil }
        var s = base
        s.replaceSubrange(start..<end,with:query)
        let slot = "constant float4& pad [[buffer(3)]],"
        guard let add = s.range(of:slot,range:begin..<s.endIndex)?.upperBound else { return nil }
        s.insert(contentsOf:"\n                         constant float4* coeff [[buffer(4)]],",at:add)
        if tile == 32 {
            // These tokens are exclusive to the pinned prepass and lookup.
            for (before,after) in [
                ("uint(pixel.y) >> 4","uint(pixel.y) >> 5"),
                ("uint(pixel.x) >> 4","uint(pixel.x) >> 5"),
                ("+ 15) >> 4","+ 31) >> 5"),
                ("+ 15u) >> 4u","+ 31u) >> 5u"),
                ("float2(tile)*16.f + 8.f","float2(tile)*32.f + 16.f"),
                ("hi*pad.w","hi*(pad.w*2.f-.001f)")
            ] {
                guard s.components(separatedBy:before).count == 2 else { return nil }
                s = s.replacingOccurrences(of:before,with:after)
            }
        }
        return s
    }

    static func checked(_ base: String, tile: Int, digest: (Data) -> String) -> String? {
        guard let s = source(base,tile:tile,digest:digest), digest(Data(s.utf8)) == expected[tile] else { return nil }
        return s
    }

    // Estimate the signed displacement rather than adding maximum drift in
    // both directions everywhere. Every term added to a radius is a bound.
    // Raw y may lie outside the volume; the wall weight then becomes zero.
    private static let query = """
        float3 span = clParams.span.xyz;
        float3 r = abs(rd)*(bin*0.5f) + hi*pad.w;
        float3 edge = abs(center-clParams.origin.xyz)/span;
        float3 edgeR = r/span;
        float3 e0 = edge - edgeR, e1 = edge + edgeR;
        float blendMin = 1.f - smoothstep(.396f,.499f,max(e1.x,max(e1.y,e1.z))+.0001f);
        float blendMax = 1.f - smoothstep(.396f,.499f,max(e0.x,max(e0.y,e0.z))-.0001f);
        float h = (center.y-clParams.origin.y)/span.y+.5f;
        float rh = edgeR.y;
        float drift = coeff[0].x*(.1f+h*h);
        float dr = abs(coeff[0].x)*rh*(2.f*abs(h)+rh);
        float theta = coeff[0].y*(.4f+.7f*h);
        float dx = abs(r.x) + dr;
        float x = center.x-drift;
        // R(theta) ≈ [1,theta;-theta,1]. Error per element is at
        // most theta²/2 at the middle angle; add both the interval's
        // maximum change in angle and the two source coordinate radii.
        float err = (.7f*abs(coeff[0].y)*rh + .5f*theta*theta) *
                    (abs(x)+abs(center.z)+dx+r.z);
        float2 midXZ = float2(theta*center.z-drift,-theta*x);
        float2 radXZ = abs(theta)*float2(r.z,dx) + err + float2(dr,0.f);
        midXZ.x += .09f*sin(coeff[1].y+.8f*center.y);
        radXZ.x += .072f*r.y;
        float lift = smoothstep(.05f,.52f,h);
        float loLift = smoothstep(.05f,.52f,h-rh);
        float hiLift = smoothstep(.05f,.52f,h+rh);
        float c = coeff[0].z;
        float midY = -c*lift;
        float radY = abs(c)*max(lift-loLift,hiLift-lift) + (.5f*abs(c)+coeff[0].w)*hiLift;
        float3 delta = float3(midXZ.x,midY,midXZ.y);
        float3 rad = float3(radXZ.x,radY,radXZ.y) + coeff[1].x + .003f;
        float3 dl = delta-rad, dh = delta+rad;
        float3 bins(80.f,56.f,80.f);
        float3 scale = bins/span;
        float3 m = (center-clParams.origin.xyz)*scale + bins*.5f;
        // A trilinear tap's texel indices are floor(Nu-.5) and
        // floor(Nu-.5)+1. Brick indices divide those by two. Hence
        // exactly a quarter of a BRICK at each end, plus f32 slack.
        float3 padTexel = .25f + (.012f+r)*scale;
        uint3 a = uint3(clamp(m+min(blendMin*dl,blendMax*dl)*scale-padTexel,float3(0.f),bins-1.f));
        uint3 b = uint3(clamp(m+max(blendMin*dh,blendMax*dh)*scale+padTexel,float3(0.f),bins-1.f)) + 1u;

    """
}
