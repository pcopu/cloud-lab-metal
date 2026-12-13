// Visibility is intentional in this program. No browser profile, network,
// simulated device, test image, timer readback or system UI automation is used.
@MainActor
private final class Cadence {
    static let shared = Cadence()
    private var display: VisibleDisplay?
    let panel: NSPanel
    private var records: [[String:Double]] = []
    private var pending: [Int:MTLCommandBuffer] = [:]
    private var presented = 0
    private var skipped = 0
    private var start = 0.0
    private var ready = 0.0
    private var active = false
    private var metal: MTLDevice?
    private var nominal = 0
    private var stopClock: (() -> Void)?

    private init() {
        panel = NSPanel(contentRect:NSRect(x:0,y:0,width:1120,height:680),
                        styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.title = "Cloud Lab · Pacing check"
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.center()
    }

    func show(_ view: NSView) {
        display = VisibleDisplay(panel)
        panel.contentView = view
        panel.orderFrontRegardless()
        guard let screen = panel.screen,
              panel.backingScaleFactor >= 1.2, view.bounds.size == NSSize(width:1120,height:680)
            else { Probe.fail("Reference surface does not fit the active screen.") }
        nominal = screen.maximumFramesPerSecond
        active = true
    }

    func launch(_ device: MTLDevice) throws {
        start = Probe.clock()
        metal = device
        let size = NSRect(x:0,y:0,width:1120,height:680)
        let scale = panel.backingScaleFactor
        if Probe.variant == "original" {
            let controls = OriginalPlayback(width:1120,height:680,scale:Double(scale),reducedMotion:false)
            let sky = try OriginalSky(frame:size,device:device,session:controls)
            sky.failed = { Probe.fail($0.localizedDescription) }
            show(sky)
            ready = Probe.clock()-start
            stopClock = { sky.stop() }
            sky.start()
        } else {
            let controls = Playback(width:1120,height:680,scale:Double(scale),reducedMotion:false)
            let sky = try Sky(frame:size,device:device,session:controls)
            sky.failed = { Probe.fail($0.localizedDescription) }
            show(sky)
            ready = Probe.clock()-start
            stopClock = { sky.stop() }
            sky.start()
        }
    }

    var canDraw: Bool { active && records.count < Probe.plan.frames.count }
    func skip() { skipped += 1 }

    func begin(_ drawable: CAMetalDrawable, from: Double) -> Step {
        guard drawable.texture.width == Probe.plan.width, drawable.texture.height == Probe.plan.height
            else { Probe.fail("Unexpected physical drawable size.") }
        let index = records.count
        let now = Probe.clock()
        records.append(["from":from,"acquire":now-from])
        drawable.addPresentedHandler { item in
            let time = item.presentedTime*1000
            DispatchQueue.main.async { Cadence.shared.observe(index,time) }
        }
        return Probe.plan.frames[index]
    }

    func submit(_ command: MTLCommandBuffer?) {
        let index = records.count-1
        guard let command else { Probe.fail("Missing render command buffer.") }
        pending[index] = command
        records[index]["submit"] = Probe.clock()-records[index]["from"]!
    }

    private func observe(_ index: Int,_ time: Double) {
        guard let command = pending.removeValue(forKey:index), command.error == nil
            else { Probe.fail("Missing or rejected submitted frame.") }
        let interval = command.gpuEndTime-command.gpuStartTime
        if interval > 0 { records[index]["gpu"] = interval * 1000 }
        records[index]["present"] = time
        presented += 1
        guard presented == Probe.plan.frames.count else { return }
        active = false
        stopClock?()
        guard let metal else { Probe.fail("Lost GPU.") }
        do {
            try report(["backend":"Metal","device":metal.name,"ready":ready,
                        "scale":panel.backingScaleFactor,"signal":"presentedTime","busy":skipped,"records":records])
        } catch { Probe.fail(error.localizedDescription) }
    }

    func report(_ output: [String:Any]) throws -> Never {
        var result = output
        result["nominalHz"] = nominal
        result["visibleAtFinish"] = panel.occlusionState.contains(.visible)
        guard let displayCheck = self.display else { Probe.fail("No visible trial.") }
        result["screen"] = displayCheck.id
        displayCheck.finish()
        panel.orderOut(nil)
        try Probe.finish(result)
    }
}

@main
private struct Visible {
    @MainActor static func main() {
        guard CommandLine.arguments.count == 2,
              ["web","original","paced","special"].contains(Probe.variant)
            else { Probe.fail("Choose web, original, paced, or special.") }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.asyncAfter(deadline:.now()+45) { Probe.fail("Visible benchmark timeout.") }
        do {
            let cells = try CloudResource.noise()
            guard Probe.digest(cells) == "1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf"
                else { Probe.fail("Noise differs.") }
            if Probe.variant == "web" {
                let browser = Browser()
                let reference = try Data(contentsOf:Probe.root.appendingPathComponent("reference.html"))
                let code = try String(contentsOf:Probe.root.appendingPathComponent("Visible.js"),encoding:.utf8)
                try browser.run(reference,cells,code)
                Cadence.shared.show(browser.web)
                withExtendedLifetime(browser) { app.run() }
            } else {
                guard let device = MTLCreateSystemDefaultDevice() else { Probe.fail("No Metal GPU.") }
                try Cadence.shared.launch(device)
                app.run()
            }
        } catch { Probe.fail(error.localizedDescription) }
    }
}
