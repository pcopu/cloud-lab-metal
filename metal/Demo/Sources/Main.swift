import Foundation
#if os(macOS)
import AppKit
import Metal
import CloudLabMetal
import CloudLabFlight

@MainActor
private func gpu() throws -> MTLDevice {
    guard let device = MTLCreateSystemDefaultDevice() else {
        throw DemoError.problem("Cloud Lab requires a Mac with Metal support.")
    }
    return device
}

@MainActor
private final class DemoDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var sky: Sky!
    private var panel: Studio!
    private var session: Playback!
    private var play: NSButton!
    private var controls: NSButton!

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { try show() } catch { report(error) }
    }

    private func report(_ error: Error) {
        let message = NSAlert(error:error)
        message.messageText = "Cloud Lab couldn’t start the renderer."
        message.informativeText = error.localizedDescription
        message.runModal()
        NSApp.terminate(nil)
    }

    private func show() throws {
        let device = try gpu()
        installMenu()
        let available = NSScreen.main?.visibleFrame.size ?? NSSize(width:1120,height:680)
        let frame = NSRect(x:0,y:0,width:min(1120,available.width),height:min(680,available.height))
        window = NSWindow(contentRect:frame,
                          styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                          backing:.buffered,defer:false)
        window.title = "Cloud Lab"
        window.appearance = NSAppearance(named:.darkAqua)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width:640,height:560)
        window.delegate = self
        window.center()
        let content = NSView(frame:frame)
        window.contentView = content
        session = Playback(width:Double(frame.width),height:Double(frame.height),
                           scale:Double(window.backingScaleFactor),
                           reducedMotion:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        sky = try Sky(frame:content.bounds,device:device,session:session)
        content.addSubview(sky)
        panel = Studio(session)
        panel.setFrameOrigin(NSPoint(x:content.bounds.width-332,y:content.bounds.height-540))
        panel.autoresizingMask = [.minXMargin,.minYMargin]
        panel.isHidden = true
        content.addSubview(panel)
        play = button(session.flight.label,24,86,#selector(togglePlay))
        controls = button("Controls",118,116,#selector(togglePanel))
        sky.changed = { [weak self] in self?.panel.synchronize() }
        sky.togglePanel = { [weak self] in self?.togglePanel() }
        sky.togglePlayback = { [weak self] in self?.togglePlay() }
        sky.failed = { [weak self] error in self?.report(error) }
        panel.onChange = { [weak self] in self?.sky.redraw() }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(sky)
        NSApp.activate(ignoringOtherApps:true)
        sky.start()
    }

    private func button(_ title: String,_ x: CGFloat,_ width: CGFloat,_ action: Selector) -> NSButton {
        let item = NSButton(title:title,target:self,action:action)
        item.frame = NSRect(x:x,y:24,width:width,height:40)
        item.isBordered = false
        item.font = .systemFont(ofSize:14,weight:.medium)
        item.wantsLayer = true
        item.layer?.cornerRadius = 20
        item.layer?.backgroundColor = NSColor(calibratedWhite:0.07,alpha:0.77).cgColor
        item.contentTintColor = .white
        window.contentView?.addSubview(item)
        return item
    }

    private func installMenu() {
        let bar = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let item = bar.addItem(withTitle:name,action:nil,keyEquivalent:"")
            let contents = NSMenu(title:name)
            item.submenu = contents
            return contents
        }
        let app = menu("Cloud Lab")
        app.addItem(withTitle:"Quit Cloud Lab",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = menu("Edit")
        for (title,selector,key) in [("Cut","cut:","x"),("Copy","copy:","c"),
                                     ("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle:title,action:NSSelectorFromString(selector),keyEquivalent:key)
        }
        let view = menu("View")
        view.addItem(withTitle:"Show or Hide Controls",action:#selector(togglePanel),keyEquivalent:",").target = self
        view.addItem(withTitle:"Pause or Fly",action:#selector(togglePlay),keyEquivalent:"p").target = self
        view.addItem(withTitle:"Toggle Full Screen",action:#selector(NSWindow.toggleFullScreen(_:)),
                     keyEquivalent:"f").keyEquivalentModifierMask = [.command,.control]
        NSApp.mainMenu = bar
    }

    @objc private func togglePlay() {
        session.toggle()
        play.title = session.flight.label
        sky.redraw()
        window.makeFirstResponder(sky)
    }

    @objc private func togglePanel() {
        window.makeFirstResponder(sky)
        panel.isHidden.toggle()
        controls.title = panel.isHidden ? "Controls" : "Hide controls"
        panel.synchronize()
    }

    func windowDidResignKey(_ notification: Notification) { session?.keys.removeAll() }
    func windowWillClose(_ notification: Notification) { sky?.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Exercise the same entry point, controls, bundled MSL and BGRA output as
/// a normal launch without opening windows, presenting or requiring a browser.
@MainActor
private func verify() throws {
    let device = try gpu()
    let session = Playback(width:320,height:180,scale:1,reducedMotion:false)
    let inspector = Studio(session)
    let sky = try Sky(frame:NSRect(x:0,y:0,width:320,height:180),device:device,session:session)
    sky.stop()
    let renderer = try createCloudRenderer(device:device)
    defer { renderer.dispose() }
    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:320,height:180,mipmapped:false)
    desc.usage = [.renderTarget,.shaderRead]
    desc.storageMode = .shared
    guard let target = device.makeTexture(descriptor:desc) else {
        throw DemoError.problem("Couldn’t allocate the Metal demo target.")
    }
    func render() throws -> [UInt8] {
        inspector.synchronize()
        try renderer.draw(session.state,camera:session.camera.view,time:session.flight.time,
                          options:session.options,into:target)
        try renderer.waitForCompletion()
        var bytes = [UInt8](repeating:0,count:320*180*4)
        bytes.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!,bytesPerRow:320*4,from:MTLRegionMake2D(0,0,320,180),mipmapLevel:0)
        }
        return bytes
    }
    let initial = try render()
    session.tick(milliseconds:0)
    session.tick(milliseconds:50)
    session.toggle()
    session.selectLight("moon")
    let night = try render()
    guard initial != night, Set(stride(from:0,to:initial.count,by:4).map { initial[$0] }).count > 8,
          stride(from:3,to:initial.count,by:4).allSatisfy({ initial[$0] == 255 }) else {
        throw DemoError.problem("Sky was blank or did not respond to controls.")
    }
    for route in Playback.routes { session.selectRoute(route); _ = try render() }
    for mode in Playback.modes.indices { session.state.pass = mode; _ = try render() }
    print("Cloud Lab: \(device.name), verified live renderer resources, BGRA, flight, light, 6 paths and 7 views.")
}
#endif

@main
struct CloudLabEntry {
    @MainActor static func main() {
        #if os(macOS)
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--verify") {
            app.setActivationPolicy(.prohibited)
            do { try verify() } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
            return
        }
        let delegate = DemoDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
        #else
        print("Cloud Lab Demo requires macOS and Metal.")
        exit(1)
        #endif
    }
}
