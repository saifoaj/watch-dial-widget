import AppKit
import Metal
import QuartzCore
import ServiceManagement

/// The clock itself: a borderless, transparent window that lives on the desktop,
/// above the wallpaper and below every ordinary window.
final class ClockView: NSView {
    let metal = CAMetalLayer()
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func makeBackingLayer() -> CALayer { metal }
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview), r = bounds.width / 2
        return hypot(p.x - r, p.y - r) < r * 1.402 / 1.46 ? self : nil     // only the watch takes clicks
    }
    func fit() {
        let k = window?.backingScaleFactor ?? 2
        metal.contentsScale = k
        metal.drawableSize = CGSize(width: bounds.width * k, height: bounds.height * k)
    }
}

final class DesktopClock: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let renderer: Renderer
    private var window: NSWindow!, view: ClockView!, stage: Stage!, guide: GuideWindow?
    private var show: (demo: Quantieme, start: CFTimeInterval)?
    private let clock = DispatchSource.makeTimerSource(queue: .main)
    private let bakery = DispatchQueue(label: "bake", qos: .userInitiated)
    private var baked = "", baking = false
    private var shownDate: Double, jump: (from: Double, to: Double, start: CFTimeInterval)?
    private(set) var slider: NSSlider!, sizeLabel: NSTextField!
    private let prefs = UserDefaults.standard
    /// Sizes are the visible diameter of the watch; the window is a little larger, for the shadow.
    /// Small and Medium match the widths of Apple's small and medium desktop widgets.
    static let sizes: [(String, CGFloat)] = [("Small", 164), ("Medium", 342), ("Large", 442), ("Extra Large", 600)]
    static let margin: CGFloat = 1.46 / 1.402

    /// Testing aids: start the watch at another moment, and log what is actually drawn.
    private let offset: TimeInterval, stats: Bool
    private var frames = 0, lastLog = CACurrentMediaTime(), drawn = Set<String>()
    private var now: Date { Date().addingTimeInterval(offset) }

    init(renderer: Renderer, offset: TimeInterval, stats: Bool) {
        self.renderer = renderer; self.offset = offset; self.stats = stats
        shownDate = Movement(Date().addingTimeInterval(offset)).date
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let side = prefs.object(forKey: "size") as? CGFloat ?? 460
        let screen = NSScreen.main!.visibleFrame
        var origin = CGPoint(x: screen.maxX - side - 24, y: screen.maxY - side - 24)
        if let s = prefs.string(forKey: "origin") { origin = NSPointFromString(s) }
        window = NSWindow(contentRect: NSRect(origin: origin, size: CGSize(width: side, height: side)), styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.isMovableByWindowBackground = true; window.isReleasedWhenClosed = false; window.delegate = self
        if !NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) { window.setFrameOrigin(CGPoint(x: screen.maxX - side - 24, y: screen.maxY - side - 24)) }

        view = ClockView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        view.metal.device = renderer.device; view.metal.pixelFormat = .bgra8Unorm
        view.metal.isOpaque = false; view.metal.framebufferOnly = true; view.metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        stage = Stage(clock: view, buttons: [
            GlassButton(icon: Self.leapIcon, label: "Quantième à date sautante") { [weak self] in self?.playJump() },
            GlassButton(icon: NSImage(systemSymbolName: "moonphase.waning.gibbous", accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 20, weight: .medium))!,
                        label: "Set the moon on my watch") { [weak self] in self?.openGuide() },
        ])
        // no words on hover: a right-click on a button says what it does
        for (b, items) in zip(stage.buttons, actions) { let m = NSMenu(); m.addItem(items); b.menu = m }
        view.menu = menu(); window.contentView = stage; view.fit()
        window.orderFrontRegardless()      // a background app's plain orderFront is ignored

        for name in [NSNotification.Name.NSSystemClockDidChange, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(tick), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(tick), name: NSWorkspace.didWakeNotification, object: nil)
        clock.setEventHandler { [weak self] in guard let self else { return }; if self.link == nil || CACurrentMediaTime() - self.lastTick > 0.1 { self.tick() } }
        beat(); clock.resume(); tick()
        if let p = option("--menu-test") { selfTest(picture: p) }
        if args.contains("--play") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.playJump() } }
    }

    /// Pressing again while it runs stops it, and the hand returns to today.
    @objc private func playJump() {
        jump = nil
        if show != nil { show = nil; tick(); return }
        show = (Quantieme(from: shownDate, today: Movement(now).date), CACurrentMediaTime()); smooth(true); tick()
    }
    @objc private func openGuide() {
        MainActor.assumeIsolated {
            if guide == nil { guide = GuideWindow(renderer: renderer, bakery: bakery) }
            guide!.open()
        }
    }

    /// Wake exactly on each beat of the balance: 8 a second.
    private func beat() {
        let hz = Movement.beatsPerSecond, wait = 1 / hz - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1 / hz)
        clock.schedule(deadline: .now() + wait + 0.001, repeating: 1 / hz, leeway: .milliseconds(3))
    }
    /// While the date hand travels, draw on every refresh of the screen, up to 120 a second.
    private var link: CADisplayLink?, lastTick = 0.0, lastDrawn: Double?
    private func smooth(_ on: Bool) {
        if !on { link?.invalidate(); link = nil } else if link == nil {
            let l = view.displayLink(target: self, selector: #selector(tick))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120); l.add(to: .main, forMode: .common); link = l
        }
    }

    @objc private func tick() {
        let m = Movement(now), time = CACurrentMediaTime(); lastTick = time
        bakeIfNeeded(m)
        let gap = (m.date - shownDate).truncatingRemainder(dividingBy: 360)
        if let s = show {
            if let a = s.demo.angle(at: time - s.start) { shownDate = a.truncatingRemainder(dividingBy: 360) }
            else { show = nil; shownDate = m.date; smooth(false) }
        } else if jump == nil, min(abs(gap), 360 - abs(gap)) < 0.3 {
            shownDate = m.date                      // the nightly change is slow: simply follow it
        } else if jump == nil, renderer.base != nil {
            // the leap from the 15th to the 16th, or catching up after sleep: always forwards
            var to = m.date; while to < shownDate { to += 360 }
            jump = (shownDate, to, time); smooth(true)
        }
        if let j = jump {
            let leap = abs(j.to - j.from - 90) < 1, t = min(1, (time - j.start) / (leap ? Quantieme.leap : 0.4))
            shownDate = j.from + (j.to - j.from) * (leap ? Quantieme.snap(t) : 1 - pow(1 - t, 3))
            if t >= 1 { shownDate = m.date; jump = nil; smooth(false) }
        }
        if stats, show != nil { print(String(format: "demo %.2fs hand %.1f", time - show!.start, shownDate)); fflush(stdout) }
        guard window.occlusionState.contains(.visible), renderer.base != nil, let d = view.metal.nextDrawable() else { return }
        var moved = (shownDate - (lastDrawn ?? shownDate)).truncatingRemainder(dividingBy: 360); if moved < 0 { moved += 360 }
        renderer.draw(m, date: shownDate, sweep: link != nil && moved < 30 ? moved : 0, to: d.texture, present: d); lastDrawn = shownDate
        if stats { log(m) }
    }

    private func log(_ m: Movement) {
        frames += 1; drawn.insert("\(m.seconds)")
        if jump != nil || show != nil { print(String(format: "moving: date hand at %.1f", shownDate)) }
        let t = CACurrentMediaTime()
        if t - lastLog >= 2 {
            print(String(format: "%.1f frames/s, %d positions, %@ %@ %d, date hand %.1f, on screen %@", Double(frames) / (t - lastLog), drawn.count, m.day, m.month, m.dayOfMonth, shownDate, window.isVisible ? "yes" : "no"))
            frames = 0; drawn = []; lastLog = t
        }
        fflush(stdout)
    }

    /// The dial is re-lit when the calendar changes, and every couple of hours as the moon creeps round.
    private func bakeIfNeeded(_ m: Movement) {
        let key = "\(m.day)\(m.month)\(m.dayOfMonth)/\((m.moon * 2).rounded())"
        guard key != baked, !baking else { return }
        baking = true
        bakery.async { [self] in
            if renderer.base == nil { let quick = renderer.bake(m, samples: 24); DispatchQueue.main.async { self.renderer.use(quick) } }
            let t = renderer.bake(m, samples: 640)
            DispatchQueue.main.async { self.renderer.use(t); self.baked = key; self.baking = false }
        }
    }

    // MARK: menu and window

    /// What the two buttons do, in the same order: fresh items for each menu that lists them.
    private var actions: [NSMenuItem] {
        [("Quantième à date sautante", "Plays the leap from the 15th to the 16th", #selector(playJump)),
         ("Set the Moon on My Watch…", "Step by step, with the number of presses", #selector(openGuide))].map { title, note, action in
            let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self
            if #available(macOS 14.4, *) { i.subtitle = note }
            return i
        }
    }
    /// A dot leaping in an arc, as the date hand does.
    static let leapIcon: NSImage = {
        let im = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { _ in
            let c = NSGraphicsContext.current!.cgContext; c.scaleBy(x: 64 / 60, y: 64 / 60); c.translateBy(x: -20, y: -26)
            c.setStrokeColor(.black); c.setFillColor(.black); c.setLineWidth(6.5); c.setLineCap(.round); c.setLineJoin(.round)
            c.fillEllipse(in: CGRect(x: 21, y: 30, width: 14, height: 14))
            c.move(to: CGPoint(x: 31, y: 53)); c.addCurve(to: CGPoint(x: 70, y: 46), control1: CGPoint(x: 38, y: 83), control2: CGPoint(x: 67, y: 80)); c.strokePath()
            c.move(to: CGPoint(x: 57.5, y: 53)); c.addLine(to: CGPoint(x: 70, y: 42)); c.addLine(to: CGPoint(x: 77, y: 57)); c.strokePath(); return true
        }
        im.isTemplate = true; return im
    }()
    private func menu() -> NSMenu {
        let m = NSMenu(); m.delegate = self
        for i in actions { m.addItem(i) }
        m.addItem(.separator())
        m.addItem(sizeSlider())
        for (name, s) in Self.sizes {
            let i = NSMenuItem(title: name, action: #selector(preset(_:)), keyEquivalent: ""); i.target = self; i.tag = Int(s); m.addItem(i)
        }
        m.addItem(.separator())
        let l = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: ""); l.target = self; m.addItem(l)
        let q = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""); q.target = NSApp; m.addItem(q)
        return m
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        slider.maxValue = Double(largest); showSize()
        for i in menu.items {
            if i.action == #selector(preset(_:)) { i.state = abs(CGFloat(i.tag) - diameter) < 1 ? .on : .off }
            if i.action == #selector(toggleLogin) { i.state = SMAppService.mainApp.status == .enabled ? .on : .off }
        }
    }
    private func sizeSlider() -> NSMenuItem {
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 50))
        let title = NSTextField(labelWithString: "Size"); title.font = .menuFont(ofSize: 0); title.frame = NSRect(x: 14, y: 28, width: 100, height: 18)
        sizeLabel = NSTextField(labelWithString: ""); sizeLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        sizeLabel.textColor = .secondaryLabelColor; sizeLabel.alignment = .right; sizeLabel.frame = NSRect(x: 136, y: 28, width: 100, height: 18)
        slider = NSSlider(value: 0, minValue: 120, maxValue: 900, target: self, action: #selector(slide(_:)))
        slider.isContinuous = true; slider.frame = NSRect(x: 12, y: 4, width: 226, height: 22); slider.setAccessibilityLabel("Clock size")
        for v in [title, sizeLabel!, slider!] as [NSView] { box.addSubview(v) }
        let i = NSMenuItem(); i.view = box; return i
    }
    private var diameter: CGFloat { window.frame.width / Self.margin }
    /// As big as the screen allows between the menu bar and the Dock.
    private var largest: CGFloat {
        let f = (window.screen ?? NSScreen.main!).visibleFrame; return min(f.width, f.height) / Self.margin
    }
    private func showSize() { slider.doubleValue = Double(diameter); sizeLabel.stringValue = "\(Int(diameter.rounded())) pt" }
    @objc private func slide(_ s: NSSlider) { resize(to: CGFloat(s.doubleValue).rounded()) }
    @objc private func preset(_ i: NSMenuItem) { resize(to: CGFloat(i.tag)) }

    /// Grows about the watch's centre, but never off the edge of the screen.
    private func resize(to d: CGFloat) {
        let side = (min(d, largest) * Self.margin).rounded(), f = window.frame, v = (window.screen ?? NSScreen.main!).visibleFrame
        let x = min(max(f.midX - side / 2, v.minX), v.maxX - side), y = min(max(f.midY - side / 2, v.minY), v.maxY - side)
        window.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: side, height: side), display: false)
        view.fit(); prefs.set(side, forKey: "size"); windowDidMove(Notification(name: NSWindow.didMoveNotification)); showSize(); tick()
    }

    /// Works the real menu controls and reports what the window did. Restores the owner's settings.
    func selfTest(picture: String) {
        let keep = (prefs.object(forKey: "size"), prefs.object(forKey: "origin"), window.frame); var bad = 0
        func check(_ ok: Bool, _ s: String) { print(ok ? "  ok   " : "  FAIL ", s); if !ok { bad += 1 } }
        let menu = view.menu!; menuNeedsUpdate(menu); let v = window.screen!.visibleFrame.insetBy(dx: -1, dy: -1)
        for d in [120.0, 342, 500, slider.maxValue] {
            slider.doubleValue = d; slider.sendAction(slider.action, to: slider.target)
            let f = window.frame, k = window.backingScaleFactor
            check(abs(diameter - d) <= 1 && f.width == f.height && v.contains(f) && view.bounds.size == f.size && view.metal.drawableSize.width == f.width * k,
                  "slider to \(Int(d)): watch \(Int(diameter.rounded())) pt, sharp and on screen, label \(sizeLabel.stringValue)")
        }
        for i in menu.items where i.action == #selector(preset(_:)) {
            menu.performActionForItem(at: menu.index(of: i)); menuNeedsUpdate(menu)
            check(abs(diameter - CGFloat(i.tag)) <= 1 && i.state == .on && abs(slider.doubleValue - Double(i.tag)) <= 1, "\(i.title): \(i.tag) pt, ticked, slider follows")
        }
        for d in [120.0, 342, 600] {
            resize(to: d); stage.layoutSubtreeIfNeeded(); let r = stage.bounds.width / 2 * 1.402 / 1.46
            let clear = stage.buttons.allSatisfy { b in stage.bounds.contains(b.frame) && hypot(b.frame.midX - stage.bounds.midX, b.frame.midY - stage.bounds.midY) >= r + b.frame.width / 2 }
            stage.reveal(false); let hidden = stage.buttons.allSatisfy { stage.hitTest(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) == nil }
            stage.reveal(true); let there = stage.buttons.allSatisfy { stage.hitTest(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) === $0 }
            check(clear && hidden && there, "at \(Int(d)) pt: buttons \(Int(stage.buttons[0].frame.width)) pt, clear of the watch, clickable only while shown")
        }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        let really = stage.uncovered; stage.uncovered = { true }
        stage.pointer = { CGPoint(x: self.window.frame.maxX - 40, y: self.window.frame.minY + 40) }
        stage.enter(); wait(1); check(stage.isShowing, "buttons stay while the pointer crosses the see-through corner")
        stage.pointer = { CGPoint(x: self.window.frame.maxX + 300, y: self.window.frame.minY) }
        stage.enter(); wait(1); check(!stage.isShowing, "buttons go once the pointer has left")
        stage.pointer = { NSEvent.mouseLocation }; stage.uncovered = really
        check(stage.buttons[0].accessibilityPerformPress() && show != nil, "the date button starts the demonstration")
        check(stage.buttons[0].accessibilityPerformPress() && show == nil, "pressing it again stops it")
        check(stage.subviews.count == 3 && stage.buttons.allSatisfy { $0.toolTip == nil }, "no words appear on hover")
        for (b, title) in zip(stage.buttons, ["Quantième à date sautante", "Set the Moon on My Watch…"]) {
            let i = b.menu?.items ?? []; check(i.count == 1 && i[0].title == title && i[0].target === self && b.menu(for: NSEvent()) === b.menu, "right-click on a button: \(title)")
        }
        check(menu.items.prefix(2).map(\.title) == stage.buttons.map { $0.menu!.items[0].title } && !menu.items.contains { $0.title.contains("True Speed") }, "the watch's own menu lists each once")
        // the overlay as drawn, laid over the dial
        resize(to: 342); stage.reveal(true); RunLoop.main.run(until: Date().addingTimeInterval(0.6)); clock.suspend()
        renderer.use(renderer.bake(Movement(now), samples: 64)); let side = Int(stage.bounds.width * 2), face = renderer.snapshot(Movement(now), size: side)
        let over = stage.buttons
        let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 0.45, green: 0.38, blue: 0.33, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: side, height: side)); c.draw(face, in: CGRect(x: 0, y: 0, width: side, height: side)); c.scaleBy(x: 2, y: 2)
        for o in over { c.saveGState(); c.translateBy(x: o.frame.minX, y: o.frame.minY); o.layer!.render(in: c); c.restoreGState() }
        writePNG(c.makeImage()!, picture.replacingOccurrences(of: ".png", with: "-buttons.png")); clock.resume()

        let box = slider.superview!, rep = box.bitmapImageRepForCachingDisplay(in: box.bounds)!
        box.cacheDisplay(in: box.bounds, to: rep); try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: picture))
        window.setFrame(keep.2, display: false); prefs.set(keep.0, forKey: "size"); prefs.set(keep.1, forKey: "origin"); prefs.synchronize()
        print(bad == 0 ? "all passed" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }

    @objc private func toggleLogin() {
        do { SMAppService.mainApp.status == .enabled ? try SMAppService.mainApp.unregister() : try SMAppService.mainApp.register() }
        catch { NSAlert(error: error).runModal() }
    }
    func windowDidMove(_ n: Notification) { prefs.set(NSStringFromPoint(window.frame.origin), forKey: "origin") }
    func windowDidChangeBackingProperties(_ n: Notification) { view.fit(); tick() }
    func windowDidChangeOcclusionState(_ n: Notification) { tick() }
}

