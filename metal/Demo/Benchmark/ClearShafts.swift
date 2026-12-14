import Foundation

/// Experimental, opt-in only; the pinned Entry path remains the control.
enum ClearShafts {
    static let input = "9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c"

    static func source(_ entry: String, digest: (Data) -> String) -> String? {
        guard digest(Data(entry.utf8)) == input,
              let window = entry.range(of:"kernel void buildLocalRayMask("),
              let cone = entry.range(of:"float2 res = ",range:window.upperBound..<entry.endIndex),
              let raw = entry.range(of:"float t0=",range:cone.upperBound..<entry.endIndex),
              let warp = entry.range(of:"float4 k=cf[0]",range:raw.upperBound..<entry.endIndex),
              let bounds = entry.range(of:"float3 bins(",range:warp.upperBound..<entry.endIndex),
              let guardRange = entry.range(of:"constexpr float safePi=",range:bounds.upperBound..<entry.endIndex),
              let query = entry.range(of:"possible=uint(",range:guardRange.upperBound..<entry.endIndex)
        else { return nil }
        // Share the exact Entry cone, local-advection analysis and trig guard
        // from our pinned source; the light support and span are independent.
        let tileLoad = "lightByTile[(uint(pixel.y) >> 4) * ((uint(clParams.resolution.x) + 15) >> 4) + (uint(pixel.x) >> 4)], "
        var result = entry
        func once(_ old: String, _ new: String) -> Bool {
            guard let hit = result.range(of:old),
                  result.range(of:old,range:hit.upperBound..<result.endIndex) == nil else { return false }
            result.replaceSubrange(hit,with:new)
            return true
        }
        let rejection = """
        if(interval.x>=interval.y)continue;
              float shaftDistance=len*((float(i)+jitter)/float(n));
              if(interval.x==0.f && (shaftDistance<lightRange.x || shaftDistance>lightRange.y))continue;
        """
        guard once("if(interval.x>=interval.y)continue;",rejection),
              once("inline float3 traceFrame_integrate(float2 envelope,",
                   "inline float3 traceFrame_integrate(float2 lightRange, float2 envelope,"),
              once("traceFrame_integrate(raysByTile[","traceFrame_integrate("+tileLoad+"raysByTile["),
              once("fragment float4 traceFrame(","fragment float4 traceFrame(device const float2* lightByTile [[buffer(2)]], ")
        else { return nil }
        // Keep the stamped fragments separate. Swift's overload solver
        // can time out on one expression mixing String and Substring.
        result += "\n"
        result += prefix
        result += "\n"
        result += header
        result += "\n"
        result += entry[cone.lowerBound..<raw.lowerBound]
        result += interval
        result += "\n"
        result += entry[warp.lowerBound..<bounds.lowerBound]
        result += entry[guardRange.lowerBound..<query.lowerBound]
        result += finish
        return result
    }

    // A count tracks actual 96×72×96 baked level-zero texels; read below
    // one includes every UNORM8 value except exactly 255. Rebuild only
    // when the lighting generation dirties; all axes are inclusive prefix.
    private static let prefix = """
    kernel void shaftPrefixX(texture3d<float,access::read> light [[texture(3)]],
                            device uint* p [[buffer(1)]], uint2 yz [[thread_position_in_grid]]) {
        uint y=yz.x,z=yz.y;
        if(y>=73u || z>=97u)return;
        uint base=y*97u+z*7081u,sum=0u;
        p[base]=0u;
        for(uint x=1u;x<97u;++x){
            if(y!=0u && z!=0u)sum+=uint(light.read(uint3(x-1u,y-1u,z-1u),0u).r<1.f);
            p[base+x]=sum;
        }
    }

    kernel void shaftPrefixY(device uint* p [[buffer(1)]], uint2 xz [[thread_position_in_grid]]) {
        uint x=xz.x,z=xz.y;
        if(x==0u || x>=97u || z==0u || z>=97u)return;
        uint base=x+z*7081u,sum=0u;
        for(uint y=1u;y<73u;++y){
            uint i=base+y*97u;
            sum+=p[i];
            p[i]=sum;
        }
    }

    kernel void shaftPrefixZ(device uint* p [[buffer(1)]], uint2 xy [[thread_position_in_grid]]) {
        uint x=xy.x,y=xy.y;
        if(x==0u || x>=97u || y==0u || y>=73u)return;
        uint base=x+y*97u,sum=0u;
        for(uint z=1u;z<97u;++z){
            uint i=base+z*7081u;
            sum+=p[i];
            p[i]=sum;
        }
    }
    """

