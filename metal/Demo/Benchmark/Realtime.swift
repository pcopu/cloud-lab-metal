// A short, live Passage with independent wall, model, submission and display
// timing. This is intentionally not a loop over a fixed number of frames.
import Foundation

struct LivePlan: Encodable {
    let warmup = 1_000.0, seedAt = 6_000.0, lightAt = 7_000.0, stop = 8_000.0
    let width, height: Int
    let scene: Scene
    let keys: [[Double]]
    let lead, period: Double

    init() {
        let trip = Passage(width:1120,height:680,scale:2)
        let state = trip.scene
        let preset = experiences["passage"]!
        precondition(state.pass == 0 && (state.pace ?? 1) == 1 && preset.phase == 0 && preset.pan == nil)
        width = trip.pixels.x
        height = trip.pixels.y
        scene = state
        period = duration
        lead = preset.lead
        var path = knots[state.cloud]!
        let origin = frame(state.cloud,1120.0/680.0).position
        for i in 0..<3 { path[0][i] = origin[i] }
        keys = path
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

struct Tick: Encodable {
    let wall, clock, time, cameraTime: Double
    let pose: View
    let seed: UInt32
    let elevation: Double
    var outcome = "pending"
    var acquire, submit, gpu, present: Double?
}

struct PassageTrace {
    let plan = LivePlan()
    var samples: [Tick] = []
    var start: Double?
    var ended: Double?
    init() { samples.reserveCapacity(1_100) }

    mutating func step(_ session: Playback, wall: Double, clock: Double) -> Bool {
        if start == nil { start = wall }
        let elapsed = wall - start!
        guard elapsed < plan.stop else {
            if ended == nil { ended = elapsed }
            return false
        }
        if elapsed >= plan.seedAt { session.state.seed = plan.scene.seed &+ 1 }
        if elapsed >= plan.lightAt { session.state.elevation = plan.scene.elevation + 9 }
        // This is the actual demo code, including its delta clamp and camera.
        guard session.tick(milliseconds:clock), session.options.quality == 0, !session.options.accumulate
            else { preconditionFailure("Unexpected flight state.") }
        samples.append(Tick(wall:wall,clock:clock,time:session.flight.time,
                            cameraTime:session.camera.elapsed,pose:session.camera.view,
                            seed:session.state.seed,elevation:session.state.elevation))
        return true
    }
}

#if os(macOS)
import AppKit
import Metal
import QuartzCore
import WebKit
import CryptoKit

enum Probe {
    static let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath,isDirectory:true)
    static func clock() -> Double { CACurrentMediaTime()*1000 }
    static func encode() throws -> Data { try LivePlan().encoded() }
    static func digest(_ data: Data) -> String {
        SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }
    static func fail(_ reason: String) -> Never {
        FileHandle.standardError.write(Data((reason+"\n").utf8))
        exit(1)
    }
}

@MainActor
final class Live {
    static let shared = Live()
    private var display: VisibleDisplay?
    private let panel: NSPanel
    private var trace = PassageTrace()
    private var screen: NSScreen?
    private var flightFrames = 0
    private var boundedFrames = 0
    private var ready = 0.0
    private var deviceName = ""
    private var pending: [Int:MTLCommandBuffer] = [:]
    private var sky: Sky?

