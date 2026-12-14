#if os(macOS)
import AppKit
import Metal
import QuartzCore
import CloudLabMetal

enum DemoError: LocalizedError {
    case problem(String)
    var errorDescription: String? {
        switch self { case .problem(let reason): return reason }
    }
}

@MainActor
final class Sky: NSView {
    private let renderer: CloudRenderer
    private let session: Playback
    private let permits = DispatchSemaphore(value:2)
    private var cancelClock: (() -> Void)?
    private var invalid = true
    private var surface: CAMetalLayer { layer as! CAMetalLayer }
    var changed: (() -> Void)?
    var togglePanel: (() -> Void)?
    var togglePlayback: (() -> Void)?
    var failed: ((Error) -> Void)?

    override func makeBackingLayer() -> CALayer { CAMetalLayer() }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    init(frame: NSRect, device: MTLDevice, session: Playback) throws {
        self.session = session
        guard let commands = device.makeCommandQueue() else {
            throw DemoError.problem("Could not create a Metal command queue.")
        }
        renderer = try createCloudRenderer(device:device, queue:commands)
        super.init(frame:frame)
        wantsLayer = true
        surface.device = device
        surface.pixelFormat = .bgra8Unorm
        surface.framebufferOnly = true
        surface.isOpaque = true
        surface.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        autoresizingMask = [.width,.height]
        resizeSurface()
    }

    required init?(coder: NSCoder) { nil }

    func start() {
        guard cancelClock == nil else { return }
        if #available(macOS 14.0, *) {
            #if compiler(>=6.0)
            // Request a shorter queue, not fewer drawable slots. The display
            // link delivers a drawable and the estimated on-screen time.
            let clock = CAMetalDisplayLink(metalLayer:surface)
            clock.preferredFrameLatency = 1
            clock.delegate = self
            #else
            let clock = displayLink(target:self,selector:#selector(onDisplayRefresh(_:)))
            #endif
            clock.add(to:.main,forMode:.common)
            cancelClock = { clock.invalidate() }
        } else {
            let clock = Timer(timeInterval:1.0/60,target:self,selector:#selector(fallback),userInfo:nil,repeats:true)
            RunLoop.main.add(clock,forMode:.common)
            cancelClock = { clock.invalidate() }
        }
    }

    @available(macOS 14.0, *)
    @objc private func onDisplayRefresh(_ link: CADisplayLink) {
        advance(now:link.targetTimestamp)
    }

    @objc private func fallback() { advance(now:CACurrentMediaTime()) }

    func stop() {
        cancelClock?()
        cancelClock = nil
        renderer.dispose()
    }

    func redraw() { invalid = true }

    private func resizeSurface() {
        guard bounds.width > 0, bounds.height > 0, let surface = layer as? CAMetalLayer else { return }
        let scale = window?.backingScaleFactor ?? 1
        session.resize(width:Double(bounds.width), height:Double(bounds.height), scale:Double(scale))
        let pixels = session.flight.pixels
        let size = CGSize(width:CGFloat(pixels.x), height:CGFloat(pixels.y))
        surface.contentsScale = scale
        if surface.drawableSize != size { surface.drawableSize = size }
        redraw()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        resizeSurface()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        resizeSurface()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resizeSurface()
    }

    private func advance(now: CFTimeInterval, supplied: CAMetalDrawable? = nil) {
        guard let window, window.occlusionState.contains(.visible), !window.isMiniaturized else { return }
        if let supplied, (supplied.texture.width != session.flight.pixels.x ||
                          supplied.texture.height != session.flight.pixels.y) {
            // A resize can overtake a queued update. Keep the next draw dirty.
            invalid = true
            return
        }
        if session.tick(milliseconds:now*1000) { invalid = true }
        guard invalid, permits.wait(timeout:.now()) == .success else { return }
        guard let drawable = supplied ?? surface.nextDrawable() else {
            permits.signal()
            return
        }
        do {
            try renderer.draw(session.state, camera:session.camera.view, time:session.flight.time,
                              options:session.options, into:drawable.texture) { [permits] command in
                command.addCompletedHandler { _ in permits.signal() }
                if supplied == nil { command.present(drawable) }
            }
            // The Metal display link requires direct presentation of its
            // drawable, after draw() has committed the render command buffer.
            supplied?.present()
            invalid = false
        } catch {
            permits.signal()
            stop()
            failed?(error)
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.modifierFlags.contains(.shift) { placeLight(event) }
    }

    private func placeLight(_ event: NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        session.aimSun(x:Double(p.x / max(bounds.width,1)),y:Double(1 - p.y / max(bounds.height,1)))
        changed?()
        redraw()
    }

    override func mouseDragged(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) { placeLight(event); return }
        session.camera.rotate(Double(event.deltaX)*0.004, Double(event.deltaY)*0.004)
        changed?()
        redraw()
    }

    override func scrollWheel(with event: NSEvent) {
        session.camera.fly(Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.012 : 0.24))
        changed?()
        redraw()
    }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command,.control,.option]).isEmpty,
              let key = event.charactersIgnoringModifiers?.lowercased() else { super.keyDown(with:event); return }
        switch key {
        case "w","a","s","d","q","e":
            session.keys.insert(key)
            session.camera.tick(0,keys:session.keys,playing:false)
            if event.modifierFlags.contains(.shift) { session.keys.insert("shift") }
        case " ": if !event.isARepeat { togglePlayback?() }
        case "c": if !event.isARepeat { togglePanel?() }
        case "r": session.home()
        case "f": session.follow()
        default: super.keyDown(with:event); return
        }
        changed?()
        redraw()
    }

    override func keyUp(with event: NSEvent) {
        if let key = event.charactersIgnoringModifiers?.lowercased() { session.keys.remove(key) }
    }

    override func flagsChanged(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) { session.keys.insert("shift") }
        else { session.keys.remove("shift") }
    }

    override func resignFirstResponder() -> Bool {
        session.keys.removeAll()
        return super.resignFirstResponder()
    }
}

#if compiler(>=6.0)
@available(macOS 14.0, *)
extension Sky: @preconcurrency CAMetalDisplayLinkDelegate {
    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        // start() associates the link only with the main run loop.
        precondition(Thread.isMainThread)
        advance(now:update.targetPresentationTimestamp,supplied:update.drawable)
    }
}
#endif
#endif
