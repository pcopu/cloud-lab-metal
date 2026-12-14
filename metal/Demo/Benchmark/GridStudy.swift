// For the isolated timing adapter only. The renderer does not link these
// experimental threadgroup layouts or their pipeline setup.
import Foundation

private enum GridStudy {
    static let shapes = ["strip":(32,2), "small":(8,4), "square":(8,8),
                         "tall":(4,16), "block":(16,16), "morton":(16,16)]
    static let stamps = [
        "base":MarchStudy.stamps["rim"]!,
        "strip":"ec0059cfd1b275b8254a51513d835c632f0f349cf9a341699ca7175b5e107902", "small":"ceb2e774fbe8f89d8e94ee00959552e10e48405ef2039d44aa5ad853e3e47f96", "square":"a45ca6489e931f67bb257e211125b15d885f3b51d68437f4f85693a11b7cffa2",
        "tall":"ef7b00deff551ec7f52fe59e2f0cb1323d9297c5ffadbb6abadc757b706f1d12", "block":"b1894d3ce9d20a1c74d54c67c3342b1d1a13491ce1e31074bc2827b9ba23ff3b", "morton":"5750430b9fe4765503afa95c1b25fc5822aafed0d9c98f3c2fbb9136a469e238"
    ]

    static func adjusted(_ s: String,_ mode: String) -> String? {
        guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,
              let baseline = MarchStudy.adjusted(s,"rim"),
              Probe.digest(Data(baseline.utf8)) == stamps["base"] else { return nil }
        if mode == "base" { return baseline }
        guard let (w,h) = shapes[mode],
              let open = baseline.range(of:"fragment float4 traceFrame(")?.upperBound,
              let inputs = baseline.range(of:"float4 position [[position]]) {",range:open..<baseline.endIndex),
              let close = baseline.range(of:"\nreturn frag;\n}",range:inputs.upperBound..<baseline.endIndex)
        else { return nil }
        let body = baseline[inputs.upperBound..<close.lowerBound]
        guard !body.contains("return"), body.contains("traceFrame_integrate("),
              body.contains("float2 pixel = position.xy;") else { return nil }
        let index = mode == "morton" ? """
            uint2 v = (uint2(lane) >> uint2(0u,1u)) & 0x55u;
            v = (v|(v>>1u)) & 0x33u;
            v = (v|(v>>2u)) & 0x0fu;
        """ : "    uint2 v = uint2(lane % \(w)u,lane / \(w)u);"
        // Same original body, same pixel centers. The last group may be
        // partial on either edge. Every in-bounds pixel is written once.
        return baseline + "\n" + """
        kernel void gridTrace(\(baseline[open..<inputs.lowerBound])
            texture2d<float,access::write> dst [[texture(5)]],
            uint2 group [[threadgroup_position_in_grid]],
            uint lane [[thread_index_in_threadgroup]]) {
        \(index)
            uint2 at = group * uint2(\(w)u,\(h)u) + v;
            if (at.x >= dst.get_width() || at.y >= dst.get_height()) return;
            float4 position = float4(float2(at) + 0.5f, 0.f, 1.f);
        \(body)
            dst.write(frag,at);
        }
        """
    }
}

#if canImport(Metal)
import Metal

final class GridPass {
    let pipeline: MTLComputePipelineState
    let work: MTLSize

    init(_ library: MTLLibrary,_ mode: String) {
        guard let (w,h) = GridStudy.shapes[mode],
              let f = library.makeFunction(name:"gridTrace"),
              let p = try? library.device.makeComputePipelineState(function:f),
              p.threadExecutionWidth == 32, p.maxTotalThreadsPerThreadgroup >= w*h
        else { Probe.fail("Requested compute layout is unavailable.") }
        work = MTLSize(width:w,height:h,depth:1)
        pipeline = p
    }

    func encode(_ c: MTLCommandBuffer,_ target: MTLTexture,_ ranges: MTLBuffer,
                _ args: [SIMD4<Float>],_ sampler: MTLSamplerState,_ inputs: [MTLTexture]) {
        guard target.pixelFormat == .rgba8Unorm, target.usage.contains(.shaderWrite),
              inputs.count == 5, TraceEnvelope.padding(args) != nil,
              let e = c.makeComputeCommandEncoder() else { Probe.fail("Missing grid inputs.") }
        e.setComputePipelineState(pipeline)
        args.withUnsafeBytes { e.setBytes($0.baseAddress!,length:$0.count,index:0) }
        e.setBuffer(ranges,offset:0,index:1)
        e.setSamplerState(sampler,index:0)
        for (i,t) in inputs.enumerated() { e.setTexture(t,index:i) }
        e.setTexture(target,index:5)
        let extent = MTLSize(width:(target.width+work.width-1)/work.width,
                             height:(target.height+work.height-1)/work.height,depth:1)
        e.dispatchThreadgroups(extent,threadsPerThreadgroup:work)
        e.endEncoding()
    }
}
#endif
