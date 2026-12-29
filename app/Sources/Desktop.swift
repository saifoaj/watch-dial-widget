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

/// What the watch sits on. The tiles are as wide, and as round at the corners, as Apple's desktop widgets.
enum Tile: String, CaseIterable { case midnight = "Midnight", glass = "Glass", black = "Black", none = "None" }

final class Backdrop: NSView {
    static let corner: CGFloat = 28          // measured from the weather widget on macOS 26
    let clock: ClockView
    private var plate: NSView?, shade = NSView(), drop = CALayer()
    var tile = Tile.none { didSet { if tile != oldValue { build() } } }
    init(clock: ClockView) {
        self.clock = clock; super.init(frame: clock.frame); wantsLayer = true
        shade.wantsLayer = true; shade.layer!.masksToBounds = true; shade.layer!.cornerRadius = Self.corner; shade.layer!.cornerCurve = .continuous
        drop.shadowOpacity = 0.5; drop.shadowRadius = 7; drop.shadowOffset = CGSize(width: 0, height: -5); shade.layer!.addSublayer(drop)
        addSubview(shade); addSubview(clock); shade.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        plate?.removeFromSuperview(); plate = nil; shade.isHidden = tile == .none
        switch tile {
        case .none: break
        case .glass:
            if #available(macOS 26.0, *) { let g = NSGlassEffectView(); g.cornerRadius = Self.corner; plate = g } else {
                let v = NSVisualEffectView(); v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active
                v.wantsLayer = true; v.layer!.cornerRadius = Self.corner; v.layer!.masksToBounds = true; plate = v
            }
        case .midnight, .black:
            let v = NSView(), g = CAGradientLayer(); g.startPoint = CGPoint(x: 0.5, y: 1); g.endPoint = CGPoint(x: 0.5, y: 0)
            g.colors = tile == .midnight ? [Ground.cg(Ground.top), Ground.cg(Ground.bottom)] : [CGColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1), CGColor(srgbRed: 0.05, green: 0.05, blue: 0.06, alpha: 1)]
            g.cornerRadius = Self.corner; g.cornerCurve = .continuous; g.borderWidth = 0.5; g.borderColor = CGColor(gray: 1, alpha: 0.12)
            v.layer = g; v.wantsLayer = true; plate = v
        }
        if let plate { addSubview(plate, positioned: .below, relativeTo: shade) }
        arrange()
    }
    func arrange() {
        plate?.frame = bounds; shade.frame = bounds
        // whole pixels on every side, or the watch would be drawn slightly soft
        let k = window?.backingScaleFactor ?? 2, inset = tile == .none ? 0 : (bounds.width * (1 - Ground.watch * DesktopClock.margin) / 2 * k).rounded() / k
        clock.frame = bounds.insetBy(dx: inset, dy: inset); clock.fit(); let side = clock.frame.width
        let r = side / DesktopClock.margin
        CATransaction.begin(); CATransaction.setDisableActions(true)
        drop.shadowPath = CGPath(ellipseIn: CGRect(x: bounds.midX - r / 2, y: bounds.midY - r / 2, width: r, height: r), transform: nil); CATransaction.commit()
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); arrange() }
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview); if let c = clock.hitTest(p) { return c }
        return tile != .none && CGPath(roundedRect: bounds, cornerWidth: min(Self.corner, bounds.width / 2), cornerHeight: min(Self.corner, bounds.width / 2), transform: nil).contains(p) ? self : nil
    }
    /// The layers as drawn, without the glass, which only the screen can show.
    func picture(face: CGImage, scale: CGFloat) -> CGImage {
        let w = Int(bounds.width * scale), c = CGContext(data: nil, width: w, height: w, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: scale, y: scale); if tile != .glass { plate?.layer?.render(in: c) }; if tile != .none { shade.layer!.render(in: c) }; c.draw(face, in: clock.frame); return c.makeImage()!
    }
}

