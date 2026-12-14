import Foundation

/// Local conservative rejection for a group of adjacent primary samples.
/// All modes leave the actual distances, shading and history unchanged.
private enum SignalStudy {
    static let stamps = [
        "base":SaturatedEnvelope.output,
        "bits":"bdfb260b8f02e7756d1ecba6d8848475e14306eb581890602d65e3c5a68019db",
        "merge":"c264fe47a9e4dbd7fbb172961d353faab757c180305306700eadc30d1911e2e9",
        "trim":"0a1a0337f9a195256fa4d9dc2d0486d2d75c8da2967b6e053ea700fd327151c3",
        "single":"607e6bb54ebcff511f78dea8d5881696baa1183d9adc3075c23298b4c5fd833e",
        "singletrim":"0a1a0337f9a195256fa4d9dc2d0486d2d75c8da2967b6e053ea700fd327151c3"
    ]

    static func single(_ mode: String) -> Bool { ["single","singletrim"].contains(mode) }
    static func trimmed(_ mode: String) -> Bool { ["trim","singletrim"].contains(mode) }

    static func adjusted(_ input: String, _ mode: String) -> String? {
        guard stamps[mode] != nil, Probe.digest(Data(input.utf8)) == stamps["base"] else { return nil }
        if mode == "base" { return input }
        if trimmed(mode) {
            // Collapse the bit span to a new continuous interval. Keep any
            // unexamined tail; a sample outside the mask has no certificate.
            // Write a different 8-byte buffer so that the original ranges
            // remain read-only for every lane of the prepass.
            let build = LocalRayMaskCode.build
            guard let a = build.range(of:"uint bits=simd_or")?.lowerBound,
                  let b = build.range(of:"\n}",range:a..<build.endIndex)?.lowerBound else { return nil }
            let tighten = """
            uint lo = simd_min(possible != 0u ? min(j,128u) : 128u);
                uint hi = simd_max(possible != 0u ? min(j+1u,128u) : 0u);
                if (lane == 0u) {
                    uint endBand = min(start+32u,128u);
                    float lower = max(envelope.x,steps[min(lo,endBand)]-.004f);
                    float upper = envelope.y;
                    if (steps[endBand]-.004f >= upper) upper = min(upper,steps[hi]+.004f);
                    result[tile] = as_type<uint2>(float2(lower,upper));
                }
            """
            return input+"\n"+build.replacingCharacters(in:a..<b,with:tighten)
        }
        guard var code = LocalRayMaskCode.checked(input,digest:Probe.digest) else { return nil }
        if mode == "bits" { return code }
        guard let a = code.range(of:"if (t+jitter*ds < envelope.x)")?.lowerBound,
              let b = code.range(of:"float3 p=traceFrame_advect(",range:a..<code.endIndex)?.lowerBound else { return nil }
        let index = single(mode) ? "uint(i)" : "(uint(i) >> 1u)"
        let merged = """
        uint relativeBand = \(index) - localMask.x;
            uint proofBit = (localMask.y >> (relativeBand & 31u)) & 1u;
            if ((t+jitter*ds < envelope.x) || (relativeBand < 32u && proofBit == 0u)) { t+=ds; continue; }
        """
        code.replaceSubrange(a..<b,with:merged+"\n    ")
        return code
    }
}
