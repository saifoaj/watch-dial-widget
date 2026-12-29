import Foundation

/// One strap comes off and the next goes on, as on the wrist: the quick-release pins are drawn back with a click,
/// both halves slide away, and the new pair glides in and snaps home. Lengths in dial units.
struct StrapChange {
    /// How far each half has to travel to be off the screen.
    let reach: Double

    static let release = 0.10, away = 0.60, enter = 0.72, touch = 1.24, snap = 1.31, length = 1.62
    /// The pins stop the new strap this far out until they are pressed.
    static let catches = 0.050

    struct Moment: Equatable {
        /// The new strap is on stage; how far out both halves are; how much of the picture is the watch and strap as one.
        var next = false, out = 0.0, whole = 1.0
    }
    private static func smooth(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

    func at(_ t: Double) -> Moment? {
        typealias C = StrapChange; if t >= C.length { return nil }
        if t < C.release { return Moment(whole: 1 - C.smooth(t / C.release)) }
        if t < C.enter {
            let nudge = 0.022 * C.smooth((t - C.release) / 0.03), go = min(1, max(0, (t - C.release - 0.09) / (C.away - C.release - 0.09)))
            return Moment(out: nudge + (reach - 0.022) * go * go * go, whole: 0)
        }
        if t < C.touch { let k = 1 - (t - C.enter) / (C.touch - C.enter); return Moment(next: true, out: C.catches + (reach - C.catches) * k * k * k, whole: 0) }
        if t < C.snap { let k = min(1, max(0, (t - C.touch - 0.035) / (C.snap - C.touch - 0.035))); return Moment(next: true, out: C.catches * (1 - k * k), whole: 0) }
        let s = t - C.snap                                     // it knocks against the case and is still
        return Moment(next: true, out: 0.0065 * abs(sin(2 * .pi * 13 * s)) * exp(-s / 0.035), whole: C.smooth((s - 0.12) / 0.16))
    }
}