    private static let header = """
    kernel void shaftTileBounds(constant Params& clParams [[buffer(0)]],
                               device const uint* table [[buffer(1)]],
                               constant float4* cf [[buffer(4)]],
                               constant float4& broad [[buffer(3)]],
                               device float2* result [[buffer(5)]],
                               texture3d<float> cells [[texture(0)]],
                               uint2 group [[threadgroup_position_in_grid]],
                               uint lane [[thread_index_in_threadgroup]]) {
    """

    private static let interval = """
        float3 span=clParams.span.xyz,origin=clParams.origin.xyz,eye=clParams.eye.xyz;
        // If sun entry was exactly zero the qualified sample is still
        // in the box. Compute a conservative maximum possible travel.
        float3 above=origin+.5f*span-eye,below=origin-.5f*span-eye;
        float3 aCap=select(float3(24.f),above/max(dir0,float3(1.e-5f)),dir0>1.e-5f);
        float3 bCap=select(float3(24.f),below/min(dir1,float3(-1.e-5f)),dir1< -1.e-5f);
        float3 cap=min(aCap,bCap);
        float travel=min(23.f,min(cap.x,min(cap.y,cap.z))+.012f);
        // Round up to a dyadic cap so the 32 chunks cover this interval.
        float stride=ceil(travel*8.f)/256.f;
        float lower=float(lane)*stride-.001f, upper=float(lane+1u)*stride+.001f;
        float t0=max(0.f,lower),t1=upper;
        float3 bb0=eye+min(t0*dir0,t1*dir0);
        float3 bb1=eye+max(t0*dir1,t1*dir1);
        float3 p=(bb0+bb1)*.5f;
        float3 r=(bb1-bb0)*.5f+.001f;
    """

    private static let finish = """
        float3 low=bb0-broad.xyz, high=bb1+broad.xyz;
        if(safe){
            low=max(low,L);
            high=min(high,H);
        }
        // A numerically inconsistent bound must never certify clear.
        bool occupied=any(low>high);
        float3 bins(96.f,72.f,96.f),sc=bins/span;
        float3 margin=.5f+.016f*sc;
        uint3 l=uint3(clamp((low-origin)*sc+bins*.5f-margin,float3(0.f),bins-1.f));
        uint3 h1=uint3(clamp((high-origin)*sc+bins*.5f+margin,float3(0.f),bins-1.f))+1u;
        l.y*=97u;h1.y*=97u;
        occupied=occupied || envelopeArea(table+h1.z*7081u,l.xy,h1.xy)!=envelopeArea(table+l.z*7081u,l.xy,h1.xy);
        float first=simd_min(occupied?lower:25.f);
        float last=simd_max(occupied?upper:-1.f);
        if(lane==0u)result[group.y*((uint(clParams.resolution.x)+15u)>>4u)+group.x]=float2(first,last);
    }
    """
}

#if canImport(Metal)
import Metal

final class ClearShaftPrograms {
    private let x, y, z, tiles: MTLComputePipelineState
    private let prefix: MTLBuffer
    private var results: MTLBuffer?
    private let paired: Bool
    private var current = false

    init(_ lib: MTLLibrary, paired: Bool) throws {
        self.paired=paired
        func pipeline(_ name: String) throws -> MTLComputePipelineState {
            try lib.device.makeComputePipelineState(function:required(lib.makeFunction(name:name),name))
        }
        x=try pipeline("shaftPrefixX")
        y=try pipeline("shaftPrefixY")
        z=try pipeline("shaftPrefixZ")
        tiles=try pipeline("shaftTileBounds")
        guard tiles.threadExecutionWidth == 32, tiles.maxTotalThreadsPerThreadgroup >= 32,
              [x,y,z].allSatisfy({ $0.maxTotalThreadsPerThreadgroup >= 64 })
        else { throw CloudError("Clear shaft support requires 32-lane tiles and 64-thread prefix groups.") }
        prefix=try required(lib.device.makeBuffer(length:97*73*97*4,options:.storageModePrivate),"light shaft prefix")
    }

