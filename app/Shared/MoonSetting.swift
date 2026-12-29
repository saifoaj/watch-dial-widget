import Foundation

/// How to bring the moon on the real watch back into step. Follows the maker's manual for this
/// movement: centre the full moon, then press once for each day since the last full moon.
struct MoonSetting {
    let lastFull: Date
    let presses: Int

    /// The disc carries two moons, so half a turn is one lunation of 29.5 daily steps.
    static let degreesPerPress = 360.0 / 59
    static func discAngle(presses: Int) -> Double { Double(presses) * degreesPerPress }

    /// When the moon reaches the given phase (0 new, 0.5 full), nearest to `t`.
    static func moment(of phase: Double, near t: Date) -> Date {
        var x = t
        for _ in 0..<8 {
            var d = phase - Movement.moonPhase(x); d -= d.rounded()
            x = x.addingTimeInterval(d * Movement.synodicMonth * 86400)
        }
        return x
    }

    init(_ now: Date, calendar: Calendar = .current) {
        // Judged at midday, so the answer holds all day: the watch itself moves once a night.
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now)!
        var full = Self.moment(of: 0.5, near: noon)
        if full.timeIntervalSince(noon) > 43200 { full = Self.moment(of: 0.5, near: full.addingTimeInterval(-Movement.synodicMonth * 86400)) }
        lastFull = full
        presses = max(0, Int((noon.timeIntervalSince(full) / 86400).rounded()))
    }

    /// The calendar train is engaged from 10 p.m. to 3 a.m.; the manual says not to use the pushers then.
    static func isSafe(_ t: Date, calendar: Calendar = .current) -> Bool { let h = calendar.component(.hour, from: t); return h >= 3 && h < 22 }

    static func describe(_ t: Date) -> String {
        let p = Movement.moonPhase(t), day = 1 / Movement.synodicMonth
        switch p {
        case ..<day, (1 - day)...: return "New moon"
        case ..<(0.25 - day): return "Waxing crescent"
        case ..<(0.25 + day): return "First quarter"
        case ..<(0.5 - day): return "Waxing, nearly full"
        case ..<(0.5 + day): return "Full moon"
        case ..<(0.75 - day): return "Waning, past full"
        case ..<(0.75 + day): return "Last quarter"
        default: return "Waning crescent"
        }
    }
}
