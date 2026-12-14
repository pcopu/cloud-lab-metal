import Foundation

/// Experimental: two fullscreen draws in one Apple GPU render pass.
/// This adds entry points to a verified, locally generated envelope library.
enum TileTrace {
    static let input = "0087b265de2e212920f333d288237f9fb70956d6a7796d344d4926264291980e"
    static let output = "0fb70dede53f56144f62bc66639fd306b226ced9e27c8e16a7fcab0943829601"

    static func source(_ text: String, digest: (Data) -> String) -> String? {
        guard digest(Data(text.utf8)) == input,
              let code = generate(text),
              digest(Data(code.utf8)) == output else { return nil }
        return code
    }

    private static func generate(_ text: String) -> String? {
        func range(_ a: String, _ b: String, after s: String.Index) -> Range<String.Index>? {
            guard let i = text.range(of:a,range:s..<text.endIndex)?.lowerBound,
                  let j = text.range(of:b,range:i..<text.endIndex)?.lowerBound,
                  j > i else { return nil }
            return i..<j
        }

        guard let sig = range("inline float3 traceFrame_integrate(", " {", after:text.startIndex),
              let split = text.range(of:"  float fog=",range:sig.upperBound..<text.endIndex)?.lowerBound,
              let march = range(" {", "  float fog=", after:sig.upperBound),
              let composite = range("  float fog=", "inline float3 traceFrame_labBackground", after:split),
              let entry = range("fragment float4 traceFrame(", ") {", after:composite.upperBound),
              let camera = range("float2 pixel = position.xy;", "  float3 air;", after:entry.upperBound),
              let sky = range("  float3 air;", "  float transmittance=", after:camera.upperBound),
              let call = range("traceFrame_integrate(", ");", after:sky.upperBound),
              let film = range("    float2 edge=", "\n  }", after:call.upperBound),
              let history = range("  float4 old=", "\n}", after:film.upperBound)
        else { return nil }

        let parameters = String(text[sig])
        let signatureTail = ",float3 background,float3 air,thread float& transmittance)"
        let envelopeParam = "float2 envelope, "
        let callTail = ",bg,air,transmittance"
        let envelopeArg = "device const float2* raysByTile [[buffer(1)]], "
        let arguments = String(text[call])
        let fragment = String(text[entry])
        guard parameters.hasSuffix(signatureTail), parameters.contains(envelopeParam),
              arguments.hasSuffix(callTail), arguments.contains("], clParams,"),
              fragment.contains(envelopeArg), text[march].contains("  transmittance=T;\n")
        else { return nil }

        // Bitcast rather than float conversion or half quantization. T has
        // already received its existing extinction fade before transport.
        let state = """
        struct TileRayState {
            uint4 sumAndT [[color(1), raster_order_group(0)]];
            uint travelBits [[color(2), raster_order_group(0)]];
        };
        """
        let marchSignature = String(parameters.dropLast(signatureTail.count))
            .replacingOccurrences(of:"inline float3 traceFrame_integrate(",with:"inline TileRayState tileRayMarch(") + ")"
        let marchBody = String(text[march]).replacingOccurrences(of:"  transmittance=T;\n",with:"")
        let finishSignature = String(parameters.dropLast(signatureTail.count))
            .replacingOccurrences(of:"inline float3 traceFrame_integrate(",with:"inline float3 tileRayFinish(")
            .replacingOccurrences(of:envelopeParam,with:"") + ",float3 background,float3 air,float3 sum,float T,float travel) {"

        let marchFragment = fragment.replacingOccurrences(of:"fragment float4 traceFrame(",with:"fragment TileRayState tileTraceMarch(")
        let marchCall = String(arguments.dropLast(callTail.count)).replacingOccurrences(of:"traceFrame_integrate(",with:"tileRayMarch(")
        let finishFragment = fragment.replacingOccurrences(of:"fragment float4 traceFrame(",with:"fragment float4 tileTraceFinish(")
            .replacingOccurrences(of:envelopeArg,with:"TileRayState ray, ")
        guard let envelopeEnd = arguments.range(of:"], ")?.upperBound,
              let finishArgs = arguments.range(of:"clParams,",range:envelopeEnd..<arguments.endIndex)?.lowerBound
        else { return nil }
        let args = String(arguments[finishArgs..<arguments.endIndex].dropLast(callTail.count))
        guard args.hasPrefix("clParams,") else { return nil }

        return text + "\n" + """
        \(state)
        \(marchSignature)\(marchBody)  return {as_type<uint4>(float4(sum,T)),as_type<uint>(travel)};
        }
        \(finishSignature)
        \(text[composite])
        \(marchFragment)) {
        \(text[camera])
          return \(marchCall));
        }
        \(finishFragment)) {
          float4 frag;
        \(text[camera])
        \(text[sky])
          float4 acc = as_type<float4>(ray.sumAndT);
          float transmittance = acc.w;
          float3 rad = tileRayFinish(\(args), bg,air,acc.xyz,transmittance,as_type<float>(ray.travelBits));
          float3 color;
        \(text[film])
        \(text[history])
        }
        """
    }
}
