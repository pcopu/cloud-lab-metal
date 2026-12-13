import Foundation

public typealias Vector = SIMD3<Double>

/// Distances are measured in kilometres, with Y up and a +Z forward axis.
public struct Cloud {
    public let kind: Int
    public let name: String
    public let span: Vector
    public let center: Double
    public let focus: Vector
    public let distance, pitch, fov, extinction: Double
}

public struct Light {
    public let name: String
    public let bearing, elevation: Double
    public let zenith, horizon, below, direct, sky, bounce: Vector
    public let mist, halo: Double
}

public struct View: Codable, Equatable {
    public var position: Vector
    /// Radians. The optional roll defaults to zero when projecting.
    public var yaw, pitch: Double
    /// Vertical angle, in degrees.
    public var fov: Double
    public var roll: Double?

    public init(position: Vector, yaw: Double, pitch: Double, fov: Double, roll: Double? = nil) {
        self.position = position
        self.yaw = yaw
        self.pitch = pitch
        self.fov = fov
        self.roll = roll
    }
}

public func wrappedSeed(_ input: Double) -> UInt32 {
    guard input.isFinite else { return 0 }
    let residue = input.rounded(.towardZero).truncatingRemainder(dividingBy: 0x1p32)
    return UInt32(truncatingIfNeeded: Int64(residue))
}

public func direction(_ yaw: Double, _ pitch: Double) -> Vector {
    Vector(sin(yaw), 0, cos(yaw)) * cos(pitch) + Vector(0, sin(pitch), 0)
}

public func orbit(_ target: Vector, _ distance: Double, _ yaw: Double, _ pitch: Double, _ fov: Double) -> View {
    View(position: target - distance * direction(yaw,pitch), yaw: yaw, pitch: pitch, fov: fov)
}

public func frame(_ family: String, _ aspect: Double = 16.0/9) -> View {
    let model = clouds[family] ?? clouds[defaults.cloud]!
    let framing = pow(max(1, 1.53 / aspect), 0.68)
    return orbit(model.focus, model.distance * framing, 0, model.pitch, model.fov)
}

public enum CloudResource {
    static func data(_ name: String) throws -> Data {
        #if SWIFT_PACKAGE
        guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Resources") else {
            throw CocoaError(.fileNoSuchFile)
        }
        #else
        let url = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent()
            .appendingPathComponent("Resources").appendingPathComponent(name)
        #endif
        return try Data(contentsOf: url)
    }
    @_spi(Parity) public static func shaderSource() throws -> Data { try data("CloudLab.metal.txt") }
    public static func noise() throws -> Data { try data("cells.dat") }
}
