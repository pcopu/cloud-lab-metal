import Foundation

/// Byte layout is X-fastest. Every lobe contributes seven contiguous Float32
/// components (centre, radii, smoothing distance), not two padded SIMD3s.
public struct Form {
    public let data: [UInt8]
    public let offset: Vector
    public let lobes: [Float]
    public static let dimensions = SIMD3<Int>(112,80,112)
    public static let stride = 7 * MemoryLayout<Float>.stride
}

/// A stateful Mulberry32 stream. UInt32 operators make every overflow explicit.
public struct Generator {
    private var state: UInt32
    public init(_ seed: UInt32) { state = seed }

    public mutating func next() -> Double {
        state &+= 0x6D2B79F5
        let a = (state ^ (state >> 15)) &* (state | 1)
        let b = a ^ (a &+ ((a ^ (a >> 7)) &* (a | 61)))
        return Double(b ^ (b >> 14)) * 0x1p-32
    }
}

final class Scaffold {
    private var stream: Generator
    private var voxels: [UInt8]
    private var records: [Float] = []
    private let scale, origin: Vector
    private let size = Form.dimensions

    init(_ family: Cloud, _ seed: UInt32) {
        stream = Generator(seed)
        scale = Vector(size) / family.span
        origin = Vector(0, family.center, 0)
        voxels = Array(repeating: 0, count: size.x * size.y * size.z)
    }

    func _rand() -> Double { stream.next() }
    func _jitter(_ radius: Double) -> Double { (2 * stream.next() - 1) * radius }

    /// Smooth maximum of the existing byte and each candidate signed distance.
    /// Round after *each* lobe, not once at the end of a floating-point reduction.
    func _puff(_ x: Double, _ y: Double, _ z: Double, _ rx: Double, _ ry: Double, _ rz: Double,
               _ blend: Double = 0.095) {
        records.append(contentsOf: [x,y,z,rx,ry,rz,blend].map(Float.init))
        let smallest = min(rx,ry,rz)
        let support = 1 + min(0.86, 0.49 / smallest)
        let center = (Vector(x,y,z) - origin) * scale + (Vector(size) - 1) / 2
        let axes = Vector(rx,ry,rz) * scale
        let extent = axes * support
        func bounds(_ axis: Int) -> Range<Int> {
            let low = max(0, Int(floor(center[axis] - extent[axis])))
            let high = min(size[axis], 1 + Int(ceil(center[axis] + extent[axis])))
            return low..<max(low,high)
        }
        let xs = bounds(0), ys = bounds(1), zs = bounds(2)
        let cutoff = support * support
        let units = 127.5 / 0.84
        let width = units * blend
        let slope = units * smallest
        guard !xs.isEmpty && !ys.isEmpty && !zs.isEmpty else { return }
        // Divide and square each coordinate once, in the same precision.
        // The temporary storage is bounded by grid width + height (192
        // Doubles). Keep the original (z² + y²) + x² evaluation order.
        withUnsafeTemporaryAllocation(of: Double.self, capacity: xs.count + ys.count) { xy in
            let x2 = UnsafeMutableBufferPointer(rebasing:xy.prefix(xs.count))
            let y2 = UnsafeMutableBufferPointer(rebasing:xy.suffix(ys.count))
            for i in x2.indices {
                let dx = (Double(xs.lowerBound + i) - center.x) / axes.x
                x2.initializeElement(at: i, to: dx * dx)
            }
            for j in y2.indices {
                let dy = (Double(ys.lowerBound + j) - center.y) / axes.y
                y2.initializeElement(at: j, to: dy * dy)
            }
            defer { xy.deinitialize() }
            voxels.withUnsafeMutableBufferPointer { voxels in
                for iz in zs {
                    let dz = (Double(iz) - center.z) / axes.z
                    for iy in y2.indices {
                        let side = dz * dz + y2[iy]
                        guard side <= cutoff else { continue }
                        let row = (iz * size.y + iy + ys.lowerBound) * size.x + xs.lowerBound
                        for ix in x2.indices {
                            let squared = side + x2[ix]
                            guard squared <= cutoff else { continue }
                            let value = 127.5 + slope * (1 - squared.squareRoot())
                            let old = Double(voxels[row + ix])
                            // Outside the smoothing band overlap is exactly
                            // zero: retain the previous byte or store the new
                            // rounded value without a divide.
                            if old - value >= width { continue }
                            if value - old >= width {
                                voxels[row + ix] = UInt8(min(255, value + 0.5))
                                continue
                            }
                            let overlap = width - abs(value - old)
                            let smooth = max(value, old) + 0.25 * overlap * overlap / width
                            voxels[row + ix] = UInt8(min(255, smooth + 0.5))
                        }
                    }
                }
            }
        }
    }

    func finish(_ family: String) -> Form {
        let offset = Vector(stream.next(),stream.next(),stream.next())
        emit(family)
        return Form(data: voxels, offset: offset, lobes: records)
    }
}

public func buildForm(_ family: String, _ seed: UInt32) -> Form {
    let key = clouds[family] == nil ? defaults.cloud : family
    return Scaffold(clouds[key]!, seed).finish(key)
}
