import Foundation

/// A proof-only cost experiment for the joined production source. No
/// approximated sample is ever substituted for an undecidable value.
enum BoundaryProof {
    static let input = "e37be5662d47d32cc8bdbb97a97d913d6b8492798fb918cc09a59e3c32609653"
    static let output = "bd6fe63a5e5f313886630adf20d3f40ab9340b17d77a39e3915e54aad7d167e5"
    static let noiseSHA = "1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf"
    static let proofSHA = "3f57f3369d9f63df0ae28e1a508a2371175716edfc7b3ff3ddaf9a09b5858010"
    static let side = 24
    static let textureIndex = 5

    static func source(_ text: String, digest: (Data) -> String) -> String? {
        guard digest(Data(text.utf8)) == input,
              let s = makeSource(text), digest(Data(s.utf8)) == output else { return nil }
        return s
    }

    private static func makeSource(_ text: String) -> String? {
        func one(_ s: String, _ key: String, _ inserted: String) -> String? {
            guard let range = s.range(of:key), s.range(of:key,range:range.upperBound..<s.endIndex) == nil
            else { return nil }
            var v = s
            v.replaceSubrange(range,with:inserted)
            return v
        }
        let sig = "inline float traceFrame_boundary("
        let call = "traceFrame_boundary("
        let integration = "inline float3 traceFrame_integrate("
        guard let b = text.range(of:sig)?.lowerBound,
              let e = text.range(of:"inline float traceFrame_forwardPhase(",range:b..<text.endIndex)?.lowerBound,
              let i = text.range(of:integration,range:e..<text.endIndex)?.lowerBound,
              let j = text.range(of:"inline float3 traceFrame_labBackground(",range:i..<text.endIndex)?.lowerBound,
              let f = text.range(of:"fragment float4 traceFrame(",range:j..<text.endIndex)?.lowerBound
        else { return nil }

        let original = String(text[b..<e])
        let bMark = "  float4 b=traceFrame_noise3("
        guard let anchor = original.range(of:bMark)?.lowerBound,
              let coordStart = original.range(of:"p*3.84f",range:anchor..<original.endIndex)?.lowerBound,
              let coordEnd = original.range(of:");",range:coordStart..<original.endIndex)?.lowerBound else { return nil }
        // Copy the exact dependent coordinate, including the original sample
        // offset. The fallback still uses its original expression verbatim.
        let q = String(original[coordStart..<coordEnd])
        let incumbent = "    if (d + erosion*(prefix - 0.042f) >  0.1815f) return  0.5f;\n"
        let extra = """
          if (d+erosion*(prefix+.016f)<-.0185f || d+erosion*(prefix-.016f)>.1815f) {
            float3 q = \(q) + clParams.offset.xyz;
            uint3 ijk = uint3(clamp(floor(fract(q)*24.f),float3(0.f),float3(23.f)));
            float2 extrema = boundaryProof.read(ijk).rg;
            float lo = .096f*(extrema.x-.485f)-.0012f;
            float hi = .096f*(extrema.y-.485f)+.0012f;
            if (d+erosion*(prefix+hi)<-.0185f) return -.5f;
            if (d+erosion*(prefix+lo)>.1815f) return  .5f;
          }

        """
        let arg = "texture3d<float,access::read> boundaryProof"
        guard let extended = one(original,incumbent,incumbent+extra),
              let helper = one(extended,sig,"inline float traceFrame_certifiedBoundary("+arg+", "),
              let wired = one(String(text[i..<j]),call,"traceFrame_certifiedBoundary(boundaryProof, "),
              let integrate = one(wired,integration,integration+arg+", "),
              let entry = one(String(text[f...]),"fragment float4 traceFrame(",
                              "fragment float4 traceFrame("+arg+" [[texture(5)]], "),
              let final = one(entry,"traceFrame_integrate(","traceFrame_integrate(boundaryProof, ")
        else { return nil }
        return String(text[..<e])+helper+String(text[e..<i])+integrate+String(text[j..<f])+final
    }

    /// From locally available pinned RGBA8 source bytes. Every record stores
    /// outward-rounded extrema of the affine cell value on the padded set
    /// of possible 8-corner supports of the actual trilinear sample.
    static func data(_ noise: Data, digest: (Data) -> String) -> Data? {
        guard noise.count == 96*96*96*4, digest(noise) == noiseSHA else { return nil }
        let raw = [UInt8](noise)
        var out = [UInt8](repeating:0,count:side*side*side*2)
        for z in 0..<side {
            for y in 0..<side {
                for x in 0..<side {
                    var lo = 255.0, hi = 0.0
                    for dz in -2..<6 {
                        for dy in -2..<6 {
                            for dx in -2..<6 {
                                let bz = (4*z+dz+96)%96, by = (4*y+dy+96)%96, bx = (4*x+dx+96)%96
                                let j = 4*((bz*96+by)*96+bx)
                                let v = (0.64*Double(raw[j+1])+0.265*Double(raw[j+2]))+0.095*Double(raw[j+3])
                                lo=min(lo,v);hi=max(hi,v)
                            }
                        }
                    }
                    let j = 2*((z*side+y)*side+x)
                    out[j]=UInt8(lo.rounded(.down))
                    out[j+1]=UInt8(hi.rounded(.up))
                }
            }
        }
        let data = Data(out)
        guard digest(data) == proofSHA else { return nil }
        return data
    }
}
#if canImport(Metal)
import Metal
import CryptoKit

extension BoundaryProof {
    static func prepare(_ noise: Data, device: MTLDevice) -> MTLTexture? {
        func digest(_ bytes: Data) -> String {
            SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
        }
        guard device.supportsFamily(.apple8),
              let pixels=data(noise,digest:digest) else { return nil }
        let d=MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = .rg8Unorm
        d.width=side; d.height=side; d.depth=side
        d.storageMode = .shared
        d.usage = .shaderRead
        guard let image = device.makeTexture(descriptor:d) else { return nil }
        image.label = "Noise boundary proof intervals"
        pixels.withUnsafeBytes {
            image.replace(region:MTLRegionMake3D(0,0,0,side,side,side),mipmapLevel:0,slice:0,
                          withBytes:$0.baseAddress!,bytesPerRow:side*2,bytesPerImage:side*side*2)
        }
        return image
    }
}
#endif
