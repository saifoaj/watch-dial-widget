import Foundation

/// The crown pulled out: the watch stops, turning the crown carries it through hours or days, and letting go brings it home.
/// Times of day are on the clock of `CACurrentMediaTime`.
struct Travel {
    /// When the crown was pulled, and the moment the hands stopped at.
    let pulled: Double, stopped: Date
    /// Seconds turned so far, and how far the crown itself has turned, in radians: up is forwards.
    private(set) var ahead: Double, angle = 0.0, speed = 0.0
    private var goal: Double, wound = 0.0, letGo: (at: Double, gap: Double)?

    static let farthest = 400 * 86400.0
    /// One flute of the crown.
    static let flute = 2 * Double.pi / 17
    init(at t: Double, stopped: Date, ahead: Double = 0) { pulled = t; self.stopped = stopped; self.ahead = ahead; goal = ahead }

    /// Minutes for each point of turning: fine when slow, days in one sweep when quick.
    static func gear(_ pointsPerSecond: Double) -> Double { min(45, 1.4 * (1 + pow(abs(pointsPerSecond) / 230, 2))) }
    mutating func turn(_ points: Double, over dt: Double, radius: Double) {
        guard letGo == nil else { return }
        goal = min(Self.farthest, max(-Self.farthest, goal + points * 60 * Self.gear(points / max(dt, 1 / 240)))); wound += points / radius
    }
    /// Sets the time reached directly; for the demonstration.
    mutating func go(to seconds: Double, wound w: Double) { goal = seconds; wound = w }
    /// Follows the hand smoothly between its movements.
    mutating func step(_ dt: Double) {
        let k = 1 - exp(-min(dt, 0.05) * 24), was = angle; ahead += (goal - ahead) * k; angle += ((letGo == nil ? wound : (angle / Self.flute).rounded() * Self.flute) - angle) * k          // let go, it settles with a flute where one was
        speed = (angle - was) / max(dt, 1e-3)
    }
    mutating func release(at t: Double, now: Date) { if letGo == nil { goal = ahead; letGo = (t, stopped.addingTimeInterval(ahead).timeIntervalSince(now)) } }
    var released: Bool { letGo != nil }
    /// The way home takes longer from farther away, but never long.
    private var homing: Double { 0.80 + 0.22 * min(3, log10(1 + abs(letGo?.gap ?? 0) / 14400)) }
    private func home(_ t: Double) -> Double { guard let l = letGo else { return 0 }; let x = min(1, max(0, (t - l.at) / homing)); return x * x * x * (x * (6 * x - 15) + 10) }

    /// The time the watch shows; nil once it is home and running again.
    func shown(at t: Double, now: Date) -> Date? {
        guard let l = letGo else { return stopped.addingTimeInterval(ahead) }
        return t - l.at >= homing ? nil : now.addingTimeInterval(l.gap * (1 - home(t)))
    }
    /// The small seconds hand stands still while the crown is out, then catches up the short way, forwards.
    func seconds(at t: Double, now: Double) -> Double {
        let was = Movement(stopped).seconds; guard letGo != nil else { return was }
        var gap = (now - was).truncatingRemainder(dividingBy: 360); if gap < 0 { gap += 360 }; return (was + gap * home(t)).truncatingRemainder(dividingBy: 360)
    }
    /// How far out the crown is, 0 to 1: out with a jerk, and pushed in as the hands arrive.
    func pull(at t: Double) -> Double {
        let x = (t - pulled) / 0.09, out = x >= 1 ? 1 + 0.10 * exp(-(x - 1) * 1.6) * sin((x - 1) * 4) : max(0, x) * max(0, x)
        guard let l = letGo else { return out }; let y = min(1, max(0, (t - l.at - homing + 0.10) / 0.09)); return out * (1 - y * y)
    }
    /// When the crown clicks home, once it has been let go.
    var pushed: Double? { letGo.map { $0.at + homing - 0.01 } }
}
