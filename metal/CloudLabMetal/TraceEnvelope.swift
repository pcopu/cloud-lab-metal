import Foundation

/// Optional conservative ray-range cull for the inside-box cumulus flight
/// shader. Not a distance field: no changes to jitter or step progression.
enum TraceEnvelope {
    static let input = "e20b04019dfdeea8ef35ecf86679c049da5c9bc3c59077be47df567bc40b17b5"

    static let output = "fb7466b1f7e3dcf89387b56916ca46c915e970709d38239faae55645dd791a5f"

    static func source(_ flight: String, digest: (Data) -> String) -> String? {
        guard let result = source(flight,digest:digest(Data(flight.utf8))),
              digest(Data(result.utf8)) == output else { return nil }
        return result
    }

    /// Return a world-space padding for the occupied field, or decline this
    /// draw. The extra component is a bound on the tile's direction error.
    static func padding(_ a: [SIMD4<Float>]) -> SIMD4<Float>? {
        guard FlightTrace.matches(a), a.allSatisfy({ v in
            v.x.isFinite && v.y.isFinite && v.z.isFinite && v.w.isFinite
        }) else { return nil }
        func arg(_ k: Slot) -> SIMD4<Float> { a[k.rawValue] }
        let w = arg(.resolution).x, h = arg(.resolution).y
        let eye = arg(.eye), v = arg(.flow), angle = arg(.angles), fov = arg(.fov).x
        guard arg(.span) == SIMD4<Float>(11.6,7.5,11.6,0),
              arg(.origin) == SIMD4<Float>(0,2,0,0),
              abs(eye.x) < 5.79, abs(eye.y - 2) < 3.74, abs(eye.z) < 5.79,
              w >= 64, h >= 64, w <= 8192, h <= 8192, w <= h * 5,
              fov > 0, fov <= 2.4, abs(angle.x) <= 13, abs(angle.y) <= 13,
              abs(arg(.roll).x) <= 13, abs(arg(.seconds).x) <= 1000,
              abs(arg(.subpixel).x) <= 0.5, abs(arg(.subpixel).y) <= 0.5,
              abs(arg(.sequence).x) <= 1, (0...1.45).contains(arg(.erosion).x),
              abs(v.x) <= 1, abs(v.y) <= 1, abs(v.z) <= 1 else { return nil }

        // Outside the wall the blend returns the original point. Inside:
        // h in [0,1], |x|, |z| <= 5.8, all noise channels in [0,1].
        let t = abs(Double(arg(.seconds).x)) * 0.018
        let drift = 0.84 * abs(Double(v.x)) * min(1,t) * 1.1
        let theta = 0.23 * abs(Double(v.z)) * min(1,0.86*t) * 1.1
        let noise = 0.5 * (0.174 + 0.21 * abs(Double(v.z)) * min(1,0.68*t))
        // |sin(a)-sin(b)| <= min(2,|a-b|); 1-cos(a) <= a²/2.
        let lift = abs(Double(v.y)) * (0.33 * min(1,1.67*t) + 0.142 * min(2,1.27*t))
        let spin = 5.8 * (theta + theta*theta*0.5)
        // At a 16x16 tile's center, normalization is 1-Lipschitz over
        // the image plane because its forward component is always 1.
        let cone = 24 * tan(Double(fov) * 0.5) / Double(h) + 0.001
        // Include full trilinear support (one field texel), and slack for
        // finite precision. Field addressing here is clamp-to-edge only.
        return SIMD4(Float(noise + 0.09 + drift + spin + 11.6/160 + 0.015),
                     Float(noise + lift + 7.5/112 + 0.015),
                     Float(noise + spin + drift*theta + 11.6/160 + 0.015),
                     Float(cone))
    }

