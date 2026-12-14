// Independent latency probes. Keep the original recurrence and compositing
// order. Speculation executes only pure texture reads and arithmetic.
import Foundation

private enum FlowStudy {
    static let stamps = [
        "base":MarchStudy.stamps["rim"]!,
        "first":"ed1e2a26473e15a4e5361b1facd36a3a595fa07374dc924cf2ad2581d2913e7f",
        "pair":"429729a144763dd9b55dc00834552b399c70879cfce336f12ef6fd513f7cad62",
        "eager":"14adecf2910564488f9ed058d3c39312d3ef2a919715ff4db25ea5eca78af610",
        "pipe":"14d8c537c1533dda5b3ae740fb01a30f16182267a37207b695d991cccfdb1fc9",
        "ahead":"fce435921ef89d56d5a6eb9cd673a996fc1a8ebec30a09352a79f19345e661fc",
        "beams":"6fb810117e3dfe7122e1b2deb475256f72852dd90baddb9296cc28cd66bcb27a"
    ]

    static func adjusted(_ s: String,_ mode: String) -> String? {
        guard stamps[mode] != nil, Probe.digest(Data(s.utf8)) == TraceEnvelope.output,
              var v = MarchStudy.adjusted(s,"rim"),
              Probe.digest(Data(v.utf8)) == stamps["base"] else { return nil }
        if mode == "base" { return v }
        func once(_ from: String,_ to: String) -> Bool {
            guard let r = v.range(of:from),
                  v.range(of:from,range:r.upperBound..<v.endIndex) == nil else { return false }
            v.replaceSubrange(r,with:to)
            return true
        }
        if mode == "beams" {
            // The 13 independent, ordered air-column queries. Ask the
            // compiler to expose instruction-level parallelism only.
            let loop = "    for(int i=0;i<28;++i){"
            guard once(loop,"    #pragma clang loop unroll_count(13)\n"+loop) else { return nil }
            return v
        }

        let eager = ["first","eager","ahead"].contains(mode)
        if eager {
            // Primary flight is restricted to kind 0. The first detail
            // coordinate uses p and a constant scroll; its value does not
            // depend on the field sample. Leave other call sites alone.
            let signature = "inline float traceFrame_boundary("
            let read = "float4 a=traceFrame_noise3("
            guard let start=v.range(of:signature)?.lowerBound,
                  let end=v.range(of:"inline float traceFrame_forwardPhase(",range:start..<v.endIndex)?.lowerBound,
                  let p=v.range(of:read,range:start..<end)?.lowerBound,
                  let q=v.range(of:";",range:p..<end)?.upperBound,
                  let a=v.range(of:"float3 scroll=",range:start..<p)?.lowerBound,
                  let b=v.range(of:";",range:a..<p)?.upperBound else { return nil }
            let original=String(v[start..<end])
            let tap=String(v[p..<q])
            let scroll=String(v[a..<b])
            let faster=original.replacingOccurrences(of:signature,with:"inline float traceWithTap(float4 a, ")
                .replacingOccurrences(of:tap,with:"")
            let call="if(d<.39f)d=traceFrame_boundary("
            let marker="\n    float d=field.sample(volumeFilter, traceFrame_coord("
            guard once(original,original+faster),
                  once(call,"if(d<.39f)d=traceWithTap(detail, "),
                  once(marker,"\n    "+tap.replacingOccurrences(of:"float4 a=",with:"float4 detail=")
                        .replacingOccurrences(of:"+scroll",with:"+("+String(scroll.dropFirst("float3 scroll=".count).dropLast())+")")
                        + marker) else { return nil }
        }
        if mode == "first" { return v }
        var cursor=v.startIndex
        var offsets = [String.Index]()
        for key in ["  for(int i=0;i<1024;++i){","    if(t>=bounds.y","    float ds=",
                    "    if (t+jitter*ds < envelope.x)","    float3 p=","    float d=",
                    "    float skirt=","    if(d< -skirt","){","    if(d<.39f)d=",
                    "    t+=ds;","  T*=smoothstep("] {
            guard let pos=v.range(of:key,range:cursor..<v.endIndex) else { return nil }
            offsets.append(pos.lowerBound)
            cursor=pos.upperBound
        }
        func part(_ i:Int) -> String {
            var ss = v[offsets[i]..<offsets[i+1]]
            while ss.last?.isWhitespace == true { ss.removeLast() }
            return String(ss)
        }
        func rename(_ text: String,_ time: String) -> String {
            var copy = text
            for name in ["ds","p","d","detail","t"] {
                copy = copy.replacingOccurrences(of:"\\b"+name+"\\b",
                    with: name == "t" ? time : name+"B",options:.regularExpression)
            }
            return copy
        }
        let accept="    if(!("+String(part(7).dropFirst(7))+")){\n"+part(9)+"\n    }"
        let nextStep=["    float nextT=t+ds;",
                      "    float probeT=nextT<bounds.y?nextT:t;",rename(part(2),"probeT")]
        let stop="    if(i+1>=1024 || nextT>=bounds.y || T<.004f)break;"
        var body=[part(6)]
        if ["pair","eager"].contains(mode) {
            // Process two original samples per iteration once inside the
            // interval. Never integrate a look-ahead if termination fired.
            body += [part(0),part(1),part(2),part(3)] + nextStep
            body += [part(4),rename(part(4),"probeT"),part(5),rename(part(5),"probeT")]
            body += [accept,stop,"    if (!(nextT+jitter*dsB < envelope.x)) {",
                     rename(accept,"nextT"),"    }","    t=nextT+dsB; ++i;","  }\n"]
        } else {
            // Establish the same first active point with the same
            // step sequence. Carry the sample, not a prediction of T.
            // Jitter is in [0,1) and all step lengths are positive.
            let change=part(2).replacingOccurrences(of:"float ds=",with:"ds=")
            body += ["  int i=0; float ds=0.0f;",
                     "  for(;i<1024 && t<bounds.y;++i){",change,
                     "    if(!(t+jitter*ds < envelope.x))break;","    t+=ds;","  }",
                     "  if(i<1024 && t<bounds.y){",part(4),part(5),"  for(;i<1024;++i){"]
            body += nextStep + [rename(part(4),"probeT"),rename(part(5),"probeT")]
            body += [accept,stop,"    t=nextT; ds=dsB; d=dB; p=pB;"]
            if eager { body.append("    detail=detailB;") }
            body.append("  }\n  }\n")
        }
        v.replaceSubrange(offsets[0]..<offsets[11],with:body.joined(separator:"\n"))
        return v
    }
}
