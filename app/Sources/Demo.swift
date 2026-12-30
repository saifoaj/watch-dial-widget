import AppKit
import AVFoundation
import CoreImage

/// A short film of the clock in use, to show to people: the desktop, the pointer, the menu and every feature once.
/// Drawn frame by frame by the clock's own code, with its own sounds, on one timeline. `Dial --demo out.mp4 --wall picture`.
struct DemoScript {
    static let fps = 60.0
    // when things happen, in seconds
    static let pointer = 0.8, grab = 1.85, carry = 3.5, zoom = 5.40, press = 8.7, drop = 12.35
    static let menuDate = 13.85, show = 14.85, menuStrap = 26.25, straps = [27.75, 29.25, 30.75], menuTurn = 32.45, over = 33.35, back = 38.35, away = 39.55, length = 41.6
    static let worn: [Strap] = [.taupe, .steel, .navy, .black]
    /// The desktop in points, and where the watch lies on it.
    static let screen = CGSize(width: 1512, height: 982), home = CGPoint(x: 300, y: 500), unit = 356 / 2.804
    static var leap: Double { show + Show.leapEnd - Quantieme.leap }
    static var showEnd: Double { show + Show.length }
    /// It is picked up and carried once round the desktop, across and up and down.
    static func watch(_ t: Double) -> CGPoint {
        let x = min(1, max(0, (t - grab - 0.10) / carry)), a = 2 * Double.pi * x * x * (3 - 2 * x); return CGPoint(x: home.x + 268 * (1 - cos(a)), y: home.y - 165 * sin(a))
    }

    static func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * t * (t * (6 * t - 15) + 10) }

    /// The camera: the point of the desktop in the middle of the picture, and pixels to a point.
    private static let shots: [(at: Double, over: Double, x: Double, y: Double, scale: Double)] = [
        (0, 0, 756, 500, 0.60), (0.75, 1.1, 566, 500, 1.0), (zoom, 1.2, 300, 491, 1.956), (press - 1.0, 1.0, 318, 500, 2.30), (drop + 0.75, 0.8, 300, 491, 1.956), (showEnd, 0.4, 320, 491, 1.956),
        (menuTurn - 0.3, 0.3, 300, 491, 1.956), (over + 0.75, 1.5, 300, 500, 2.75), (back - 0.55, 1.1, 300, 491, 1.956), (away, 1.4, 756, 500, 0.60)]
    static func camera(_ t: Double) -> (x: Double, y: Double, scale: Double) {
        var c = (x: shots[0].x, y: shots[0].y, scale: shots[0].scale)
        for s in shots.dropFirst() where t > s.at {
            let k = ease((t - s.at) / s.over), z = c.scale * pow(s.scale / c.scale, k)
            let u = abs(s.scale - c.scale) < 1e-6 ? k : (1 / z - 1 / c.scale) / (1 / s.scale - 1 / c.scale)          // the point it closes in on stays put
            c = (c.x + (s.x - c.x) * u, c.y + (s.y - c.y) * u, z)
        }
        return c
    }

    /// The pointer goes from place to place as a hand does: it sets off, and arrives, gently.
    private static let path: [(at: Double, x: Double, y: Double)] = [
        (pointer, 760, 1040), (grab - 0.15, 345, 585), (grab + 0.10, 345, 585), (grab + carry + 0.25, 345, 585), (6.1, 455, 640), (6.7, 460, 340), (7.3, 190, 300), (7.9, 150, 640), (press - 0.3, 493, 508), (press + 0.15, 493, 508), (press + 1.05, 493, 452), (press + 1.10, 493, 450), (press + 1.90, 494, 125), (press + 2.15, 494, 125), (press + 3.30, 490, 880), (drop + 0.15, 490, 880),
        (menuDate - 0.1, 175, 330), (menuDate + 0.12, 175, 330), (menuDate + 0.62, 262, 0), (showEnd - 0.15, 262, 0),
        (menuStrap - 0.05, 128, 330), (menuStrap + 0.10, 128, 330), (menuStrap + 0.55, 210, 1), (menuStrap + 0.68, 210, 1), (menuStrap + 1.15, 450, 2), (straps[0] - 0.1, 450, 2), (straps[0] + 0.9, 545, 800), (menuTurn - 0.5, 545, 800),
        (menuTurn - 0.05, 175, 330), (menuTurn + 0.10, 175, 330), (menuTurn + 0.60, 262, 3), (over - 0.05, 262, 3), (over + 1.0, 440, 640), (over + 1.9, 170, 650), (over + 2.8, 430, 560), (over + 3.7, 165, 600), (over + 4.5, 420, 690), (back + 0.9, 560, 900), (away + 0.8, 700, 1040)]
    /// Rows of the menu that the pointer goes for are written as small numbers above.
    static func hand(_ t: Double) -> CGPoint {
        func place(_ p: (at: Double, x: Double, y: Double)) -> CGPoint {
            switch p.y { case 0: DemoMenu(at: CGPoint(x: 175, y: 330)).middle(0, x: p.x); case 1: DemoMenu(at: CGPoint(x: 128, y: 330)).middle(DemoMenu.strap, x: p.x)
            case 2: DemoMenu(at: CGPoint(x: 128, y: 330)).choice(.steel, x: p.x); case 3: DemoMenu(at: CGPoint(x: 175, y: 330)).middle(2, x: p.x); default: CGPoint(x: p.x, y: p.y) }
        }
        if t > grab, t < grab + carry + 0.2 { let w = watch(t); return CGPoint(x: 345 + w.x - home.x, y: 585 + w.y - home.y) }
        guard let i = path.lastIndex(where: { $0.at <= t }) else { return place(path[0]) }; guard i + 1 < path.count else { return place(path[i]) }
        let a = place(path[i]), b = place(path[i + 1]), x = (t - path[i].at) / (path[i + 1].at - path[i].at), k = CGFloat(x * x * x * (x * (6 * x - 15) + 10)); return CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }
    /// Presses of the button, for the ring that shows them.
    static let presses = [grab, press, menuDate, show - 0.12, menuStrap, straps[0] - 0.12, menuTurn, over - 0.12]

    static let words: [(from: Double, to: Double, text: String)] = [
        (0.25, 1.9, "My watch, running live on my Mac"), (2.1, 5.3, "Drag it anywhere on the desktop"), (6.1, 8.2, "The light follows the mouse"), (press, 13.4, "Pull the crown to travel in time"),
        (show + Show.lead + 0.5, leap - 1.0, "The date hand goes round to the 15th…"), (leap + 0.2, leap + 2.1, "…and jumps to the 16th, like the real one"),
        (straps[0] - 0.1, straps[2] + 1.45, "A different strap every day"), (over + 0.9, back - 0.1, "Turn it over to see the movement at work")]
}

