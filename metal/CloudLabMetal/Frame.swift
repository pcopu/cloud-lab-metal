import Foundation

public struct DrawOptions: Equatable {
    public var quality: Int
    public var accumulate: Bool
    public var history: Double
    public init(quality: Int = 1, accumulate: Bool = true, history: Double = 0.88) {
        self.quality = quality
        self.accumulate = accumulate
        self.history = history
    }

    public static func still(sample index: Int) -> Self {
        DrawOptions(quality:2,accumulate:index > 0,history:1)
    }
}

@_spi(Parity) public struct BuildCounts: Codable {
    public fileprivate(set) var form = 0
    public fileprivate(set) var field = 0
    public fileprivate(set) var light = 0
}

@_spi(Parity) public struct DrawRecord: Codable {
    public let blend: Double
    public let subpixel: SIMD2<Double>
    public let sequence: Double
    public let quality: Int
    public let emitter: SIMD2<Double>
    public let shaft: Vector
    public let filtering: Double
}

private let radians = Double.pi / 180

private struct GeometryKey: Equatable {
    var name: String
    var seed: UInt32
}
private struct FieldKey: Equatable {
    var geometry: GeometryKey
    var erosion: Double
}
private struct LightKey: Equatable {
    var field: FieldKey
    var bearing, elevation, density: Double
}
private struct HistoryKey: Equatable {
    var scene: Scene
    var view: View
    var size: SIMD2<Int>
    var quality: Int
}

/// Metadata behind the renderer's actual cache and ping-pong decisions. The caller
/// stages a copy, then advances the active cache only after encoding succeeds.
@_spi(Parity) public struct FrameSchedule {
    public private(set) var counts = BuildCounts()
    private var lightingKey: LightKey?
    private var historyKey: HistoryKey?
    private var next = 0
    public init() {}

    mutating func step(_ input: Scene, _ view: View, _ size: SIMD2<Int>, _ options: DrawOptions) -> Frame {
        var s = input
        if clouds[s.cloud] == nil { s.cloud = defaults.cloud }
        if lighting[s.lighting] == nil { s.lighting = defaults.lighting }
        let geometry = GeometryKey(name:s.cloud,seed:s.seed)
        let field = FieldKey(geometry:geometry,erosion:s.erosion)
        let light = LightKey(field:field,bearing:s.bearing,elevation:s.elevation,density:s.density)
        let formDirty = lightingKey?.field.geometry != geometry
        let fieldDirty = lightingKey?.field != field
        let lightDirty = lightingKey != light
        if formDirty { counts.form += 1 }
        if fieldDirty { counts.field += 1 }
        if lightDirty { counts.light += 1 }
        lightingKey = light

        var key = HistoryKey(scene:s,view:view,size:size,quality:options.quality)
        // Motion does not invalidate history. Neither does changing the blend cap.
        key.scene.wind = 0
        key.scene.pace = nil
        key.view.roll = view.roll ?? 0
        let reset = key != historyKey || !options.accumulate || s.pass >= 5
        historyKey = key
        let index = reset ? 0 : next
        next = index + 1
        return Frame(state:s,view:view,size:size,index:index,options:options,
                     formDirty:formDirty,fieldDirty:fieldDirty,lightDirty:lightDirty)
    }

    public mutating func observe(_ state: Scene, camera: View, width: Int, height: Int,
                                 options: DrawOptions) -> DrawRecord {
        step(state,camera,SIMD2(width,height),options).record
    }
}

struct Frame {
    let state: Scene
    let view: View
    let size: SIMD2<Int>
    let index: Int
    let options: DrawOptions
    let formDirty, fieldDirty, lightDirty: Bool
    var writeIndex: Int { index & 1 }
    var model: Cloud { clouds[state.cloud]! }
    var lamp: Light { lighting[state.lighting]! }
    var sun: Vector { direction(state.bearing * radians,state.elevation * radians) }
    var decks: Bool { model.kind == 5 || model.kind == 7 }

    private func projectSun() -> (SIMD2<Double>, Vector) {
        let ray = sun, roll = view.roll ?? 0
        let forward = ray.x * sin(view.yaw) + ray.z * cos(view.yaw)
        let depth = forward * cos(view.pitch) + ray.y * sin(view.pitch)
        let right = ray.x * cos(view.yaw) - ray.z * sin(view.yaw)
        let up = ray.y * cos(view.pitch) - forward * sin(view.pitch)
        let lens = max(0.01,depth) * (2 * tan(view.fov * radians * 0.5))
        let x = (right * cos(roll) + up * sin(roll)) * Double(size.y) / (lens * Double(size.x))
        let y = (up * cos(roll) - right * sin(roll)) / lens
        let center = SIMD2(x + 0.5, y + 0.5)
        let margin = min(center.x,center.y,1-center.x,1-center.y)
        let hidden = (state.pass != 0 && state.reveal >= 1) || depth <= 0
        let intensity = hidden ? 0 : min(1,max(0,margin*8)) * state.rays * state.haze * lamp.halo
        let shaft = lamp.direct.squareRoot() * intensity * 1.54
        return (center,shaft)
    }

