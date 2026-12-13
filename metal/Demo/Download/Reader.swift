import Foundation
import JavaScriptCore

/// A fresh, isolated JavaScriptCore global with no native objects or host
/// callbacks. Its only input is the complete verified local snapshot. No JS
/// runs on the playback loop. The interpreter is consulted on seed changes.
private final class RecipeMachine {
    private let context: JSGlobalContextRef

    init() throws {
        guard let context = JSGlobalContextCreate(nil) else { throw InputIssue("Could not start the local reader.") }
        self.context = context
    }

    deinit { JSGlobalContextRelease(context) }

    func load(_ inputs: VerifiedInputs) throws -> LocalCatalog {
        try decode(inputs.program(localTranslator),as:LocalCatalog.self)
    }

    func lobes(_ kind: Int,_ seed: UInt32) throws -> [[Double]] {
        // Both values are bounded integers, never caller-supplied expressions.
        guard (0..<8).contains(kind) else { throw InputIssue("Unknown formation.") }
        let rows = try decode("localCloud.generate(\(kind),\(seed));",as:[[Double]].self)
        guard (1...8192).contains(rows.count),
              rows.allSatisfy({ (6...7).contains($0.count) && $0.allSatisfy(\.isFinite)
                  && $0[3...5].allSatisfy({ $0 > 0 }) && ($0.count == 6 || $0[6] > 0) }) else {
            throw InputIssue("Invalid formation data.")
        }
        return rows
    }

    private func decode<T:Decodable>(_ code: String,as: T.Type) throws -> T {
        let problem = InputIssue("Could not prepare the local reference.")
        guard let script = JSStringCreateWithUTF8CString(code) else { throw problem }
        defer { JSStringRelease(script) }
        var failure: JSValueRef?
        guard let value = JSEvaluateScript(context,script,nil,nil,1,&failure),
              failure == nil, JSValueIsString(context,value),
              let json = JSValueToStringCopy(context,value,&failure), failure == nil else { throw problem }
        defer { JSStringRelease(json) }
        let capacity = JSStringGetMaximumUTF8CStringSize(json)
        guard (2...2_000_000).contains(capacity) else { throw problem }
        var buffer = [CChar](repeating:0,count:capacity)
        let count = JSStringGetUTF8CString(json,&buffer,capacity)
        guard count > 1 else { throw problem }
        let data = buffer.withUnsafeBytes { Data($0.prefix(count-1)) }
        return try JSONDecoder().decode(T.self,from:data)
    }
}

// These are schema definitions only. The client ships no source-specific
// preset values, lobe tables, paths, shader program or noise.
public struct Scene: Codable, Equatable {
    public var cloud, lighting: String
    public var seed: UInt32
    public var density, erosion, wind, scattering, rays, exposure, haze, shear, lift, swirl: Double
    public var pass: Int
    public var reveal, slice, assembly, bearing, elevation: Double
    public var pace: Double?
}

extension Cloud: Decodable {}
extension Light: Decodable {}
extension Experience: Decodable {}

private struct LocalCatalog: Decodable {
    let clouds: [String:Cloud]
    let lighting: [String:Light]
    let paths: [String:Experience]
    let initial: Scene
    let duration: Double
    let knots: [String:[[Double]]]
    let slots: [String]
    let shader: String
}

private enum Uniform: String, CaseIterable {
    case angles, assembly, below, blend, bounce, cutPlane, diagnostic, direct, emitter
    case erosion, exposure, extinction, eye, filtering, flow, fov, halo, haze, horizon
    case kind, offset, origin, quality, rays, resolution, reveal, roll, scattering
    case seconds, sequence, shaft, sky, span, subpixel, sun, zenith
    var location: Int { LocalSession.current.index[self]! }
}

private final class LocalSession {
    // The standalone demo has a single serial owner. Install the validated
    // session before initializing Playback, Studio or any device resources.
    static private(set) var current: LocalSession!
    let noise: Data
    let shader: Data
    let index: [Uniform:Int]
    let catalog: LocalCatalog
    let machine: RecipeMachine

    static func load(_ url: URL) throws {
        let verified = try VerifiedInputs(url)
        current = try LocalSession(verified)
    }

    private init(_ verified: VerifiedInputs) throws {
        let machine = try RecipeMachine()
        let value = try machine.load(verified)
        let shader = Data(value.shader.utf8)
        guard sha256(shader) == "3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361",
              value.clouds.values.map(\.kind).sorted() == Array(0..<8),
              Set(value.knots.keys) == Set(value.clouds.keys), value.duration > 0,
              value.knots.values.allSatisfy({ $0.count == 12 && $0.allSatisfy { $0.count == 6 } }),
              Set(value.paths.keys) == Set(Playback.routes),
              Set(value.lighting.keys) == Set(Playback.lamps),
              value.paths.values.allSatisfy({ value.clouds[$0.state.cloud] != nil && value.lighting[$0.state.lighting] != nil }),
              value.clouds[value.initial.cloud] != nil, value.lighting[value.initial.lighting] != nil,
              Set(value.slots) == Set(Uniform.allCases.map(\.rawValue)), value.slots.count == Uniform.allCases.count
            else { throw InputIssue("The local renderer data does not match this application.") }
        self.index = Dictionary(uniqueKeysWithValues:value.slots.enumerated().map { (Uniform(rawValue:$0.element)!,$0.offset) })
        self.noise = verified.noise
        self.shader = shader
        self.catalog = value
        self.machine = machine
    }
}

public var clouds: [String:Cloud] { LocalSession.current.catalog.clouds }
public var lighting: [String:Light] { LocalSession.current.catalog.lighting }
public var defaults: Scene { LocalSession.current.catalog.initial }
public var duration: Double { LocalSession.current.catalog.duration }
var knots: [String:[[Double]]] { LocalSession.current.catalog.knots }
public var experiences: [String:Experience] { LocalSession.current.catalog.paths }

public enum CloudResource {
    static func data(_ name: String) throws -> Data {
        switch name {
        case "CloudLab.metal.txt": return LocalSession.current.shader
        case "cells.dat": return LocalSession.current.noise
        default: throw InputIssue("Unknown source asset.")
        }
    }
    public static func noise() throws -> Data { try data("cells.dat") }
}