/// The clock's right-click menu, drawn as macOS draws it. Lengths in points, `y` downwards.
struct DemoMenu {
    let at: CGPoint
    static let width = 280.0, strap = 12, side = 188.0
    private enum Row { case note(String, String), item(String, more: Bool, tick: Bool), line, slider }
    private static let rows: [Row] = [.note("Quantième à date sautante", "Plays the leap from the 15th to the 16th"), .note("Pull the Crown", "Two days fly by. Or drag the crown yourself"), .note("Turn It Over", "The movement at work, through the glass back"), .note("Set the Moon on My Watch…", "Step by step, with the number of presses"), .line, .slider]
        + [("Small", false), ("Medium", false), ("Large", false), ("Extra Large", false)].map { .item($0.0, more: false, tick: $0.1) } + [.line, .item("Style", more: true, tick: false), .item("Strap", more: true, tick: false), .item("Effects", more: true, tick: false), .item("Open at Login", more: false, tick: false), .item("Quit", more: false, tick: false)]
    private static func height(_ r: Row) -> Double { switch r { case .note: 38; case .item: 24; case .line: 11; case .slider: 50 } }
    private func top(_ i: Int) -> Double { at.y + 5 + Self.rows.prefix(i).map(Self.height).reduce(0, +) }
    static var height: Double { rows.map(height).reduce(10, +) }
    func middle(_ i: Int, x: Double) -> CGPoint { CGPoint(x: x, y: top(i) + Self.height(Self.rows[i]) / 2) }
    private var beside: CGPoint { CGPoint(x: at.x + Self.width - 4, y: top(Self.strap) - 5) }
    func choice(_ s: Strap, x: Double) -> CGPoint { CGPoint(x: x, y: beside.y + 5 + 24 + 11 + 24 * (Double(Strap.allCases.firstIndex(of: s)!) + 0.5)) }

