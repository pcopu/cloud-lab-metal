import Foundation

/// Benchmark-only raw-position atlas layered over the measured flight path.
/// A zero bit certifies a zero base-field contribution after any advection
/// within the referenced half-second phase cell. No changes to sample steps.
enum PackedAtlasCode {
    static let input = "e37be5662d47d32cc8bdbb97a97d913d6b8492798fb918cc09a59e3c32609653"
    static let output = "5baf94deafd41274b1724277c52f5e7cf8cc20dfc25b173a85f6bca3121d6a2a"
    static let words = 40*28*10

    struct Key: Equatable {
        let phase: Int
        let flow, offset: SIMD4<Float>
        init(_ args: [SIMD4<Float>]) {
            let seconds = Double(args[Slot.seconds.rawValue].x)
            phase = Int(floor(seconds*2))
            flow = args[Slot.flow.rawValue]
            offset = args[Slot.offset.rawValue]
        }

        /// Exact packed-f32 ABI. Phase derives from the same float as the
        /// original render so crossings, including negative time, agree.
        var coefficients: [SIMD4<Float>] {
            let s = (Double(phase)+0.5)*0.5
            let u = 0.018*s, dt = 0.25
            let x = Double(flow.x), y = Double(flow.y), z = Double(flow.z)
            return [
                SIMD4(Float(0.84*x*sin(u)),Float(0.23*z*sin(0.86*u)),
                      Float(0.22*y*sin(1.67*u)),Float(0.284*y*sin(0.635*u))),
                SIMD4(Float(s),Float(0.174+0.21*z*sin(0.68*u)),Float(dt),Float(0.635*u)),
                SIMD4(Float(0.84*abs(x)*0.018*dt),Float(0.23*abs(z)*0.86*0.018*dt),
                      Float(abs(y)*(0.22*1.67*1.5+0.284*0.635)*0.018*dt),
                      Float(0.5*0.21*abs(z)*0.68*0.018*dt)),
            ]
        }
    }

    static func source(_ baseline: String, digest: (Data) -> String) -> String? {
        guard digest(Data(baseline.utf8)) == input,
              let integrate = baseline.range(of:"inline float3 traceFrame_integrate(")?.lowerBound,
              let fragment = baseline.range(of:"fragment float4 traceFrame(")?.lowerBound,
              let exit = baseline.range(of:"  T*=smoothstep(",range:integrate..<fragment)?.lowerBound
        else { return nil }
        var s = baseline
        func once(_ key: String, _ replacement: String, from start: String.Index, until end: String.Index) -> Bool {
            guard let hit = s.range(of:key,range:start..<end),
                  s.range(of:key,range:hit.upperBound..<end) == nil else { return false }
            s.replaceSubrange(hit,with:replacement)
            return true
        }
        // Apply replacements backwards so the relevant offsets stay valid.
        guard once("traceFrame_integrate(raysByTile", "traceFrame_integrate(atlasBits,raysByTile",from:fragment,until:s.endIndex),
              once("fragment float4 traceFrame(", "fragment float4 traceFrame(device const uint* atlasBits [[buffer(2)]], ",
                   from:fragment,until:s.endIndex),
              once("    float3 p=traceFrame_advect(", check+"\n    float3 p=traceFrame_advect(", from:integrate,until:exit),
              once("  float t=bounds.x;", "  uint lastWord = ~0u; uint activeBits = ~0u;\n  float t=bounds.x;",
                   from:integrate,until:exit),
              once("inline float3 traceFrame_integrate(", "inline float3 traceFrame_integrate(device const uint* atlasBits, ",
                   from:integrate,until:exit) else { return nil }
        return s + "\n" + build
    }

    static func checked(_ baseline: String, digest: (Data) -> String) -> String? {
        guard let source = source(baseline,digest:digest), digest(Data(source.utf8)) == output
        else { return nil }
        return source
    }

    private static let check = """
        float3 rawPosition = clParams.eye.xyz + (t+jitter*ds)*rd;
        float3 atlasUV = (rawPosition-clParams.origin.xyz)/clParams.span.xyz+.5f;
        // Edge and last jittered samples outside the box must fall back.
        if (all(atlasUV >= 0.f) && all(atlasUV < 1.f)) {
          uint3 brick = min(uint3(atlasUV*float3(80.f,56.f,80.f)),uint3(79u,55u,79u));
          uint word = ((brick.z >> 3u)*28u+(brick.y >> 1u))*40u+(brick.x >> 1u);
          if (word != lastWord) {
            activeBits = atlasBits[word];
            lastWord = word;
          }
          uint bit = ((brick.z & 7u)<<2u) | ((brick.y & 1u)<<1u) | (brick.x & 1u);
          if ((activeBits & (1u << bit)) == 0u) { t+=ds; continue; }
        }

    """

