private final class FineGrid {
    let build: MTLComputePipelineState
    let table: MTLBuffer
    init(_ lib: MTLLibrary) throws {
        build=try lib.device.makeComputePipelineState(function:required(lib.makeFunction(name:"packetBuild"),"packet build"))
        table=try required(lib.device.makeBuffer(length:80*56*80*8,options:.storageModePrivate),"packed support")
        ScreenLog.fineBytes.append(table.length)
    }
    func encode(_ command:MTLCommandBuffer,_ field:MTLTexture)throws {
        let c=try required(command.makeComputeCommandEncoder(),"packed support")
        c.setComputePipelineState(build)
        c.setBuffer(table,offset:0,index:1)
        c.setTexture(field,index:2)
        c.dispatchThreadgroups(MTLSize(width:20,height:14,depth:20),threadsPerThreadgroup:MTLSize(width:4,height:4,depth:4))
        c.endEncoding()
        ScreenLog.fineBuilds+=1
    }
}

private enum VolumeStudy {
    static let stamps = [
        "base":"9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c",
        "gap":"cbb78c30f0f4cff984e697d00af5fa678acc61e5e9697fb5589d887636717944", "wide":"d41c83d634b5ca802d7e15dc4808bcfc926dba2052ee7f6ee272879334a4f2b8", "bits":"f0905750011bb0e6950664790dc576a49488d617dfe85172e36bddc58a3dc4d6"
    ]
    static func full(_ mode:String) -> Bool { false }
    static func dual(_ mode:String) -> Bool { mode != "base" }