    /// `pointed` is the row under the pointer; `open` shows the straps as well.
    func draw(_ c: CGContext, pointer p: CGPoint, open: Bool, worn: Strap, alpha: Double, plate: (CGRect) -> Void) {
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }; NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        c.saveGState(); c.setAlpha(alpha); c.beginTransparencyLayer(auxiliaryInfo: nil); defer { c.endTransparencyLayer(); c.restoreGState() }
        let ink = NSColor(white: 0.10, alpha: 1), pale = NSColor(white: 0.40, alpha: 1), blue = NSColor(srgbRed: 0.04, green: 0.45, blue: 0.98, alpha: 1), inside = open && p.x > beside.x
        func say(_ s: String, _ x: Double, _ y: Double, _ size: Double, _ color: NSColor, right: Bool = false) { let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color]), z = a.size(); a.draw(at: NSPoint(x: right ? x - z.width : x, y: y - z.height / 2)) }
        func lit(_ r: CGRect) { c.addPath(CGPath(roundedRect: r, cornerWidth: 7, cornerHeight: 7, transform: nil)); c.setFillColor(blue.cgColor); c.fillPath() }
        plate(CGRect(x: at.x, y: at.y, width: Self.width, height: Self.height)); var y = at.y + 5
        for (i, r) in Self.rows.enumerated() {
            let h = Self.height(r), box = CGRect(x: at.x + 5, y: y, width: Self.width - 10, height: h); var on = !inside && box.contains(p); if case .line = r { on = false }; if case .slider = r { on = false }; if open && i == Self.strap { on = true }
            if on { lit(box) }; let a = on ? NSColor.white : ink, b = on ? NSColor(white: 1, alpha: 0.85) : pale
            switch r {
            case .note(let s, let n): say(s, at.x + 24, y + 12.5, 13, a); say(n, at.x + 24, y + 27.5, 11, b)
            case .item(let s, let more, let tick): say(s, at.x + 24, y + h / 2, 13, a); if tick { say("✓", at.x + 11, y + h / 2, 12, a) }; if more { say("›", at.x + Self.width - 16, y + h / 2 - 1, 16, a, right: true) }
            case .line: c.setFillColor(NSColor(white: 0, alpha: 0.12).cgColor); c.fill(CGRect(x: at.x + 14, y: y + 5, width: Self.width - 28, height: 1))
            case .slider:
                say("Size", at.x + 24, y + 13, 13, ink); say("356 pt", at.x + Self.width - 16, y + 13, 13, pale, right: true); let w = Self.width - 40, k = (356.0 - 120) / 780
                for (z, col) in [(w, NSColor(white: 0, alpha: 0.13)), (w * k, blue)] { c.addPath(CGPath(roundedRect: CGRect(x: at.x + 24, y: y + 33, width: z, height: 5), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)); c.setFillColor(col.cgColor); c.fillPath() }
                c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 0.5), blur: 3, color: NSColor(white: 0, alpha: 0.3).cgColor); c.setFillColor(.white); c.addPath(CGPath(roundedRect: CGRect(x: at.x + 24 + w * k - 11, y: y + 28, width: 22, height: 15), cornerWidth: 7.5, cornerHeight: 7.5, transform: nil)); c.fillPath(); c.restoreGState()
            }
            y += h
        }
        guard open else { return }; let q = beside, all = Strap.allCases; plate(CGRect(x: q.x, y: q.y, width: Self.side, height: 45 + 24 * Double(all.count))); say("A Different One Every Day", q.x + 22, q.y + 17, 13, ink); say("✓", q.x + 9, q.y + 17, 12, ink)
        c.setFillColor(NSColor(white: 0, alpha: 0.12).cgColor); c.fill(CGRect(x: q.x + 12, y: q.y + 34, width: Self.side - 24, height: 1))
        for (i, s) in all.enumerated() { let box = CGRect(x: q.x + 5, y: q.y + 40 + 24 * Double(i), width: Self.side - 10, height: 24), on = box.contains(p); if on { lit(box) }; say(s.rawValue, q.x + 22, box.midY, 13, on ? .white : ink); if s == worn { say("✓", q.x + 9, box.midY, 12, on ? .white : ink) } }
    }
}

/// Runs the clock through the script. Every frame is worked out from the one before, so stills are reached by running up to them.
final class DemoFilm {
    typealias S = DemoScript
    let r: Renderer, base: Date, W = 1080, H = 1920
    private let film: Show, fine: MTLTexture, space = CGColorSpace(name: CGColorSpace.sRGB)!, ci = CIContext(options: [.cacheIntermediates: false]), desk: CGImage, arrow: CGImage, place: Daylight.Place
    private var bodies = [Strap: MTLTexture](), pieces = [Strap: Renderer.Pieces](), behind: MTLTexture, back: Renderer.Back, suns = [Float: (MTLTexture, MTLTexture)](), parts = [String: MTLTexture]()
    private var travel: Travel?, laid = [String](), clicks = (rib: 0, at: 0.0, day: 0), lastShown: Date?, date: Double, lean = SIMD2<Float>(), rotor = Rotor(), still: (key: [Double], image: CGImage)?, soft: CGImage?, lastHand: Double?
    private static let stage = 806.0
    /// Sounds and when they fall.
    private(set) var sounds = [(at: Double, sound: Soundtrack, gain: Float)]()
    private var known = false
    /// Back to the start, with every sound known.
    func rewind() { known = true; travel = nil; laid = []; clicks = (0, 0, 0); lastShown = nil; date = Movement(base).date; lean = .zero; rotor = Rotor(); still = nil; lastHand = nil }
    private func hear(_ t: Double, _ c: Soundtrack.Clip) { if !known { sounds.append((t, Soundtrack(clip: c), 1)) } }

