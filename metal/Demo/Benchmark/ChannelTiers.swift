import Foundation

/// Separate read residency only. The original field and light volumes stay
/// available to every other consumer. Run copies after normal generation.
enum ChannelTiers {
    enum Arm: String, CaseIterable {
        case lightR, fieldR, both
        var field: Bool { self != .lightR }
        var light: Bool { self != .fieldR }

        var output: String {
            switch self {
            case .lightR: return "6ed8ab198193a4e97720c5b4ca3cd60ebcbd71d72d586eb09856c13d87cb9658"
            case .fieldR: return "df1204a3ecfe900654d6a166808ca07036f14a7a7140a93ae0a89596cf0f0513"
            case .both: return "1da47c35bedc1e1e577494c4bf5ff562bb0c8ab64e4cf3ec9cc10960d87b9626"
            }
        }
    }

    static let input = "9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c"
    static let fieldIndex = 5
    static let lightIndex = 6

    static func source(_ text: String, arm: Arm, digest: (Data) -> String) -> String? {
        guard digest(Data(text.utf8)) == input,
              let shader = adapt(text,arm:arm),
              digest(Data(shader.utf8)) == arm.output else { return nil }
        return shader
    }

    private static func adapt(_ text: String, arm: Arm) -> String? {
        let scatter = "inline float3 traceFrame_scatter("
        let march = "inline float3 traceFrame_integrate("
        let frame = "fragment float4 traceFrame("
        guard let a=text.range(of:scatter)?.lowerBound,
              let b=text.range(of:"inline float2 traceFrame_intersect(",range:a..<text.endIndex)?.lowerBound,
              let c=text.range(of:march,range:b..<text.endIndex)?.lowerBound,
              let d=text.range(of:"inline float3 traceFrame_labBackground(",range:c..<text.endIndex)?.lowerBound,
              let e=text.range(of:frame,range:d..<text.endIndex)?.lowerBound,
              let f=text.range(of:"inline float3 finishFrame_",range:e..<text.endIndex)?.lowerBound
        else { return nil }
        var scatterCode=String(text[a..<b]), marchCode=String(text[c..<d]), frameCode=String(text[e..<f])

        func replace(_ code: inout String, _ pattern: String, _ replacement: String) -> Bool {
            guard let r=code.range(of:pattern),
                  code.range(of:pattern,range:r.upperBound..<code.endIndex) == nil else { return false }
            code.replaceSubrange(r,with:replacement)
            return true
        }
        var args="", pass="", binding="", kernels=[String]()
        if arm.field {
            args += "texture3d<float> fieldRed, "
            pass += "fieldRed, "
            binding += "texture3d<float> fieldRed [[texture(\(fieldIndex))]], "
            kernels.append(copy("residencyFieldR",from:2,to:fieldIndex))
            // Only the two level-zero red reads change. The mid-distance
            // green and every other original consumer are untouched.
            let from="  float d=field.sample("
            let to="  float d=fieldRed.sample("
            guard replace(&scatterCode,from,to),replace(&marchCode,from,to) else { return nil }
        }
        if arm.light {
            args += "texture3d<float> lightRed, "
            pass += "lightRed, "
            binding += "texture3d<float> lightRed [[texture(\(lightIndex))]], "
            kernels.append(copy("residencyLightR",from:3,to:lightIndex))
            // Only level-zero R. GA aperture and original B mips still
            // sample the RGBA8 source, with the existing mip filter.
            guard replace(&scatterCode,"  float4 cache=lighting.sample(","  float4 cache=lightRed.sample("),
                  replace(&marchCode,"      float visibility=lighting.sample(",
                                     "      float visibility=lightRed.sample(") else { return nil }
        }
        guard replace(&scatterCode,scatter,scatter+args),
              replace(&marchCode,march,march+args),
              replace(&marchCode,"traceFrame_scatter(","traceFrame_scatter("+pass),
              replace(&frameCode,frame,frame+binding),
              replace(&frameCode,"traceFrame_integrate(","traceFrame_integrate("+pass)
        else { return nil }
        return [String(text[..<a]),scatterCode,String(text[b..<c]),marchCode,
                String(text[d..<e]),frameCode,String(text[f...]),"\n",kernels.joined(separator:"\n")].joined()
    }

