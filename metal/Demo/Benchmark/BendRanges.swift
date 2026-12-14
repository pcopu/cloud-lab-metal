// Experimental range proof only. No changes to the fragment program. The
// sweep exercises this extra kernel only outside the original flow window.
import Foundation
enum BendRanges {
    static let output = "d9efb8721392c9e811a890e6a1a6dada6f7445e4d6842670cc3686e4430c8c4a"

    static func select(_ args: [SIMD4<Float>]) -> Bool {
        let flow = args[Slot.flow.rawValue]
        return abs(args[Slot.seconds.rawValue].x) > 90 ||
               abs(flow.x) > 1 || abs(flow.y) > 1 || abs(flow.z) > 1
    }

    static func program(_ original: String, digest: (Data) -> String) -> String? {
        guard digest(Data(original.utf8)) == MovingEnvelope.output,
              let a = original.range(of:"kernel void envelopeTile("),
              let b = original.range(of:"float3 bins(80.f,56.f,80.f);",range:a.upperBound..<original.endIndex),
              let c = original.range(of:"kernel void envelopeSupport(",range:b.upperBound..<original.endIndex)
        else { return nil }
        let full = original + "\nkernel void bendTile(" + String(original[a.upperBound..<b.lowerBound])
            + body + "\n    " + String(original[b.lowerBound..<c.lowerBound])
        return digest(Data(full.utf8)) == output ? full : nil
    }

    private static let body = """
    {
        // Every ray point for this tile and distance band lies in c +/- r.
        float3 c=center, r=abs(rd)*(bin*.5f)+hi*pad.w;
        float3 world=clParams.origin.xyz, extent=clParams.span.xyz;
        float3 flow=clParams.flow.xyz;
        float h=(c.y-world.y)/extent.y+.5f;
        float h0=clamp(h-r.y/extent.y-.0005f,0.f,1.f);
        float h1=clamp(h+r.y/extent.y+.0005f,0.f,1.f);
        float3 e0=(abs(c-world)-r)/extent;
        float3 e1=(abs(c-world)+r)/extent;
        float g0=1.f-smoothstep(.396f,.499f,max(e1.x,max(e1.y,e1.z))+.0005f);
        float g1=1.f-smoothstep(.396f,.499f,max(e0.x,max(e0.y,e0.z))-.0005f);

        // Use signed time coefficients inside the small-angle domain.
        // Otherwise enclose the entire wave, not a reduced-angle estimate.
        int kind=int(clParams.kind.x);
        float time=.018f*clParams.seconds.x;
        float4 angles=time*float4(1.f,.86f,1.67f,.68f);
        float scaleY=kind==3?.33f:(kind==4?-.52f:1.f);
        float scaleW=kind==2?.55f:(kind==3?.132f:(kind==4?.305f:1.f));
        float4 coeff=float4(-.84f*flow.x,(kind==6?.74f:.23f)*flow.z,
                            -.22f*flow.y*scaleY,.21f*flow.z);
        bool4 settled=abs(angles)<=3.1315f;
        float4 signedC=coeff*sin(select(float4(0.f),angles,settled));
        float4 unc=select(abs(coeff),float4(0.f),settled);

        // Center/radius of the sheared box, then rotate it. The derivative
        // of each xz coordinate is the other coordinate up to sign. Bound
        // the second-order residual by radius * half the squared angle.
        float drift=signedC.x*(.1f+.5f*(h0*h0+h1*h1));
        float driftR=.5f*abs(signedC.x)*(h1*h1-h0*h0)+unc.x*(.1f+h1*h1);
        float theta=signedC.y*(.4f+.35f*(h0+h1));
        float tr=.35f*abs(signedC.y)*(h1-h0)+unc.y*(.4f+.7f*h1)+(kind==6?.074f:0.f);
        float2 point=c.xz+float2(drift,0.f), halfSize=r.xz+float2(driftR,0.f);
        float cs=cos(theta), sn=sin(theta);
        float2 rotated=point*cs+point.yx*float2(sn,-sn);
        float2 halfBox=halfSize*abs(cs)+halfSize.yx*abs(sn);
        float rem=.5f*tr*tr*length(abs(point)+halfSize);
        float2 rr=halfBox+tr*(abs(rotated.yx)+halfBox.yx)+rem;

        // The billow half-width exceeds half the rise coefficient. The
        // vertical interval therefore contains zero for every clamped h.
        float fade=smoothstep(.05f,.52f,h1);
        float ry=(1.5f*unc.z+.5f*abs(signedC.z)+.284f*abs(flow.y*scaleY))*fade;
        float3 shift=float3(rotated.x-c.x,signedC.z*fade,rotated.y-c.z);
        float3 width=float3(rr.x+.09f,r.y+ry,rr.y)
                    + .5f*scaleW*(abs(.174f+signedC.w)+unc.w);

        // Mix the two interval endpoints at both wall extremes. Include
        // half a native voxel for linear sampling, clamp later exactly as
        // in the normal kernel. Never enlarge the original coarse interval.
        float3 guardBand=extent/float3(320.f,224.f,320.f)+.025f;
        float3 lowerB=max(-radius,min(mix(-r,shift-width,g0),mix(-r,shift-width,g1))-guardBand);
        float3 upperB=min(radius,max(mix(r,shift+width,g0),mix(r,shift+width,g1))+guardBand);
        if (all(lowerB<=upperB)) {
            center+=.5f*(lowerB+upperB);
            radius=.5f*(upperB-lowerB);
        }
    }
    """
}