    init(_ r: Renderer, base: Date, wall: CGImage) {
        _ = NSApplication.shared          // without it there is no pointer to draw
        self.r = r; self.base = base; let m = Movement(base), zone = TimeZone.current; date = m.date; r.strap = S.worn[0]
        place = Daylight.place(zone: zone, list: try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8), at: base)
        // the show as a tall screen would have it: this wide, the watch grows as large as the picture allows
        film = Show(demo: Quantieme(from: m.date, today: m.date), x: Self.stage / 2, y: S.home.y, unit: S.unit, width: Self.stage, height: S.screen.height, strap: true); fine = r.bakeCloseUp()
        r.use(r.bake(m, samples: 320)); back = r.bakeBack(samples: 256); r.forgetRelief(); behind = r.bakeBody(width: 1400, strap: S.worn.last!, piece: .behind)
        for s in S.worn { bodies[s] = r.bakeBody(width: 1400, strap: s) }; var first: Renderer.Pieces?
        for s in S.worn { let p = r.pieces(width: 1400, strap: s, sunFrom: nil, casing: first.map { ($0.casing, nil) }); first = first ?? p; pieces[s] = p }
        for side in [Float(1), -1] { suns[side] = (r.bakeSun(m, side: side, samples: 64, size: 1152), r.bakeBody(width: 900, sunFrom: side)) }
        // the desktop: the picture, and a menu bar with a clock that agrees with the watch
        let w = Int(S.screen.width) * 2, h = Int(S.screen.height) * 2, c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.interpolationQuality = .high
        let k = max(CGFloat(w) / CGFloat(wall.width), CGFloat(h) / CGFloat(wall.height)), z = CGSize(width: CGFloat(wall.width) * k, height: CGFloat(wall.height) * k); c.draw(wall, in: CGRect(x: (CGFloat(w) - z.width) / 2, y: (CGFloat(h) - z.height) / 2, width: z.width, height: z.height))
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 2, y: -2); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        func say(_ s: String, _ x: Double, bold: Bool = false, right: Bool = false) { let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 13.5, weight: bold ? .bold : .medium), .foregroundColor: NSColor.white]), q = a.size(); a.draw(at: NSPoint(x: right ? x - q.width : x, y: 17 - q.height / 2)) }
        func symbol(_ n: String, _ x: Double, _ size: Double) { if let i = NSImage(systemSymbolName: n, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .medium).applying(.init(paletteColors: [.white]))) { i.draw(in: NSRect(x: x - i.size.width / 2, y: 17 - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) } }
        symbol("apple.logo", 28, 15); var x = 56.0; for (i, s) in ["Finder", "File", "Edit", "View", "Go", "Window", "Help"].enumerated() { say(s, x, bold: i == 0); x += NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 13.5, weight: i == 0 ? .bold : .medium)]).size().width + 21 }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "EEE d MMM  HH:mm"; say(f.string(from: base), 1494, right: true); symbol("switch.2", 1354, 13); symbol("magnifyingglass", 1318, 13); symbol("wifi", 1282, 13); symbol("battery.75percent", 1242, 15)
        NSGraphicsContext.restoreGraphicsState(); desk = c.makeImage()!
        let a = NSCursor.arrow.image; var box = NSRect(x: 0, y: 0, width: a.size.width * 6, height: a.size.height * 6); arrow = a.cgImage(forProposedRect: &box, context: nil, hints: [.interpolation: NSImageInterpolation.high.rawValue])!
        plan()
    }

    /// The sounds that do not depend on how the crown is turned.
    private func plan() {
        sounds.append((S.show, Soundtrack(show: film, beat: nil, pan: 0), 0.55))
        for (i, t) in S.straps.enumerated() { sounds.append((t, Soundtrack(changeTo: S.worn[i + 1], from: S.worn[i], pan: 0), 1)) }
        for t in [S.over, S.back] { sounds.append((t, Soundtrack(turning: 0), 1.2)) }
    }

    private func now(_ t: Double) -> Date { base.addingTimeInterval(t) }
    private func calendar(_ m: Movement) {
        let home = Movement(base)
        for (i, p) in Renderer.Part.allCases.enumerated() where laid[i] != p.says(m) {
            let s = p.says(m), k = "\(p) \(s)"; if s == p.says(home) { r.lay(p, nil) } else { if parts[k] == nil { var at = m; if p == .moon { at.moon = m.moon.rounded() }; parts[k] = r.trace(p, at: at, samples: p == .moon ? 72 : 96) }; r.lay(p, parts[k]) }; laid[i] = s
        }
    }
    private func shine(_ at: Date, days: Double, _ dt: Double) {          // as on the desktop
        let s = Daylight.sun(at: at, place), l = Daylight(height: s.height, rising: s.rising), k = Float(1 - exp(-dt / 0.11)), w = Float(1 / (1 + pow(days / 1.1, 2))); var n = r.light; let even = SIMD3<Float>(0.80, 0.78, 0.76)
        n.ambient += (even + (l.ambient - even) * w - n.ambient) * k; n.night += (l.night * w - n.night) * k; if n.side != l.side, n.sun.x < 0.02 || !n.sunny { n.side = l.side; n.sun = .zero }
        n.sun += ((n.side == l.side ? l.sun * w : .zero) - n.sun) * k; if n.sun.x < 0.003, !l.sunny { n.sun = .zero }; r.light = n; let sun = n.sunny ? suns[n.side] : nil; r.sunDial = sun?.0; r.sunBody = sun?.1
    }

    /// The clock at `t`, having been at `t - dt`; draws it into `c` when there is one.
    func step(_ t: Double, _ dt: Double, into c: CGContext?) {
        let cam = S.camera(t), at = S.watch(t), p = S.hand(t), before = S.hand(t - dt); var m = Movement(now(t)), run = 0.0, sweep = 0.0; m.date = Movement(base).date; m.moon = Movement(base).moon
        // the lean follows the pointer as it does on the desktop
        let showing = t >= S.show && t < S.showEnd, far = hypot(p.x - at.x, p.y - at.y), aim = showing ? lean : t > S.pointer && far > 1 && t < S.away ? SIMD2(Float((p.x - at.x) / far), Float((p.y - at.y) / far)) * 0.15 * Float(tanh(far / (1.1 * 356))) : .zero
        lean += (aim - lean) * Float(1 - exp(-dt * 9)); r.lean = lean
        // the crown
        if t >= S.press, travel == nil, laid.isEmpty { travel = Travel(at: t, stopped: now(t)); r.beginTurning(m); laid = Renderer.Part.allCases.map { $0.says(m) }; clicks = (0, 0, m.dayOfMonth); hear(t, .pull) }
        if var x = travel {
            if t < S.drop, p.y != before.y { x.turn(before.y - p.y, over: dt, radius: 0.188 * S.unit) }; if t >= S.drop { x.release(at: S.drop, now: now(t)) }; x.step(dt); travel = x
            if let at = x.shown(at: t, now: now(t)) {
                let sec = x.seconds(at: t, now: Movement(now(t)).seconds); m = Movement(at); m.seconds = sec; run = at.timeIntervalSince(lastShown ?? at); lastShown = at; shine(at, days: abs(run) / 86400 / dt, dt); calendar(m)
                let ribs = abs(x.speed) / Travel.flute / 120, rib = Int((x.angle / Travel.flute).rounded(.down)); r.crown = SIMD3(Float(0.062 * x.pull(at: t)), Float(x.angle.remainder(dividingBy: Travel.flute)), Float(min(1, max(0, ribs - 0.12) / 0.4)))
                if rib != clicks.rib, !x.released, t - clicks.at > 0.034 { clicks.at = t; hear(t, .tick) }; clicks.rib = rib
                if m.dayOfMonth != clicks.day, t - clicks.at > 0.02 { clicks.day = m.dayOfMonth; hear(t, .day) }
                if let q = x.pushed, t >= q, clicks.at < q { clicks.at = q + 1; hear(t, .push) }
                let gap = (m.date - date).truncatingRemainder(dividingBy: 360), way = gap > 180 ? gap - 360 : gap < -180 ? gap + 360 : gap; sweep = way * (1 - exp(-dt * 24)); date += sweep; if abs(sweep) >= 60 { sweep = 0 }
            } else { travel = nil; r.endTurning(); r.crown = .zero; r.light = Daylight(); r.sunDial = nil; r.sunBody = nil; date = m.date; lastShown = nil }
        }
        if t >= S.show { date = m.date }
        m.date = date.truncatingRemainder(dividingBy: 360)
        // straps
        let k = S.straps.lastIndex { t >= $0 }, change = StrapChange(reach: 482 / S.unit - 1.0), moment = k.flatMap { change.at(t - S.straps[$0]) }, old = S.worn[k ?? 0], new = S.worn[k.map { $0 + 1 } ?? 0]; r.strap = moment?.next == false ? old : new
        // over and back
        var angle: (Double, Double)?, rear = false
        for (start, to) in [(S.over, true), (S.back, false)] where t >= start { let f = Flip(toBack: to); rear = to; if let a = f.angle(at: t - start) { let b = f.angle(at: t - start + dt / 2) ?? a; angle = (a, b); if t - start > Flip.hold { rotor.kick((b - a) * 2 / dt * dt * (to ? -2.2 : 2.2)) } } }
        rotor.step(dt, leanX: Double(lean.x), leanY: Double(lean.y)); guard let c else { return }

        // the desktop, seen by the camera
        let s = cam.scale, view = CGAffineTransform(translationX: CGFloat(W) / 2 - cam.x * s, y: CGFloat(H) / 2 - cam.y * s).scaledBy(x: s, y: s), key = [cam.x, cam.y, cam.scale]          // points of the desktop to pixels, y downwards
        if still?.key != key { still = (key, backdrop(view)) }; c.draw(still!.image, in: CGRect(x: 0, y: 0, width: W, height: H))
        let u = S.unit * s, rect = SIMD4<Float>(Float((cam.x - at.x) / S.unit), Float((cam.y - at.y) / S.unit), Float(Double(W) / 2 / u), Float(Double(H) / 2 / u)), full = CGRect(x: 0, y: 0, width: W, height: H)
        c.saveGState(); c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: 1, y: -1); c.concatenate(view); c.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: S.screen), cornerWidth: 16, cornerHeight: 16, transform: nil)); c.clip(); c.concatenate(view.inverted()); c.scaleBy(x: 1, y: -1); c.translateBy(x: 0, y: -CGFloat(H))
        var B = Renderer.Beating(); let w = Balance.at(t, open: 1 / 120); B.rotor = Float(rotor.angle); B.blur = Float(abs(rotor.speed) / 120); B.balance = Float(w.angle); B.swing = Float(w.sweep); B.wheel = Float(rotor.wound.truncatingRemainder(dividingBy: 2 * .pi))
        if showing, var o = film.scene(at: t - S.show) {
            if soft == nil { soft = ci.createCGImage(CIImage(cgImage: still!.image).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 60]).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.8]), from: full) }
            c.saveGState(); c.setAlpha(o.blur); c.draw(soft!, in: full); c.restoreGState()
            o.x += S.home.x - Self.stage / 2 - cam.x + Double(W) / 2 / s; o.y += Double(H) / 2 / s - cam.y; o.leanX += Double(lean.x) * (1 - S.ease((t - S.show - 0.25) / 1.3) + S.ease((t - S.showEnd + 1.3) / 1.3)); o.leanY += Double(lean.y) * (1 - S.ease((t - S.show - 0.25) / 1.3) + S.ease((t - S.showEnd + 1.3) / 1.3))
            c.draw(r.stagePicture(m, o, sweep: min(30, max(0, o.hand - (lastHand ?? o.hand))), body: bodies[.taupe]!, fine: fine, scale: s, width: W, height: H)!, in: full); lastHand = o.hand
        } else if let a = angle, a.0 > 0.0004, a.0 < .pi - 0.0004 {
            c.draw(r.turnPicture(m, back, B, Renderer.Sides(front: bodies[.black], behind: behind), angle: a, disc: 1100, width: W, height: H, rect: rect), in: full)
        } else if angle.map({ $0.0 > 1 }) ?? rear {
            let keep = r.lean; r.lean = .zero; c.draw(r.bodyPicture(behind, width: W, height: H, rect: rect, asLit: true), in: full); r.lean = keep; let half = rect.z
            c.draw(r.backPicture(back, B, size: W, rect: SIMD4(rect.x, rect.y, half, half)), in: CGRect(x: 0, y: (H - W) / 2, width: W, height: W))
        } else {
            if let x = moment { c.draw(r.swapPicture(pieces[r.strap]!, r.strap, x, width: W, height: H, rect: rect), in: full) } else { c.draw(r.bodyPicture(bodies[r.strap]!, width: W, height: H, rect: rect, asLit: true), in: full) }
            let half = 1.459 * u, x = CGFloat(W) / 2 + (at.x - cam.x) * s, y = CGFloat(H) / 2 - (at.y - cam.y) * s; c.clip(to: CGRect(x: x - half, y: y - half, width: half * 2, height: half * 2)); c.draw(r.snapshot(m, size: W, sweep: sweep, run: run, height: H, rect: rect, asLit: true), in: full)
        }
        c.restoreGState(); c.saveGState(); c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: 1, y: -1); c.concatenate(view)
        // the menu, the pointer and its presses
        for (start, end, at) in [(S.menuDate, S.show - 0.08, CGPoint(x: 175, y: 330)), (S.menuStrap, S.straps[0] - 0.08, CGPoint(x: 128, y: 330)), (S.menuTurn, S.over - 0.08, CGPoint(x: 175, y: 330))] where t > start + 0.03 && t < end + 0.16 {
            let seen = c.makeImage()!, open = start == S.menuStrap && t > start + 0.62
            DemoMenu(at: at).draw(c, pointer: p, open: open, worn: r.strap, alpha: min(1, (t - start - 0.03) / 0.07) * (1 - min(1, max(0, (t - end) / 0.16)))) { box in self.plate(c, box, seen, view) }
        }
        for q in S.presses where t >= q && t < q + 0.4 { let x = (t - q) / 0.4, at = S.hand(q), d = 7 + 17 * (1 - (1 - x) * (1 - x)); c.setStrokeColor(CGColor(gray: 1, alpha: 0.85 * (1 - x))); c.setLineWidth(2.2); c.strokeEllipse(in: CGRect(x: at.x - d, y: at.y - d, width: d * 2, height: d * 2)) }
        if t > S.pointer, t < S.away + 0.8, t < S.show + 0.05 || t > S.showEnd - 0.1 { let h = NSCursor.arrow.hotSpot, i = NSCursor.arrow.image.size, z = CGSize(width: i.width * 1.1, height: i.height * 1.1); c.saveGState(); c.translateBy(x: p.x - h.x / i.width * z.width, y: p.y - h.y / i.height * z.height + z.height); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high; c.draw(arrow, in: CGRect(origin: .zero, size: z)); c.restoreGState() }
        c.restoreGState()
        for q in S.words where t > q.from && t < q.to { caption(c, q.text, S.ease((t - q.from) / 0.35) * (1 - S.ease((t - q.to + 0.3) / 0.3)), rise: 1 - S.ease((t - q.from) / 0.45)) }
    }

    /// Frosted glass: what lies behind, blurred and brightened.
    private func plate(_ c: CGContext, _ box: CGRect, _ seen: CGImage, _ view: CGAffineTransform) {
        let px = box.applying(view), low = CGRect(x: px.minX, y: CGFloat(H) - px.maxY, width: px.width, height: px.height), shape = CGPath(roundedRect: box, cornerWidth: 12, cornerHeight: 12, transform: nil)
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -14), blur: 44, color: CGColor(gray: 0, alpha: 0.42)); c.addPath(shape); c.setFillColor(CGColor(gray: 0.9, alpha: 1)); c.fillPath(); c.restoreGState()
        let soft = CIImage(cgImage: seen).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 34]); guard let i = ci.createCGImage(soft, from: low) else { return }
        c.saveGState(); c.addPath(shape); c.clip(); c.saveGState(); c.translateBy(x: 0, y: box.midY * 2); c.scaleBy(x: 1, y: -1); c.draw(i, in: box); c.restoreGState(); c.setFillColor(CGColor(gray: 0.97, alpha: 0.86)); c.fill(box); c.restoreGState()
        c.addPath(CGPath(roundedRect: box.insetBy(dx: 0.25, dy: 0.25), cornerWidth: 12, cornerHeight: 12, transform: nil)); c.setStrokeColor(CGColor(gray: 1, alpha: 0.55)); c.setLineWidth(0.5); c.strokePath()
    }

    private func caption(_ c: CGContext, _ s: String, _ k: Double, rise: Double) {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 44, weight: .semibold), .foregroundColor: NSColor.white]), z = a.size(), box = CGRect(x: (CGFloat(W) - z.width) / 2 - 38, y: 176 - 26 * rise, width: z.width + 76, height: z.height + 38)
        c.saveGState(); c.setAlpha(k); c.beginTransparencyLayer(auxiliaryInfo: nil); c.addPath(CGPath(roundedRect: box, cornerWidth: box.height / 2, cornerHeight: box.height / 2, transform: nil)); c.setFillColor(CGColor(gray: 0.04, alpha: 0.72)); c.fillPath()
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); a.draw(at: NSPoint(x: box.minX + 38, y: box.minY + 19)); NSGraphicsContext.restoreGraphicsState(); c.endTransparencyLayer(); c.restoreGState()
    }

    /// The desktop on its laptop, without the watch.
    private func backdrop(_ view: CGAffineTransform) -> CGImage {
        let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!; c.interpolationQuality = .high
        let whole = CGRect(origin: .zero, size: S.screen), tones = CGGradient(colorsSpace: space, colors: [CGColor(srgbRed: 0.17, green: 0.18, blue: 0.20, alpha: 1), CGColor(srgbRed: 0.055, green: 0.058, blue: 0.066, alpha: 1)] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(tones, startCenter: CGPoint(x: W / 2, y: H / 2), startRadius: 0, endCenter: CGPoint(x: W / 2, y: H / 2), endRadius: CGFloat(H) * 0.62, options: .drawsAfterEndLocation)
        c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: 1, y: -1); c.concatenate(view); func round(_ r: CGRect, _ k: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil) }
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -30), blur: 70, color: CGColor(gray: 0, alpha: 0.6)); c.addPath(round(whole.insetBy(dx: -19, dy: -19), 34)); c.setFillColor(CGColor(gray: 0.52, alpha: 1)); c.fillPath(); c.restoreGState()
        c.addPath(round(whole.insetBy(dx: -17, dy: -17), 32)); c.setFillColor(CGColor(gray: 0.015, alpha: 1)); c.fillPath()
        c.saveGState(); c.addPath(round(whole, 16)); c.clip(); c.translateBy(x: 0, y: S.screen.height); c.scaleBy(x: 1, y: -1); c.draw(desk, in: whole); c.restoreGState()
        c.addPath(round(CGRect(x: 756 - 92, y: -8, width: 184, height: 40), 9)); c.setFillColor(CGColor(gray: 0.015, alpha: 1)); c.fillPath()
        // the edge of the lower half
        let deck = CGRect(x: -92, y: S.screen.height + 18, width: S.screen.width + 184, height: 30), metal = CGGradient(colorsSpace: space, colors: [CGColor(gray: 0.80, alpha: 1), CGColor(gray: 0.62, alpha: 1), CGColor(gray: 0.30, alpha: 1)] as CFArray, locations: [0, 0.4, 1])!
        c.saveGState(); let lip = CGMutablePath(); lip.move(to: CGPoint(x: deck.minX, y: deck.minY)); lip.addLine(to: CGPoint(x: deck.maxX, y: deck.minY)); lip.addLine(to: CGPoint(x: deck.maxX, y: deck.minY + 10)); lip.addQuadCurve(to: CGPoint(x: deck.maxX - 60, y: deck.maxY), control: CGPoint(x: deck.maxX - 6, y: deck.maxY)); lip.addLine(to: CGPoint(x: deck.minX + 60, y: deck.maxY)); lip.addQuadCurve(to: CGPoint(x: deck.minX, y: deck.minY + 10), control: CGPoint(x: deck.minX + 6, y: deck.maxY)); lip.closeSubpath()
        c.addPath(lip); c.clip(); c.drawLinearGradient(metal, start: CGPoint(x: 0, y: deck.minY), end: CGPoint(x: 0, y: deck.maxY), options: []); c.addPath(round(CGRect(x: 756 - 130, y: deck.minY - 12, width: 260, height: 22), 10)); c.setFillColor(CGColor(gray: 0.36, alpha: 1)); c.fillPath(); c.restoreGState()
        return c.makeImage()!
    }

    /// Everything that sounds, laid on one track.
    func mix() -> (left: [Float], right: [Float]) {
        let n = Int(S.length * Soundtrack.rate); var l = [Float](repeating: 0, count: n), r = l
        for s in sounds { let from = Int((s.at * Soundtrack.rate).rounded()); for i in max(0, -from)..<max(max(0, -from), min(s.sound.left.count, n - from)) { l[from + i] += s.sound.left[i] * s.gain; r[from + i] += s.sound.right[i] * s.gain } }
        let fade = Int(0.5 * Soundtrack.rate), loud: Float = 2.4; for i in 0..<n { let k = min(1, Float(n - 1 - i) / Float(fade), Float(i) / 2400) * loud; l[i] = 0.93 * tanh(l[i] * k); r[i] = 0.93 * tanh(r[i] * k) }
        return (l, r)
    }
}

