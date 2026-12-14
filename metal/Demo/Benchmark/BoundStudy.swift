// Conservative clip, threshold and filter support study for an otherwise
// unchanged saturated flight. ScreenLog verifies each complete output hash.
import Foundation

private enum BoundStudy {
    static let stamps = [
        "base":MarchStudy.stamps["rim"]!,
        "clip":SupportEnvelope.output,
        "threshold":"7b339df2b52272a88187a9b74a00ba38093a243230b4f89f0c56f5cbdf536f2b",
        "footprint":"a0aa73a9d2a77b806dee30d4b44c4b4e9255ac76b8ea826caee24ca7d82b41ad",
        "both":"1df2485866c5698fd8985d5641a599e8b3a67abd8e19c2aeab19a074f1c25316",
        "joined":"6f4fda239bef9b7e448df6bd75d0e64ff1769413217a512446b151fda1df1cc9"
    ]

    static func adjusted(_ s: String,_ mode: String) -> String? {
        guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,
              let baseline = MarchStudy.adjusted(s,"rim"),
              Probe.digest(Data(baseline.utf8)) == stamps["base"] else { return nil }
        if mode == "base" { return baseline }
        guard var v = SupportEnvelope.checked(baseline,digest:Probe.digest) else { return nil }
        func once(_ a: String,_ b: String) -> Bool {
            guard let key = v.range(of:a),
                  v.range(of:a,range:key.upperBound..<v.endIndex) == nil else { return false }
            v.replaceSubrange(key,with:b)
            return true
        }
        // With erosion <= 1.45 and the pinned texture strength, all
        // density samples require red >= 0.32305. The 82/255 level lies
        // below this cutoff even after the numerical margin.
        if ["threshold","both","joined"].contains(mode) {
            guard once("peak >= 0.30f","peak >= 0.322f") else { return nil }
        }
        if ["footprint","both","joined"].contains(mode) {
            // Keep the outer clipping box padded by a full texel; only
            // narrow individual bin lookups to half a texel plus slack.
            guard once(" + pad.xyz + hi*pad.w;",
                " + (pad.xyz-clParams.span.xyz/float3(320.f,224.f,320.f)) + hi*pad.w;") else { return nil }
        }
        if mode == "joined" {
            // Pinned texture extrema; identical to the isolated range arm.
            guard once("prefix + 0.0496f","prefix + 0.044f"),
                  once("prefix - 0.0467f","prefix - 0.042f") else { return nil }
        }
        return v
    }
}
