#if os(macOS)
import AppKit
import CoreGraphics

/// A hidden view may not receive any animation callbacks at all. Treat this
/// as a missing display, not an infinitely slow browser. Never wake the Mac,
/// activate the panel, change power preferences, or synthesize a callback.
@MainActor
final class VisibleDisplay: NSObject {
    private let window: NSPanel
    private let screen: NSScreen
    let id: CGDirectDisplayID
    private var confirmed = false
    private var finished = false

    init(_ panel: NSPanel) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let target = panel.screen ?? NSScreen.main,
              let number = target.deviceDescription[key] as? NSNumber
            else { Probe.fail("No display available for the visible trial.") }
        window = panel
        screen = target
        id = number.uint32Value
        super.init()
        checkPower()
        panel.ignoresMouseEvents = true
        let workspace = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.screensDidSleepNotification,NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self,selector:#selector(inactive(_:)),name:event,object:nil)
        }
        let center = NotificationCenter.default
        for event in [NSWindow.didChangeScreenNotification,NSWindow.didChangeOcclusionStateNotification] {
            center.addObserver(self,selector:#selector(changed(_:)),name:event,object:panel)
        }
        // Allow the initial window-order operation to settle. No polling
        // timer or synchronous Core Graphics query in the drawing loop.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in
            self?.validate()
        }
    }

    private func checkPower() {
        guard CGDisplayIsActive(id) != 0, CGDisplayIsAsleep(id) == 0 else {
            Probe.fail("Display asleep or inactive. Wait for an awake display before timing.")
        }
    }

    @objc private func inactive(_ notification: Notification) {
        if !finished { Probe.fail("Display or session became inactive during the trial.") }
    }

    @objc private func changed(_ notification: Notification) {
        if confirmed { validate() }
    }

    private func validate() {
        guard !finished else { return }
        checkPower()
        guard window.screen == screen, window.occlusionState.contains(.visible),
              screen.frame.contains(window.frame) else { Probe.fail("Panel is not visible on the original display.") }
        confirmed = true
    }

    func finish() {
        validate()
        finished = true
    }
}
#endif
