import CloudLabMetal
import Foundation

public struct Experience {
    public let name: String
    public let pan: Double?
    public let lead, phase: Double
    public let state: Scene
}

public func recipe(_ id: String) -> Scene { experiences[id]!.state }

private func magnitude(_ v: Vector) -> Double { hypot(hypot(v.x,v.y),v.z) }
private func clamp(_ n: Double, _ lo: Double, _ hi: Double) -> Double { max(lo,min(n,hi)) }

public struct Aim: Codable {
    public let bearing, elevation: Double
}

/// Input coordinates are normalized and have their origin in the upper left.
public func aim(_ view: View, _ x: Double, _ y: Double, _ aspect: Double) -> Aim {
    let half = tan(view.fov * (.pi / 360))
    let u = (2*x - 1) * aspect * half
    let v = (1 - 2*y) * half
    let horizontal = cos(view.pitch) - sin(view.pitch) * v
    let vertical = sin(view.pitch) + cos(view.pitch) * v
    let angle = view.yaw + atan2(u, horizontal)
    let bearing = atan2(sin(angle), cos(angle)) * 180 / .pi
    let elevation = asin(clamp(vertical / hypot(1,hypot(u, v)), -1, 1)) * 180 / .pi
    func tenth(_ n: Double) -> Double { floor(n * 10 + 0.5) / 10 }
    return Aim(bearing: tenth(bearing), elevation: tenth(clamp(elevation,-35,89)))
}

/// Closed, uniform Catmull–Rom spline. Interpolate yaw on the unwrapped circle,
/// including control points on the previous and following revolutions.
public func flight(_ id: String, _ seconds: Double, _ aspect: Double) -> View {
    let keys = knots[id]!
    let home = frame(id,aspect)
    let time = (seconds.truncatingRemainder(dividingBy: duration) + duration)
        .truncatingRemainder(dividingBy: duration)
    let phase = time * Double(keys.count) / duration
    let segment = Int(phase)
    let t = phase - Double(segment)
    func coordinate(_ i: Int, _ component: Int) -> Double {
        let index = (i + keys.count) % keys.count
        if index == 0 && component < 3 { return home.position[component] }
        let winding = component == 3 ? floor(Double(i) / Double(keys.count)) : 0
        return keys[index][component] - (2 * Double.pi * winding)
    }
    func value(_ component: Int) -> Double {
        let a = coordinate(segment-1,component), b = coordinate(segment,component)
        let c = coordinate(segment+1,component), d = coordinate(segment+2,component)
        let cubic = (d-a) + 3*(b-c)
        let square = (2*a - 5*b) + (4*c - d)
        return b + 0.5*t*((c-a) + t*(square + t*cubic))
    }
    return View(position: Vector(value(0),value(1),value(2)), yaw: value(3), pitch: value(4), fov: value(5))
}

public func panView(_ route: String, _ seconds: Double, _ aspect: Double) -> View {
    let path = experiences[route]!
    let view = frame(path.state.cloud,aspect)
    let center = clouds[path.state.cloud]!.focus
    let phase = seconds * .pi / 27
    let distance = magnitude(view.position - center) * (0.97 + 0.048 * cos(phase))
    return orbit(center, distance, (path.pan ?? 0) * sin(phase), view.pitch + 0.063 * sin(phase), view.fov)
}

public final class Camera {
    public enum Mode: String, Codable { case orbit, fly }
    public private(set) var id: String
    public private(set) var aspect: Double
    public var view: View
    public private(set) var mode: Mode = .orbit
    public private(set) var elapsed = 0.0
    public private(set) var guided = false
    public private(set) var pristine = true
    public private(set) var route: String?
    private var target: Vector { clouds[id]!.focus }
    public var radius: Double { magnitude(view.position - target) }

    public init(_ family: String, _ aspect: Double) {
        id = family
        self.aspect = aspect
        view = frame(family,aspect)
    }

    public func reset(_ family: String? = nil, _ aspect: Double? = nil) {
        self.id = family ?? self.id
        self.aspect = aspect ?? self.aspect
        route = nil
        elapsed = 0
        guided = false
        mode = .orbit
        pristine = true
        view = frame(id,self.aspect)
    }

    public func resize(_ ratio: Double) {
        aspect = ratio
        if pristine { view = frame(id,aspect) }
    }

    public func seek(_ seconds: Double) {
        elapsed = seconds
        guard guided else { return }
        let path = route.flatMap { experiences[$0] }
        if let route, let pan = path?.pan, pan != 0 {
            view = panView(route,seconds,aspect)
        } else {
            view = flight(id,seconds + (path?.lead ?? 0),aspect)
        }
    }

    public func setMode(_ next: Mode, route: String? = nil) {
        self.route = route
        guided = next == .fly
        if guided {
            pristine = false
            seek(0)
        } else {
            center()
        }
        mode = next
    }

    public func center() {
        guard radius >= 0.35 else { reset(); return }
        let v = target - view.position
        view.yaw = atan2(v.x,v.z)
        view.pitch = atan2(v.y,hypot(v.x,v.z))
    }

    public func rotate(_ dx: Double, _ dy: Double) {
        guided = false
        pristine = false
        view.yaw += dx
        view.pitch = clamp(view.pitch - dy,-1.553,1.553)
        if mode == .orbit { view = orbit(target,radius,view.yaw,view.pitch,view.fov) }
    }

    public func fly(_ forward: Double, _ strafe: Double = 0, _ vertical: Double = 0) {
        guided = false
        pristine = false
        if strafe != 0 || vertical != 0 || radius-forward < 0.32 { mode = .fly }
        let heading = direction(view.yaw, view.pitch)
        let right = Vector(cos(view.yaw),0,-sin(view.yaw))
        let position = view.position + heading * forward + right * strafe + Vector(0,vertical,0)
        for i in 0..<3 { view.position[i] = clamp(position[i],-47,47) }
    }

    @discardableResult
    public func tick(_ dt: Double, keys: Set<String>, playing: Bool) -> Bool {
        func sign(_ positive: String, _ negative: String) -> Double {
            (keys.contains(positive) ? 1 : 0) - (keys.contains(negative) ? 1 : 0)
        }
        let input = Vector(sign("w","s"), sign("d","a"), sign("e","q"))
        if input != .zero {
            let speed = (keys.contains("shift") ? 4.0 : 1.02) * dt * clouds[id]!.distance / 8.92
            mode = .fly
            fly(input.x*speed,input.y*speed,input.z*speed)
            return true
        }
        guard guided && playing else { return false }
        seek(elapsed + dt)
        return true
    }
}