    static func adjusted(_ input:String,_ mode:String)->String? {
        guard stamps[mode] != nil, Probe.digest(Data(input.utf8)) == stamps["base"] else { return nil }
        if mode == "base" { return input }
        guard let k=input.range(of:"kernel void buildLocalRayMask(")?.lowerBound else { return nil }
        var front=String(input[..<k])
        var body=String(input[k...])
        func rewrite(_ s:inout String,_ key:String,_ to:String)->Bool {
            guard let r=s.range(of:key),s.range(of:key,range:r.upperBound..<s.endIndex)==nil else {return false}
            s.replaceSubrange(r,with:to)
            return true
        }
        guard let lo=body.range(of:"        float3 bins(")?.lowerBound,
              let hi=body.range(of:"        // Never cull")?.lowerBound,lo<hi else { return nil }
        let query="""
                float3 dims(160.f,112.f,160.f), sc=dims/span;
                float3 top=2.f*(dims-1.f);
                uint3 l=uint3(floor(clamp(2.f*((L-origin-.016f)*sc)+dims-1.f,float3(0.f),top)));
                uint3 u1=uint3(ceil(clamp(2.f*((H-origin+.016f)*sc)+dims-1.f,float3(0.f),top)))+1u;

        """
        body.replaceSubrange(lo..<hi,with:query)
        guard rewrite(&body,"device const uint* table","device const uint2* table"),
              rewrite(&body,"envelopeArea(table+u1.z*4617u,l.xy,u1.xy)!=envelopeArea(table+l.z*4617u,l.xy,u1.xy)","fineOccupied(table,l,u1)") else { return nil }
        if dual(mode) {
            let useBits=mode=="bits"
            guard let a=body.range(of:"    uint j=start+lane;")?.lowerBound,
                  let b=body.range(of:"    uint lo = simd_min(possible")?.lowerBound, a<b else { return nil }
            let header=String(body[..<a]).replacingOccurrences(of:"128u",with:"256u")
            let sample=String(body[a..<b]).replacingOccurrences(of:"128u",with:"256u")
                .replacingOccurrences(of:"uint j=start+lane;",with:"uint j=start+lane+32u*batch;")
            let consume = (useBits || mode=="gap") ? "flags[batch] = simd_or(possible<<lane);" : ""
            let emit = useBits ? "uint4(as_type<uint2>(float2(lower,upper)),flags)" : "as_type<uint2>(float2(lower,upper))"
            body=header+"""
                uint2 flags=uint2(0u);
                uint lo=256u,hi=0u;
                for (uint batch=0u;batch<2u;++batch) {
                \(sample)
                    lo=min(lo,simd_min(possible!=0u ? min(j,256u) : 256u));
                    hi=max(hi,simd_max(possible!=0u ? min(j+1u,256u) : 0u));
                    \(consume)
                }
                if (lane==0u) {
                    uint endBand=min(start+64u,256u);
                    float lower=max(envelope.x,steps[min(lo,endBand)]-.004f);
                    float upper=envelope.y;
                    if (steps[endBand]-.004f>=upper) upper=min(upper,steps[hi]+.004f);
                    result[tile]=\(emit);
                }
            }
            """
            if mode=="gap" {
                // Keep at most one interior empty interval. Reuse the
                // exact original scalar recurrence to cross it. The
                // normal march checks its loop boundary as before.
                let gap="""
                    uint tail0=flags.x>>lane,tail1=flags.y>>lane;
                    uint h0=tail0 ? ctz(tail0) : 32u-lane+(flags.y ? ctz(flags.y):32u);
                    uint h1=tail1 ? ctz(tail1) : 32u-lane;
                    uint score0=start+lane<lo || start+lane>=hi ? 0u : (h0<<8u)+lane;
                    uint score1=start+lane+32u<lo || start+lane+32u>=hi ? 0u : (h1<<8u)+lane+32u;
                    uint best=simd_max(max(score0,score1));
                    uint firstClear=start+(best&255u),lastClear=firstClear+(best>>8u);
                    if (best<256u || firstClear>=hi) firstClear=lastClear=1024u;
                    if (lane==0u) {
                        uint endBand=
                """
                guard rewrite(&body,"if (lane==0u) {\n        uint endBand=",gap),
                      rewrite(&body,"device uint2* result","device uint4* result"),
                      rewrite(&body,"result[tile] = uint2(0u,0u);","result[tile] = uint4(0u,0u,1024u,1024u);"),
                      rewrite(&body,"result[tile]=\(emit);","result[tile]=uint4(\(emit),firstClear,lastClear);"),
                      rewrite(&front,"device const float2* raysByTile","device const uint4* raysByTile"),
                      rewrite(&front,"traceFrame_integrate(float2 envelope,","traceFrame_integrate(uint4 fineWindow,"),
                      rewrite(&front,"bounds.y = min(bounds.y, envelope.y);","float2 envelope=as_type<float2>(fineWindow.xy); bounds.y = min(bounds.y, envelope.y);"),
                      let t=front.range(of:"if (!(t+jitter*ds < envelope.x)) break;")?.upperBound,
                      let f=front.range(of:"  for(;i<1024;++i){",range:t..<front.endIndex),
                      let p=front.range(of:"    float ds=",range:f.upperBound..<front.endIndex)?.lowerBound,
                      let q=front.range(of:"    float3 p=traceFrame_advect(",range:p..<front.endIndex)?.lowerBound,
                      let end=front.range(of:"\n  }\n  T*=",range:q..<front.endIndex)?.lowerBound else { return nil }
                let ds=String(front[p..<q])
                let cross="""

                        if (bound==1024 || t>=bounds.y || T<.004f) break;
                        for (;i<int(fineWindow.w);++i) {
                            \(ds)
                            t+=ds;
                        }
                        bound=1024;
                      }
                """
                front.insert(contentsOf:cross,at:end)
                // Search afresh after insertion in a Swift String.
                guard let m=front.range(of:"  for(;i<1024;++i){",range:t..<front.endIndex) else { return nil }
                front.replaceSubrange(m,with:"  int bound=int(fineWindow.z);\n  for (;;) {\n  for(;i<bound;++i){")
            }

            if useBits {
                // Index by original sample ordinal. Store the covered
                // ordinal as a fifth word; no bits apply to the tail.
                guard rewrite(&body,"device uint2* result","device uint* result"),
                      rewrite(&body,"result[tile] = uint2(0u,0u);","for(uint u=0u;u<5u;u++)result[5u*tile+u]=0u;"),
                      rewrite(&body,"result[tile]=\(emit);","uint4 boundsAndBits=\(emit); for(uint u=0u;u<4u;u++)result[5u*tile+u]=boundsAndBits[u]; result[5u*tile+4u]=start;"),
                      rewrite(&front,"device const float2* raysByTile","device const uint* raysByTile"),
                      rewrite(&front,"traceFrame_integrate(float2 envelope,","traceFrame_integrate(device const uint* header,"),
                      rewrite(&front,"bounds.y = min(bounds.y, envelope.y);","float2 envelope=as_type<float2>(uint2(header[0],header[1])); uint2 active=uint2(header[2],header[3]); uint ordinal=header[4]; bounds.y = min(bounds.y, envelope.y);"),
                      let t=front.range(of:"raysByTile[")?.lowerBound,
                      let u=front.range(of:"], clParams,",range:t..<front.endIndex)?.upperBound else { return nil }
                let old=String(front[t..<u]), index=String(old.dropFirst("raysByTile[".count).dropLast("], clParams,".count))
                front.replaceSubrange(t..<u,with:"raysByTile+5u*(\(index)), clParams,")
                guard let t=front.range(of:"if (!(t+jitter*ds < envelope.x)) break;")?.upperBound,
                      let p=front.range(of:"    float3 p=traceFrame_advect(",range:t..<front.endIndex)?.lowerBound else { return nil }
                front.insert(contentsOf:"    uint rel=uint(i)-ordinal; if (rel<64u && ((active[(rel>>5u)&1u]>>(rel&31u))&1u)==0u) { t+=ds; continue; }\n",at:p)
            }
        }
        return front+functions+"\n"+body
    }

