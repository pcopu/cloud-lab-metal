// Alternate bound queries and two-draw tile-local composition. These are
// isolated screens: no production fallback may silently substitute itself.
import Foundation

private enum TileStudy {
    static let stamps = [
        "base":TraceEnvelope.output,
        "slim":"073850b4050a2298ae731ee7bb87ea3cd5deff67e6218e23de111b03cadf63b2",
        "tight":AnalyticEnvelope.expected[16]!,
        "wide":AnalyticEnvelope.expected[32]!,
        "sky":MarchStudy.stamps["sky"]!,
        "split":TileTrace.output
    ]

    static func adjusted(_ s: String,_ mode: String) -> String? {
        guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output else { return nil }
        switch mode {
        case "slim":
            // With normalized u, linear filtering addresses floor(N*u-0.5)
            // and that value + 1. Half a voxel either way therefore covers
            // both taps once rounded down to an enclosing two-voxel brick.
            // Retain the existing 0.015 world-unit numerical guard.
            let key = " + pad.xyz + hi*pad.w;"
            guard s.components(separatedBy:key).count == 2 else { return nil }
            return s.replacingOccurrences(of:key,with:
                " + (pad.xyz-clParams.span.xyz/float3(320.f,224.f,320.f)) + hi*pad.w;")
        case "tight","wide":
            return AnalyticEnvelope.checked(s,tile:mode=="wide" ? 32 : 16,digest:Probe.digest)
        case "split":
            return TileTrace.source(s,digest:Probe.digest)
        default:
            guard stamps[mode] != nil else { return nil }
            return MarchStudy.adjusted(s,mode)
        }
    }
}
