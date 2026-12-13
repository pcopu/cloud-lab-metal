#if os(macOS)
import AppKit
import CloudLabFlight
import CloudLabMetal

/// A compact inspector over the view. Changing the light does not create a
/// new recipe: camera, seed and the wind clock are preserved.
@MainActor
final class Studio: NSVisualEffectView {
    override var isFlipped: Bool { true }
    private typealias Key = WritableKeyPath<Scene, Double>
    private typealias Parameter = (name: String, key: Key, range: ClosedRange<Double>)
    private let sections: [[Parameter]] = [
        [("Density", \.density, 0.15...2.5), ("Erosion", \.erosion, 0.25...2.2),
         ("Wind", \.wind, 0...24), ("Shear", \.shear, -2...2),
         ("Lift", \.lift, 0...2), ("Swirl", \.swirl, 0...2)],
        [("Bearing", \.bearing, -180...180), ("Elevation", \.elevation, -35...89),
         ("Exposure", \.exposure, -2.5...2.5), ("Scattering", \.scattering, 0.12...2),
         ("Rays", \.rays, 0...3), ("Haze", \.haze, 0...2.5)],
        [("Slice", \.slice, 0...1), ("Reveal", \.reveal, 0...1), ("Assembly", \.assembly, 0...1)]
    ]
    private let session: Playback
    private let route = NSPopUpButton(frame: .zero, pullsDown: false)
    private let cloud = NSPopUpButton(frame: .zero, pullsDown: false)
    private let light = NSPopUpButton(frame: .zero, pullsDown: false)
    private let mode = NSPopUpButton(frame: .zero, pullsDown: false)
    private let seed = NSTextField()
    private let pages = NSSegmentedControl(labels: ["Air", "Light", "Inspect"],
                                            trackingMode: .selectOne, target: nil, action: nil)
    private let quality = NSSegmentedControl(labels: ["Auto", "0", "1", "2"],
                                              trackingMode: .selectOne, target: nil, action: nil)
    private var rows: [(NSTextField, NSSlider, NSTextField)] = []
    var onChange: (() -> Void)?

