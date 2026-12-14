import Foundation

/// Benchmark-only: one 32-bit mask per 16x16 tile. Each bit covers two
/// ORIGINAL jittered steps. The recurrence in traceFrame_integrate is
/// byte-identical, including all surviving advection/sample expressions.
enum LocalRayMaskCode {
    static let input = "e37be5662d47d32cc8bdbb97a97d913d6b8492798fb918cc09a59e3c32609653"
    static let output = "bdfb260b8f02e7756d1ecba6d8848475e14306eb581890602d65e3c5a68019db"

    // Only used by the prepass for conservative intervals, never by the
    // fragment integrator. Max late recurrence error is spread with a
    // 0.004 world-unit time margin in the builder, not rounded away.
    static let endpoints = endpoints(group:2)
    static let singles = endpoints(group:1)
    private static func endpoints(group: Int) -> [Float] {
        var t: Double = 0
        var points = [Float(0)]
        for i in 1...(128*group) {
            let q = min(1,max(0,t/0.72))
            let s = q*q*(3-2*q)
            t += 0.062 * (0.55 + 0.45*s + 0.04*t)
            if i % group == 0 { points.append(Float(t)) }
        }
        return points
    }

    static func coefficients(_ args: [SIMD4<Float>]) -> [SIMD4<Float>] {
        let s = Double(args[Slot.seconds.rawValue].x)
        let u = 0.018*s
        let f = args[Slot.flow.rawValue]
        let x = Double(f.x), y = Double(f.y), z=Double(f.z)
        return [
            SIMD4(Float(0.84*x*sin(u)),Float(0.23*z*sin(0.86*u)),
                  Float(0.22*y*sin(1.67*u)),Float(0.284*y*sin(0.635*u))),
            SIMD4(Float(s),Float(0.174+0.21*z*sin(0.68*u)),Float(0.635*u),0)
        ]
    }

    static func source(_ base: String, digest: (Data) -> String) -> String? {
        guard digest(Data(base.utf8)) == input,
              let begin = base.range(of:"inline float3 traceFrame_integrate(")?.lowerBound,
              let fragment = base.range(of:"fragment float4 traceFrame(")?.lowerBound,
              let end = base.range(of:"  T*=smoothstep(",range:begin..<fragment)?.lowerBound
        else { return nil }
        var s = base
        func edit(_ key: String, _ new: String, _ start: String.Index, _ stop: String.Index) -> Bool {
            guard let hit=s.range(of:key,range:start..<stop),
                  s.range(of:key,range:hit.upperBound..<stop)==nil else { return false }
            s.replaceSubrange(hit,with:new)
            return true
        }
        let tile = "(uint(pixel.y) >> 4) * ((uint(clParams.resolution.x) + 15) >> 4) + (uint(pixel.x) >> 4)"
        guard edit("traceFrame_integrate(raysByTile", "traceFrame_integrate(rayMasks["+tile+"], raysByTile", fragment,s.endIndex),
              edit("fragment float4 traceFrame(", "fragment float4 traceFrame(device const uint2* rayMasks [[buffer(2)]], ",fragment,s.endIndex),
              edit("    float3 p=traceFrame_advect(", """
                  uint relativeBand = (uint(i) >> 1u) - localMask.x;
                  if (relativeBand < 32u && (localMask.y & (1u << relativeBand)) == 0u) { t+=ds; continue; }
                  float3 p=traceFrame_advect(
              """,begin,end),
              edit("inline float3 traceFrame_integrate(", "inline float3 traceFrame_integrate(uint2 localMask, ",begin,end)
        else { return nil }
        return s + "\n" + build
    }

    static func checked(_ baseline: String, digest: (Data) -> String) -> String? {
        guard let s = source(baseline,digest:digest),digest(Data(s.utf8)) == output else { return nil }
        return s
    }

