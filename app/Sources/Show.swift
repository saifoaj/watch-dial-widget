import Foundation

/// What the camera and the lights do at one instant. Lengths in points, `y` downwards from the top of the screen.
struct Scene {
    var x = 0.0, y = 0.0, unit = 1.0              // where the dial's centre is, and how long a dial unit is
    var roll = 0.0, blur = 0.0, dim = 0.0         // degrees; desktop blurred, desktop black
    var key = 1.0, head = 0.0, rim = 0.0, sweep = -4.0      // dial light, light running round the bezel, light crossing the dial
    var focus = 0.0, flash = 0.0, trail = 0.0, ripple = -1.0, sparks = -1.0
    var strap = 1.0, hand = 0.0
    var leanX = 0.0, leanY = 0.0, day = 1.0       // the watch's own lean, and how much of the desktop's daylight is on it

    static func mix(_ a: Scene, _ b: Scene, _ k: Double) -> Scene {
        func m(_ p: KeyPath<Scene, Double>) -> Double { a[keyPath: p] + (b[keyPath: p] - a[keyPath: p]) * k }
        return Scene(x: m(\.x), y: m(\.y), unit: a.unit * pow(b.unit / a.unit, k), roll: m(\.roll), blur: m(\.blur), dim: m(\.dim), key: m(\.key), head: a.head, rim: m(\.rim), sweep: k > 0 && a.sweep > 3.9 ? a.sweep : m(\.sweep),
                     focus: m(\.focus), flash: a.flash * (1 - k), trail: a.trail * (1 - k), ripple: -1, sparks: -1, strap: m(\.strap), hand: a.hand, leanX: m(\.leanX), leanY: m(\.leanY), day: m(\.day))
    }
}

/// The demonstration as a short film: the watch rises off the desktop into the dark, a light runs round its bezel
/// and across the dial, the camera closes in as the days slow down, and pulls back after the leap.
/// The date hand itself keeps to `Quantieme`.
struct Show {
    let demo: Quantieme, home: Scene, width: Double, height: Double, strap: Bool
    /// For people who ask their Mac for less motion: the watch stays where it is and only the desktop darkens.
    var calm = false
    /// Set to cut the film short; the watch then goes straight home.
    var cut: Double?

    static let lead = 2.7
    static let length = lead + Quantieme.length + 0.5
    static let leapEnd = lead + Quantieme.leapStart + Quantieme.leap
    static let escape = 0.85

    init(demo: Quantieme, x: Double, y: Double, unit: Double, width: Double, height: Double, strap: Bool, leanX: Double = 0, leanY: Double = 0) {
        self.demo = demo; self.width = width; self.height = height; self.strap = strap
        home = Scene(x: x, y: y, unit: unit, strap: strap ? 1 : 0, hand: demo.today, leanX: leanX, leanY: leanY)
    }

    private static func smooth(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
    private static func glide(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * t * (t * (6 * t - 15) + 10) }

    func scene(at t: Double) -> Scene? {
        guard let c = cut, t > c else { return t < Self.length ? film(t) : nil }
        if t >= c + Self.escape { return nil }
        let a = film(min(c, Self.length)); var s = Scene.mix(a, home, Self.glide((t - c) / Self.escape))
        var to = demo.today; while to < a.hand - 1e-6 { to += 360 }
        s.hand = a.hand + (to - a.hand) * Self.smooth((t - c) / 0.7); return s
    }

    private func film(_ t: Double) -> Scene {
        typealias Q = Quantieme; let q = t - Self.lead, s = Self.smooth, g = Self.glide, x = q - Q.leapStart - Q.leap
        let eleventh = Q.firstDay + Q.pace.prefix(10).reduce(0, +)
        var o = home; o.hand = q < 0 ? demo.from : demo.angle(at: q) ?? demo.today
        if calm { o.blur = s(t / 1.2) * (1 - s((q - Q.length + 0.8) / 1.2)); o.dim = 0.7 * o.blur; return o }
        let rise = g((t - 0.25) / 1.3), back = g((q - Q.length + 0.8) / 1.3), away = rise * (1 - back)
        // the camera closes in on the gap between the 15th and the 16th
        let push = g((q - Q.firstDay - 0.9) / (Q.leapStart - Q.firstDay - 1.0)) * (1 - g((q - Q.leapStart - Q.leap - 0.35) / 1.0))
        let large = min(width * 0.62, height * 0.80) / 2.804
        o.unit = home.unit * pow(large / home.unit, away) * pow(1.55, push) * (1 - 0.035 * sin(.pi * min(1, max(0, t / 0.34))))
        o.x = home.x + (width / 2 - home.x) * away; o.y = home.y + (height / 2 - home.y) * away - 0.62 * o.unit * push
        o.roll = -7 * sin(.pi * rise) + 5 * sin(.pi * back)
        o.blur = s(t / 0.7) * (1 - s((q - Q.length + 0.35) / 0.8)); o.dim = s((t - 0.2) / 1.05) * (1 - s((q - Q.length + 0.55) / 0.95))
        // it leans as it flies and sways a little under the lights, so the steel stays alive; the leap knocks it
        let sway = away * (1 - 0.45 * push), knock = x >= 0 ? exp(-6 * x) * cos(2 * .pi * 5 * x) : 0
        o.leanX = home.leanX * (1 - away) + sway * 0.10 * sin(1.15 * t - 0.6) + (width / 2 - home.x) / width * 0.34 * sin(.pi * rise) - 0.05 * knock
        o.leanY = home.leanY * (1 - away) + sway * 0.07 * cos(0.85 * t) - 0.05 * knock
        o.day = (1 - s((t - 0.5) / 0.9)) + s((q - Q.length + 0.6) / 0.9)
        // lights out as it arrives, then one light round the bezel and one across the dial
        o.key = 1 - 0.996 * s((t - 0.55) / 0.8) * (1 - s((t - 3.2) / 0.1))
        o.head = 1.3 * s((t - 1.15) / 1.25); o.rim = s((t - 1.1) / 0.25) * (1 - s((t - 2.35) / 0.6)); o.sweep = -4 + 8 * min(1, max(0, (t - 1.7) / 1.3))
        o.focus = s((q - eleventh) / (Q.leapStart - eleventh - 0.15)) * (1 - s((x + 0.05) / 0.25))
        if x > -0.02 { o.flash = exp(-max(0, x) / 0.17) }
        if q > Q.leapStart { o.trail = exp(-max(0, x) / 0.32) }
        if x >= 0 {
            o.ripple = x < 1 ? x : -1; o.sparks = x < 1.4 ? x : -1
            let kick = 0.030 * o.unit * exp(-8 * x) * cos(2 * .pi * 8 * x)       // the hand arrives heading up and to the left
            o.x -= kick; o.y -= kick; o.unit *= 1 + 0.045 * exp(-7 * x)
        }
        o.strap = strap ? 1 : s((t - 0.7) / 0.6) * (1 - s((q - Q.length + 0.5) / 0.5))
        return o
    }
}