    private static func copy(_ name: String, from: Int, to: Int) -> String {
        """
        kernel void \(name)(texture3d<float,access::read> original [[texture(\(from))]],
                             texture3d<float,access::write> tier [[texture(\(to))]],
                             uint3 p [[thread_position_in_grid]]) {
            uint3 extent = uint3(tier.get_width(),tier.get_height(),tier.get_depth());
            if (any(p >= extent)) return;
            float r = original.read(p).r;
            tier.write(float4(r,0.f,0.f,1.f),p);
        }
        """
    }
}

// Experimental working-set check. The source mip chain is still created
// for its other consumers, exactly as in the unmodified engine.
private enum TierStudy {
    static let stamps = [
        "base":ChannelTiers.input,
        "light":ChannelTiers.Arm.lightR.output,
        "density":ChannelTiers.Arm.fieldR.output,
        "both":ChannelTiers.Arm.both.output
    ]

    static func arm(_ mode: String) -> ChannelTiers.Arm? {
        switch mode {
        case "light": return .lightR
        case "density": return .fieldR
        case "both": return .both
        default: return nil
        }
    }

    static func adjusted(_ shader: String, _ mode: String) -> String? {
        if mode == "base" { return shader }
        guard let a = arm(mode) else { return nil }
        return ChannelTiers.source(shader,arm:a,digest:Probe.digest)
    }
}

#if canImport(Metal)
import Metal

final class RedTier {
    let sourceIndex: Int
    let index: Int
    let data: MTLTexture
    let copy: MTLComputePipelineState
    private var current = false

    init(_ lib: MTLLibrary, field: Bool) throws {
        let name = field ? "residencyFieldR" : "residencyLightR"
        let function = try required(lib.makeFunction(name:name),name)
        copy = try lib.device.makeComputePipelineState(function:function)
        sourceIndex = field ? 2 : 3
        index = field ? ChannelTiers.fieldIndex : ChannelTiers.lightIndex
        let d = MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = .r8Unorm
        d.width = field ? 160 : 96
        d.height = field ? 112 : 72
        d.depth = d.width
        d.mipmapLevelCount = 1
        d.storageMode = .private
        d.usage = [.shaderRead,.shaderWrite]
        data = try required(lib.device.makeTexture(descriptor:d),name)
        data.label = name
    }

    func encode(_ command: MTLCommandBuffer, _ source: MTLTexture, dirty: Bool) throws {
        guard dirty || !current else { return }
        guard source.textureType == .type3D, source.width == data.width,
              source.height == data.height, source.depth == data.depth,
              source.pixelFormat == (sourceIndex == 2 ? .rg8Unorm : .rgba8Unorm)
        else { throw CloudError("Unexpected source for red channel.") }
        let c = try required(command.makeComputeCommandEncoder(),"copy resident red channel")
        c.label = data.label
        c.setComputePipelineState(copy)
        c.setTexture(source,index:sourceIndex)
        c.setTexture(data,index:index)
        let size = MTLSize(width:8,height:4,depth:4)
        c.dispatchThreadgroups(MTLSize(width:data.width/8,height:data.height/4,depth:data.depth/4),
                               threadsPerThreadgroup:size)
        c.endEncoding()
        ScreenLog.copies[sourceIndex-2] += 1
    }

    func bind(_ encoder: MTLRenderCommandEncoder) {
        encoder.setFragmentTexture(data,index:index)
        ScreenLog.binds[sourceIndex-2] += 1
    }

    // Publish only after the whole frame was submitted. A skipped draw
    // with a changed source must force a fresh copy when the path resumes.
    func commit(used: Bool, dirty: Bool) {
        current = used || (current && !dirty)
    }
}
#endif