    private static let build = """
    kernel void buildPackedAtlas(constant Params& clParams [[buffer(0)]],
                                 device const uint* table [[buffer(1)]],
                                 device uint* atlas [[buffer(2)]],
                                 constant float4* cf [[buffer(3)]],
                                 texture3d<float> cells [[texture(0)]],
                                 uint3 group [[threadgroup_position_in_grid]],
                                 uint lane [[thread_index_in_threadgroup]]) {
        float3 dims(80.f,56.f,80.f);
        float3 span = clParams.span.xyz;
        float3 origin = clParams.origin.xyz;
        uint3 brick = group*uint3(2u,2u,8u) + uint3(lane&1u,(lane>>1u)&1u,lane>>2u);
        float3 p = ((float3(brick)+.5f)/dims-.5f)*span + origin;
        float3 r = (.5f/dims)*span + .001f;
        float h = (p.y-origin.y)/span.y+.5f, dh=r.y/span.y;
        float4 k=cf[0], phase=cf[1], temporal=cf[2];
        float d=k.x*(.1f+h*h);
        float dr=abs(k.x)*dh*(2.f*abs(h)+dh);
        float theta=k.y*(.4f+.7f*h), dtheta=.7f*abs(k.y)*dh;
        float co=cos(theta), si=sin(theta);
        float x=p.x-d;
        float3 q=float3(co*x+si*p.z,p.y,co*p.z-si*x);
        float rot=dtheta*(abs(x)+r.x+dr+abs(p.z)+r.z);
        float e1=temporal.x*(.1f+(abs(h)+dh)*(abs(h)+dh));
        float e2=temporal.y*(abs(.4f+.7f*h)+.7f*dh);
        float e=e1+e2*(abs(x)+r.x+dr+e1+abs(p.z)+r.z);
        float3 qr=float3(abs(co)*(r.x+dr)+abs(si)*r.z+rot+e,r.y,
                         abs(co)*r.z+abs(si)*(r.x+dr)+rot+e);
        float3 scroll(-.0011f,-.00053f,.00034f);
        float3 w=cells.sample(tileFilter,q*.126f+scroll*phase.x+clParams.offset.xyz,level(0.f)).rgb;
        float3 nr=qr*.126f+abs(scroll)*phase.z;
        // Per-axis maxima of wrapping adjacent source noise byte differences.
        // A derivative of trilinear interpolant is a convex combination of
        // those edge differences, scaled by the 96-texel coordinate system.
        float3 wr=(96.f/255.f)*(nr.x*float3(16.f,14.f,30.f)
                  +nr.y*float3(17.f,14.f,30.f)+nr.z*float3(21.f,14.f,30.f))+.002f;
        wr=min(wr,max(w,1.f-w));
        float s=smoothstep(.05f,.52f,h);
        float s0=smoothstep(.05f,.52f,h-dh),s1=smoothstep(.05f,.52f,h+dh);
        float lift=k.z*(.5f+w.r)+k.w*cos(.54f*q.x+.75f*q.z+phase.w);
        float yr=abs(lift)*max(s-s0,s1-s) +
           (abs(k.z)*wr.r+abs(k.w)*min(2.f,.54f*qr.x+.75f*qr.z+.635f*.018f*phase.z)+temporal.z)*s1;
        float3 delta=float3(q.x-p.x+.09f*sin(.017f*phase.x+.8f*p.y),-lift*s,q.z-p.z)
                     +phase.y*(w-.5f);
        float padX = abs(co-1.f)*r.x+abs(si)*r.z+abs(co)*dr+rot+e+.072f*r.y+.09f*.017f*phase.z;
        float padZ = abs(co-1.f)*r.z+abs(si)*(r.x+dr)+rot+e;
        float3 deltaR=float3(padX,yr,padZ)+abs(phase.y)*wr+temporal.w+.003f;
        float3 a=abs(p-origin)/span-r/span, b=abs(p-origin)/span+r/span;
        float alpha=1.f-smoothstep(.396f,.499f,max(b.x,max(b.y,b.z))+.0001f);
        float beta=1.f-smoothstep(.396f,.499f,max(a.x,max(a.y,a.z))-.0001f);
        float3 dl=delta-deltaR, dhigh=delta+deltaR;
        float3 L=p-r+min(alpha*dl,beta*dl), U=p+r+max(alpha*dhigh,beta*dhigh);
        // Half of a base voxel = .25 of a prefix brick. Add ordinary f32 slack.
        float3 margin=.016f*dims/span+.25f;
        uint3 lo=uint3(clamp((L-origin)*dims/span+dims*.5f-margin,float3(0.f),dims-1.f));
        uint3 hi=uint3(clamp((U-origin)*dims/span+dims*.5f+margin,float3(0.f),dims-1.f))+1u;
        lo.y*=81u; hi.y*=81u;
        uint upper=envelopeArea(table+hi.z*4617u,lo.xy,hi.xy);
        uint lower=envelopeArea(table+lo.z*4617u,lo.xy,hi.xy);
        uint mask=simd_or(upper!=lower ? (1u<<lane) : 0u);
        if (lane==0u) atlas[(group.z*28u+group.y)*40u+group.x]=mask;
    }
    """
}

#if canImport(Metal)
import Metal

final class PackedAtlas {
    let buffer: MTLBuffer
    let kernel: MTLComputePipelineState

    init(_ library: MTLLibrary) throws {
        let device = library.device
        buffer = try required(device.makeBuffer(length:PackedAtlasCode.words*4,options:.storageModePrivate),"packed atlas")
        kernel = try device.makeComputePipelineState(function:required(library.makeFunction(name:"buildPackedAtlas"),"packed atlas"))
        guard kernel.threadExecutionWidth == 32, kernel.maxTotalThreadsPerThreadgroup >= 32
        else { throw CloudError("Packed atlas requires 32-lane SIMD.") }
    }

    func encode(_ command: MTLCommandBuffer,args: [SIMD4<Float>],noise: MTLTexture,
                prefix: MTLBuffer,key: PackedAtlasCode.Key) throws {
        let c = try required(command.makeComputeCommandEncoder(),"packed atlas")
        c.label = "Build packed raw-position atlas"
        c.setComputePipelineState(kernel)
        args.withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:0) }
        c.setBuffer(prefix,offset:0,index:1)
        c.setBuffer(buffer,offset:0,index:2)
        key.coefficients.withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:3) }
        c.setTexture(noise,index:0)
        c.dispatchThreadgroups(MTLSize(width:40,height:28,depth:10),
                               threadsPerThreadgroup:MTLSize(width:32,height:1,depth:1))
        c.endEncoding()
    }
}
#endif