    // No changes to the Entry eligibility, ineligible frame render, or
    // any production path; do not expand the strict shader math domain.
    func encode(_ command: MTLCommandBuffer, _ args: [SIMD4<Float>], light: MTLTexture,
                cells: MTLTexture, dirty: Bool) throws -> MTLBuffer? {
        guard var broad=TraceEnvelope.padding(args), args[Slot.rays.rawValue].x>0 else { return nil }
        let angle=args[Slot.angles.rawValue]
        let roll=args[Slot.roll.rawValue].x, sec=args[Slot.seconds.rawValue].x
        let safePi: Float=3.13159265
        guard abs(angle.x)<=safePi, abs(angle.y)<=safePi, abs(roll)<=safePi,
              1.67*abs(0.018*sec)<=safePi,
              light.width==96,light.height==72,light.depth==96,light.pixelFormat == .rgba8Unorm
        else { return nil }
        broad -= SIMD4<Float>(11.6/160-0.003,7.5/112-0.003,11.6/160-0.003,0)
        let res=args[Slot.resolution.rawValue]
        let w=(Int(res.x)+15)/16,h=(Int(res.y)+15)/16
        if (results?.length ?? 0)<w*h*8 {
            results=try required(light.device.makeBuffer(length:w*h*8,options:.storageModePrivate),"shaft ranges")
        }
        let output=try required(results,"shaft ranges")
        if dirty || !current {
            for (pipeline,w,h) in [(x,73,97),(y,97,97),(z,97,73)] {
                let c=try required(command.makeComputeCommandEncoder(),"light shaft prefix")
                c.label="Shafts: lighting visibility prefix"
                c.setComputePipelineState(pipeline)
                c.setBuffer(prefix,offset:0,index:1)
                c.setTexture(light,index:3)
                c.dispatchThreadgroups(MTLSize(width:(w+7)/8,height:(h+7)/8,depth:1),
                                       threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
                c.endEncoding()
            }
        }
        let c=try required(command.makeComputeCommandEncoder(),"shaft ranges")
        c.label="Shafts: 16×16 ray ranges"
        c.setComputePipelineState(tiles)
        args.withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:0) }
        c.setBuffer(prefix,offset:0,index:1)
        c.setBytes(&broad,length:MemoryLayout<SIMD4<Float>>.stride,index:3)
        RayWindow.coefficients(args).withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:4) }
        c.setBuffer(output,offset:0,index:5)
        c.setTexture(cells,index:0)
        c.dispatchThreadgroups(MTLSize(width:paired ? (w+1)/2 : w,height:h,depth:1),
                               threadsPerThreadgroup:MTLSize(width:32,height:1,depth:1))
        c.endEncoding()
        ScreenLog.tiles += w*h
        ScreenLog.groups += (paired ? (w+1)/2 : w)*h
        return output
    }

    func commit(used: Bool, dirty: Bool) {
        if used && (dirty || !current) { ScreenLog.rebuilds += 1 }
        current=used || (current && !dirty)
    }
}
#endif

private enum ShaftStudy {
    static let stamps = [
        "base":ClearShafts.input,
        "bounds":"06af2395827eb0068041efd8ec7a8ab5d9e4e0da0d6c6b94e20ad84fec7fd2b6",
        "paired":"9b046143371ba2a7f5346560ab689bc8103dc671967380128935433dc4c28b73"
    ]
    static func adjusted(_ entry: String,_ mode: String) -> String? {
        guard stamps[mode] != nil, Probe.digest(Data(entry.utf8)) == ClearShafts.input else { return nil }
        if mode=="base" { return entry }
        guard let wide=ClearShafts.source(entry,digest:Probe.digest),
              Probe.digest(Data(wide.utf8)) == stamps["bounds"] else { return nil }
        if mode=="bounds" { return wide }
        guard let begin=wide.range(of:"kernel void shaftTileBounds(")?.lowerBound,
              let header=wide.range(of:"uint2 group [[threadgroup_position_in_grid]]",range:begin..<wide.endIndex)?.lowerBound,
              let cone=wide.range(of:"float2 res = ",range:header..<wide.endIndex)?.lowerBound,
              let finish=wide.range(of:"float first=simd_min(",range:cone..<wide.endIndex)?.lowerBound else { return nil }
        let prefix="""
        uint2 task [[threadgroup_position_in_grid]],
                                   uint index [[thread_index_in_threadgroup]]) {
            uint w=(uint(clParams.resolution.x)+15u)>>4u;
            uint column=2u*task.x+(index>>4u);
            // Keep the group uniform even at an unpaired right-hand tile.
            uint2 group=uint2(min(column,w-1u),task.y);
            uint lane=index&15u;

        """
        var body=String(wide[cone..<finish])
        let stride="ceil(travel*8.f)/256.f"
        guard body.components(separatedBy:stride).count==2 else { return nil }
        body=body.replacingOccurrences(of:stride,with:"ceil(travel*8.f)/128.f")
        let suffix="""
            // Each reduction sees all 32 lanes. Neutral inputs isolate
            // neighbors; no inactive lane reads or contributes to a peer.
            float near0=simd_min(occupied && index<16u ? lower:25.f);
            float far0=simd_max(occupied && index<16u ? upper:-1.f);
            float near1=simd_min(occupied && index>=16u ? lower:25.f);
            float far1=simd_max(occupied && index>=16u ? upper:-1.f);
            if (lane==0u && column<w)
                result[group.y*w+column]=index==0u ? float2(near0,far0) : float2(near1,far1);
        }
        """
        return String(wide[..<header])+prefix+body+suffix
    }
}