    /// Use only the known specialization. Reuse its exact camera expression;
    /// don't publish or maintain a second copy of the generated shader.
    static func source(_ flight: String, digest: String) -> String? {
        guard digest == input || digest == FlightTrace.pin,
              let frame = flight.range(of:"fragment float4 traceFrame(")?.lowerBound,
              let camera = flight.range(of:"float2 uv=",range:frame..<flight.endIndex)?.lowerBound,
              let jitter = flight.range(of:"float jitter=",range:camera..<flight.endIndex)?.lowerBound,
              let integrator = flight.range(of:"inline float3 traceFrame_integrate(")?.lowerBound,
              let exit = flight.range(of:"  T*=smoothstep(",range:integrator..<frame)?.lowerBound else { return nil }
        var output = flight
        func once(_ old: String, _ new: String, from: String.Index, until: String.Index) -> Bool {
            guard let hit = output.range(of:old,range:from..<until),
                  output.range(of:old,range:hit.upperBound..<until) == nil else { return false }
            output.replaceSubrange(hit,with:new)
            return true
        }
        // Descending replacements preserve earlier offsets. Restrict each
        // replacement to the relevant function to prevent accidental matches.
        let addArg = "device const float2* raysByTile [[buffer(1)]], "
        let load = "raysByTile[(uint(pixel.y) >> 4) * ((uint(clParams.resolution.x) + 15) >> 4) + (uint(pixel.x) >> 4)], "
        guard once("traceFrame_integrate(clParams,", "traceFrame_integrate(" + load + "clParams,",
                   from:frame,until:output.endIndex),
              once("fragment float4 traceFrame(", "fragment float4 traceFrame(" + addArg,
                   from:frame,until:output.endIndex),
              once("    float3 p=traceFrame_advect(", """
                      if (t+jitter*ds < envelope.x) { t+=ds; continue; }
                      float3 p=traceFrame_advect(
                  """,from:integrator,until:exit),
              once("  float t=bounds.x;", """
                    bounds.y = min(bounds.y, envelope.y);
                    float t=bounds.x;
                  """,from:integrator,until:exit),
              once("inline float3 traceFrame_integrate(", "inline float3 traceFrame_integrate(float2 envelope, ",
                   from:integrator,until:exit) else { return nil }
        return output + "\n" + kernels.replacingOccurrences(of:"/*CAMERA*/",with:String(flight[camera..<jitter]))
    }

