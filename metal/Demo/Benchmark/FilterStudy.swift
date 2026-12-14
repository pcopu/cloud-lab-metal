// Source-only hardware study. No new texture, level, coordinates or color
// math. The eligible cumulus path always uses normalized clamped UVW.
import Foundation

enum FilterStudy {
    static let stamps = [
        "base":"9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c",
        "static":"a0d835953d436319e33ef4195e6ca4bd9b5cdc0968cc92141273170ece48bc6d",
        "level":"b08ca119f162814b408de2517034d1a89feae2189f344ec07dbe961b02d0418f",
        "nearest":"dcbea56e0337c9fd8e4337ef46eadf82c733b52a2374554bccdfa960c9f68f7a",
        "compact":"9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c",
        "both":"b08ca119f162814b408de2517034d1a89feae2189f344ec07dbe961b02d0418f"
    ]

    static func size(_ mode: String) -> Bool { mode == "compact" || mode == "both" }

    static func adjusted(_ source: String, _ mode: String) -> String? {
        guard stamps[mode] != nil, Probe.digest(Data(source.utf8)) == stamps["base"] else { return nil }
        if mode=="base" || mode=="compact" { return source }

        // Limit substitution to the eight statically addressed field/light
        // taps in the active scatter, integration and air-column helpers.
        guard let a=source.range(of:"inline float3 traceFrame_scatter(")?.lowerBound,
              let b=source.range(of:"inline float3 traceFrame_labBackground(",range:a..<source.endIndex)?.lowerBound
        else { return nil }
        var affected=0, integer=0, fractional=0
        var body=source[a..<b].components(separatedBy:"\n")
        for i in body.indices where body[i].contains(".sample(volumeFilter,") {
            let sampler:String
            if body[i].contains("level(3.6f)") {
                sampler="imageFilter"
                fractional += 1
            } else if body[i].contains("level(2.f)") {
                sampler=mode=="nearest" ? "integerFilter" : "imageFilter"
                integer += 1
            } else if body[i].contains("level(0.f)") || body[i].contains("level(.0f)") {
                sampler=mode=="static" ? "imageFilter" : "edgeFilter"
            } else { return nil }
            body[i]=body[i].replacingOccurrences(of:".sample(volumeFilter,",with:".sample("+sampler+",")
            affected += 1
        }
        guard affected==8, integer==1, fractional==1 else { return nil }
        let nearest="""
        constexpr sampler integerFilter(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::nearest);

        """
        var out=String(source[..<a])
        if mode=="nearest" { out += nearest }
        out += body.joined(separator:"\n")
        out += source[b...]
        return out
    }
}

#if canImport(Metal)
import Metal
extension FilterStudy {
    static func make(_ device: MTLDevice,_ shader: String,_ options: MTLCompileOptions) throws -> MTLLibrary {
        let previous = options.optimizationLevel
        defer { options.optimizationLevel = previous }
        let compact = size(ScreenLog.mode)
        guard previous == .default else { Probe.fail("The default arm must use normal compiler optimization.") }
        if compact { options.optimizationLevel = .size }
        let library = try device.makeLibrary(source:shader,options:options)
        ScreenLog.levels.append(options.optimizationLevel == .size ? "size" : "default")
        return library
    }
}
#endif