/// A small round button that is only there while the pointer is over the watch.
final class GlassButton: NSView {
    let label: String; private let action: () -> Void, icon = NSImageView()
    private var over = false { didSet { paint() } }
    init(icon image: NSImage, label: String, action: @escaping () -> Void) {
        self.label = label; self.action = action; super.init(frame: .zero)
        wantsLayer = true; layer!.borderWidth = 1; icon.contentTintColor = .white; icon.imageScaling = .scaleProportionallyUpOrDown
        icon.image = image; addSubview(icon)
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(label); paint()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func paint() {
        layer!.backgroundColor = CGColor(srgbRed: 0.07, green: 0.09, blue: 0.15, alpha: over ? 0.92 : 0.68); layer!.borderColor = CGColor(gray: 1, alpha: over ? 0.55 : 0.28)
    }
    override func layout() { super.layout(); layer!.cornerRadius = bounds.width / 2; icon.frame = bounds.insetBy(dx: bounds.width * 0.24, dy: bounds.width * 0.24) }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas()
    }
    override func mouseEntered(with e: NSEvent) { over = true }
    override func mouseExited(with e: NSEvent) { over = false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { action() } }
    override func accessibilityPerformPress() -> Bool { action(); return true }
}

/// The watch, with its two buttons tucked into the empty corners below it.
final class Stage: NSView {
    let clock: ClockView, buttons: [GlassButton]
    private(set) var isShowing = false
    init(clock: ClockView, buttons: [GlassButton]) {
        self.clock = clock; self.buttons = buttons; super.init(frame: clock.frame); wantsLayer = true
        clock.autoresizingMask = [.width, .height]; addSubview(clock)
        for b in buttons { b.alphaValue = 0; addSubview(b) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        // the largest circle that fits between the watch and the corner, up to a comfortable 34 pt
        let half = bounds.width / 2, r = half * 1.402 / 1.46, d = min(34, 2 * (0.4727 * r - 5.8) / 2.414)
        buttons[0].frame = NSRect(x: 2, y: 2, width: d, height: d); buttons[1].frame = NSRect(x: bounds.width - d - 2, y: 2, width: d, height: d)
    }
    func reveal(_ on: Bool) {
        isShowing = on
        NSAnimationContext.runAnimationGroup { c in c.duration = on ? 0.18 : 0.35; buttons.forEach { $0.animator().alphaValue = on ? 1 : 0 } }
    }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas()
    }
    override func mouseEntered(with e: NSEvent) { enter() }
    override func mouseExited(with e: NSEvent) {}

    /// The gap between the watch and a button is see-through, and the system may report an exit there.
    /// So the pointer's position decides, not the exit event.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    lazy var uncovered: () -> Bool = { [weak self] in self?.window?.occlusionState.contains(.visible) ?? false }
    private var watcher: Timer?
    func enter() {
        reveal(true); watcher?.invalidate(); var away = 0
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] t in
            guard let self, let w = self.window else { t.invalidate(); return }
            away = w.frame.contains(self.pointer()) && self.uncovered() ? 0 : away + 1
            if away >= 2 { t.invalidate(); self.reveal(false) }
        }
        watcher = t; RunLoop.main.add(t, forMode: .common)
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        if isShowing, let b = buttons.first(where: { $0.frame.contains(p) }) { return b }
        return clock.hitTest(p)
    }
}

func runDesktopClock(resources: URL, signature: Signature?, offset: TimeInterval, stats: Bool) {
    do {
        let app = NSApplication.shared, d = DesktopClock(renderer: try Renderer(resources: resources, signature: signature), offset: offset, stats: stats)
        app.delegate = d; app.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { app.run() }
    } catch { FileHandle.standardError.write(Data("could not start: \(error)\n".utf8)); exit(1) }
}
