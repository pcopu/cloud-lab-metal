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
