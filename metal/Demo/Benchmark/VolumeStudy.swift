// Benchmark-only: refine the occupancy proof, never the rendered field.
// The original full-size textures and trilinear sampling are unchanged.
import Foundation

private enum VolumeStudy {
    static let stamps = [
        "base":EntryInterior.input,
        "inner":"0635e928153b47391db63a1ae896fd436dee5ffa5b2cdab7c85e9f73fe25936f",
        "native":"49e906f822a9435b75e6f148363028235784eefc2081b6f3a3e89958c75c29e7",
        "joined":"8befcb10e38b05a51d0e5bd429e1f572d10e3da48f118bc7be349c1a63a25285",
        "single":"c005a1b9a866ff727b78331565ac8710752d5501abd6b3173e3c6bfe6be608d0",
        "detail":"03f94cb355f00beb074cb3cae1bcc75117d443689c1810e305a9a4cde74f960b"
    ]

    static func full(_ mode: String) -> Bool { ["native","joined","detail"].contains(mode) }

    static func adjusted(_ input: String, _ mode: String) -> String? {
        guard stamps[mode] != nil, Probe.digest(Data(input.utf8)) == EntryInterior.input else { return nil }
        var code = input
        if ["inner","joined","single","detail"].contains(mode) {
            guard let interior = EntryInterior.source(code,digest:Probe.digest) else { return nil }
            code = interior
        }
        if dual(mode) {
            guard let focused = ends(code) else { return nil }
            code = focused
        }
        if !full(mode) { return code }

        // Only edit occupancy builders following the entire rendering
        // library. Shift the prefix boundary from every second sample to
        // every sample; its first slice on each axis is still zero.
        guard let tail = code.range(of:"kernel void envelopeX(")?.lowerBound,
              let a = code.range(of:"uint3 p = 2u * (uint3(x,y,z) - 1u);",range:tail..<code.endIndex)?.lowerBound,
              let b = code.range(of:"count += uint(peak >= 0.322f);",range:a..<code.endIndex)?.lowerBound else { return nil }
        code.replaceSubrange(a..<b,with:"float peak = sourceField.read(uint3(x,y,z) - 1u).r;\n            ")
        var kernels = String(code[tail...])
        // Match complete integer tokens only. Preserve 1/256 intervals
        // and all floating-point slack in world coordinates.
        for (old,new) in [(80,160),(56,112),(81,161),(57,113),(4617,18193)] {
            kernels = kernels.replacingOccurrences(of:"(?<![0-9])\(old)(?![0-9])",
                with:String(new),options:.regularExpression)
        }
        let margin = "float3 padding=.25f+.016f*sc;"
        guard kernels.components(separatedBy:margin).count == 2 else { return nil }
        // One half texel equals a quarter of a 2-wide brick, but a half
        // of the new 1-wide brick. This keeps the exact trilinear halo.
        kernels = kernels.replacingOccurrences(of:margin,with:"float3 padding=.5f+.016f*sc;")
        return String(code[..<tail])+kernels
    }
    // One threadgroup still performs exactly 32 conservative queries.
    // Check the first and last 16 individual steps instead of 32 pairs
    // at the front. Retain the *entire* middle if they do not meet.
    static func dual(_ mode: String) -> Bool { mode == "single" || mode == "detail" }

    private static func ends(_ source: String) -> String? {
        guard let k = source.range(of:"kernel void buildLocalRayMask(")?.lowerBound,
              let lower = source.range(of:"    uint start = 0u;",range:k..<source.endIndex)?.lowerBound,
              let body = source.range(of:"    else {\n        float2 res =",range:lower..<source.endIndex)?.lowerBound,
              let stop = source.range(of:"    uint lo = simd_min(possible",range:body..<source.endIndex)?.lowerBound
        else { return nil }

        let halves = """
            uint first=0u, end=256u;
            if (lane==0u) {
                uint lo=0u, hi=256u;
                while (lo<hi) {
                    uint j=(lo+hi)>>1u;
                    if (steps[j+1u]+.004f < envelope.x) lo=j+1u;
                    else hi=j;
                }
                first=lo;
                hi=256u;
                while (lo<hi) {
                    uint j=(lo+hi)>>1u;
                    if (steps[j]-.004f < envelope.y) lo=j+1u;
                    else hi=j;
                }
                end=lo;
            }
            first=simd_broadcast_first(first);
            end=simd_broadcast_first(end);
            uint farStart=max(first,max(16u,end)-16u);
            uint j=(lane<16u ? first : farStart)+(lane&15u);
            uint possible=1u;
            if (j>=end) possible=0u;

        """
        let bounds = """
            uint lo=simd_min(possible!=0u ? j : 256u);
            uint hi=simd_max(possible!=0u ? j+1u : 0u);
            if (lane==0u) {
                if (first+16u<farStart) {
                    lo=min(lo,first+16u);
                    hi=max(hi,farStart);
                }
                float nearT=max(envelope.x,steps[lo]-.004f);
                float farT=envelope.y;
                if (steps[256]-.004f>=farT) farT=min(farT,steps[hi]+.004f);
                result[tile]=as_type<uint2>(float2(nearT,farT));
            }
        }
        """
        return String(source[..<lower])+halves+String(source[body..<stop])+bounds
    }
}