final class DesktopClock: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let renderer: Renderer
    private var window: NSWindow!, view: ClockView!, backdrop: Backdrop!, guide: GuideWindow?
    private var show: (demo: Quantieme, start: CFTimeInterval)?
    private let clock = DispatchSource.makeTimerSource(queue: .main)
    private let bakery = DispatchQueue(label: "bake", qos: .userInitiated)
    private var baked = "", baking = false
    private var shownDate: Double, jump: (from: Double, to: Double, start: CFTimeInterval)?
    private(set) var slider: NSSlider!, sizeLabel: NSTextField!
    private let prefs = UserDefaults.standard
    /// Sizes are what is seen: the width of the tile or, without one, of the watch, whose window is a little larger for its shadow.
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
        let tile = prefs.string(forKey: "tile").flatMap(Tile.init) ?? .midnight, before = prefs.object(forKey: "size") as? CGFloat ?? 460
        let side = (prefs.string(forKey: "tile") == nil ? before / Self.margin * scale(tile) : before).rounded()
        let screen = NSScreen.main!.visibleFrame
        var origin = CGPoint(x: screen.maxX - side - 24, y: screen.maxY - side - 24)
        if let s = prefs.string(forKey: "origin") { origin = NSPointFromString(s); origin.x += ((before - side) / 2).rounded(); origin.y += ((before - side) / 2).rounded() }
        window = NSWindow(contentRect: NSRect(origin: origin, size: CGSize(width: side, height: side)), styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.isMovableByWindowBackground = true; window.isReleasedWhenClosed = false; window.delegate = self
        if !NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) { window.setFrameOrigin(CGPoint(x: screen.maxX - side - 24, y: screen.maxY - side - 24)) }

        view = ClockView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        view.metal.device = renderer.device; view.metal.pixelFormat = .bgra8Unorm
        view.metal.isOpaque = false; view.metal.framebufferOnly = true; view.metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        backdrop = Backdrop(clock: view); backdrop.menu = menu(); view.menu = backdrop.menu; backdrop.tile = tile
        window.contentView = backdrop; backdrop.arrange()
        prefs.set(side, forKey: "size"); prefs.set(tile.rawValue, forKey: "tile"); prefs.set(NSStringFromPoint(window.frame.origin), forKey: "origin")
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

    /// The demonstration and the moon guide.
    private var actions: [NSMenuItem] {
        [("Quantième à date sautante", "Plays the leap from the 15th to the 16th", #selector(playJump)),
         ("Set the Moon on My Watch…", "Step by step, with the number of presses", #selector(openGuide))].map { title, note, action in
            let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self
            if #available(macOS 14.4, *) { i.subtitle = note }
            return i
        }
    }
    private func menu() -> NSMenu {
        let m = NSMenu(); m.delegate = self
        for i in actions { m.addItem(i) }
        m.addItem(.separator())
        m.addItem(sizeSlider())
        for (name, s) in Self.sizes {
            let i = NSMenuItem(title: name, action: #selector(preset(_:)), keyEquivalent: ""); i.target = self; i.tag = Int(s); m.addItem(i)
        }
        m.addItem(.separator())
        let b = NSMenuItem(title: "Background", action: nil, keyEquivalent: ""); b.submenu = NSMenu(); m.addItem(b)
        for t in Tile.allCases { let i = NSMenuItem(title: t.rawValue, action: #selector(lay(_:)), keyEquivalent: ""); i.target = self; b.submenu!.addItem(i) }
        let l = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: ""); l.target = self; m.addItem(l)
        let q = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""); q.target = NSApp; m.addItem(q)
        return m
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        slider.maxValue = Double(largest); showSize()
        for i in menu.items {
            if i.action == #selector(preset(_:)) { i.state = abs(CGFloat(i.tag) - diameter) < 1 ? .on : .off }
            i.submenu?.items.forEach { $0.state = $0.title == backdrop.tile.rawValue ? .on : .off }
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
    private func scale(_ t: Tile) -> CGFloat { t == .none ? Self.margin : 1 }
    private var diameter: CGFloat { window.frame.width / scale(backdrop.tile) }
    /// As big as the screen allows between the menu bar and the Dock.
    private var largest: CGFloat {
        let f = (window.screen ?? NSScreen.main!).visibleFrame; return min(f.width, f.height) / scale(backdrop.tile)
    }
    private func showSize() { slider.doubleValue = Double(diameter); sizeLabel.stringValue = "\(Int(diameter.rounded())) pt" }
    @objc private func slide(_ s: NSSlider) { resize(to: CGFloat(s.doubleValue).rounded()) }
    @objc private func preset(_ i: NSMenuItem) { resize(to: CGFloat(i.tag)) }
    @objc private func lay(_ i: NSMenuItem) { let d = diameter; backdrop.tile = Tile(rawValue: i.title)!; resize(to: d) }

    /// Grows about the watch's centre, but never off the edge of the screen.
    private func resize(to d: CGFloat) {
        let side = (min(d, largest) * scale(backdrop.tile)).rounded(), f = window.frame, v = (window.screen ?? NSScreen.main!).visibleFrame
        let x = min(max(f.midX - side / 2, v.minX), v.maxX - side), y = min(max(f.midY - side / 2, v.minY), v.maxY - side)
        window.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: side, height: side), display: false)
        backdrop.arrange(); prefs.set(side, forKey: "size"); prefs.set(backdrop.tile.rawValue, forKey: "tile"); windowDidMove(Notification(name: NSWindow.didMoveNotification)); showSize(); tick()
    }

    /// Works the real menu controls and reports what the window did. Restores the owner's settings.
    func selfTest(picture: String) {
        let keep = (prefs.object(forKey: "size"), prefs.object(forKey: "origin"), window.frame, prefs.object(forKey: "tile")); var bad = 0
        func check(_ ok: Bool, _ s: String) { print(ok ? "  ok   " : "  FAIL ", s); if !ok { bad += 1 } }
        let menu = view.menu!; menuNeedsUpdate(menu); let v = window.screen!.visibleFrame.insetBy(dx: -1, dy: -1)
        for d in [120.0, 342, 500, slider.maxValue] {
            slider.doubleValue = d; slider.sendAction(slider.action, to: slider.target)
            let f = window.frame, k = window.backingScaleFactor
            check(abs(diameter - d) <= 1 && f.width == f.height && v.contains(f) && abs(view.metal.drawableSize.width - view.frame.width * k) < 0.01,
                  "slider to \(Int(d)): watch \(Int(diameter.rounded())) pt, sharp and on screen, label \(sizeLabel.stringValue)")
        }
        for i in menu.items where i.action == #selector(preset(_:)) {
            menu.performActionForItem(at: menu.index(of: i)); menuNeedsUpdate(menu)
            check(abs(diameter - CGFloat(i.tag)) <= 1 && i.state == .on && abs(slider.doubleValue - Double(i.tag)) <= 1, "\(i.title): \(i.tag) pt, ticked, slider follows")
        }
        let choices = menu.items.first { $0.title == "Background" }!.submenu!
        for (n, t) in Tile.allCases.enumerated() {
            resize(to: 342); let was = window.frame; choices.performActionForItem(at: n); menuNeedsUpdate(menu); let f = window.frame, edge = CGPoint(x: f.width - 9, y: 9)
            let corner = CGPoint(x: f.width * 0.1, y: f.width * 0.1), hit = backdrop.hitTest(corner), watch = view.frame.width / Self.margin
            check(abs(diameter - 342) <= 1 && abs(f.midX - was.midX) <= 1 && abs(f.midY - was.midY) <= 1 && choices.items.filter { $0.state == .on }.map(\.title) == [t.rawValue]
                  && (t == .none ? hit == nil && abs(watch - 342) < 1 : hit === backdrop && hit!.menu === menu && abs(watch - 310) < 1) && backdrop.hitTest(CGPoint(x: 2, y: 2)) == nil && (edge.x > 0),
                  "\(t.rawValue): 342 pt wide, watch \(Int(watch.rounded())) pt, same centre, ticked, draggable from \(t == .none ? "the watch only" : "the whole tile")")
            clock.suspend(); if renderer.base == nil || n == 0 { renderer.use(renderer.bake(Movement(now), samples: 128)) }
            writePNG(backdrop.picture(face: renderer.snapshot(Movement(now), size: Int(view.frame.width * 3)), scale: 3), picture.replacingOccurrences(of: ".png", with: "-\(t.rawValue).png")); clock.resume()
        }
        check(view.subviews.isEmpty && view.trackingAreas.isEmpty && view.toolTip == nil, "nothing appears on hover")
        check(menu.items.prefix(2).map(\.title) == ["Quantième à date sautante", "Set the Moon on My Watch…"], "right-click offers the demonstration and the moon guide")
        menu.performActionForItem(at: 0); check(show != nil, "the first starts the demonstration")
        menu.performActionForItem(at: 0); check(show == nil, "choosing it again stops it")
        check(menu.items[1].action == #selector(openGuide) && menu.items[1].target === self, "the second opens the moon guide")

        let box = slider.superview!, rep = box.bitmapImageRepForCachingDisplay(in: box.bounds)!
        box.cacheDisplay(in: box.bounds, to: rep); try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: picture))
        window.setFrame(keep.2, display: false); prefs.set(keep.0, forKey: "size"); prefs.set(keep.1, forKey: "origin"); prefs.set(keep.3, forKey: "tile"); prefs.synchronize()
        print(bad == 0 ? "all passed" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }

    @objc private func toggleLogin() {
        do { SMAppService.mainApp.status == .enabled ? try SMAppService.mainApp.unregister() : try SMAppService.mainApp.register() }
        catch { NSAlert(error: error).runModal() }
    }
    func windowDidMove(_ n: Notification) { prefs.set(NSStringFromPoint(window.frame.origin), forKey: "origin") }
    func windowDidChangeBackingProperties(_ n: Notification) { backdrop.arrange(); tick() }
    func windowDidChangeOcclusionState(_ n: Notification) { tick() }
}

func runDesktopClock(resources: URL, signature: Signature?, offset: TimeInterval, stats: Bool) {
    do {
        let app = NSApplication.shared, d = DesktopClock(renderer: try Renderer(resources: resources, signature: signature), offset: offset, stats: stats)
        app.delegate = d; app.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { app.run() }
    } catch { FileHandle.standardError.write(Data("could not start: \(error)\n".utf8)); exit(1) }
}
