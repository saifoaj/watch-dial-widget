import Foundation

/// The watch turned over on its upright axis, from the dial to the movement or back. Angles in radians: 0 shows the dial, pi the back.
struct Flip {
    let toBack: Bool
    static let length = 1.05
    /// The watch as it stands is drawn for this long at either end, while one window hands over to the other.
    static let hold = 0.05

    /// Nil once it is over.
    func angle(at t: Double) -> Double? {
        if t >= Self.length + 2 * Self.hold { return nil }
        let x = min(1, max(0, (t - Self.hold) / Self.length)), k = x * x * x * (x * (6 * x - 15) + 10); return .pi * (toBack ? k : 1 - k)
    }
}

/// The rotor: a half disc of gold on a ball bearing, always hanging towards the lowest point. Its angle runs clockwise as seen from behind.
struct Rotor {
    private(set) var angle = 0.0, speed = 0.0
    /// What it has wound: the winding wheel turns the same way whichever way the rotor goes.
    private(set) var wound = 0.0
    /// Swings a second when it hangs freely, and how quickly the bearing calms it.
    static let hertz = 1.05, drag = 1.15
    /// How far the lean of the watch tips it: a full lean to the side is about forty degrees.
    static let tip = 5.6

    /// The angle at which it would come to rest. `x` and `y` are the lean of the watch, to the right and down.
    static func rest(_ x: Double, _ y: Double) -> Double { atan2(-tip * x, max(0.25, 1 + 0.5 * tip * y)) }
    /// `pushX` and `pushY`: how hard the watch itself is being moved, right and down, in units of gravity.
    mutating func step(_ dt: Double, leanX: Double = 0, leanY: Double = 0, pushX: Double = 0, pushY: Double = 0) {
        let w = 2 * .pi * Self.hertz, n = max(1, Int((min(dt, 0.1) * 480).rounded(.up))), h = min(dt, 0.1) / Double(n), was = angle
        let gx = Self.tip * leanX - pushX, gy = max(0.25, 1 + 0.5 * Self.tip * leanY) - pushY
        for _ in 0..<n { speed += (-w * w * (gy * sin(angle) + gx * cos(angle)) - 2 * Self.drag * speed) * h; angle += speed * h }
        speed = min(40, max(-40, speed)); if angle > .pi { angle -= 2 * .pi }; if angle < -.pi { angle += 2 * .pi }
        wound += abs((angle - was).remainder(dividingBy: 2 * .pi)) * 1.6
    }
    /// The jolt of being turned over.
    mutating func kick(_ v: Double) { speed += v }
}

/// The balance: 28,800 half swings an hour, passing the middle on every beat of the seconds hand.
enum Balance {
    static let reach = 285 * Double.pi / 180
    /// `t` in seconds; the angle, and how far it goes in the time a frame is open.
    static func at(_ t: Double, open: Double) -> (angle: Double, sweep: Double) {
        let p = 2 * .pi * (t * Movement.beatsPerSecond / 2).truncatingRemainder(dividingBy: 1); return (reach * sin(p), reach * cos(p) * 2 * .pi * Movement.beatsPerSecond / 2 * open)
    }
}