/// `--demo out.mp4`, or with `--at 1,2.5` only those moments, as pictures beside it.
func makeDemo(_ r: Renderer, to out: String, base: Date, wall: CGImage, at moments: [Double]) throws {
    let t0 = Date(), film = DemoFilm(r, base: base, wall: wall), dt = 1 / DemoScript.fps, total = Int(DemoScript.length * DemoScript.fps), space = CGColorSpace(name: CGColorSpace.sRGB)!; print(String(format: "lit in %.1f s", Date().timeIntervalSince(t0)))
    if !moments.isEmpty {
        let wanted = Set(moments.map { Int(($0 * DemoScript.fps).rounded()) })
        for i in 0...wanted.max()! {
            guard wanted.contains(i) else { film.step(Double(i) * dt, dt, into: nil); continue }
            let c = CGContext(data: nil, width: film.W, height: film.H, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!; let a = Date(); film.step(Double(i) * dt, dt, into: c); writePNG(c.makeImage()!, out + String(format: "-%05.2f.png", Double(i) * dt)); print(String(format: "%.2f s drawn in %.0f ms", Double(i) * dt, Date().timeIntervalSince(a) * 1000))
        }
        return
    }
    let url = URL(fileURLWithPath: out); try? FileManager.default.removeItem(at: url); let w = try AVAssetWriter(outputURL: url, fileType: .mp4); w.shouldOptimizeForNetworkUse = true
    let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: film.W, AVVideoHeightKey: film.H, AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(option("--rate") ?? "") ?? 6_500_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoExpectedSourceFrameRateKey: 60, AVVideoMaxKeyFrameIntervalKey: 120]])
    let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Soundtrack.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
    let pool = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: film.W, kCVPixelBufferHeightKey as String: film.H])
    v.expectsMediaDataInRealTime = false; a.expectsMediaDataInRealTime = false; w.add(v); w.add(a); guard w.startWriting() else { throw w.error! }; w.startSession(atSourceTime: .zero)
    let t1 = Date(); for i in 0..<total { film.step(Double(i) * dt, dt, into: nil) }; film.rewind(); print(String(format: "run through in %.1f s", Date().timeIntervalSince(t1))); fflush(stdout)
    let (l, q) = film.mix(), n = l.count, piece = 4800; var heard = 0, f: CMAudioFormatDescription?
    var asbd = AudioStreamBasicDescription(mSampleRate: Soundtrack.rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &f)
    /// The next piece of sound.
    func sound() throws {
        let m = min(piece, n - heard); var s = [Int16](repeating: 0, count: m * 2); for i in 0..<m { s[2 * i] = Int16(l[heard + i] * 32767); s[2 * i + 1] = Int16(q[heard + i] * 32767) }
        var block: CMBlockBuffer?, sample: CMSampleBuffer?; CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: m * 4, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: m * 4, flags: 0, blockBufferOut: &block); CMBlockBufferReplaceDataBytes(with: s, blockBuffer: block!, offsetIntoDestination: 0, dataLength: m * 4)
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: f!, sampleCount: m, presentationTimeStamp: CMTime(value: Int64(heard), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &sample); if !a.append(sample!) { throw w.error! }; heard += m; if heard == n { a.markAsFinished() }          // or the pictures would wait for more of it
    }
    for i in 0..<total {
        while heard < n, Double(heard) / Soundtrack.rate < Double(i) * dt + 1, a.isReadyForMoreMediaData { try sound() }
        try autoreleasepool {
            while !v.isReadyForMoreMediaData { if w.status == .failed { throw w.error! }; if heard < n, a.isReadyForMoreMediaData { try sound() } else { usleep(1500) } }
            var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool.pixelBufferPool!, &b); let p = b!; CVPixelBufferLockBaseAddress(p, [])
            let c = CGContext(data: CVPixelBufferGetBaseAddress(p), width: film.W, height: film.H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(p), space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            film.step(Double(i) * dt, dt, into: c); CVPixelBufferUnlockBaseAddress(p, []); if !pool.append(p, withPresentationTime: CMTime(value: Int64(i), timescale: 60)) { throw w.error! }
        }
        if i % 300 == 299 { print(String(format: "%d of %d frames, %.0f s", i + 1, total, Date().timeIntervalSince(t1))); fflush(stdout) }
    }
    v.markAsFinished()
    while heard < n { while !a.isReadyForMoreMediaData { if w.status == .failed { throw w.error! }; usleep(1500) }; try sound() }
    let done = DispatchSemaphore(value: 0); w.finishWriting { done.signal() }; done.wait(); if w.status != .completed { throw w.error! }
    print(String(format: "%d frames in %.0f s, loudest %.2f, %@", total, Date().timeIntervalSince(t1), max(l.map(abs).max()!, q.map(abs).max()!), out))
}