    var record: DrawRecord {
        let n = Double(index)
        func fraction(_ x: Double) -> Double { x.truncatingRemainder(dividingBy:1) }
        func shift(_ k: Double) -> Double { fraction(n*k+0.5)-0.5 }
        let (emitter,shaft) = projectSun()
        return DrawRecord(blend:min(options.history,n / (n+1)),
                          subpixel:SIMD2(shift(0.754877666),shift(0.56984029)),
                          sequence:fraction(n * 0.61803398875),quality:options.quality,
                          emitter:emitter,shaft:shaft,filtering:options.quality == 0 ? 0.74 : 0)
    }

    /// Every slot is a 16-byte float4 on both sides of the ABI. Integer
    /// controls are small and exact when promoted, then explicitly cast in MSL.
    func uniforms(offset: Vector, seconds: Double) -> [SIMD4<Float>] {
        let s = state, draw = record
        var values = Array(repeating: SIMD4<Float>.zero,count:Slot.allCases.count)
        func scalar(_ slot: Slot, _ v: Double) { values[slot.rawValue].x = Float(v) }
        func pair(_ slot: Slot, _ v: SIMD2<Double>) { values[slot.rawValue] = SIMD4(Float(v.x),Float(v.y),0,0) }
        func triple(_ slot: Slot, _ v: Vector) { values[slot.rawValue] = SIMD4(SIMD3<Float>(v),0) }

        triple(.span,model.span)
        triple(.origin,Vector(0,model.center,0))
        triple(.offset,offset)
        triple(.sun,sun)
        scalar(.extinction,model.extinction*s.density)
        scalar(.erosion,s.erosion)
        scalar(.kind,Double(model.kind))
        pair(.resolution,SIMD2<Double>(size))
        pair(.angles,SIMD2(view.yaw,view.pitch))
        pair(.subpixel,draw.subpixel)
        triple(.eye,view.position)
        triple(.zenith,lamp.zenith)
        triple(.horizon,lamp.horizon)
        triple(.below,lamp.below)
        triple(.direct,lamp.direct)
        triple(.sky,lamp.sky)
        triple(.bounce,lamp.bounce)
        scalar(.fov,view.fov*radians)
        scalar(.seconds,seconds*s.wind)
        scalar(.scattering,s.scattering)
        scalar(.rays,s.rays)
        scalar(.haze,s.haze*lamp.mist)
        scalar(.halo,lamp.halo)
        scalar(.exposure,s.exposure)
        scalar(.sequence,draw.sequence)
        scalar(.blend,draw.blend)
        scalar(.quality,Double(draw.quality))
        scalar(.diagnostic,Double(s.pass))
        scalar(.reveal,s.reveal)
        scalar(.cutPlane,s.slice)
        scalar(.roll,view.roll ?? 0)
        triple(.flow,Vector(s.shear,s.lift,s.swirl))
        scalar(.filtering,draw.filtering)
        pair(.emitter,draw.emitter)
        triple(.shaft,draw.shaft)
        scalar(.assembly,s.assembly)
        return values
    }
}

// The default moving flight has four exact zero inputs. Expose them as
// constants only for this draw, without changing the shader ABI, the ray
// count, history, or the general program used by all other combinations.
enum FlightTrace {
    static let pin = "3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361"

    static func matches(_ args: [SIMD4<Float>]) -> Bool {
        func zero(_ slot: Slot) -> Bool { args[slot.rawValue].x.bitPattern == 0 }
        return args.count == Slot.allCases.count && zero(.kind) && zero(.quality)
            && zero(.diagnostic) && zero(.blend)
    }

    // Reject any unmeasured source version. Baking, the lens, and all other
    // stages still use the untouched library even on this path.
    static func source(_ data: Data, digest: String) -> String? {
        guard digest == pin else { return nil }
        var msl = String(decoding:data,as:UTF8.self)
        guard let start = msl.range(of:"inline float4 traceFrame_noise3(")?.lowerBound,
              let end = msl.range(of:"inline float3 finishFrame_")?.lowerBound, start < end
            else { return nil }
        let stage = String(msl[start..<end])
        var code = stage
        for (expression,value) in [("int(clParams.kind.x)","0"),("int(clParams.quality.x)","0"),
                                    ("int(clParams.diagnostic.x)","0"),("clParams.blend.x","0.f")] {
            guard code.contains(expression) else { return nil }
            code = code.replacingOccurrences(of:expression,with:value)
        }
        msl.replaceSubrange(start..<end,with:code)
        return msl
    }
}
