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

/// How the watch sits on the desktop: on its strap, by itself, or on a tile as wide, and as round at the corners, as Apple's widgets.
enum Tile: String, CaseIterable {
    case strap = "On Its Strap", none = "Watch Only", midnight = "Midnight Tile", glass = "Glass Tile", black = "Black Tile"
    /// No plate behind it: the watch itself is the widget.
    var bare: Bool { self == .strap || self == .none }
}

/// The lugs, crown and strap, running from edge to edge of the screen under the watch. Drawn once, moves with the watch, ignores the mouse.
final class StrapWindow: NSWindow {
    private let view = ClockView(frame: .zero), renderer: Renderer
    private var front: (light: MTLTexture, strap: Strap)?, rear: (light: MTLTexture, strap: Strap, sun: MTLTexture?, side: Float)?, rect = SIMD4<Float>(), wide = 0
    /// Lying on its face, so that the lugs and strap are seen from behind; and while it is on its way over, which `turn` draws.
    var behind = false, turning = false
    var worn: Strap? { behind ? rear?.strap : front?.strap }
    init(renderer: Renderer) {
        self.renderer = renderer
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; ignoresMouseEvents = true; isReleasedWhenClosed = false
        view.metal.device = renderer.device; view.metal.pixelFormat = .bgra8Unorm; view.metal.isOpaque = false; view.metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB); contentView = view
    }
    /// `middle` is the dial's centre on screen and `unit` a dial unit, both in points.
    func fit(middle: CGPoint, unit: CGFloat, screen: NSScreen) {
        let k = screen.backingScaleFactor, w = (3.5 * unit).rounded(.up), h = screen.frame.height * 2          // reaches both edges wherever the watch is
        setFrame(NSRect(x: ((middle.x - w / 2) * k).rounded() / k, y: ((middle.y - h / 2) * k).rounded() / k, width: w, height: h), display: false)
        view.metal.contentsScale = k; view.metal.drawableSize = CGSize(width: w * k, height: h * k)
        wide = min(2400, max(500, Int(3.5 * unit * k))); ready(behind: behind)
        rect = SIMD4(Float((frame.midX - middle.x) / unit), Float((middle.y - frame.midY) / unit), Float(w / 2 / unit), Float(h / 2 / unit)); paint()
    }
    /// Lights that side of the body, if it has not been already.
    private func ready(behind: Bool) {
        if behind { if rear?.light.width != wide || rear?.strap != renderer.strap { rear = (renderer.bakeBody(width: wide, piece: .behind), renderer.strap, nil, 0) } }
        else if front?.light.width != wide || front?.strap != renderer.strap { front = (renderer.bakeBody(width: wide), renderer.strap) }
    }
    /// The low sun on the strap from behind; slow.
    func sunBehind(_ side: Float) -> (MTLTexture, Strap, Float) { let s = renderer.strap; return (renderer.bakeBody(width: 1100, sunFrom: side, strap: s, piece: .behind), s, side) }
    func use(_ s: (MTLTexture, Strap, Float)) { ready(behind: true); if rear!.strap == s.1 { rear!.sun = s.0; rear!.side = s.2; paint() } }
    /// Both sides are lit before the first frame, so that none is late.
    func prepare() { ready(behind: true); ready(behind: false) }
    /// One frame of the whole watch turning over.
    func turn(_ m: Movement, date: Double, _ b: Renderer.Back, _ at: Renderer.Beating, angle: (Double, Double), disc: Int) {
        guard let front, let rear, let d = view.metal.nextDrawable() else { return }
        renderer.drawTurn(m, date: date, b, at, Renderer.Sides(front: front.light, frontSun: renderer.sunBody, behind: rear.light, behindSun: rear.side == renderer.light.side ? rear.sun : nil), angle: angle, disc: disc, to: d.texture, present: d, rect: rect)
    }
    /// Draws it anew. While a strap is being changed only the change draws, frame by frame, or its last frame could pass unnoticed and it would never be over.
    func paint() { if change == nil { draw() } }
    private func draw() {
        if turning { return }
        if behind { if let rear, let d = view.metal.nextDrawable() { renderer.drawBody(rear.light, behind: true, sun: rear.side == renderer.light.side ? rear.sun : nil, to: d.texture, present: d, rect: rect) }; return }
        if let c = change, let now = c.film.at(CACurrentMediaTime() - c.start) {
            let x = now.next ? c.new : c.old; if let d = view.metal.nextDrawable() { renderer.drawSwap(x.1, x.0, now, to: d.texture, present: d, rect: rect); frames += 1 }
        } else if let front, let d = view.metal.nextDrawable() { change = nil; renderer.drawBody(front.light, to: d.texture, present: d, rect: rect) }
    }

    // MARK: changing the strap in view

    private var change: (film: StrapChange, old: (Strap, Renderer.Pieces), new: (Strap, Renderer.Pieces), start: CFTimeInterval)?, order = 0
    private(set) var changing = false, frames = 0
    /// Lights both straps in pieces on `queue`, then plays the change from `start`. `begun` is told the new strap's share of the low sun.
    func change(to s: Strap, start: CFTimeInterval, sunFrom side: Float?, on queue: DispatchQueue, begun: @escaping (MTLTexture?) -> Void) {
        guard let body = front?.light, let old = front?.strap, let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? screen else { return }
        order += 1; changing = true; frames = 0; let mine = order, wide = body.width, unit = CGFloat(rect.z) > 0 ? frame.width / 2 / CGFloat(rect.z) : 1, middle = frame.midY + CGFloat(rect.y) * unit
        let film = StrapChange(reach: Double(max(screen.frame.maxY - middle, middle - screen.frame.minY) / unit) - 1.2)
        queue.async { [self] in
            let a = renderer.pieces(width: wide, strap: old, sunFrom: side), b = renderer.pieces(width: wide, strap: s, sunFrom: side, casing: (a.casing, a.casingSun))
            DispatchQueue.main.async { [self] in guard mine == order else { return }; change = (film, (old, a), (s, b), max(start, CACurrentMediaTime())); if self.front?.light.width == wide { self.front = (b.whole, s) }; begun(b.wholeSun) }
        }
    }
    /// Draws the next frame of the change; false once it is over.
    func turn() -> Bool { if change != nil { draw(); if change == nil { changing = false } }; return changing }
    func finish() { order += 1; change = nil; changing = false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

/// Lies unseen over the crown and feels for the pointer: press to pull it out, drag up or down, or scroll, to turn it.
final class CrownWindow: NSWindow {
    var pull: () -> Void = {}, turn: (Double, Double) -> Void = { _, _ in }, drop: () -> Void = {}
    private final class Grip: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        private var last = (y: 0.0, t: 0.0), scrolls = 0
        private var crown: CrownWindow? { window as? CrownWindow }
        private func height(_ e: NSEvent) -> Double { window!.convertPoint(toScreen: e.locationInWindow).y }
        override func mouseDown(with e: NSEvent) { last = (height(e), e.timestamp); crown?.pull() }
        override func mouseDragged(with e: NSEvent) { let y = height(e); crown?.turn(y - last.y, e.timestamp - last.t); last = (y, e.timestamp) }
        override func mouseUp(with e: NSEvent) { crown?.drop() }
        override func scrollWheel(with e: NSEvent) {
            guard e.scrollingDeltaY != 0 else { return }
            let dt = min(0.1, e.timestamp - last.t); last.t = e.timestamp; crown?.pull()
            crown?.turn((e.isDirectionInvertedFromDevice ? -1 : 1) * e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 9), dt); scrolls += 1; let mine = scrolls
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { if self.scrolls == mine { self.crown?.drop() } }
        }
    }
    init(menu: NSMenu) {
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; isReleasedWhenClosed = false; ignoresMouseEvents = false; contentView = Grip(); contentView!.menu = menu
    }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