    static let build = """
    kernel void buildLocalRayMask(constant Params& clParams [[buffer(0)]],
                                   device const uint* table [[buffer(1)]],
                                   device const float2* ranges [[buffer(2)]],
                                   constant float* steps [[buffer(3)]],
                                   constant float4* cf [[buffer(4)]],
                                   device uint2* result [[buffer(5)]],
                                   texture3d<float> cells [[texture(0)]],
                                   uint2 group [[threadgroup_position_in_grid]],
                                   uint lane [[thread_index_in_threadgroup]]) {
        uint tile = group.y*((uint(clParams.resolution.x)+15u)>>4u)+group.x;
        float2 envelope = ranges[tile];
        if (envelope.x>=envelope.y) {
            if (lane==0u) result[tile] = uint2(0u,0u);
            return;
        }
        uint start = 0u;
        if (lane==0u) {
            uint low=0u, high=128u;
            while (low<high) {
                uint j=(low+high)>>1u;
                if (steps[j]<envelope.x-.004f) low=j+1u; else high=j;
            }
            start = low>0u ? low-1u : 0u;
        }
        start = simd_broadcast_first(start);
        uint j=start+lane;
        uint possible=1u;
        // At group indices beyond the mask's coverage the renderer falls
        // back. Within it, bands not intersecting the original envelope
        // may be removed without doing the noise/prefix computation.
        if (j>=128u) possible=1u;
        else if (steps[j+1u]+.004f < envelope.x || steps[j]-.004f >= envelope.y) possible=0u;
        else {
            float2 res = clParams.resolution.xy;
            float2 a = min(float2(group)*16.f+.5f,res-.5f);
            float2 b = min(float2(group)*16.f+15.5f,res-.5f);
            float lens = tan(.5f*clParams.fov.x)/res.y;
            a = (2.f*(a+clParams.subpixel.xy)-res)*lens;
            b = (2.f*(b+clParams.subpixel.xy)-res)*lens;
            float3 az(float(sin(clParams.angles.x)),0.f,float(cos(clParams.angles.x)));
            float3 right(az.z,0.f,-az.x);
            float3 forward = az*cos(clParams.angles.y)+UP*sin(clParams.angles.y);
            float3 up = UP*cos(clParams.angles.y)-az*sin(clParams.angles.y);
            float cr=cos(clParams.roll.x),sr=sin(clParams.roll.x);
            float3 u=cr*right+sr*up,v=-sr*right+cr*up;
            float3 n0=forward+min(a.x*u,b.x*u)+min(a.y*v,b.y*v);
            float3 n1=forward+max(a.x*u,b.x*u)+max(a.y*v,b.y*v);
            float2 nearPlane=select(min(a*a,b*b),float2(0.f),(a*b)<0.f);
            float2 farPlane=max(a*a,b*b);
            float d0=sqrt(1.f+nearPlane.x+nearPlane.y);
            float d1=sqrt(1.f+farPlane.x+farPlane.y);
            float3 dir0=min(n0/d0,n0/d1)-.004f;
            float3 dir1=max(n1/d0,n1/d1)+.004f;
            float t0=max(0.f,steps[j]-.004f),t1=steps[j+1u]+.004f;
            float3 bb0=clParams.eye.xyz+min(t0*dir0,t1*dir0);
            float3 bb1=clParams.eye.xyz+max(t0*dir1,t1*dir1);
            float3 p=(bb0+bb1)*.5f;
            float3 r=(bb1-bb0)*.5f+.001f;
            float3 span=clParams.span.xyz,origin=clParams.origin.xyz;

            float4 k=cf[0], phase=cf[1];
            float h=(p.y-origin.y)/span.y+.5f, dh=r.y/span.y;
            float drift=k.x*(.1f+h*h), dr=abs(k.x)*dh*(2.f*abs(h)+dh);
            float theta=k.y*(.4f+.7f*h),dtheta=.7f*abs(k.y)*dh;
            float co=cos(theta),si=sin(theta),x=p.x-drift;
            float3 q=float3(co*x+si*p.z,p.y,co*p.z-si*x);
            float rot=dtheta*(abs(x)+r.x+dr+abs(p.z)+r.z);
            float3 qr=float3(abs(co)*(r.x+dr)+abs(si)*r.z+rot,r.y,
                             abs(co)*r.z+abs(si)*(r.x+dr)+rot);
            float3 scroll(-.0011f,-.00053f,.00034f);
            float3 noise=cells.sample(tileFilter,q*.126f+phase.x*scroll+clParams.offset.xyz,level(0.f)).rgb;
            float3 nr=qr*.126f;
            float3 wr=(96.f/255.f)*(nr.x*float3(16.f,14.f,30.f)+nr.y*float3(17.f,14.f,30.f)
                        +nr.z*float3(21.f,14.f,30.f))+.002f;
            wr=min(wr,max(noise,1.f-noise));
            float lift=k.z*(.5f+noise.r)+k.w*cos(.54f*q.x+.75f*q.z+phase.z);
            float s0=smoothstep(.05f,.52f,h-dh),s=smoothstep(.05f,.52f,h),s1=smoothstep(.05f,.52f,h+dh);
            float yr=abs(lift)*max(s-s0,s1-s)+(abs(k.z)*wr.r+abs(k.w)*min(2.f,.54f*qr.x+.75f*qr.z))*s1;
            float3 delta=float3(q.x-p.x+.09f*sin(.017f*phase.x+.8f*p.y),-s*lift,q.z-p.z)+phase.y*(noise-.5f);
            float3 rad=float3(abs(co-1.f)*r.x+abs(si)*r.z+abs(co)*dr+rot+.072f*r.y,yr,
                              abs(co-1.f)*r.z+abs(si)*(r.x+dr)+rot)+abs(phase.y)*wr+.003f;
            float3 m0=abs(p-origin)/span-r/span,m1=abs(p-origin)/span+r/span;
            float alpha=1.f-smoothstep(.396f,.499f,max(m1.x,max(m1.y,m1.z))+.0001f);
            float beta=1.f-smoothstep(.396f,.499f,max(m0.x,max(m0.y,m0.z))-.0001f);
            float3 L=p-r+min(alpha*(delta-rad),beta*(delta-rad));
            float3 H=p+r+max(alpha*(delta+rad),beta*(delta+rad));
            float3 bins(80.f,56.f,80.f), sc=bins/span;
            float3 padding=.25f+.016f*sc;
            uint3 l=uint3(clamp((L-origin)*sc+bins*.5f-padding,float3(0.f),bins-1.f));
            uint3 u1=uint3(clamp((H-origin)*sc+bins*.5f+padding,float3(0.f),bins-1.f))+1u;
            l.y*=81u;u1.y*=81u;
            // Never cull using large-angle fast trig. Keep the entire
            // band if any camera, flow, rotation, billow or ripple angle
            // could go beyond pi, including rounding and phase slack.
            constexpr float safePi=3.13159265f;
            float phaseU=abs(.018f*phase.x);
            bool safe=all(abs(float3(clParams.angles.xy,clParams.roll.x))<=safePi)
                && 1.67f*phaseU<=safePi && abs(theta)+dtheta<=safePi
                && abs(.54f*q.x+.75f*q.z)+dot(float2(.54f,.75f),qr.xz)+1.27f*phaseU<=safePi
                && abs(.017f*phase.x+.8f*p.y)+.8f*r.y<=safePi;
            possible=uint(!safe || envelopeArea(table+u1.z*4617u,l.xy,u1.xy)!=envelopeArea(table+l.z*4617u,l.xy,u1.xy));
        }
        uint bits=simd_or(possible<<lane);
        if (lane==0u) result[tile]=uint2(start,bits);
    }
    """
}

