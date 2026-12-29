import Foundation

/// The demonstration of the "quantième à date sautante": up to 31, through the days to the 15th,
/// the leap across the moon to the 16th, and back to today.
struct Quantieme {
    let from: Double, today: Double

    /// The leap is all but instantaneous: twelve frames on a 120 Hz screen, just enough to see the hand cross.
    static let leap = 0.1
    /// Seconds given to each day, 1 to 15: quick as far as the 10th, then slower and slower.
    static let pace = Array(repeating: 0.13, count: 10) + [0.19, 0.28, 0.40, 0.56, 0.76]
    private static let home = 0.9, settle = 0.35, suspense = 0.5, rest = 1.3, back = 1.2

    static let firstDay = home + settle
    static let leapStart = firstDay + pace.reduce(0, +) + suspense
    static let length = leapStart + leap + rest + back

    /// When the hand clicks into the 1st, the 2nd and so on to the 15th.
    static let arrivals: [Double] = { var t = firstDay; return pace.map { let a = t + 0.9 * min(0.3, 0.7 * $0); t += $0; return a } }()

    private static func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
    /// Released like a spring: gathers speed and stops dead.
    static func snap(_ x: Double) -> Double { pow(min(1, max(0, x)), 1.7) }
    private static func ahead(_ a: Double, of b: Double) -> Double { var x = a; while x < b - 1e-9 { x += 360 }; return x }

    /// The date hand's angle, always moving forwards; nil once it is over.
    func angle(at s: Double) -> Double? {
        if s >= Self.length { return nil }
        let top = Self.ahead(360, of: from)
        if s < Self.firstDay { return from + (top - from) * Self.ease(s / Self.home) }
        if s < Self.leapStart {
            var start = Self.firstDay
            for (day, time) in Self.pace.enumerated() {
                if s < start + time { return top + 9 * (Double(day) + Self.ease((s - start) / min(0.3, 0.7 * time))) }
                start += time
            }
            return top + 135
        }
        let sixteenth = top + 225
        if s < Self.leapStart + Self.leap { return top + 135 + 90 * Self.snap((s - Self.leapStart) / Self.leap) }
        return sixteenth + (Self.ahead(today, of: sixteenth) - sixteenth) * Self.ease((s - Self.length + Self.back) / Self.back)
    }
}
