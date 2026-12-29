import Foundation

/// Where every moving part of the watch sits at a given instant.
/// Angles are degrees clockwise from 12.
struct Movement {
    var hour: Double, minute: Double, seconds: Double
    var date: Double
    var moon: Double          // moon's angle on its disc: -90 new, 0 full, +90 new again
    var day: String, month: String
    var dayOfMonth: Int

    /// 28,800 vibrations an hour: the train advances eight times a second.
    static let beatsPerSecond = 8.0
    static let synodicMonth = 29.530588853
    static let days = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
    static let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN",
                         "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

    /// The date track is not a full circle. Dates step 9 degrees, 1-15 down the right
    /// and 16-31 up the left, leaving the gap at 6 o'clock that the hand jumps across.
    static func dateAngle(_ d: Int) -> Double {
        d <= 15 ? 9 * Double(d) : 225 + 9 * Double(d - 16)
    }

    /// The hand creeps to the next day (the maker's manual: "less than 3 hours"), but leaps from the 15th
    /// to the 16th, as it does on the real watch. The manual gives no start time; midnight is an assumption.
    static func dateHand(_ t: Date, _ cal: Calendar) -> Double {
        let today = cal.startOfDay(for: t), tomorrow = cal.date(byAdding: .day, value: 1, to: today)!
        let night = t.timeIntervalSince(today) < 43200 ? today : tomorrow
        let before = cal.component(.day, from: night.addingTimeInterval(-3600)), after = cal.component(.day, from: night.addingTimeInterval(3600))
        if before == 15 { return dateAngle(t < night ? 15 : 16) }
        let p = min(1, max(0, t.timeIntervalSince(night) / (150.0 * 60) + 0.5))
        let a = dateAngle(before); var b = dateAngle(after); if b <= a { b += 360 }
        let x = a + (b - a) * p
        return x > 360 ? x - 360 : x
    }

    /// Fraction of the lunation, 0 = new, 0.5 = full. Mean lunation plus the largest
    /// periodic terms (Meeus, ch. 47/48): good to a few hours, far finer than the dial shows.
    static func moonPhase(_ t: Date) -> Double {
        let jd = t.timeIntervalSince1970 / 86400 + 2440587.5
        let T = (jd - 2451545) / 36525
        let rad = Double.pi / 180
        let D = 297.8501921 + 445267.1114034 * T
        let M = (357.5291092 + 35999.0502909 * T) * rad
        let Mp = (134.9633964 + 477198.8675055 * T) * rad
        let F = (93.2720950 + 483202.0175233 * T) * rad
        let Dr = D * rad
        // geocentric longitude of moon minus sun
        var e = D
        e += 6.289 * sin(Mp) + 1.274 * sin(2 * Dr - Mp) + 0.658 * sin(2 * Dr)
        e += 0.214 * sin(2 * Mp) - 0.186 * sin(M) - 0.114 * sin(2 * F)
        e -= 1.915 * sin(M) + 0.020 * sin(2 * M)
        let f = e / 360
        return f - f.rounded(.down)
    }

    init(_ t: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.hour, .minute, .second, .nanosecond, .weekday, .day, .month], from: t)
        let raw = Double(c.second!) + Double(c.nanosecond!) / 1e9
        let s = (raw * Self.beatsPerSecond + 1e-6).rounded(.down) / Self.beatsPerSecond
        let m = Double(c.minute!) + s / 60
        seconds = s * 6
        minute = m * 6
        hour = (Double(c.hour! % 12) + m / 60) * 30
        dayOfMonth = c.day!
        date = Self.dateHand(t, calendar)
        day = Self.days[c.weekday! - 1]
        month = Self.months[c.month! - 1]
        moon = -90 + 180 * Self.moonPhase(t)
    }
}