    // Clip to the occupied box expanded by full padding, including a
    // texel. For individual slabs, trilinear support across a brick face
    // reaches half a texel, not a full one. Keep the separate 0.015 guard.
    // 80x56x80 binary 2-voxel bricks in a padded 3D summed-volume table.
    // Integer prefix counts fit comfortably in uint. Each pass has one
    // writer per line; the three encoders run in order on the frame queue.
    private static let kernels = """
    kernel void envelopeX(texture3d<float,access::read> sourceField [[texture(2)]],
                          device uint *table [[buffer(1)]], uint2 yz [[thread_position_in_grid]]) {
        uint y = yz.x, z = yz.y;
        if (y > 56 || z > 80) return;
        uint idx = (z * 57 + y) * 81;
        uint count = 0;
        table[idx] = 0;
        for (uint x = 1; x <= 80; ++x) {
            if (y && z) {
                uint3 p = 2u * (uint3(x,y,z) - 1u);
                float peak = 0.f;
                for (uint i = 0; i < 8; ++i) {
                    uint3 corner = (uint3(i) >> uint3(0,1,2)) & 1u;
                    peak = max(peak,sourceField.read(p+corner).r);
                }
                // A sample can survive the original cull only above 0.323
                // in this range. Keep all red levels from 83/255 upward.
                count += uint(peak >= 0.322f);
            }
            table[idx + x] = count;
        }
    }
    kernel void envelopeY(device uint *table [[buffer(1)]], uint2 xz [[thread_position_in_grid]]) {
        if (xz.x > 80 || xz.y > 80) return;
        uint idx = xz.y * 57 * 81 + xz.x, count = 0;
        for (uint y = 1; y <= 56; ++y) {
            idx += 81;
            count += table[idx];
            table[idx] = count;
        }
    }
    kernel void envelopeZ(device uint *table [[buffer(1)]], uint2 xy [[thread_position_in_grid]]) {
        if (xy.x > 80 || xy.y > 56) return;
        uint idx = xy.y * 81 + xy.x, count = 0;
        for (uint z = 1; z <= 80; ++z) {
            idx += 57 * 81;
            count += table[idx];
            table[idx] = count;
        }
    }
    inline uint envelopeArea(device const uint *p, uint2 a, uint2 b) {
        return (p[b.y+b.x]-p[b.y+a.x]) - (p[a.y+b.x]-p[a.y+a.x]);
    }
    kernel void envelopeTile(constant Params& clParams [[buffer(0)]],
                             device const uint *table [[buffer(1)]],
                             device float2 *result [[buffer(2)]],
                             constant float4& pad [[buffer(3)]],
                             uint2 tile [[threadgroup_position_in_grid]],
                             uint lane [[thread_index_in_threadgroup]]) {
        float2 pixel = float2(tile)*16.f + 8.f;
        /*CAMERA*/
        const uint top = 81u*57u*81u - 1u;
        if (table[top] == 0u) {
            if (lane == 0) result[tile.y*((uint(clParams.resolution.x)+15u)>>4u)+tile.x] = float2(20.f,0.f);
            return;
        }
        float3 dims(80.f,56.f,80.f);
        float3 center0 = clParams.origin.xyz;
        float3 span0 = clParams.span.xyz;
        float3 eye = clParams.eye.xyz;
        float3 clipPad = pad.xyz + .004f;
        float3 lowerBrick(table[top+1u],table[top+2u],table[top+3u]);
        float3 upperBrick(table[top+4u],table[top+5u],table[top+6u]);
        float3 lower = (lowerBrick/dims-.5f)*span0+center0-clipPad;
        float3 upper = (upperBrick/dims-.5f)*span0+center0+clipPad;
        // An occupied edge texel could be seen by clamp-to-edge even
        // beyond this box. Treat those axes as extending indefinitely.
        lower = select(lower,float3(-100.f),lowerBrick==0.f);
        upper = select(upper,float3(100.f),upperBrick==dims);
        // Tile-cone necessary constraints for raw t >= 0:
        // (rd-eps)t <= upper-eye, (-rd-eps)t <= eye-lower.
        // Ignoring near-zero slopes is conservative. Flooring the near
        // endpoint and ceiling the far endpoint preserve bin boundaries.
        float nearT=0.f, farT=length(abs(eye-center0)+span0*.5f)+.25f;
        for (int dim=0; dim<3; ++dim) {
            float slope1 = rd[dim]-pad.w;
            float slope2 = -rd[dim]-pad.w;
            if (slope1 < -.00001f) nearT=max(nearT,(upper[dim]-eye[dim])/slope1);
            if (slope2 < -.00001f) nearT=max(nearT,(eye[dim]-lower[dim])/slope2);
            if (slope1 > .00001f) farT=min(farT,(upper[dim]-eye[dim])/slope1);
            if (slope2 > .00001f) farT=min(farT,(eye[dim]-lower[dim])/slope2);
        }
        if (farT < nearT - .004f) {
            if (lane == 0) result[tile.y*((uint(clParams.resolution.x)+15u)>>4u)+tile.x] = float2(20.f,0.f);
            return;
        }
        nearT = max(0.f,floor((nearT-.002f)*256.f)/256.f);
        farT = ceil((farT+.002f)*256.f)/256.f;
        float bin = max(1.f,ceil((farT-nearT)*8.f))/256.f;
        float lo = nearT + float(lane)*bin;
        float hi = lo + bin;
        float3 center = clParams.eye.xyz + rd*(lo + bin*0.5f);
        float3 radius = abs(rd)*(bin*0.5f) + (pad.xyz-clParams.span.xyz/float3(320.f,224.f,320.f)) + hi*pad.w;
        float3 bins(80.f,56.f,80.f);
        float3 scale = bins / clParams.span.xyz;
        float3 m = (center-clParams.origin.xyz)*scale + bins*0.5f;
        // Clamp both ends, including footprints wholly beyond a wall:
        // the field's edge sample remains in the queried set.
        uint3 a = uint3(clamp(m-radius*scale,float3(0.f),bins-1.f));
        uint3 b = uint3(clamp(m+radius*scale,float3(0.f),bins-1.f)) + 1u;
        a.y *= 81u; b.y *= 81u;
        uint high = envelopeArea(table+b.z*4617u,a.xy,b.xy);
        uint low = envelopeArea(table+a.z*4617u,a.xy,b.xy);
        float start = simd_min(high != low ? lo : 20.f);
        float stop = simd_max(high != low ? hi : 0.f);
        if (lane == 0) result[tile.y * ((uint(clParams.resolution.x) + 15u) >> 4u) + tile.x] = float2(start,stop);
    }
    kernel void envelopeSupport(device uint* table [[buffer(1)]],
                                uint lane [[thread_position_in_grid]]) {
        const uint end = 81u*57u*81u - 1u;
        if (lane >= 6u) return;
        uint total = table[end];
        uint axis = lane % 3u;
        uint units = axis == 1u ? 56u : 80u;
        uint stride = axis == 0u ? 1u : axis == 1u ? 81u : 81u*57u;
        uint lower = 0u, upper = units;
        // Find the first inclusive prefix that sees any (lower bound)
        // or all (upper bound) occupied bricks. Convert to box edges.
        uint atLeast = lane < 3u ? 1u : total;
        while (lower < upper) {
            uint j = (lower + upper) >> 1u;
            if (table[end - (units-j)*stride] < atLeast) lower = j+1u;
            else upper = j;
        }
        table[end+1u+lane] = lane < 3u ? (lower == 0u ? 0u : lower-1u) : lower;
    }
    """
}