    static let functions="""
    // One packet encodes four dyadic samples on each axis. Interpolate
    // the quantized values with integer sums (twice the desired rows,
    // then four times on each plane and eight after combining depth).
    inline uint4 packetRow(texture3d<float,access::read> f,uint3 p) {
        uint a=uint(round(f.read(p).r*255.f));
        uint b=uint(round(f.read(p+uint3(1,0,0)).r*255.f));
        uint c=uint(round(f.read(min(p+uint3(2,0,0),uint3(159,111,159))).r*255.f));
        return uint4(2u*a,a+b,2u*b,b+c);
    }
    struct PacketPlane { uint4 a,b,c,d; };
    inline PacketPlane packetPlane(texture3d<float,access::read> f,uint3 p) {
        uint4 a=packetRow(f,p);
        uint4 b=packetRow(f,p+uint3(0,1,0));
        uint4 c=packetRow(f,min(p+uint3(0,2,0),uint3(159,111,159)));
        return {2u*a,a+b,2u*b,b+c};
    }
    inline uint packetNibble(uint4 e) {
        uint4 yes=select(uint4(0u),uint4(1u,2u,4u,8u),e>=640u);
        return (yes.x|yes.y)|(yes.z|yes.w);
    }
    inline uint packetLayer(PacketPlane a,PacketPlane b) {
        return packetNibble(a.a+b.a)|(packetNibble(a.b+b.b)<<4u)
                 |(packetNibble(a.c+b.c)<<8u)|(packetNibble(a.d+b.d)<<12u);
    }
    kernel void packetBuild(texture3d<float,access::read> field [[texture(2)]],
                            device uint2* values [[buffer(1)]],
                            uint3 i [[thread_position_in_grid]]) {
        if (any(i>=uint3(80,56,80))) return;
        uint3 p=i*2u;
        PacketPlane a=packetPlane(field,p),b=packetPlane(field,p+uint3(0,0,1)),
                    c=packetPlane(field,min(p+uint3(0,0,2),uint3(159,111,159)));
        values[i.x+80u*i.y+4480u*i.z]=uint2(
            packetLayer(a,a)|(packetLayer(a,b)<<16u),
            packetLayer(b,b)|(packetLayer(b,c)<<16u));
    }
    inline bool fineOccupied(device const uint2* v,uint3 l,uint3 h) {
        // h is exclusive. Reject no box without checking every brick.
        // Above the search budget keep the original iteration.
        h-=1u;
        uint3 a=l>>2u,b=h>>2u;
        uint3 width=b-a+1u;
        if (width.x*width.y*width.z>27u) return true;
        for (uint z=a.z;z<=b.z;z++) {
            uint zl=z==a.z?(l.z&3u):0u,zh=z==b.z?(h.z&3u):3u;
            uint2 pair=uint2((zl==0u?65535u:0u)|((zl<=1u&&zh>=1u)?0xffff0000u:0u),
                            (zl<=2u&&zh>=2u?65535u:0u)|(zh==3u?0xffff0000u:0u));
            for (uint y=a.y;y<=b.y;y++) {
                uint yl=y==a.y?(l.y&3u):0u,yh=y==b.y?(h.y&3u):3u;
                uint ys=((16u<<(4u*yh))-(1u<<(4u*yl)))*0x10001u;
                uint2 mask=pair&ys;
                for (uint x=a.x;x<=b.x;x++) {
                    uint xl=x==a.x?(l.x&3u):0u,xh=x==b.x?(h.x&3u):3u;
                    uint xs=((2u<<xh)-(1u<<xl))*0x11111111u;
                    if (any((v[x+80u*y+4480u*z]&mask&xs)!=uint2(0u))) return true;
                }
            }
        }
        return false;
    }
    """
}
