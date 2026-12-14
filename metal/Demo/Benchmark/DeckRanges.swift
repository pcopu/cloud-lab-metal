/// Periodic layers use a slab of fixed reach rather than the tower's
/// axis-aligned box. Query the existing prefix after folding each interval
/// at *every* reflected edge; never truncate a ray at the first period.
enum DeckRanges {
    static let output = "871c627025284fbcc6444f79211ff4c68603e3c2eb971d8c530a5197bbd15ecb"
    static func program(_ original: String) -> String? {
        guard let start = original.range(of:"kernel void envelopeTile("),
              let end = original.range(of:"const uint top =",range:start.upperBound..<original.endIndex)
        else { return nil }
        // Keep camera projection, rounding and sample offsets identical.
        return original + "\nkernel void deckTile(" + String(original[start.upperBound..<end.lowerBound]) + body
    }
    private static let body = """
        // The ray test caps t at 42, and even the last jittered sample
        // remains below 43. Exact dyadic knots concentrate work up front.
        float a=float(lane)*(1.f/32.f);
        float b=float(lane+1u)*(1.f/32.f);
        float lo=43.f*a*a, hi=43.f*b*b;
        float3 mid=clParams.eye.xyz+rd*(.5f*(lo+hi));
        float3 radius=abs(rd)*(.5f*(hi-lo))+hi*pad.w+.003f;
        float3 v=clParams.span.xyz;
        float3 center=clParams.origin.xyz;
        float2 h=clamp((mid.y+float2(-radius.y,radius.y)-center.y)/v.y+.5f,float2(0.f),float2(1.f));
        // h outside [0,1] returns the raw position through the wall mix.
        float ch=(h.x+h.y)*.5f, eh=(h.y-h.x)*.5f;
        float seconds=clParams.seconds.x, phase=seconds*.018f;
        float3 strength=clParams.flow.xyz;
        float shear=-1.6f*phase*strength.x;
        float turn=.23f*strength.z*sin(.86f*phase);
        float sx=mid.x+shear*(.1f+ch*ch), sz=mid.z;
        float rx=radius.x+abs(shear)*eh*(2.f*ch+eh)+.0005f;
        float rz=radius.z;
        float angle=turn*(.4f+.7f*ch);
        float turnRadius=(.7f*abs(turn)*eh+.0005f)*(abs(sx)+rx+abs(sz)+rz);
        float cs=cos(angle), sn=sin(angle);
        float2 q=float2(sx*cs+sz*sn,sz*cs-sx*sn);
        float2 spread=float2(rx,rz)+abs(sn)*float2(rz,rx)+turnRadius;
        float noisePad=.5f*abs(.174f+.21f*strength.z*sin(.68f*phase))+.0006f;
        // For angles close to or outside the short trig interval, use
        // the entire output range instead of a derivative estimate.
        float2 wave=float2(.54f,.75f);
        float reach=1.27f*abs(phase);
        float arc=(abs(dot(wave,q))+dot(wave,spread)+reach<3.13f)?reach+.0006f:2.001f;
        float lift=-.22f*strength.y*sin(1.67f*phase);
        float extent=.5f*abs(lift)+.142f*abs(strength.y)*arc+.0006f;
        float2 rise=smoothstep(float2(0.05f),float2(.52f),h);
        float low=min((lift-extent)*rise.x,(lift-extent)*rise.y);
        float high=max((lift+extent)*rise.x,(lift+extent)*rise.y);
        float ripple=.017f*seconds+.8f*mid.y;
        float rr=.8f*radius.y+.002f;
        bool shortWave=abs(ripple)+rr<3.13f;
        q.x+=shortWave?.09f*sin(ripple):0.f;
        spread+=noisePad;
        spread.x+=shortWave?.09f*rr:.0901f;
        float2 period=float2(.43f,.13f);
        float offset=dot(period,q)+.002f*seconds;
        float envelope=dot(period,spread)+.002f;
        bool shortOffset=abs(offset)+envelope<3.13f;
        low+=.34f*(shortOffset?max(-1.f,sin(offset)-envelope):-1.f)-noisePad;
        high+=.34f*(shortOffset?min(1.f,sin(offset)+envelope):1.f)+noisePad;
        float edge=max(abs(h.x-.5f),abs(h.y-.5f));
        float blend=smoothstep(.396f,.499f,edge);
        float3 lower=float3(q.x-spread.x,mid.y-radius.y+low,q.y-spread.y);
        float3 upper=float3(q.x+spread.x,mid.y+radius.y+high,q.y+spread.y);
        lower=(min(lower,mix(lower,mid-radius,blend))-.025f-center)/v+.5f;
        upper=(max(upper,mix(upper,mid+radius,blend))+.025f-center)/v+.5f;
        // An interval containing any even seam touches zero, any odd seam
        // touches one. Handle negative coordinates and multiple repeats.
        float2 u0=.5f*lower.xz, u1=.5f*upper.xz;
        float2 z0=1.f-abs(1.f-2.f*fract(u0));
        float2 z1=1.f-abs(1.f-2.f*fract(u1));
        lower.xz=select(min(z0,z1),float2(0.f),ceil(u0)<=floor(u1));
        upper.xz=select(max(z0,z1),float2(1.f),ceil(u0-.5f)<=floor(u1-.5f));
        float3 dims(80.f,56.f,80.f);
        uint3 l=uint3(clamp(dims*lower-.27f,float3(0.f),dims-1.f));
        uint3 r=uint3(clamp(dims*upper+.27f,float3(0.f),dims-1.f))+1u;
        l.y*=81u; r.y*=81u;
        bool live=envelopeArea(table+l.z*4617u,l.xy,r.xy)!=envelopeArea(table+r.z*4617u,l.xy,r.xy);
        float first=simd_min(live?lo-.003f:64.f);
        float last=simd_max(live?hi+.003f:0.f);
        if(lane==0u) result[tile.y*((uint(clParams.resolution.x)+15u)>>4u)+tile.x]=float2(first,last);
    }
    """
}