#if canImport(Metal)
import Metal

/// Owned by one renderer and its ordered command queue. Allocations,
/// compilation and dispatch are optional; the original trace stays usable.
final class EnvelopePrograms {
    let x, y, z, support, tiles: MTLComputePipelineState
    let table: MTLBuffer
    private var results: MTLBuffer?
    private let filter: LocalRayFilter?

    init(_ lib: MTLLibrary) throws {
        func pipe(_ name: String) throws -> MTLComputePipelineState {
            try lib.device.makeComputePipelineState(function:required(lib.makeFunction(name:name),name))
        }
        filter = try? LocalRayFilter(lib)
        x = try pipe("envelopeX")
        y = try pipe("envelopeY")
        z = try pipe("envelopeZ")
        support = try pipe("envelopeSupport")
        tiles = try pipe("envelopeTile")
        guard tiles.threadExecutionWidth == 32, tiles.maxTotalThreadsPerThreadgroup >= 32 else {
            throw CloudError("Tile culling requires 32-lane SIMD.")
        }
        table = try required(lib.device.makeBuffer(length:(81*57*81+6)*4,options:.storageModePrivate),"field prefix")
    }

    // One Resources instance per ordered queue. Reusing tracked private
    // buffers is safe across submissions, even while the GPU is busy.
    func encode(on command: MTLCommandBuffer, args: [SIMD4<Float>], field: MTLTexture,
                cells: MTLTexture, rebuild: Bool, expand: Bool) throws -> MTLBuffer? {
        let primary = TraceEnvelope.padding(args)
        guard var pad = primary ?? (expand ? MovingEnvelope.padding(args) : nil) else { return nil }
        if rebuild {
            for (pass,w,h) in [(x,57,81),(y,81,81),(z,81,57)] {
                let c = try required(command.makeComputeCommandEncoder(),"field prefix")
                c.label = "Envelope: build field prefix"
                c.setComputePipelineState(pass)
                c.setBuffer(table,offset:0,index:1)
                c.setTexture(field,index:2)
                c.dispatchThreadgroups(MTLSize(width:(w+7)/8,height:(h+7)/8,depth:1),
                                       threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
                c.endEncoding()
            }
            // The extra six integers describe this field generation only.
            // Compute them in order, after the prefix and before ray ranges.
            let c = try required(command.makeComputeCommandEncoder(),"occupied field box")
            c.label = "Envelope: one occupied box"
            c.setComputePipelineState(support)
            c.setBuffer(table,offset:0,index:1)
            c.dispatchThreadgroups(MTLSize(width:1,height:1,depth:1),
                                   threadsPerThreadgroup:MTLSize(width:8,height:1,depth:1))
            c.endEncoding()
        }
        let size = args[Slot.resolution.rawValue]
        let w = (Int(size.x)+15)/16, h = (Int(size.y)+15)/16
        if (results?.length ?? 0) < w*h*8 {
            results = try required(field.device.makeBuffer(length:w*h*8,options:.storageModePrivate),"ray ranges")
        }
        let ranges = try required(results,"ray ranges")
        let c = try required(command.makeComputeCommandEncoder(),"ray ranges")
        c.label = "Envelope: 16x16 tile ranges"
        c.setComputePipelineState(tiles)
        args.withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:0) }
        c.setBuffer(table,offset:0,index:1)
        c.setBuffer(ranges,offset:0,index:2)
        c.setBytes(&pad,length:MemoryLayout<SIMD4<Float>>.stride,index:3)
        c.dispatchThreadgroups(MTLSize(width:w,height:h,depth:1),
                               threadsPerThreadgroup:MTLSize(width:32,height:1,depth:1))
        c.endEncoding()
        // The simpler interval remains valid if this optional refinement
        // cannot allocate a buffer or create an encoder.
        // This optional second pass uses t=0 and the Cumulus parameters.
        // The broad interval is independent of both and works from outside.
        if primary != nil, let filter, let refined = try? filter.encode(command,args,noise:cells,table:table,ranges:ranges) {
            return refined
        }
        return ranges
    }
}

