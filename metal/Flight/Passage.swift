import CloudLabMetal
import Foundation

/// A caller-driven version of the separate flight example. A view supplies its
/// size, frame timestamps in milliseconds and the user's Pause/Fly action.
public final class Passage {
    public let scene = recipe("passage")
    public let camera: Camera
    public private(set) var time = 0.0
    public private(set) var playing: Bool
    public private(set) var pixels = SIMD2<Int>(1,1)
    private var last: Double?
    public var label: String { playing ? "Pause" : "Fly" }
    public var quality: Int { playing ? 0 : 2 }
    public var accumulate: Bool { false }

    public init(width: Double, height: Double, scale: Double = 1, reducedMotion: Bool = false) {
        playing = !reducedMotion
        camera = Camera(scene.cloud,width / height)
        camera.setMode(.fly,route:"passage")
        resize(width:width,height:height,scale:scale)
    }

    public func resize(width: Double, height: Double, scale: Double) {
        let ratio = min(scale,(1_000_000 / (width * height)).squareRoot())
        pixels = SIMD2(max(1,Int((width * ratio).rounded())),max(1,Int((height * ratio).rounded())))
        camera.resize(width / height)
        camera.seek(time)
    }

    public func toggle() {
        playing.toggle()
        camera.seek(time)
    }

    @discardableResult
    public func tick(milliseconds now: Double) -> Bool {
        defer { last = now }
        guard playing else { return false }
        time += min(0.1, (now - (last ?? now)) / 1000)
        camera.seek(time)
        return true
    }
}
