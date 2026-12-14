// Original trace, with optional conservative rejection before advection.
// A second, independent control exposes the six scatter reads up front.
import Foundation

private enum AtlasStudy {
    static let stamps = [
        "base":SaturatedEnvelope.output,
        "cached":PackedAtlasCode.output,
        "direct":"fda04f538722f07f678ba79265473d025c7df1cf63b1623ed9c62e1f31401375",
        "uniform":"5357b13cb85abd1c56fd5ff5514b2a19c748d599335b8274bcfe65b55b8ae2b3",
        "compact":"de8e4ca60e98b528252c9ff1cd910c2a1d34e0e3b167d8468b8229d81baf06de",
        "schedule":"ea8f46bd2c17cd481914c0f736d538c7e3737ef791e9cdd74c781b78467732d0",
        "proof":BoundaryProof.output,
        "selective":"570a359dcab6c775cc51a18e6a6aee1d89b9061f8d554443ff730406da71cf38"
    ]

    static func usesAtlas(_ mode: String) -> Bool {
        ["cached","uniform","direct","compact"].contains(mode)
    }

    static func adjusted(_ input:String,_ mode:String) -> String? {
        guard stamps[mode] != nil, Probe.digest(Data(input.utf8)) == stamps["base"] else { return nil }
        if mode == "base" { return input }
        if mode == "schedule" { return reorder(input) }
        if mode == "proof" || mode == "selective" {
            guard let proof = BoundaryProof.source(input,digest:Probe.digest) else { return nil }
            if mode == "proof" { return proof }
            return proof.replacingOccurrences(of:"prefix+.016f",with:"prefix+.022f")
                        .replacingOccurrences(of:"prefix-.016f",with:"prefix-.022f")
        }
        guard var code = PackedAtlasCode.checked(input,digest:Probe.digest) else { return nil }
        if mode == "cached" { return code }
        if mode == "uniform" {
            // The read-only mask is 44,800 bytes. No buffer writes here.
            let old = "device const uint* atlasBits"
            guard code.components(separatedBy:old).count == 3 else { return nil }
            return code.replacingOccurrences(of:old,with:"constant uint* atlasBits")
        }
        if mode == "direct" {
            guard let p = code.range(of:"if (word != lastWord) {")?.lowerBound,
                  let q = code.range(of:"uint bit =",range:p..<code.endIndex)?.lowerBound else { return nil }
            code.replaceSubrange(p..<q,with:"activeBits = atlasBits[word];\n      ")
            return code
        }
        // Same 32 voxels and semantically identical addressing; issue the
        // bounded read without a per-ray last-item register. Only reject
        // samples genuinely inside the raw volume, never clamped points.
        guard let p = code.range(of:"if (all(atlasUV >= 0.f)")?.lowerBound,
              let q = code.range(of:"float3 p=traceFrame_advect(",range:p..<code.endIndex)?.lowerBound else { return nil }
        let mask = """
        bool interior = all(atlasUV >= 0.f) && all(atlasUV < 1.f);
            uint3 brick = uint3(clamp(atlasUV*float3(80.f,56.f,80.f),float3(0.f),float3(79.f,55.f,79.f)));
            uint word = (brick.z >> 3u)*1120u + (brick.y >> 1u)*40u + (brick.x >> 1u);
            uint bit = ((brick.z & 7u)<<2u) | ((brick.y & 1u)<<1u) | (brick.x & 1u);
            if (interior && ((atlasBits[word] >> bit) & 1u) == 0u) { t+=ds; continue; }
        """
        code.replaceSubrange(p..<q,with:mask+"\n    ")
        return code
    }

    private static func reorder(_ text: String) -> String? {
        guard let a = text.range(of:"inline float3 traceFrame_scatter(")?.lowerBound,
              let b = text.range(of:"inline float2 traceFrame_intersect(",
                                 range:a..<text.endIndex)?.lowerBound else { return nil }
        var body=String(text[a..<b])
        var reads=[String]()
        for name in ["float k2=field.sample(", "float4 cache=lighting.sample(",
                     "float4 aperture=lighting.sample(", "float4 local=lighting.sample(",
                     "float4 wide=lighting.sample("] {
            let start = "  " + name
            guard let r=body.range(of:start),
                  body.range(of:start,range:r.upperBound..<body.endIndex) == nil,
                  let end=body.range(of:";\n",range:r.upperBound..<body.endIndex)?.upperBound
            else { return nil }
            reads.append(String(body[r.lowerBound..<end]))
            body.removeSubrange(r.lowerBound..<end)
        }
        guard let d=body.range(of:"  float d=field.sample("),
              let insertion=body.range(of:";\n",range:d.upperBound..<body.endIndex)?.upperBound
        else { return nil }
        body.insert(contentsOf:reads.joined(),at:insertion)
        var result=text
        result.replaceSubrange(a..<b,with:body)
        return result
    }
}