private final class LocalRayFilter {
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
        let steps = RayWindow.endpoints
        steps.withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:3) }
        RayWindow.coefficients(args).withUnsafeBytes { c.setBytes($0.baseAddress!,length:$0.count,index:4) }
        c.setBuffer(output,offset:0,index:5)
        c.setTexture(noise,index:0)
        c.dispatchThreadgroups(MTLSize(width:w,height:h,depth:1),
                               threadsPerThreadgroup:MTLSize(width:32,height:1,depth:1))
        c.endEncoding()
        return output
    }
}
#endif

/// On the quality-zero composite path the signed boundary value goes
/// directly into the density mask. A proven saturated value can therefore
/// avoid the second dependent 3D noise read; all other samples are untouched.
enum SaturatedEnvelope {
    static let input = TraceEnvelope.input
    static let output = "9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c"

    static func source(_ flight: String, digest: (Data) -> String) -> String? {
        guard var code = TraceEnvelope.source(flight,digest:digest) else { return nil }
        func once(_ key: String, _ new: String) -> Bool {
            guard let r = code.range(of:key),
                  code.range(of:key,range:r.upperBound..<code.endIndex) == nil else { return false }
            code.replaceSubrange(r,with:new)
            return true
        }

        // The pinned texture's second term spans [-0.040106,0.042226].
        // Trilinear filtering forms convex combinations. Allow >4 source
        // quantization levels of slack, then another 0.0005 at the mask.
        // Conservative limits for this texture are [-0.042,0.044]
        // before erosion. Return a sentinel only when the NEXT operation,
        // smoothstep, must saturate either way. Never reuse the rounded
        // prefix for uncertain samples. Keep fine/inspection code intact.
        guard let a = code.range(of:"float ripple=")?.upperBound,
              let b = code.range(of:"+.096f*traceFrame_cell",range:a..<code.endIndex)?.lowerBound,
              !code[a..<b].contains(";") else { return nil }
        let marker = "float4 b=traceFrame_noise3("
        let clipped = """
        if (!fine) {
            float prefix = \(code[a..<b]);
            float erosion = clParams.erosion.x;
            if (d + erosion*(prefix + 0.044f) < -0.0185f) return -0.5f;
            if (d + erosion*(prefix - 0.042f) >  0.1815f) return  0.5f;
          }
        """
        guard once(marker,clipped+"\n  "+marker) else { return nil }
        guard digest(Data(code.utf8)) == "e37be5662d47d32cc8bdbb97a97d913d6b8492798fb918cc09a59e3c32609653",
              let front = peel(code) else { return nil }
        let ready = front+"\n"+RayWindow.build
        return digest(Data(ready.utf8)) == output ? ready : nil
    }