#if canImport(Metal)
import Metal

final class LocalRayMask {
    let build: MTLComputePipelineState
    private var masks: MTLBuffer?

    init(_ lib: MTLLibrary) throws {
        build = try lib.device.makeComputePipelineState(function:required(lib.makeFunction(name:"buildLocalRayMask"),"local ray mask"))
        guard build.threadExecutionWidth == 32, build.maxTotalThreadsPerThreadgroup >= 32 else {
            throw CloudError("Local ray mask requires 32-lane SIMD.")
        }
    }

    func encode(_ command: MTLCommandBuffer, _ args: [SIMD4<Float>], noise: MTLTexture,
                table: MTLBuffer, ranges: MTLBuffer) throws -> MTLBuffer {
        let size = args[Slot.resolution.rawValue]
        let w = (Int(size.x)+15)/16,h = (Int(size.y)+15)/16
        if (masks?.length ?? 0) < w*h*8 {
            masks = try required(noise.device.makeBuffer(length:w*h*8,options:.storageModePrivate),"local ray mask")
        }
        let output = try required(masks,"local ray mask")
        let c = try required(command.makeComputeCommandEncoder(),"local ray mask")
        c.label = "Local ray mask: phase-aligned support intervals"
        c.setComputePipelineState(build)
        args.withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:0) }
        c.setBuffer(table,offset:0,index:1)
        c.setBuffer(ranges,offset:0,index:2)
        let steps = SignalStudy.single(ScreenLog.mode) ? LocalRayMaskCode.singles : LocalRayMaskCode.endpoints
        if ScreenLog.endpointDigest.isEmpty {
            ScreenLog.endpointDigest = Probe.digest(steps.withUnsafeBytes { Data($0) })
        }
        steps.withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:3) }
        LocalRayMaskCode.coefficients(args).withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:4) }
        c.setBuffer(output,offset:0,index:5)
        c.setTexture(noise,index:0)
        c.dispatchThreadgroups(MTLSize(width:w,height:h,depth:1),
                               threadsPerThreadgroup:MTLSize(width:32,height:1,depth:1))
        c.endEncoding()
        return output
    }
}
#endif