/// The whole screen, for as long as the show lasts.
final class StageWindow: NSPanel {
    let blur = NSVisualEffectView(), view = ClockView(frame: .zero), body: MTLTexture, fine: MTLTexture
    var skip: () -> Void = {}
    private var others: [NSWindow] = []
    init(screen: NSScreen, renderer: Renderer) {
        body = renderer.bakeBody(); fine = renderer.bakeCloseUp()
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; isReleasedWhenClosed = false; level = .screenSaver; hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]; appearance = NSAppearance(named: .darkAqua)
        let all = NSRect(origin: .zero, size: screen.frame.size), box = NSView(frame: all); box.wantsLayer = true
        blur.frame = all; blur.material = .fullScreenUI; blur.blendingMode = .behindWindow; blur.state = .active; blur.alphaValue = 0
        view.frame = all; view.metal.device = renderer.device; view.metal.pixelFormat = .bgra8Unorm; view.metal.isOpaque = false; view.metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.metal.contentsScale = screen.backingScaleFactor; view.metal.drawableSize = CGSize(width: all.width * screen.backingScaleFactor, height: all.height * screen.backingScaleFactor)
        box.addSubview(blur); box.addSubview(view); contentView = box; setFrame(screen.frame, display: false)
        for s in NSScreen.screens where s != screen {
            let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false); w.setFrame(s.frame, display: false)
            w.backgroundColor = .black; w.alphaValue = 0; w.level = level; w.collectionBehavior = collectionBehavior; w.isReleasedWhenClosed = false; w.ignoresMouseEvents = true; others.append(w)
        }
    }
    func open() { others.forEach { $0.orderFrontRegardless() }; orderFrontRegardless(); makeKey(); NSCursor.setHiddenUntilMouseMoves(true) }
    func shade(_ s: Scene) { blur.alphaValue = s.blur; others.forEach { $0.alphaValue = s.dim } }
    func shut() { others.forEach { $0.orderOut(nil) }; orderOut(nil) }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .leftMouseDown || e.type == .rightMouseDown || (e.type == .keyDown && e.keyCode == 53) { skip() } else if e.type != .keyDown { super.sendEvent(e) }
    }
}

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
        plate?.removeFromSuperview(); plate = nil; shade.isHidden = tile.bare
        switch tile {
        case .strap, .none: break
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
        let k = window?.backingScaleFactor ?? 2, inset = tile.bare ? 0 : (bounds.width * (1 - Ground.watch * DesktopClock.margin) / 2 * k).rounded() / k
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
        return !tile.bare && CGPath(roundedRect: bounds, cornerWidth: min(Self.corner, bounds.width / 2), cornerHeight: min(Self.corner, bounds.width / 2), transform: nil).contains(p) ? self : nil
    }
    func shadow(_ hidden: Bool) { drop.isHidden = hidden }
    /// The watch's shadow on its tile narrows as it turns.
    func squeeze(_ k: CGFloat) {
        CATransaction.begin(); CATransaction.setDisableActions(true); let x = bounds.midX
        drop.transform = k == 1 ? CATransform3DIdentity : CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(x, 0, 0), k, 1, 1), -x, 0, 0); CATransaction.commit()
    }
    /// The layers as drawn, without the glass, which only the screen can show.
    func picture(face: CGImage, scale: CGFloat) -> CGImage {
        let w = Int(bounds.width * scale), c = CGContext(data: nil, width: w, height: w, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: scale, y: scale); if tile != .glass { plate?.layer?.render(in: c) }; if !tile.bare { shade.layer!.render(in: c) }; c.draw(face, in: clock.frame); return c.makeImage()!
    }
}

