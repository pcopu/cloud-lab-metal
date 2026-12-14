// Isolated experiment: screen the combined candidates relative to the
// hashed production saturation branch, not the older bounds-only control.
import Foundation

private enum FusionStudy {
    static let stamps = [
        "base":MarchStudy.stamps["rim"]!,
        "slim":"4fb1b8b20858b053f48aaa38d2b4e1f8fa9978b6fa046a4f8ded0a56baae6da0",
        "wide":"220a0029ed9ef12d6351673f4d17d72c6cb736a5cbfcdf4f60926bdb01e6c47d",
        "split":"d08ed8123a4d88df47aa40cbc117584839fafc2fab13ad94bafe92f527ed86eb",
        "held":"f0f6311c7ca5f2143a259de21805b4149267996589a50d1886b89afeb33fe2d3",
        "range":"e0edf4f7745e51b9049ad2506f3202158fe3d4a44ce26612cc02559b5a5875c4",
        "steps":StepLadder.output
    ]

    static func adjusted(_ s: String,_ mode: String) -> String? {
        guard stamps[mode] != nil else { return nil }
        let geometry = mode == "held" ? "slim" : (["range","steps"].contains(mode) ? "base" : mode)
        guard let source = TileStudy.adjusted(s,geometry),
              Probe.digest(Data(source.utf8)) == TileStudy.stamps[geometry],
              var output = MarchStudy.adjusted(source,"rim") else { return nil }
        if mode == "steps" { return StepLadder.source(output,digest:Probe.digest) }
        if mode == "held" {
            // Only the prepass footprint changed in 'slim'; its steering
            // address, arguments and fragment march are identical to 'base'.
            guard let split = TileTrace.source(s,digest:Probe.digest), split.hasPrefix(s) else { return nil }
            output += split.dropFirst(s.count)
        }
        if mode == "range" {
            // This screen alone depends on the exact, pinned cells texture.
            // At its 884,736 original texels, the affine second term before
            // erosion is in [-0.040106,0.042226]. The trilinear result is
            // a convex combination. Retain >4 UNORM levels of slack in
            // the weighted source channels, plus the mask test margin.
            for (old,new) in [("prefix + 0.0496f","prefix + 0.044f"),
                              ("prefix - 0.0467f","prefix - 0.042f")] {
                guard output.components(separatedBy:old).count == 2 else { return nil }
                output = output.replacingOccurrences(of:old,with:new)
            }
        }
        return output
    }
}