    private init() {
        panel = NSPanel(contentRect:NSRect(x:0,y:0,width:1120,height:680),
                        styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.title = "Cloud Lab · Live timing"
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.center()
    }

    func show(_ view: NSView) {
        display = VisibleDisplay(panel)
        panel.contentView = view
        panel.orderFrontRegardless()
        guard let target = panel.screen, panel.backingScaleFactor >= 1.2,
              view.bounds.size == NSSize(width:1120,height:680),target.frame.contains(panel.frame)
            else { Probe.fail("Live check requires an unobstructed Retina screen.") }
        screen = target
    }

    func launch(_ device: MTLDevice) throws {
        let start = Probe.clock()
        let session = Playback(width:1120,height:680,scale:Double(panel.backingScaleFactor),reducedMotion:false)
        deviceName = device.name
        let view = try Sky(frame:NSRect(x:0,y:0,width:1120,height:680),device:device,session:session)
        view.failed = { Probe.fail($0.localizedDescription) }
        sky = view
        show(view)
        ready = Probe.clock()-start
        view.start()
    }

    func tick(_ session: Playback,wall: Double,clock: Double) -> Bool {
        guard panel.screen == screen, trace.samples.count < 4_096 else { Probe.fail("Display or tick limit changed.") }
        guard trace.step(session,wall:wall,clock:clock) else { finishWhenDrained(); return false }
        return true
    }

    func skip(_ reason: String) {
        trace.samples[trace.samples.count-1].outcome = reason
    }

    func begin(_ drawable: CAMetalDrawable,acquisition: Double) {
        let index = trace.samples.count-1
        trace.samples[index].acquire = Probe.clock()-acquisition
        guard drawable.texture.width == trace.plan.width,drawable.texture.height == trace.plan.height
            else { Probe.fail("Physical drawable size changed.") }
        drawable.addPresentedHandler { item in
            let time = item.presentedTime*1000
            DispatchQueue.main.async { Live.shared.observe(index,time) }
        }
    }

    func submitted(_ command: MTLCommandBuffer?, flight: Bool, envelope: Bool) {
        if envelope { boundedFrames += 1 }
        if flight { flightFrames += 1 }
        guard let command else { Probe.fail("Missing submitted Metal buffer.") }
        let index = trace.samples.count-1
        let cost = Probe.clock()-trace.samples[index].wall
        trace.samples[index].submit = cost
        pending[index] = command
    }

    private func observe(_ index: Int,_ time: Double) {
        guard let command = pending.removeValue(forKey:index), command.error == nil
            else { Probe.fail("Missing or rejected submitted frame.") }
        let interval = command.gpuEndTime-command.gpuStartTime
        if interval > 0 { trace.samples[index].gpu = interval*1000 }
        trace.samples[index].present = time
        trace.samples[index].outcome = time == 0 ? "dropped" : "presented"
        finishWhenDrained()
    }

    private func finishWhenDrained() {
        guard let ended = trace.ended,pending.isEmpty else { return }
        sky?.stop()
        do {
            let rows = try JSONSerialization.jsonObject(with:JSONEncoder().encode(trace.samples))
            try report(["backend":"Metal","device":deviceName,"ready":ready,"signal":"presentedTime",
                        "ended":ended,"scale":panel.backingScaleFactor,
                        "specializedSubmissions":flightFrames,"envelopeSubmissions":boundedFrames,"records":rows])
        } catch { Probe.fail(error.localizedDescription) }
    }

    func report(_ result: [String:Any]) throws -> Never {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let screen, panel.screen == screen, panel.occlusionState.contains(.visible),
              let display = screen.deviceDescription[key] as? NSNumber else { Probe.fail("Screen changed.") }
        var output = result
        output["engine"] = flightEngineSHA
        output["source"] = flightSource
        output["plan"] = Probe.digest(try Probe.encode())
        output["screen"] = display
        output["width"] = trace.plan.width
        output["height"] = trace.plan.height
        output["nominalHz"] = screen.maximumFramesPerSecond
        guard let displayCheck = self.display else { Probe.fail("No visible trial.") }
        displayCheck.finish()
        panel.orderOut(nil)
        let data = try JSONSerialization.data(withJSONObject:output,options:[.sortedKeys])
        try FileHandle.standardOutput.write(contentsOf:data)
        exit(0)
    }
}

@main
private struct RunLive {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.asyncAfter(deadline:.now()+25) { Probe.fail("Live timing timeout.") }
        do {
            let cells = try CloudResource.noise()
            let shader = try CloudResource.data("CloudLab.metal.txt")
            guard Probe.digest(cells) == "1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf",
                  Probe.digest(shader) == "3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361"
                else { Probe.fail("Runtime inputs changed.") }
            if CommandLine.arguments.count == 2 && CommandLine.arguments[1] == "web" {
                let browser = Browser()
                let source = try Data(contentsOf:Probe.root.appendingPathComponent("reference.html"))
                let code = try String(contentsOf:Probe.root.appendingPathComponent("Realtime.js"),encoding:.utf8)
                try browser.run(source,cells,code)
                Live.shared.show(browser.web)
                withExtendedLifetime(browser) { app.run() }
            } else {
                guard CommandLine.arguments.count == 1, let device = MTLCreateSystemDefaultDevice()
                    else { Probe.fail("Unknown run or no Metal GPU.") }
                try Live.shared.launch(device)
                app.run()
            }
        } catch { Probe.fail(error.localizedDescription) }
    }
}
#endif