    // Ray entry is clamped to zero. For nonnegative t the step is
    // positive and nondecreasing, and jitter is in [0,1). Once the first
    // sample reaches the near bound, the remaining samples cannot precede it.
    // Keep the source recurrence, increment and breaks, not an inverse step
    // estimate or a distance produced by a different GPU stage.
    static func peel(_ shader: String) -> String? {
        guard let a = shader.range(of:"inline float3 traceFrame_integrate(")?.lowerBound,
              let loop = shader.range(of:"for(int i=0;i<1024;++i){",range:a..<shader.endIndex),
              let stop = shader.range(of:"\n  }\n  T*=",range:loop.upperBound..<shader.endIndex),
              let reject = shader.range(of:"if (t+jitter*ds < envelope.x)",range:loop.upperBound..<stop.lowerBound),
              let p = shader.range(of:"float3 p=traceFrame_advect(",range:reject.upperBound..<stop.lowerBound)?.lowerBound
        else { return nil }
        let step = String(shader[loop.upperBound..<reject.lowerBound])
        let start = "{\n  int i=0;\n  for(;i<1024;++i){"+step
            + "if (!(t+jitter*ds < envelope.x)) break;\n    t+=ds;\n  }\n"
            + "  for(;i<1024;++i){"+step
        let march = start+shader[p..<stop.lowerBound]+"\n  }"
        return shader.replacingCharacters(in:loop.lowerBound..<stop.lowerBound,with:march)
    }
}
/// Inside the already verified box, each lane refines a pair of marching
/// intervals. The nominal table only bounds which samples could be occupied;
/// it never provides positions to the fragment. Every unexamined interval
/// and every large-angle/uncertain band survives. The local noise derivatives
/// refer to the exact wrapped bytes checked by Programs before this path.
private enum RayWindow {
    // Including rounding, the nominal double endpoints may differ from the
    // original Float recurrence. Widen each end by .004 in the prepass.
    static let endpoints: [Float] = {
        var t: Double = 0
        var points = [Float(0)]
        for i in 1...256 {
            let q = min(1,max(0,t/0.72))
            let s = q*q*(3-2*q)
            t += 0.062 * (0.55 + 0.45*s + 0.04*t)
            if i % 2 == 0 { points.append(Float(t)) }
        }
        return points
    }()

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
        uint lo = simd_min(possible != 0u ? min(j,128u) : 128u);
        uint hi = simd_max(possible != 0u ? min(j+1u,128u) : 0u);
        if (lane == 0u) {
            uint endBand = min(start+32u,128u);
            float lower = max(envelope.x,steps[min(lo,endBand)]-.004f);
            float upper = envelope.y;
            if (steps[endBand]-.004f >= upper) upper = min(upper,steps[hi]+.004f);
            result[tile] = as_type<uint2>(float2(lower,upper));
        }
    }
    """
}

/// For non-repeating moving volumes, keep every family, quality and blend
/// input dynamic. Use the existing field prefix and move the empty initial
/// steps out of the expensive loop. The jitter, t and ds recurrences remain
/// in the fragment shader, including for an eye outside the box.
enum MovingEnvelope {
    static let output = "247c4e2ace78df7c01c7c8c0222eb732903c3a4e84471263cb9a074b1dfd60fc"

    static func source(_ bytes: Data, digest: (Data) -> String) -> String? {
        guard digest(bytes) == FlightTrace.pin,
              let code = TraceEnvelope.source(String(decoding:bytes,as:UTF8.self),digest:FlightTrace.pin),
              let ready = SaturatedEnvelope.peel(code),
              digest(Data(ready.utf8)) == output else { return nil }
        return ready
    }

    static func padding(_ args: [SIMD4<Float>]) -> SIMD4<Float>? {
        func arg(_ key: Slot) -> SIMD4<Float> { args[key.rawValue] }
        guard args.count == Slot.allCases.count,
              arg(.quality).x.bitPattern == 0, arg(.diagnostic).x.bitPattern == 0,
              arg(.blend).x.bitPattern == 0, (0...1.45).contains(arg(.erosion).x),
              args.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite }),
              let k = Int(exactly:arg(.kind).x), [0,1,2,3,4,6].contains(k),
              k != 0 || FlightTrace.matches(args)
        else { return nil }
        let span = arg(.span), origin = arg(.origin), eye = arg(.eye), flow = arg(.flow)
        let w = arg(.resolution).x, h = arg(.resolution).y, fov = arg(.fov).x
        guard let cloud = clouds.values.first(where:{ $0.kind == k }),
              span == SIMD4(Float(cloud.span.x),Float(cloud.span.y),Float(cloud.span.z),0),
              origin == SIMD4(0,Float(cloud.center),0,0),
              w >= 64, h >= 64, w <= 8192, h <= 8192, w <= h*5,
              w.rounded() == w, h.rounded() == h, fov > 0, fov <= 2.4,
              abs(arg(.angles).x) < 3.13, abs(arg(.angles).y) < 3.13,
              abs(arg(.roll).x) < 3.13, abs(arg(.seconds).x) <= 90,
              abs(arg(.subpixel).x) <= 0.5, abs(arg(.subpixel).y) <= 0.5,
              abs(arg(.sequence).x) <= 1, abs(flow.x) <= 1,
              abs(flow.y) <= 1, abs(flow.z) <= 1 else { return nil }

        // Every intersected point lies in this ball. With t < 64 the final
        // jittered step extends < .221 beyond its base; envelopeTile adds .25.
        var far2: Float = 0
        for d in 0..<3 {
            let plane = abs(eye[d]-origin[d]) + 0.5*span[d]
            far2 += plane*plane
        }
        guard far2 < 63.9*63.9 else { return nil }

        // Outside the wall, displacement is zero; inside, h is in [0,1].
        // Enclose the backtraced xz rotation of the full rectangle. The
        // Supercell adds a bounded independent spin to the flow term.
        let t = abs(Double(arg(.seconds).x))*0.018
        let shear = abs(Double(flow.x)), swirl = abs(Double(flow.z))
        let drift = 0.84*shear*min(1,t)*1.1
        let spin = (k == 6 ? 0.74 : 0.23)*swirl*min(1,0.86*t)*1.1
        let theta = spin + (k == 6 ? 0.074 : 0.0)
        let strength: Double = k == 2 ? 0.55 : k == 3 ? 0.132 : k == 4 ? 0.305 : 1
        let layer: Double = k == 3 ? 0.33 : k == 4 ? 0.52 : 1
        let noise = 0.5*strength*(0.174 + 0.21*swirl*min(1,0.68*t))
        // Bound the difference of the two billow sines by two, regardless
        // of phase. No folding or sampling of the actual motion expressions.
        let lift = abs(Double(flow.y))*layer*(0.33*min(1,1.67*t)+0.284)
        let mx = Double(span.x)*0.5, mz = Double(span.z)*0.5
        let dx = drift + mz*theta + mx*theta*theta*0.5 + 0.09
        let dz = (mx+drift)*theta + mz*theta*theta*0.5
        return SIMD4(Float(dx+noise+0.025)+span.x/160,
                     Float(lift+noise+0.025)+span.y/112,
                     Float(dz+noise+0.025)+span.z/160,
                     Float(24*tan(Double(fov)*0.5)/Double(h)+0.005))
    }
}
