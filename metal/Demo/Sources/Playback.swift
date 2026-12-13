import Foundation
import CloudLabMetal
import CloudLabFlight

/// The example owns its clock and inputs. The initial flight is the same
/// Passage used by the standalone camera replay, not a second animation.
final class Playback {
    static let routes = ["passage", "thermal", "vortex", "tide", "wave", "vault"]
    static let families = clouds.keys.sorted { clouds[$0]!.kind < clouds[$1]!.kind }
    static let lamps = ["alpine", "silver", "dawn", "gold", "ember", "storm", "moon"]
    static let modes = ["Composite", "Distance field", "Density section",
                        "Sun visibility", "Direct light", "Ellipsoids", "Voxels"]
    private(set) var flight: Passage
    private(set) var route: String?
    var state: Scene
    var quality: Int?
    var keys = Set<String>()
    var camera: Camera { flight.camera }
    var playing: Bool { flight.playing }
    var options: DrawOptions {
        DrawOptions(quality: quality ?? flight.quality, accumulate: flight.accumulate)
    }
    private var width: Double
    private var height: Double
    private var scale: Double
    private var previous: Double?

    init(width: Double, height: Double, scale: Double, reducedMotion: Bool) {
        self.width = width
        self.height = height
        self.scale = scale
        let initial = Passage(width: width, height: height, scale: scale, reducedMotion: reducedMotion)
        flight = initial
        state = initial.scene
        route = "passage"
    }

    func resize(width: Double, height: Double, scale: Double) {
        guard width > 0, height > 0, scale > 0 else { return }
        self.width = width
        self.height = height
        self.scale = scale
        flight.resize(width: width, height: height, scale: scale)
        syncRoute()
    }

    func selectRoute(_ id: String) {
        guard let preset = experiences[id] else { return }
        keys.removeAll()
        previous = nil
        flight = Passage(width: width, height: height, scale: scale, reducedMotion: !playing)
        state = preset.state
        route = id
        camera.reset(state.cloud)
        follow()
    }

    func selectCloud(_ id: String) {
        guard clouds[id] != nil else { return }
        state.cloud = id
        route = nil
        home()
    }

    func selectLight(_ id: String) {
        guard let light = lighting[id] else { return }
        state.lighting = id
        state.bearing = light.bearing
        state.elevation = light.elevation
    }

    func aimSun(x: Double, y: Double) {
        let angles = aim(camera.view, x, y, camera.aspect)
        state.bearing = angles.bearing
        state.elevation = angles.elevation
    }

    func home() {
        keys.removeAll()
        camera.reset(state.cloud)
    }

    func follow() {
        keys.removeAll()
        camera.setMode(.fly, route: route)
        syncRoute()
    }

    func toggle() {
        flight.toggle()
        syncRoute()
    }

    private func syncRoute() {
        guard camera.guided, let id = route, let preset = experiences[id] else { return }
        // Passage already sought ordinary playback time. Only a non-unit
        // rate or an offset needs a second interpolation. Changing route via
        // follow() also requires a seek, even with the default clock.
        let authored = flight.time * (state.pace ?? 1) + preset.phase
        if camera.elapsed != authored { camera.seek(authored) }
    }

    @discardableResult
    func tick(milliseconds now: Double) -> Bool {
        let step = min(0.1, max(0, (now - (previous ?? now)) / 1000))
        previous = now
        let advanced = flight.tick(milliseconds: now)
        if advanced { syncRoute() }
        let moved = camera.tick(step, keys: keys, playing: false)
        return advanced || moved
    }
}