    init(_ session: Playback) {
        self.session = session
        super.init(frame: NSRect(x:0, y:0, width:312, height:500))
        appearance = NSAppearance(named: .darkAqua)
        blendingMode = .withinWindow
        material = .hudWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 17
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        let title = label("Cloud Lab", 18, 16, 166)
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        let reset = NSButton(title:"Reset", target:self, action:#selector(resetScene))
        reset.frame = NSRect(x:216, y:10, width:82, height:29)
        addSubview(reset)
        picker("Flight", route, 50, ["Free camera"] + Playback.routes.map { experiences[$0]!.name })
        picker("Cloud", cloud, 82, Playback.families.map { clouds[$0]!.name })
        picker("Light", light, 114, Playback.lamps.map { lighting[$0]!.name })
        picker("View", mode, 146, Playback.modes)
        label("Seed", 18, 181, 70)
        seed.frame = NSRect(x:87, y:177, width:132, height:23)
        seed.font = .monospacedDigitSystemFont(ofSize:13, weight:.regular)
        seed.target = self
        seed.action = #selector(commitSeed)
        seed.cell?.sendsActionOnEndEditing = true
        addSubview(seed)
        let next = NSButton(title:"Next", target:self, action:#selector(nextSeed))
        next.frame = NSRect(x:222, y:174, width:77, height:30)
        addSubview(next)
        label("Quality", 18, 213, 70)
        quality.frame = NSRect(x:85, y:208, width:213, height:27)
        quality.target = self
        quality.action = #selector(changeQuality)
        addSubview(quality)
        pages.frame = NSRect(x:15, y:246, width:282, height:26)
        pages.selectedSegment = 0
        pages.target = self
        pages.action = #selector(changeTab)
        addSubview(pages)
        for tag in 0..<6 {
            let y = CGFloat(285 + 26*tag)
            let name = label("", 18, y, 74)
            let value = label("", 239, y, 55)
            value.font = .monospacedDigitSystemFont(ofSize:11, weight:.regular)
            value.alignment = .right
            let range = NSSlider(value:0, minValue:0, maxValue:1, target:self, action:#selector(adjust(_:)))
            range.frame = NSRect(x:95, y:y-2, width:140, height:21)
            range.isContinuous = true
            range.tag = tag
            addSubview(range)
            rows.append((name,range,value))
        }
        let tip = label("Drag to look  ·  Scroll to move  ·  ⇧ Click for sun",18,451,281)
        let tip2 = label("WASD + Q/E to fly  ·  F to follow  ·  R to frame",18,472,281)
        for item in [tip,tip2] {
            item.font = .systemFont(ofSize:11)
            item.textColor = .secondaryLabelColor
        }
        synchronize()
    }

    required init?(coder: NSCoder) { nil }

    @discardableResult private func label(_ text: String,_ x: CGFloat,_ y: CGFloat,_ w: CGFloat) -> NSTextField {
        let item = NSTextField(labelWithString:text)
        item.frame = NSRect(x:x, y:y, width:w, height:21)
        item.font = .systemFont(ofSize:12)
        addSubview(item)
        return item
    }

    private func picker(_ title: String,_ box: NSPopUpButton,_ y: CGFloat,_ entries: [String]) {
        label(title,18,y+4,72)
        box.frame = NSRect(x:83,y:y,width:216,height:26)
        box.addItems(withTitles:entries)
        box.target = self
        box.action = #selector(choose(_:))
        box.setAccessibilityLabel(title)
        addSubview(box)
    }

    func synchronize() {
        let s = session.state
        let selected = session.route.flatMap { Playback.routes.firstIndex(of:$0) }
        route.selectItem(at:session.camera.guided ? (selected.map { $0 + 1 } ?? 0) : 0)
        cloud.selectItem(at:Playback.families.firstIndex(of:s.cloud)!)
        light.selectItem(at:Playback.lamps.firstIndex(of:s.lighting)!)
        mode.selectItem(at:s.pass)
        seed.stringValue = String(s.seed)
        quality.selectedSegment = (session.quality ?? -1) + 1
        updateSliders()
    }

    private func updateSliders() {
        let controls = sections[pages.selectedSegment]
        for (i,(label,slider,value)) in rows.enumerated() {
            label.isHidden = i >= controls.count
            value.isHidden = label.isHidden
            slider.isHidden = label.isHidden
            guard i < controls.count else { continue }
            let item = controls[i]
            label.stringValue = item.name
            slider.setAccessibilityLabel(item.name)
            slider.minValue = item.range.lowerBound
            slider.maxValue = item.range.upperBound
            slider.doubleValue = session.state[keyPath:item.key]
            value.stringValue = String(format:"%.2f",slider.doubleValue)
        }
    }

    private func changed() {
        synchronize()
        onChange?()
    }

    @objc private func choose(_ sender: NSPopUpButton) {
        let i = sender.indexOfSelectedItem
        guard i >= 0 else { return }
        if sender === route {
            if i == 0 { session.home() }
            else { session.selectRoute(Playback.routes[i-1]) }
            pages.selectedSegment = 0
        } else if sender === cloud {
            session.selectCloud(Playback.families[i])
        } else if sender === light {
            session.selectLight(Playback.lamps[i])
            pages.selectedSegment = 1
        } else if sender === mode {
            session.state.pass = i
            if i != 0 { pages.selectedSegment = 2 }
        }
        changed()
    }

    @objc private func changeTab() { updateSliders() }
    @objc private func changeQuality() {
        session.quality = quality.selectedSegment > 0 ? quality.selectedSegment - 1 : nil
        changed()
    }
    @objc private func resetScene() {
        session.quality = nil
        session.selectRoute("passage")
        pages.selectedSegment = 0
        changed()
    }
    @objc private func commitSeed() {
        if let value = UInt32(seed.stringValue.trimmingCharacters(in:.whitespaces)) { session.state.seed = value }
        changed()
    }
    @objc private func nextSeed() {
        session.state.seed &+= 1
        changed()
    }
    @objc private func adjust(_ sender: NSSlider) {
        let control = sections[pages.selectedSegment][sender.tag]
        session.state[keyPath:control.key] = sender.doubleValue
        rows[sender.tag].2.stringValue = String(format:"%.2f",sender.doubleValue)
        onChange?()
    }
}
#endif
