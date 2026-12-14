import Foundation

/// Optional experiment for horizontally repeating layers only. 64 bands,
/// two visibility intervals and the usual 8-byte tile ABI. The mask starts
/// at zero depth, not the first slab hit; this matters for approaching rays.
enum TwinDeck {
    static let output = "895523f7a958d40ff40fcfb0f65fd6b507f51e6c89810e7e6d8794af46d75a6c"
    static func program(_ input: String, digest: (Data)->String) -> String? {
        guard digest(Data(input.utf8)) == DeckRanges.output,
              let start = input.range(of:"    float a=float(lane)*(1.f/32.f);",options:.backwards),
              let end = input.range(of:"    float first=simd_min(live?",range:start.upperBound..<input.endIndex)
        else { return nil }
        var tile = String(input[start.lowerBound..<end.lowerBound])
        tile = tile.replacingOccurrences(of:"float(lane",with:"float(position")
                   .replacingOccurrences(of:"1.f/32.f",with:"1.f/64.f")
        let code = String(input[..<start.lowerBound]) + open + "\n" + tile + close + "\n}"
        guard let param = code.range(of:"traceFrame_integrate(float2 envelope,"),
              let bounds = code.range(of:"  bounds.y = min(bounds.y, envelope.y);",range:param.upperBound..<code.endIndex),
              let probe = code.range(of:"    float3 p=traceFrame_advect(",range:bounds.upperBound..<code.endIndex)
        else { return nil }
        let parts = [
            String(code[..<param.lowerBound]), "traceFrame_integrate(float2 packedIntervals,",
            String(code[param.upperBound..<bounds.lowerBound]), decode, "\n",
            String(code[bounds.lowerBound..<probe.lowerBound]), skip, "\n", String(code[probe.lowerBound...])
        ]
        return parts.joined()
    }
    private static let open = """
        uint bit=1u<<lane;
        uint2 hits=uint2(0u);
        for(uint page=0;page<2u;++page){
            uint position=(page<<5u)+lane;
    """
    private static let close = """
            // Each lane owns one bit of this 32-lane dispatch.
            hits[page]=simd_sum(live?bit:0u);
        }
        uint score=0u;
        for(uint group=0;group<2u;++group){
            uint word=hits[group];
            uint left=word&(bit-1u);
            uint prev=left ? group*32u+32u-clz(left) : (group && hits.x ? 32u-clz(hits.x) : 0u);
            uint here=group*32u+lane;
            // Rank gaps by width in band space, then prefer the nearer one.
            if((word&bit) && prev && prev<here) score=max(score,((here-prev)<<7u)+(64u-here));
        }
        uint best=simd_max(score);
        if(lane==0u){
            uint first=hits.x ? ctz(hits.x) : (hits.y ? 32u+ctz(hits.y) : 64u);
            uint last=hits.y ? 64u-clz(hits.y) : (hits.x ? 32u-clz(hits.x) : 0u);
            uint right=best?64u-(best&127u):0u;
            uint left=right-(best>>7u);
            // Integers in [0,16448] are represented exactly in Float32.
            result[tile.y*((uint(clParams.resolution.x)+15u)>>4u)+tile.x]=
                float2(float(first*256u+last),float(left*256u+right));
        }
    """
    private static let decode = """
      uint2 pairs=uint2(packedIntervals);
      uint4 bins=uint4(pairs>>8u,pairs&255u).xzyw;
      float4 knots=float4(bins)*(1.f/64.f);
      // Widen occupied intervals at BOTH ends. The jittered sample itself
      // determines the gap test; actual t/ds recurrence remains untouched.
      float4 envelope=43.f*knots*knots+float4(-.003f,.003f,.003f,-.003f);
      if (bins.y==0u) envelope.xy=float2(64.f,0.f);
    """
    private static let skip = """
        float candidate=t+jitter*ds;
        if(candidate>=envelope.z && candidate<envelope.w){ t+=ds;continue; }
    """
}

#if canImport(Metal)
extension TwinDeck {
    static func choose(_ code: String) -> String? {
        if !Probe.twins { return code }
        guard let trial = program(code,digest:Probe.digest),
              Probe.digest(Data(trial.utf8)) == output else { return nil }
        return trial
    }
}
#endif
