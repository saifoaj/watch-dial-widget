import Foundation

/// When a phone widget has to be redrawn. The system turns the hands by itself, so only the calendar
/// needs new pictures: at midnight, while the date hand creeps over, and as the moon moves a step.
/// Few of them, because every one is stored with all its images.
enum Schedule {
    static let moonSteps = 60
    static func moonStep(_ angle: Double) -> Int { min(moonSteps - 1, max(0, Int(((angle + 90) / 180 * Double(moonSteps)).rounded(.down)))) }

    static func moments(from now: Date, days: Int = 1, calendar: Calendar = .current) -> [Date] {
        var out = [now], last = Movement(now, calendar: calendar)
        let grid = 900.0, first = (now.timeIntervalSinceReferenceDate / grid).rounded(.down) * grid + grid
        for i in 0..<(days * 96) {
            let t = Date(timeIntervalSinceReferenceDate: first + Double(i) * grid), m = Movement(t, calendar: calendar)
            if m.date != last.date || m.dayOfMonth != last.dayOfMonth || m.day != last.day || moonStep(m.moon) != moonStep(last.moon) { out.append(t); last = m }
        }
        return out
    }
    /// Without help from the system, one picture a minute.
    static func everyMinute(from now: Date, count: Int = 120) -> [Date] {
        let first = (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
        return [now] + (1..<count).map { Date(timeIntervalSinceReferenceDate: first + Double($0) * 60) }
    }
}