final class DesktopClock: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let renderer: Renderer
    private var window: NSWindow!, view: ClockView!, backdrop: Backdrop!, guide: GuideWindow?
    private(set) var show: (film: Show, start: CFTimeInterval)?
    private var stage: StageWindow?, strap: StrapWindow?
    private let player = Player()
    private let clock = DispatchSource.makeTimerSource(queue: .main)
    private let bakery = DispatchQueue(label: "bake", qos: .userInitiated)
    private var baked = "", baking = false
    private var shownDate: Double, jump: (from: Double, to: Double, start: CFTimeInterval)?
    private(set) var slider: NSSlider!, sizeLabel: NSTextField!
    /// Tests have settings of their own, so that they never touch the owner's.
    private let prefs = args.contains("--quiet") || args.contains("--menu-test") ? UserDefaults(suiteName: "local.dial.clock.tests")! : .standard
    /// Sizes are what is seen: the width of the tile or, without one, of the watch, whose window is a little larger for its shadow.
    /// Small and Medium match the widths of Apple's small and medium desktop widgets.
    static let sizes: [(String, CGFloat)] = [("Small", 164), ("Medium", 342), ("Large", 442), ("Extra Large", 600)]
    static let margin: CGFloat = 1.46 / 1.402

    /// Testing aids: start the watch at another moment, and log what is actually drawn.
    private var offset: TimeInterval; private let stats: Bool
    private var frames = 0, lastLog = CACurrentMediaTime(), drawn = Set<String>()
    private var now: Date { Date().addingTimeInterval(offset) }

    init(renderer: Renderer, offset: TimeInterval, stats: Bool) {
        self.renderer = renderer; self.offset = offset; self.stats = stats
        shownDate = Movement(Date().addingTimeInterval(offset)).date
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let tile = prefs.string(forKey: "tile").flatMap(Tile.init) ?? .strap, before = prefs.object(forKey: "size") as? CGFloat ?? 460
        let side = before.rounded(); worn = Strap.day(now); wanted = strapOfTheDay; renderer.strap = wanted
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
        dress()
        NotificationCenter.default.addObserver(self, selector: #selector(dress), name: NSApplication.didChangeScreenParametersNotification, object: nil)

        for name in [NSNotification.Name.NSSystemClockDidChange, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(tick), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(tick), name: NSWorkspace.didWakeNotification, object: nil)
        clock.setEventHandler { [weak self] in guard let self else { return }; if self.link == nil || CACurrentMediaTime() - self.lastTick > 0.1 { self.tick() } }
        let mouse: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: mouse) { [weak self] _ in self?.follow() } as Any, NSEvent.addLocalMonitorForEvents(matching: mouse) { [weak self] e in self?.follow(); return e } as Any]
        beat(); clock.resume(); tick()
        if quiet {          // a sleeping screen gives no signal to draw by; tests go on without it
            let t = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in if let self, self.link != nil, CACurrentMediaTime() - self.lastTick > 0.020 || self.asleep { self.asleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0; self.tick() } }; RunLoop.main.add(t, forMode: .common)
        }
        if let p = option("--menu-test") { selfTest(picture: p) }
        if args.contains("--sway") { drawAnyway = true; Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in let t = CACurrentMediaTime(); self.aim(SIMD2(Float(sin(t * 2)), Float(cos(t * 1.7))) * 0.13) } }
        if args.contains("--try-straps") {       // for tests: hurries through the straps twice, over and over what is still being traced
            for i in 0..<13 { DispatchQueue.main.asyncAfter(deadline: .now() + 14 + Double(i) * 0.23) { let j = NSMenuItem(); j.title = Strap.allCases[(i + 1) % 7].rawValue; self.wear(j) } }
        }
        if args.contains("--tour") { drawAnyway = true; DispatchQueue.main.asyncAfter(deadline: .now() + 9) { self.demonstrateCrown() } }
        if args.contains("--over") { drawAnyway = true; for t in [6.0, 11] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { self.turnOver() } } }
        if args.contains("--play") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.playJump() } }
    }

    /// Fits the strap to the watch, or takes it off.
    @objc private func dress() {
        guard backdrop.tile == .strap, let screen = window.screen ?? NSScreen.main else { for s in [strap, crown].compactMap({ $0 }) { window.removeChildWindow(s); s.orderOut(nil) }; strap = nil; crown = nil; renderer.alone = true; return }; renderer.alone = false
        let s = strap ?? StrapWindow(renderer: renderer), f = window.frame; if flip == nil { s.behind = over }
        s.fit(middle: CGPoint(x: f.midX, y: f.midY), unit: diameter / 2.804, screen: screen)
        if strap == nil { s.level = window.level; s.collectionBehavior = window.collectionBehavior; window.addChildWindow(s, ordered: .below); strap = s }
        let u = diameter / 2.804, c = crown ?? CrownWindow(menu: view.menu!); c.setFrame(NSRect(x: f.midX + 1.385 * u, y: f.midY - 0.31 * u, width: 0.36 * u, height: 0.54 * u), display: false)
        if crown == nil { c.pull = { [weak self] in self?.pullCrown() }; c.turn = { [weak self] d, t in self?.turnCrown(d, t) }; c.drop = { [weak self] in self?.dropCrown() }; c.level = window.level; c.collectionBehavior = window.collectionBehavior; window.addChildWindow(c, ordered: .above); crown = c }
        c.ignoresMouseEvents = over || flip != nil
    }

    // MARK: the back of the watch

    /// Lying on its face; the movement as lit; the turn under way, how many frames it has had and how many since it came to rest.
    private(set) var over = false
    private var back: Renderer.Back?, flip: (film: Flip, start: CFTimeInterval, frames: Int, landed: Int, then: () -> Void)?, getting = false, rotor = Rotor(), moving = (at: CGPoint.zero, speed: SIMD2<Double>.zero, push: SIMD2<Double>.zero)
    @objc private func turnOver() { turn() }
    /// The movement takes half a second to light, so that starts when the menu opens. What nobody turned over to see is dropped again.
    private func warm() {
        guard back == nil, !getting, renderer.base != nil else { return }; getting = true
        bakery.async { [self] in let b = renderer.bakeBack(samples: 48); DispatchQueue.main.async { self.getting = false; if self.back == nil { self.back = b }; self.cool(after: 60) } }
    }
    private func cool(after s: Double) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { if !self.over, self.flip == nil, self.awaiting == nil { self.back = nil; self.bakery.async { self.renderer.forgetRelief() } } } }
    private var awaiting: (() -> Void)?
    /// Turns the watch over, or back, and then does `then`.
    private func turn(then: @escaping () -> Void = {}) {
        guard show == nil, renderer.base != nil, flip == nil, awaiting == nil else { return }
        if travel != nil { arrive() }; jump = nil; settle(); let low = renderer.light.sunny && !over ? renderer.light.side : nil, w = strap; awaiting = then; warm()
        bakery.async { [self] in          // after whatever is being lit just now
            let sun = low.map { (renderer.bakeBack(samples: 48, sunFrom: $0).light, w?.sunBehind($0)) }
            DispatchQueue.main.async { DispatchQueue.main.async { [self] in
                guard let then = awaiting, back != nil else { awaiting = nil; return }; awaiting = nil
                if let sun, let low { back!.sun = sun.0; back!.side = low; if let s = sun.1 { strap?.use(s) } }
                level(); strap?.prepare(); flip = (Flip(toBack: !over), CACurrentMediaTime(), 0, 0, then); strap?.turning = true; crown?.ignoresMouseEvents = true; if !over { rotor = Rotor() }; moving = (window.frame.origin, .zero, .zero); pace = []
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { land() } else { if on(.sound), !quiet { let pan = pan; player.play(start: flip!.start) { Soundtrack(turning: pan) } }; smooth(true); hurry() }
            } }
        }
    }
    /// Comes to rest at once on whichever side it was turning to.
    private func land() {
        guard let f = flip else { return }
        flip = nil; over = f.film.toBack; strap?.behind = over; strap?.turning = false; crown?.ignoresMouseEvents = over; backdrop.squeeze(1); lastDrawn = nil; shownDate = Movement(now).date; strap?.paint(); hurry(); lit = 0
        if stats, pace.count > 2 { let g = zip(pace, pace.dropFirst()).map { $1 - $0 }; print(String(format: "turned %@: %d frames in %.2f s, %d gaps over 12 ms, longest %.1f ms", over ? "over" : "back", pace.count, pace.last! - pace[0], g.filter { $0 > 0.012 }.count, g.max()! * 1000)); pace = []; fflush(stdout) }
        if over { bakery.asyncAfter(deadline: .now() + 0.3) { [self] in let b = renderer.bakeBack(samples: 320, gently: true); renderer.forgetRelief(); DispatchQueue.main.async { if let was = self.back { self.back = b; self.back!.sun = was.sun; self.back!.side = was.side } } } } else { cool(after: 30) }
        if wanted != renderer.strap { over ? settle() : exchange(sound: false) }              // picked while it was on its way
        f.then()
    }
    /// The balance goes by sixty times a second; a turn is drawn as often as the screen can.
    private func hurry() { link?.preferredFrameRateRange = over && flip == nil && grip == nil && sway.level ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60) : CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120) }
    /// How the movement stands. The rotor hangs from the lean of the watch, and lags behind when the watch is dragged about.
    private func beating(_ dt: Double) -> Renderer.Beating {
        let p = window.frame.origin, step = max(dt, 0.002), v = SIMD2(Double(p.x - moving.at.x), Double(moving.at.y - p.y)) / step, was = moving.speed, k = 1 - exp(-step / 0.030)
        moving.speed += (v - was) * k; moving.push += ((moving.speed - was) / step / 2600 - moving.push) * k; moving.at = p; let limit = SIMD2(repeating: 1.6), push = moving.push.clamped(lowerBound: -limit, upperBound: limit)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { rotor = Rotor() } else { rotor.step(dt, leanX: Double(renderer.lean.x), leanY: Double(renderer.lean.y), pushX: dt < 0.1 ? push.x : 0, pushY: dt < 0.1 ? push.y : 0) }
        var b = Renderer.Beating(); let open = min(dt, 1 / 30.0) / 2, w = Balance.at(now.timeIntervalSince1970.truncatingRemainder(dividingBy: 3600), open: open)
        b.rotor = Float(rotor.angle); b.blur = Float(abs(rotor.speed) * open); b.balance = Float(w.angle); b.swing = Float(w.sweep); b.wheel = Float(rotor.wound.truncatingRemainder(dividingBy: 2 * .pi)); return b
    }
    private func drawBack(_ at: Renderer.Beating) { if let back, let d = view.metal.nextDrawable() { renderer.drawBack(back, at, to: d.texture, present: d) } }
    /// A frame of the watch on its way over. On its strap it is drawn by the strap's window, which takes it over from the dial's, and hands it back, while it stands still.
    private func drawFlip(_ m: Movement, _ time: Double, _ dt: Double) {
        guard var f = flip, let back else { return }
        let t = time - f.start, end = Flip.length + 2 * Flip.hold, a = f.film.angle(at: t) ?? (f.film.toBack ? .pi : 0), next = f.film.angle(at: t + 1 / 240.0) ?? a, still = t < Flip.hold || t >= end - Flip.hold
        if t > Flip.hold { rotor.kick((next - a) * 240 * dt * (f.film.toBack ? -2.2 : 2.2)) }
        let at = beating(dt), disc = Int(view.metal.drawableSize.width), angle = (a, still ? a : next); f.frames += 1; if t >= end { f.landed += 1 }; flip = f; if stats { pace.append(time) }
        if let strap {
            strap.turn(m, date: shownDate, back, at, angle: angle, disc: disc)
            if t >= end { f.film.toBack ? drawBack(at) : drawFace(m) } else if f.frames <= 3 { over ? drawBack(at) : drawFace(m) } else if t > Flip.hold * 0.8, let d = view.metal.nextDrawable() { renderer.blank(d) }
        } else if let d = view.metal.nextDrawable() {
            renderer.drawTurn(m, date: shownDate, back, at, Renderer.Sides(), angle: angle, disc: disc, to: d.texture, present: d); if !backdrop.tile.bare { backdrop.squeeze(max(0.27, abs(cos(a)))) }
        }
        if f.landed > 3 { land() }
    }
    private func drawFace(_ m: Movement) { if let d = view.metal.nextDrawable() { renderer.draw(m, date: shownDate, to: d.texture, present: d) } }

    // MARK: the crown

    private var crown: CrownWindow?, travel: Travel?, tour: CFTimeInterval?, was: (light: Daylight, dial: MTLTexture?, body: MTLTexture?)?, lastShown: Date?, clicks = (rib: 0, at: 0.0, day: 0)
    /// Traced as they are needed: what each part of the calendar can say, and the dial and body under the morning and the evening sun.
    private var parts = [String: MTLTexture](), laid = [String](), tracing = false, suns = [Float: (MTLTexture, MTLTexture)]()
    private(set) var voyage = (frames: 0, traced: 0)
    private func pullCrown() {
        let time = CACurrentMediaTime(); if travel?.released == false { return }
        guard show == nil, renderer.base != nil, !over, flip == nil, awaiting == nil else { return }
        if let t = travel, let at = t.shown(at: time, now: now) { travel = Travel(at: time - 1, stopped: now, ahead: at.timeIntervalSince(now)); return }       // caught again on its way home
        jump = nil; settle(); let m = Movement(now); travel = Travel(at: time, stopped: now); was = (renderer.light, renderer.sunDial, renderer.sunBody); lastShown = nil; voyage = (0, 0); clicks = (0, 0, m.dayOfMonth)
        renderer.beginTurning(m); laid = Renderer.Part.allCases.map { $0.says(m) }; if on(.sound), !quiet { player.tap(.pull, pan: Float(pan)) }
        smooth(true)
    }
    private func turnCrown(_ points: Double, _ dt: Double) { tour = nil; travel?.turn(points, over: dt, radius: 0.188 * diameter / 2.804) }
    private func dropCrown() { tour = nil; travel?.release(at: CACurrentMediaTime(), now: now) }
    /// The crown pulled and turned for you: two days go by, and it all comes back.
    @objc private func demonstrateCrown() { if over { turn { self.demonstrateCrown() }; return }; if show != nil || travel != nil { dropCrown(); return }; pullCrown(); if travel != nil { tour = CACurrentMediaTime() + 0.45 } }

    /// The watch at the time it has been turned to, and how many seconds its hands have run since the last frame; nil once it is home.
    private func travelled(_ time: Double, _ dt: Double) -> (Movement, Double)? {
        guard var t = travel else { return nil }
        if let s = tour { let x = (time - s) / 6.5; if x > 1.04 { tour = nil; t.release(at: time, now: now) } else if x > 0 { let k = min(1, x), e = k * k * (3 - 2 * k); t.go(to: 2 * 86400 * e, wound: 26 * e) } }
        t.step(dt); travel = t
        guard let at = t.shown(at: time, now: now) else { arrive(); return nil }
        var m = Movement(at); m.seconds = t.seconds(at: time, now: Movement(now).seconds); let run = at.timeIntervalSince(lastShown ?? at); lastShown = at; voyage.frames += 1
        if on(.daylight), let p = place { shine(p.at, at, days: abs(run) / 86400 / max(dt, 0.002), dt) }
        turnCalendar(to: m); let ribs = abs(t.speed) / Travel.flute / 120
        renderer.crown = SIMD3(Float(0.062 * t.pull(at: time)), Float(t.angle.remainder(dividingBy: Travel.flute)), Float(min(1, max(0, ribs - 0.12) / 0.4))); strap?.paint()
        if on(.sound), !quiet {
            let rib = Int((t.angle / Travel.flute).rounded(.down)); if rib != clicks.rib, !t.released, time - clicks.at > 0.034 { clicks.at = time; player.tap(.tick, level: 0.75 + 0.25 * Float.random(in: 0...1), pan: Float(pan) + 0.2) }; clicks.rib = rib
            if m.dayOfMonth != clicks.day, time - clicks.at > 0.02 { clicks.day = m.dayOfMonth; player.tap(.day, pan: Float(pan)) }
            if let p = t.pushed, time >= p, clicks.at < p { clicks.at = p + 1; player.tap(.push, pan: Float(pan)) }
        }
        return (m, run)
    }
    private func arrive() {
        travel = nil; tour = nil; renderer.endTurning(); renderer.crown = .zero; laid = []; lastShown = nil; shownDate = Movement(now).date; lastDrawn = nil; lit = 0
        if let w = was { renderer.light = w.light; renderer.sunDial = w.dial; renderer.sunBody = w.body; was = nil }; strap?.paint()
        let v = voyage
        if stats, pace.count > 2 { let g = zip(pace, pace.dropFirst()).map { $1 - $0 }; print(String(format: "crown home: %d frames in %.2f s, %d gaps over 12 ms, longest %.1f ms, %d parts traced", v.frames, pace.last! - pace[0], g.filter { $0 > 0.012 }.count, g.max()! * 1000, v.traced)); for s in stride(from: 0.0, to: pace.last! - pace[0], by: 1) { let n = pace.filter { $0 - pace[0] >= s && $0 - pace[0] < s + 1 }.count; print(String(format: "  second %.0f: %d frames", s, n)) }; pace = []; fflush(stdout) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { if self.travel == nil { self.parts = [:]; self.suns = [:] } }
    }
    /// The daylight of the time shown. When days fly by it settles to an even light, for nobody should have to look at a flicker.
    private func shine(_ place: Daylight.Place, _ at: Date, days: Double, _ dt: Double) {
        let s = Daylight.sun(at: at, place), l = Daylight(height: s.height, rising: s.rising), k = Float(1 - exp(-min(dt, 0.05) / 0.11)), w = Float(1 / (1 + pow(days / 1.1, 2)))
        var n = renderer.light; let even = SIMD3<Float>(0.80, 0.78, 0.76)
        n.ambient += (even + (l.ambient - even) * w - n.ambient) * k; n.night += (l.night * w - n.night) * k
        if n.side != l.side, n.sun.x < 0.02 || n.sunny == false { n.side = l.side; n.sun = .zero }
        n.sun += ((n.side == l.side && suns[l.side] != nil ? l.sun * w : .zero) - n.sun) * k; if n.sun.x < 0.003, !l.sunny { n.sun = .zero }
        renderer.light = n; let sun = n.sunny ? suns[n.side] : nil; renderer.sunDial = sun?.0; renderer.sunBody = sun?.1
    }
    /// Day, month and moon follow, each traced the first time it is seen.
    private func turnCalendar(to m: Movement) {
        let home = Movement(now)
        func key(_ p: Renderer.Part, _ s: String) -> String { "\(p) \(s)" }
        func trace(_ p: Renderer.Part, _ m: Movement) {
            tracing = true; voyage.traced += 1; let k = key(p, p.says(m)); var at = m; if p == .moon { at.moon = m.moon.rounded() }
            bakery.async { [self] in let t = renderer.trace(p, at: at, samples: p == .moon ? 72 : 96); DispatchQueue.main.async { self.tracing = false; if let t { self.parts[k] = t } } }
        }
        for (i, p) in Renderer.Part.allCases.enumerated() where laid[i] != p.says(m) {
            let s = p.says(m)
            if s == p.says(home) { renderer.lay(p, nil); laid[i] = s } else if let t = parts[key(p, s)] { renderer.lay(p, t); laid[i] = s } else if !tracing { trace(p, m) }
        }
        guard !tracing, travel?.released == false else { return }              // nothing pressing: get the low suns and the other days ready
        if on(.daylight), let side = [Float(1), -1].first(where: { suns[$0] == nil }) {
            tracing = true; let ready = was!.light.sunny && was!.light.side == side ? was!.dial : nil
            bakery.async { [self] in let s = (ready ?? renderer.bakeSun(home, side: side, samples: 64, size: 1152), renderer.bakeBody(width: 900, sunFrom: side)); DispatchQueue.main.async { self.tracing = false; self.suns[side] = s } }; return
        }
        for d in Movement.days where d != home.day && parts[key(.day, d)] == nil { var o = m; o.day = d; trace(.day, o); return }
    }

    /// The watch leaves the desktop for the middle of a darkened screen. Click, Escape or choosing it again cuts it short.
    @objc private func playJump() {
        if over { turn { self.playJump() }; return }; if flip != nil || awaiting != nil { return }
        jump = nil; if travel != nil { arrive() }
        if show != nil { skip(); return }
        guard renderer.base != nil, let screen = window.screen else { return }
        settle()
        let f = window.frame, s = screen.frame, d = view.frame.width / Self.margin
        var film = Show(demo: Quantieme(from: shownDate, today: Movement(now).date), x: f.midX - s.minX, y: s.maxY - f.midY, unit: d / 2.804, width: s.width, height: s.height, strap: backdrop.tile == .strap, leanX: Double(renderer.lean.x), leanY: Double(renderer.lean.y))
        film.calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let w = StageWindow(screen: screen, renderer: renderer); w.skip = { [weak self] in self?.skip() }; if quiet { w.level = NSWindow.Level(rawValue: window.level.rawValue + 1) }; stage = w
        show = (film, CACurrentMediaTime())
        if on(.sound), !quiet || args.contains("--sound") { let beat = 0.125 - now.timeIntervalSince1970.truncatingRemainder(dividingBy: 0.125), pan = pan; player.play(start: show!.start) { Soundtrack(show: film, beat: beat, pan: pan) } }
        quiet ? w.orderFrontRegardless() : w.open(); smooth(true); tick()
    }
    /// Where the watch lies between the left and right edges of the screen, for the ears.
    private var pan: Double { let s = (window.screen ?? NSScreen.main!).frame; return Double((window.frame.midX - s.midX) / s.width) * 1.2 }
    /// For tests: the show stays down on the desktop, behind the owner's windows, and leaves the keyboard alone.
    private let quiet = args.contains("--quiet") || args.contains("--menu-test")
    private func skip() { if let s = show, s.film.cut == nil { show!.film.cut = CACurrentMediaTime() - s.start; player.stop() } }
    /// The desktop's own watch is out of sight while the show has it.
    private func lend(_ away: Bool) { if backdrop.tile.bare { window.alphaValue = away ? 0 : 1; strap?.alphaValue = away ? 0 : 1 } else { view.isHidden = away; backdrop.shadow(away) } }
    private func drawStage(_ m: Movement, _ s: Scene) {
        guard let stage else { return }
        stage.shade(s)
        guard let d = stage.view.metal.nextDrawable() else { return }
        renderer.drawStage(m, s, sweep: min(30, max(0, s.hand - (lastHand ?? s.hand))), body: stage.body, fine: stage.fine, scale: Double(stage.view.metal.contentsScale), to: d.texture, present: d); lastHand = s.hand
    }
    private var lastHand: Double?, pace: [CFTimeInterval] = []
    @objc private func openGuide() {
        MainActor.assumeIsolated {
            if guide == nil { guide = GuideWindow(renderer: renderer, bakery: bakery) }
            guide!.open()
        }
    }

    // MARK: light and reflections

    enum Effect: String, CaseIterable { case sound = "Sound", daylight = "Light Follows the Day", depth = "Reflections Follow the Pointer", tilt = "Tilts as You Drag It" }
    private func on(_ e: Effect) -> Bool { prefs.object(forKey: e.rawValue) as? Bool ?? true }
    @objc private func toggle(_ i: NSMenuItem) {
        let e = Effect(rawValue: i.title)!; prefs.set(!on(e), forKey: e.rawValue)
        if e == .daylight { lit = 0; tick() }; if e == .depth { follow() }; if e == .sound, !on(.sound) { player.stop() }; if e == .tilt { level() }
    }

    private static let cities = ["/usr/share/zoneinfo/zone.tab", "/usr/share/zoneinfo.default/zone.tab"].lazy.compactMap { try? String(contentsOfFile: $0, encoding: .utf8) }.first
    private var place: (zone: String, at: Daylight.Place)?, lit = 0.0, sunKey = ""
    /// Follows the sun over the time zone's city, a few times a minute. A low sun is traced separately, once for each morning and evening.
    private func follow(sun m: Movement) {
        let time = CACurrentMediaTime(); guard time - lit > 15 || lit == 0 else { return }; lit = time
        var l = Daylight(); let zone = TimeZone.current
        if on(.daylight) {
            if place?.zone != zone.identifier { place = (zone.identifier, Daylight.place(zone: zone, list: Self.cities, at: now)) }
            let s = Daylight.sun(at: now, place!.at); l = Daylight(height: s.height, rising: s.rising)
        }
        let key = l.sunny ? "\(l.side)/\(baked)/\(renderer.strap)" : ""
        if key != sunKey, baking || (baked.isEmpty && !key.isEmpty) { lit = 0 }      // the dial comes first: look again on the next beat
        if key != sunKey, !baking {
            if key.isEmpty { sunKey = ""; renderer.sunDial = nil; renderer.sunBody = nil } else if !baked.isEmpty {
                baking = true; let dial = sunKey.hasPrefix("\(l.side)/\(baked)/") ? renderer.sunDial : nil, worn = renderer.strap          // a change of strap alone leaves the dial as it is
                bakery.async { [self] in
                    let d = dial ?? renderer.bakeSun(m, side: l.side, samples: 384), b = renderer.bakeBody(sunFrom: l.side, strap: worn)
                    DispatchQueue.main.async { self.renderer.sunDial = d; self.renderer.sunBody = worn == self.renderer.strap ? b : nil; self.sunKey = key; self.lit = 0; self.baking = false; self.strap?.paint() }
                }
            }
        }
        if l != renderer.light { renderer.light = l; strap?.paint() }
        if over, l.sunny, !baking, let b = back, b.side != l.side {                // the movement's own share of the low sun
            baking = true; let w = strap
            bakery.async { [self] in let s = (renderer.bakeBack(samples: 96, sunFrom: l.side, gently: true).light, w?.sunBehind(l.side)); renderer.forgetRelief(); DispatchQueue.main.async { self.baking = false; self.back?.sun = s.0; self.back?.side = l.side; if let x = s.1, self.over { self.strap?.use(x) } } }
        }
    }

    private var monitors: [Any] = [], target = SIMD2<Float>(), painted = SIMD4<Float>()
    /// The watch leans a little towards the pointer, up to about nine degrees.
    private func follow() {
        guard show == nil, window.occlusionState.contains(.visible) || quiet else { return }
        let p = NSEvent.mouseLocation, d = CGPoint(x: p.x - window.frame.midX, y: window.frame.midY - p.y), far = hypot(d.x, d.y)
        aim(on(.depth) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && far > 1 ? SIMD2(Float(d.x / far), Float(d.y / far)) * 0.15 * Float(tanh(far / (1.1 * diameter))) : .zero)
    }
    private func aim(_ to: SIMD2<Float>) { target = to; if abs(target.x - renderer.lean.x) + abs(target.y - renderer.lean.y) > 0.0008 { smooth(true) } }
    /// Eases the lean along; false once it has come to rest.
    private func ease(_ dt: Double) -> Bool {
        let gap = target - renderer.lean; if abs(gap.x) + abs(gap.y) < 0.0004 { renderer.lean = target } else { renderer.lean += gap * Float(1 - exp(-min(dt, 0.05) * 9)) }
        let is_ = SIMD4(lowHalf: renderer.lean, highHalf: renderer.tilt), off = is_ - painted; if abs(off.x) + abs(off.y) > 0.0012 || off.z != 0 || off.w != 0 || (renderer.lean == target && off != .zero) { painted = is_; strap?.paint() }
        return renderer.lean != target
    }

    // MARK: in the hand

    private var sway = Sway(), grip: (at: CGPoint, mouse: Bool)?, seat = CGPoint.zero, sized = 0.0, drill = args.contains("--carry")
    /// The button of the mouse is down; a rehearsal does not look at the real one.
    private var held: Bool { !drill && NSEvent.pressedMouseButtons & 1 == 1 }
    /// The window has moved: with the button of the mouse down it is being carried. The pointer itself is followed from then on, for it is always up to date.
    private func carried() {
        defer { seat = window.frame.origin }          // kept up to date at rest too, or the next drag would begin with a leap
        let held = held; guard held || drill, grip?.mouse != true, CACurrentMediaTime() - sized > 0.3, on(.tilt), show == nil, flip == nil, travel == nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        if held || grip == nil { grip = (held ? NSEvent.mouseLocation : seat, held) }; smooth(true); hurry()
    }
    /// Whether the window server has already moved the window without the app having been told.
    private var adrift: Bool {
        guard let i = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(window.windowNumber)) as? [[String: Any]], let b = i.first?[kCGWindowBounds as String] as? NSDictionary, let at = CGRect(dictionaryRepresentation: b), let main = NSScreen.screens.first else { return false }
        return abs(at.minX - window.frame.minX) + abs(main.frame.maxY - at.maxY - window.frame.minY) > 1
    }
    /// Tips the watch the way it is going; false once it is let go and lies level again.
    private func sways(_ dt: Double) -> Bool {
        var moved = SIMD2<Double>.zero; let was = seat; seat = window.frame.origin; if was != .zero, grip == nil, travel == nil, held, was != seat || adrift { carried() }
        if let g = grip {
            let p = g.mouse ? NSEvent.mouseLocation : seat; moved = SIMD2(p.x - g.at.x, g.at.y - p.y); grip!.at = p
            if g.mouse ? !held : moved == .zero && sway.level { grip = nil }
        }
        if strap?.changing == true { if !sway.level { sway = Sway(); renderer.tilt = .zero }; return grip != nil }          // one thing at a time
        if grip == nil, sway.level { return false }
        sway.step(dt, moved: moved); renderer.tilt = SIMD2(Float(sway.tilt.x), Float(sway.tilt.y)); if grip == nil, sway.level { hurry(); return false }; return true
    }
    /// Lays it level at once, before anything else is done with it.
    private func level() { grip = nil; if !sway.level || renderer.tilt != .zero { sway = Sway(); renderer.tilt = .zero; painted = SIMD4(lowHalf: renderer.lean, highHalf: .zero); strap?.paint() } }

    /// Wake exactly on each beat of the balance: 8 a second.
    private func beat() {
        let hz = Movement.beatsPerSecond, wait = 1 / hz - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1 / hz)
        clock.schedule(deadline: .now() + wait + 0.001, repeating: 1 / hz, leeway: .milliseconds(3))
    }
    /// While the date hand travels, draw on every refresh of the screen, up to 120 a second.
    private var link: CADisplayLink?, lastTick = 0.0, lastDrawn: Double?, lent = false, drawAnyway = false, asleep = false
    private func smooth(_ on: Bool) {
        if !on { link?.invalidate(); link = nil } else if link == nil {
            let l = (stage?.view ?? view).displayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common); link = l; hurry()
        }
    }

    @objc private func tick() {
        var m = Movement(now), run = 0.0; let time = CACurrentMediaTime(), dt = time - lastTick; lastTick = time
        if show == nil, travel == nil { newDay() }; bakeIfNeeded(m); if travel == nil { follow(sun: m) } else if let v = travelled(time, dt) { (m, run) = v }
        if show == nil {
            let swaying = sways(dt), leaning = ease(dt); if let s = strap, s.changing, !s.turn() { if stats { print("strap changed: \(s.frames) frames") }; if wanted != renderer.strap { exchange(sound: false) } }
            if !leaning, !swaying, jump == nil, travel == nil, strap?.changing != true, flip == nil, !over, link != nil { smooth(false) }
            if flip != nil { drawFlip(m, time, dt); return }
            if over {
                jump = nil; shownDate = m.date; let seen = window.occlusionState.contains(.visible) || drawAnyway; if seen != (link != nil) { smooth(seen) }
                let at = beating(dt); if seen { drawBack(at); if stats { log(m) } }; return
            }
        }
        let gap = (m.date - shownDate).truncatingRemainder(dividingBy: 360)
        if let s = show {
            if let a = s.film.scene(at: time - s.start) {
                shownDate = a.hand.truncatingRemainder(dividingBy: 360); drawStage(m, a)
                if lastHand != nil, time - s.start > 0.05, !lent { lent = true; lend(true) }
                if stats { pace.append(time) }; return
            }
            if stats { print(player.report); for (a, b) in zip(pace, pace.dropFirst()) where b - a > 0.012 { print(String(format: "  a gap of %.1f ms at %.2f s", (b - a) * 1000, a - s.start)) } }
            if stats, pace.count > 2 {
                let g = zip(pace, pace.dropFirst()).map { $1 - $0 }.sorted()
                print(String(format: "show: %d frames in %.2f s, %.0f a second, %d gaps over 12 ms, longest %.1f ms; the watch comes home to %.1f, %@", pace.count, pace.last! - pace.first!, Double(pace.count - 1) / (pace.last! - pace.first!), g.filter { $0 > 0.012 }.count, g.last! * 1000, m.date, NSStringFromRect(window.frame))); pace = []; fflush(stdout)
            }
            show = nil; shownDate = m.date; lastDrawn = nil; lastHand = nil; smooth(false); lent = false; lend(false); drawAnyway = true
            let w = stage; stage = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { w?.shut(); self.drawAnyway = false }        // once the desktop's watch is back on screen
        } else if travel != nil {                      // forwards or back, whichever way it is being turned
            let way = gap > 180 ? gap - 360 : gap < -180 ? gap + 360 : gap, step = way * (1 - exp(-min(dt, 0.05) * 24)); shownDate += step
            guard window.occlusionState.contains(.visible) || drawAnyway, let d = view.metal.nextDrawable() else { return }
            renderer.draw(m, date: shownDate, sweep: abs(step) < 60 ? step : 0, run: run, to: d.texture, present: d); lastDrawn = shownDate; if stats { pace.append(time); log(m) }; return
        } else if jump == nil, min(abs(gap), 360 - abs(gap)) < 0.3 {
            shownDate = m.date
        } else if jump == nil, renderer.base != nil {
            // midnight, the leap from the 15th to the 16th, or catching up after sleep: always forwards
            var to = m.date; while to < shownDate { to += 360 }
            jump = (shownDate, to, time); smooth(true)
        }
        if let j = jump {
            let leap = abs(j.to - j.from - 90) < 1, t = min(1, (time - j.start) / (leap ? Quantieme.leap : 0.4))
            shownDate = j.from + (j.to - j.from) * (leap ? Quantieme.snap(t) : 1 - pow(1 - t, 3))
            if t >= 1 { shownDate = m.date; jump = nil }
        }
        guard window.occlusionState.contains(.visible) || drawAnyway, renderer.base != nil, let d = view.metal.nextDrawable() else { return }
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
            print(String(format: "  light: ambient %.2f %.2f %.2f, sun %.2f from the %@, night %.2f, low sun %@, %@", renderer.light.ambient.x, renderer.light.ambient.y, renderer.light.ambient.z, renderer.light.sun.x, renderer.light.side < 0 ? "left" : "right", renderer.light.night, renderer.sunDial != nil && renderer.sunBody != nil ? "traced" : renderer.light.sunny ? "MISSING" : "not needed", renderer.strap.rawValue + (strap?.worn == renderer.strap ? "" : " NOT WORN")))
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
         ("Pull the Crown", "Two days fly by. Or drag the crown yourself", #selector(demonstrateCrown)),
         (Self.turnTitles[0].0, Self.turnTitles[0].1, #selector(turnOver)),
         ("Set the Moon on My Watch…", "Step by step, with the number of presses", #selector(openGuide))].map { title, note, action in
            let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self
            if #available(macOS 14.4, *) { i.subtitle = note }
            return i
        }
    }
    static let turnTitles = [("Turn It Over", "The movement at work, through the glass back"), ("Turn It Back", "Dial up again")]
    private func menu() -> NSMenu {
        let m = NSMenu(); m.delegate = self
        for i in actions { m.addItem(i) }
        m.addItem(.separator())
        m.addItem(sizeSlider())
        for (name, s) in Self.sizes {
            let i = NSMenuItem(title: name, action: #selector(preset(_:)), keyEquivalent: ""); i.target = self; i.tag = Int(s); m.addItem(i)
        }
        m.addItem(.separator())
        let b = NSMenuItem(title: "Style", action: nil, keyEquivalent: ""); b.submenu = NSMenu(); m.addItem(b)
        for t in Tile.allCases { let i = NSMenuItem(title: t.rawValue, action: #selector(lay(_:)), keyEquivalent: ""); i.target = self; b.submenu!.addItem(i) }
        let on = NSMenuItem(title: "Strap", action: nil, keyEquivalent: ""); on.submenu = NSMenu(); m.addItem(on)
        let daily = NSMenuItem(title: Self.shuffleTitle, action: #selector(toggleShuffle), keyEquivalent: ""); daily.target = self; on.submenu!.addItem(daily); on.submenu!.addItem(.separator())
        for s in Strap.allCases { let i = NSMenuItem(title: s.rawValue, action: #selector(wear(_:)), keyEquivalent: ""); i.target = self; on.submenu!.addItem(i) }
        let fx = NSMenuItem(title: "Effects", action: nil, keyEquivalent: ""); fx.submenu = NSMenu(); m.addItem(fx)
        for e in Effect.allCases { let i = NSMenuItem(title: e.rawValue, action: #selector(toggle(_:)), keyEquivalent: ""); i.target = self; fx.submenu!.addItem(i) }
        let l = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: ""); l.target = self; m.addItem(l)
        let q = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""); q.target = NSApp; m.addItem(q)
        return m
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        slider.maxValue = Double(largest); showSize(); warm()
        for i in menu.items {
            if i.action == #selector(turnOver) { let t = Self.turnTitles[over ? 1 : 0]; i.title = t.0; if #available(macOS 14.4, *) { i.subtitle = t.1 } }
            if i.action == #selector(preset(_:)) { i.state = abs(CGFloat(i.tag) - diameter) < 1 ? .on : .off }
            i.submenu?.items.forEach { $0.state = Effect(rawValue: $0.title).map(on) ?? ($0.title == backdrop.tile.rawValue || backdrop.tile == .strap && $0.title == wanted.rawValue) ? .on : .off }
            i.submenu?.items.filter { $0.action == #selector(toggleShuffle) }.forEach { $0.state = shuffling ? .on : .off }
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
    private func scale(_ t: Tile) -> CGFloat { t.bare ? Self.margin : 1 }
    private var diameter: CGFloat { window.frame.width / scale(backdrop.tile) }
    /// As big as the screen allows between the menu bar and the Dock.
    private var largest: CGFloat {
        let f = (window.screen ?? NSScreen.main!).visibleFrame; return min(f.width, f.height) / scale(backdrop.tile)
    }
    private func showSize() { slider.doubleValue = Double(diameter); sizeLabel.stringValue = "\(Int(diameter.rounded())) pt" }
    @objc private func slide(_ s: NSSlider) { resize(to: CGFloat(s.doubleValue).rounded()) }
    @objc private func preset(_ i: NSMenuItem) { resize(to: CGFloat(i.tag)) }
    @objc private func lay(_ i: NSMenuItem) { land(); let d = diameter; backdrop.tile = Tile(rawValue: i.title)!; resize(to: d) }

    // MARK: straps

    static let shuffleTitle = "A Different One Every Day"
    private var shuffling: Bool { prefs.object(forKey: "shuffle") as? Bool ?? true }
    /// A strap chosen by hand stays on: until midnight while they change daily, otherwise for good.
    private var strapOfTheDay: Strap {
        let chosen = prefs.string(forKey: "strap").flatMap(Strap.init), today = Strap.day(now)
        return shuffling ? (prefs.object(forKey: "strapDay") as? Int == today ? chosen : nil) ?? Strap.of(day: today) : chosen ?? .black
    }
    private var worn = 0, wanted = Strap.black, brisk = args.contains("--menu-test")
    private func newDay() { let d = Strap.day(now); if d != worn { worn = d; put(strapOfTheDay, sound: false) } }          // nobody wants to be woken by it
    /// Changes the strap in view of its owner, or at once if nobody is looking.
    private func put(_ s: Strap, sound: Bool) {
        guard s != wanted else { return }
        wanted = s; if strap?.changing == true || flip != nil { return }                 // it goes on after the one that is on its way
        if let w = strap, w.occlusionState.contains(.visible) || quiet, !brisk, !over, show == nil, renderer.base != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { exchange(sound: sound) } else { settle() }
    }
    private func exchange(sound: Bool) {
        guard let w = strap else { settle(); return }
        let new = wanted, old = renderer.strap, start = CACurrentMediaTime() + 0.32, pan = pan          // time enough to light the straps, and for the menu to fade
        if sound, on(.sound), !quiet { player.play(start: start) { Soundtrack(changeTo: new, from: old, pan: pan) } }
        w.change(to: new, start: start, sunFrom: renderer.light.sunny && renderer.sunDial != nil ? renderer.light.side : nil, on: bakery) { [self] sun in outdate(); renderer.strap = new; renderer.sunBody = sun; smooth(true) }
        smooth(true)
    }
    private func outdate() { lit = 0; if !sunKey.isEmpty { sunKey += "?" } }          // the low sun was traced on another strap
    /// Whatever strap is wanted is on, without further ado.
    private func settle() { level(); strap?.finish(); if renderer.strap != wanted { renderer.strap = wanted; renderer.sunBody = nil; outdate() }; dress() }
    /// Changes the strap, putting it on if the watch was without one.
    @objc private func wear(_ i: NSMenuItem) {
        if over, !brisk { turn { self.wear(i) }; return }; land()
        prefs.set(i.title, forKey: "strap"); prefs.set(Strap.day(now), forKey: "strapDay"); put(Strap(rawValue: i.title)!, sound: true)
        let d = diameter; backdrop.tile = .strap; resize(to: d)
    }
    @objc private func toggleShuffle() {
        if shuffling { prefs.set(wanted.rawValue, forKey: "strap") }; prefs.set(!shuffling, forKey: "shuffle"); prefs.removeObject(forKey: "strapDay"); put(strapOfTheDay, sound: true)
    }

    /// Grows about the watch's centre, but never off the edge of the screen.
    private func resize(to d: CGFloat) {
        let side = (min(d, largest) * scale(backdrop.tile)).rounded(), f = window.frame, v = (window.screen ?? NSScreen.main!).visibleFrame
        let x = min(max(f.midX - side / 2, v.minX), v.maxX - side), y = min(max(f.midY - side / 2, v.minY), v.maxY - side)
        sized = CACurrentMediaTime(); level(); window.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: side, height: side), display: false); seat = window.frame.origin
        backdrop.arrange(); dress(); prefs.set(side, forKey: "size"); prefs.set(backdrop.tile.rawValue, forKey: "tile"); windowDidMove(Notification(name: NSWindow.didMoveNotification)); showSize(); tick()
    }

    /// Works the real menu controls and reports what the window did. Restores the owner's settings.
    func selfTest(picture: String) {
        let keep = (prefs.object(forKey: "size"), prefs.object(forKey: "origin"), window.frame, prefs.object(forKey: "tile"), ["strap", "strapDay", "shuffle"].map { ($0, prefs.object(forKey: $0)) }); var bad = 0
        func check(_ ok: Bool, _ s: String) { print(ok ? "  ok   " : "  FAIL ", s); if !ok { bad += 1 } }
        window.ignoresMouseEvents = true          // it lies on somebody's desktop, who may be using it
        for l in renderer.engraving?.back?.lines ?? [] where l.on == "raised" { let r = Works.writing(l, renderer.engraving).map(Works.reach) ?? 0...0; check(r.lowerBound > Works.plate.lowerBound + 0.008 && r.upperBound < Works.plate.upperBound - 0.008, String(format: "on the back, writing from %.3f to %.3f keeps to its plate", r.lowerBound, r.upperBound)) }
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
        let choices = menu.items.first { $0.title == "Style" }!.submenu!
        for (n, t) in Tile.allCases.enumerated() {
            resize(to: 342); let was = window.frame; choices.performActionForItem(at: n); menuNeedsUpdate(menu); let f = window.frame, edge = CGPoint(x: f.width - 9, y: 9)
            let corner = CGPoint(x: f.width * 0.1, y: f.width * 0.1), hit = backdrop.hitTest(corner), watch = view.frame.width / Self.margin
            check(abs(diameter - 342) <= 1 && abs(f.midX - was.midX) <= 1 && abs(f.midY - was.midY) <= 1 && choices.items.filter { $0.state == .on }.map(\.title) == [t.rawValue]
                  && (t.bare ? hit == nil && abs(watch - 342) < 1 : hit === backdrop && hit!.menu === menu && abs(watch - 310) < 1) && backdrop.hitTest(CGPoint(x: 2, y: 2)) == nil && (edge.x > 0),
                  "\(t.rawValue): 342 pt wide, watch \(Int(watch.rounded())) pt, same centre, ticked, draggable from \(t.bare ? "the watch only" : "the whole tile")")
            clock.suspend(); if renderer.base == nil || n == 0 { renderer.use(renderer.bake(Movement(now), samples: 128)) }
            writePNG(backdrop.picture(face: renderer.snapshot(Movement(now), size: Int(view.frame.width * 3)), scale: 3), picture.replacingOccurrences(of: ".png", with: "-\(t.rawValue).png")); clock.resume()
        }
        check(view.subviews.isEmpty && view.trackingAreas.isEmpty && view.toolTip == nil, "nothing appears on hover")
        check(menu.items.prefix(4).map(\.title) == ["Quantième à date sautante", "Pull the Crown", "Turn It Over", "Set the Moon on My Watch…"], "right-click offers the demonstration, the crown, the back and the moon guide")
        let full = window.screen!.frame, choose = choices.items.firstIndex { $0.title == Tile.strap.rawValue }!; choices.performActionForItem(at: choose)
        func holds() -> Bool {
            guard let s = strap else { return false }
            let order = NSApp.orderedWindows
            return abs(s.frame.midX - window.frame.midX) <= 0.5 && s.frame.minY <= full.minY && s.frame.maxY >= full.maxY && s.ignoresMouseEvents && s.level == window.level
                && (order.firstIndex { $0 === window } ?? 9) < (order.firstIndex { $0 === s } ?? -1)
        }
        var held = holds()
        for p in [CGPoint(x: full.minX, y: full.minY), CGPoint(x: full.maxX - 356, y: full.maxY - 356), CGPoint(x: 600, y: 300)] { window.setFrameOrigin(p); held = held && holds() }
        check(held, "the strap stays centred under the watch and reaches both edges of the screen, in the corners too"); resize(to: 600); check(holds(), "and when the size changes")
        choices.performActionForItem(at: choices.items.firstIndex { $0.title == Tile.none.rawValue }!); check(strap == nil && window.childWindows?.isEmpty != false, "Watch Only takes the strap off")
        let straps = menu.items.first { $0.title == "Strap" }!.submenu!, offered = straps.items.filter { $0.action == #selector(wear(_:)) }
        prefs.set(true, forKey: "shuffle"); prefs.removeObject(forKey: "strapDay"); menuNeedsUpdate(menu)
        check(offered.map(\.title) == Strap.allCases.map(\.rawValue) && offered.allSatisfy { $0.state == .off }, "the strap menu offers \(offered.map(\.title).joined(separator: ", ")), none ticked while there is no strap")
        for s in Strap.allCases {
            let was = window.frame; straps.performActionForItem(at: straps.indexOfItem(withTitle: s.rawValue)); menuNeedsUpdate(menu)
            check(holds() && strap?.worn == s && renderer.strap == s && prefs.string(forKey: "strap") == s.rawValue && offered.filter { $0.state == .on }.map(\.title) == [s.rawValue] && choices.items.filter { $0.state == .on }.map(\.title) == [Tile.strap.rawValue]
                  && abs(window.frame.midX - was.midX) <= 1 && abs(window.frame.midY - was.midY) <= 1, "\(s.rawValue): on the watch, remembered, ticked, and the watch stays put")
        }
        let daily = straps.indexOfItem(withTitle: Self.shuffleTitle), today = Strap.day(now)
        check(straps.items[0].title == Self.shuffleTitle && straps.items[daily].state == .on, "a different one every day is on, at the top of the menu")
        // picked by hand, then two midnights
        let picked = Strap.allCases.first { $0 != Strap.of(day: today) && $0 != Strap.of(day: today + 1) }!; straps.performActionForItem(at: straps.indexOfItem(withTitle: picked.rawValue)); newDay()
        let kept0 = renderer.strap; offset += 86400; newDay(); let next = renderer.strap; offset += 86400; newDay(); let after = renderer.strap; offset -= 2 * 86400
        check(kept0 == picked && next == Strap.of(day: today + 1) && after == Strap.of(day: today + 2) && next != after && strap?.worn == after, "one picked by hand stays for the day, then \(next.rawValue), then \(after.rawValue)")
        newDay(); straps.performActionForItem(at: straps.indexOfItem(withTitle: picked.rawValue)); straps.performActionForItem(at: daily); menuNeedsUpdate(menu); offset += 86400; newDay()
        check(straps.items[daily].state == .off && renderer.strap == picked, "switched off, the \(picked.rawValue) stays on for good"); offset -= 86400; newDay()
        straps.performActionForItem(at: daily); menuNeedsUpdate(menu); check(straps.items[daily].state == .on && renderer.strap == Strap.of(day: today), "switched back on, it wears today's: \(renderer.strap.rawValue)")
        /// Until nothing more is being lit: one job may ask for the next on the following beat.
        func lit_() { for _ in 0..<2 { wait(0.3) { false }; var clear = false; bakery.async { DispatchQueue.main.async { clear = true } }; wait(25) { clear && !baking } } }
        func why(_ c: KeyValuePairs<String, Bool>) -> String { let no = c.filter { !$0.value }.map(\.key); return no.isEmpty ? "" : "; not so: " + no.joined(separator: ", ") }
        // the change itself, in view, with a second one asked for while it is under way, and the pointer never still
        func wait(_ s: Double, until done: () -> Bool) { let end = Date().addingTimeInterval(s); while !done(), Date() < end { let t = Date(); RunLoop.current.run(until: t.addingTimeInterval(0.01)); let held = Date().timeIntervalSince(t); if held > 0.2 { print(String(format: "  note: held up for %.2f s", held)) } } }
        let first = Strap.allCases.first { $0 != renderer.strap }!, second = Strap.allCases.last { $0 != renderer.strap && $0 != first }!, stays = window.frame; brisk = false; lit_()
        straps.performActionForItem(at: straps.indexOfItem(withTitle: first.rawValue)); menuNeedsUpdate(menu); let begun = strap!.changing && offered.filter { $0.state == .on }.map(\.title) == [first.rawValue]
        func stir() { let t = CACurrentMediaTime(); aim(SIMD2(Float(sin(t * 7)), Float(cos(t * 5))) * 0.1) }
        wait(3) { stir(); return renderer.strap == first && strap!.frames > 20 }; let half = strap!.changing, seen = strap!.frames; straps.performActionForItem(at: straps.indexOfItem(withTitle: second.rawValue))
        wait(10) { stir(); return renderer.strap == second && !strap!.changing }; aim(.zero)
        let went = why(["begun": begun, "half way": half && seen > 20, "right strap": renderer.strap == second && strap!.worn == second, "finished": !strap!.changing, "frames": strap!.frames > 60, "not moved": window.frame == stays])
        check(went.isEmpty, "the \(first.rawValue) slides on in view, then the \(second.rawValue) that was picked meanwhile, in \(strap!.frames) frames" + went); brisk = true
        // the crown, with the pointer's own events
        if let c = crown, let g = c.contentView {
            let size = g.bounds.size, spot = CGPoint(x: size.width * 0.35, y: size.height / 2), base0 = renderer.base!.light, place0 = window.frame, u = diameter / 2.804; var at = ProcessInfo.processInfo.systemUptime
            func send(_ t: NSEvent.EventType, _ y: Double) { at += 1 / 60.0; c.sendEvent(NSEvent.mouseEvent(with: t, location: CGPoint(x: spot.x, y: spot.y + y), modifierFlags: [], timestamp: at, windowNumber: c.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
            check(!c.ignoresMouseEvents && c.frame.contains(CGPoint(x: window.frame.midX + 1.5 * u, y: window.frame.midY - 0.038 * u)) && c.contentView!.menu === menu && !g.mouseDownCanMoveWindow, "the crown can be taken hold of, and has the same menu")
            lit_(); send(.leftMouseDown, 0); wait(0.4) { false }; let out = renderer.crown.x, stopped = Movement(travel!.shown(at: CACurrentMediaTime(), now: now)!).seconds
            for i in 1...40 { send(.leftMouseDragged, Double(i) * 2.5); wait(0.012) { false } }; wait(0.6) { false }
            let ahead = travel!.ahead, forward = ahead > 3600, stands = Movement(travel!.stopped).seconds == stopped
            for i in 1...80 { send(.leftMouseDragged, 100 - Double(i) * 9); wait(0.012) { false } }; wait(0.8) { false }
            let since = Date(); wait(6) { let m = Movement(travel!.shown(at: CACurrentMediaTime(), now: now)!); return laid == Renderer.Part.allCases.map { $0.says(m) } }; let late = Date().timeIntervalSince(since)
            let back = travel!.ahead, there = travel!.shown(at: CACurrentMediaTime(), now: now)!, m = Movement(there), shows = laid == Renderer.Part.allCases.map { $0.says(m) }, hand = abs((shownDate - m.date).remainder(dividingBy: 360))
            check(abs(out - 0.062) < 0.004 && forward && stands, String(format: "pulled out %.2f mm, the seconds stop; dragged up slowly it runs %.1f hours ahead", Double(out) * 14.27, ahead / 3600))
            check(back < -86400 && shows && hand < 0.2, String(format: "dragged down fast it runs %.1f days back, to %@ %d %@, with the day, month, moon and date hand to match %.1f s after it stops", -back / 86400, m.day, m.dayOfMonth, m.month, 0.8 + late) + (shows && hand < 0.2 ? "" : " (shows \(laid), hand \(hand) off, tracing \(tracing), \(voyage.traced) traced)"))
            send(.leftMouseUp, 0); wait(4) { travel == nil }; let n = Movement(now)
            check(travel == nil && renderer.crown == .zero && renderer.base!.light === base0 && shownDate == n.date && window.frame == place0 && !renderer.turning, "let go, it comes home to now, on the very same dial, and the watch has not moved")
        } else { check(false, "there is a crown") }
        // turned over and back, on the strap and off it
        for t in [Tile.strap, .none, .glass] {
            choices.performActionForItem(at: choices.items.firstIndex { $0.title == t.rawValue }!); resize(to: 342); let place = window.frame; lit_(); let asked = Date(); menu.performActionForItem(at: 2); wait(6) { over && flip == nil }; menuNeedsUpdate(menu); let took = Date().timeIntervalSince(asked)
            let there = over && back != nil && menu.items[2].title == "Turn It Back" && window.frame == place && (t == .strap ? strap!.behind && strap!.worn == renderer.strap && crown!.ignoresMouseEvents : strap == nil); pullCrown(); let deaf = travel == nil
            let hz = Balance.at(0, open: 1).angle; aim(SIMD2(0.15, 0)); while ease(1.0 / 60) {}; wait(0.8) { false }; let tipped = beating(0.016).rotor; aim(.zero); while ease(1) {}
            menu.performActionForItem(at: 2); wait(6) { !over && flip == nil }; menuNeedsUpdate(menu)
            check(there && deaf && hz == 0 && tipped < -0.2, String(format: "%@: turned over in %.1f s, the menu says so, the crown is out of reach, and the rotor swings %.0f degrees towards the pointer", t.rawValue, took, -tipped * 180 / .pi))
            let home = why(["dial up": !over && menu.items[2].title == "Turn It Over", "not moved": window.frame == place, "strap": t == .strap ? !strap!.behind && !strap!.turning && holds() : strap == nil, "crown": t != .strap || !crown!.ignoresMouseEvents]); check(home.isEmpty, "   and back again, on the same spot" + home)
        }
        choices.performActionForItem(at: choose); menu.performActionForItem(at: 2); wait(6) { over && flip == nil }
        let other = Strap.allCases.first { $0 != renderer.strap }!; brisk = false; straps.performActionForItem(at: straps.indexOfItem(withTitle: other.rawValue)); wait(8) { !over && renderer.strap == other && !strap!.changing }
        check(!over && renderer.strap == other && strap!.worn == other, "a strap picked while it lies on its face turns it back first, then goes on"); brisk = true
        menu.performActionForItem(at: 2); wait(6) { over && flip == nil }; menu.performActionForItem(at: 0); wait(6) { show != nil }
        check(!over && show != nil, "so does the demonstration"); stage?.shut(); stage = nil; show = nil; lent = false; lend(false); smooth(false)
        resize(to: 342); let still = window.frame, wanted = CGPoint(x: still.midX - full.minX, y: full.maxY - still.midY)
        menu.performActionForItem(at: 0); let a = show?.film.scene(at: 0)
        check(show != nil && stage?.frame == full && a.map { abs($0.x - wanted.x) < 0.01 && abs($0.y - wanted.y) < 0.01 && abs($0.unit * 2.804 - 342) < 1 } == true, "the first starts the show, from exactly where the watch is")
        menu.performActionForItem(at: 0); check(show?.film.cut != nil, "choosing it again cuts it short"); check(stage!.canBecomeKey, "Escape can reach it")
        stage?.shut(); stage = nil; show = nil; smooth(false); check(window.frame == still, "the watch's window has not moved")
        check(menu.items[3].action == #selector(openGuide) && menu.items[3].target === self, "the fourth opens the moon guide")

        let fx = menu.items.first { $0.title == "Effects" }!.submenu!, kept = Effect.allCases.map { prefs.object(forKey: $0.rawValue) }
        for (n, e) in Effect.allCases.enumerated() {
            let was = on(e); fx.performActionForItem(at: n); menuNeedsUpdate(menu); let flipped = on(e) != was && (fx.items[n].state == .on) == on(e); fx.performActionForItem(at: n); menuNeedsUpdate(menu)
            check(flipped && on(e) == was && (fx.items[n].state == .on) == was, "\(e.rawValue): switches, and is ticked when on")
        }
        aim(SIMD2(0.12, -0.05)); var steps = 0; while ease(1.0 / 60), steps < 600 { steps += 1 }
        check(renderer.lean == SIMD2(0.12, -0.05) && steps > 10 && steps < 90, "leans towards the pointer and comes to rest in \(String(format: "%.1f", Double(steps) / 60)) s"); aim(.zero); while ease(1) {}; smooth(false)

        // carried about, and put down again
        for t in [Tile.strap, .none] {
            choices.performActionForItem(at: choices.items.firstIndex { $0.title == t.rawValue }!); resize(to: 342); window.setFrameOrigin(CGPoint(x: full.minX + 300, y: full.minY + 300)); wait(0.35) { false }; wait(3) { link == nil }; drill = true
            func carry(_ x: CGFloat, _ y: CGFloat) -> SIMD2<Float> { var last = CACurrentMediaTime(), most = SIMD2<Float>(); let end = last + 0.45; wait(0.5) { let n = CACurrentMediaTime(), o = window.frame.origin; if n < end { window.setFrameOrigin(CGPoint(x: o.x + x * (n - last), y: o.y + y * (n - last))) }; last = n; if (renderer.tilt * renderer.tilt).sum() > (most * most).sum() { most = renderer.tilt }; return false }; return most }
            for i in 0..<12 { resize(to: 300 + Double(i) * 6); wait(0.02) { renderer.tilt != .zero } }; let slid = renderer.tilt; resize(to: 342); window.setFrameOrigin(CGPoint(x: full.minX + 300, y: full.minY + 300)); wait(0.35) { false }
            let right = carry(900, 0), put = window.frame, t0 = Date(); wait(4) { sway.level && link == nil }; let rest = Date().timeIntervalSince(t0), flat = renderer.tilt == .zero && window.frame == put, up = carry(-300, 700); wait(4) { sway.level && link == nil }; prefs.set(false, forKey: Effect.tilt.rawValue); let off = carry(900, 0); prefs.set(true, forKey: Effect.tilt.rawValue); drill = false
            check(right.x > 0.15 && abs(right.y) < 0.03 && up.x < -0.03 && up.y < -0.12, String(format: "%@: carried right it tips %.0f degrees that way, carried up %.0f", t.rawValue, asin(Double(right.x)) * 180 / .pi, asin(Double(-up.y)) * 180 / .pi))
            check(flat && rest < 2.5 && off == .zero && slid == .zero && (t == .none) == renderer.alone, String(format: "   put down it lies level after %.1f s, where it was left; switched off, or when its size changes, it stays level", rest))
        }

        let box = slider.superview!, rep = box.bitmapImageRepForCachingDisplay(in: box.bounds)!
        box.cacheDisplay(in: box.bounds, to: rep); try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: picture))
        for (e, v) in zip(Effect.allCases, kept) { prefs.set(v, forKey: e.rawValue) }; window.setFrame(keep.2, display: false); prefs.set(keep.0, forKey: "size"); prefs.set(keep.1, forKey: "origin"); prefs.set(keep.3, forKey: "tile"); keep.4.forEach { prefs.set($0.1, forKey: $0.0) }; prefs.synchronize()
        print(bad == 0 ? "all passed" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }

    @objc private func toggleLogin() {
        do { SMAppService.mainApp.status == .enabled ? try SMAppService.mainApp.unregister() : try SMAppService.mainApp.register() }
        catch { NSAlert(error: error).runModal() }
    }
    func windowDidMove(_ n: Notification) { prefs.set(NSStringFromPoint(window.frame.origin), forKey: "origin"); carried() }
    func windowDidChangeBackingProperties(_ n: Notification) { backdrop.arrange(); dress(); tick() }
    func windowDidChangeOcclusionState(_ n: Notification) { tick() }
}

func runDesktopClock(resources: URL, signature: Signature?, offset: TimeInterval, stats: Bool) {
    do {
        let app = NSApplication.shared, d = DesktopClock(renderer: try Renderer(resources: resources, signature: signature), offset: offset, stats: stats)
        app.delegate = d; app.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { app.run() }
    } catch { FileHandle.standardError.write(Data("could not start: \(error)\n".utf8)); exit(1) }
}
