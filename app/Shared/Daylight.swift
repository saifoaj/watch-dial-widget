import Foundation

/// The light of the hour, wherever the Mac's time zone is. The system's own list of time zones gives each
/// zone's main city, so nobody's location is asked for or looked up.
struct Daylight: Equatable {
    /// The room: how bright and what colour, 1 1 1 being the studio of the photo.
    var ambient = SIMD3<Float>(1, 1, 1)
    /// After dark the light comes from one lamp above and falls away down the watch: 0 by day, 1 at night.
    var night: Float = 0
    /// A low sun from one side, and which: 1 the right, in the evening, -1 the left, in the morning.
    var sun = SIMD3<Float>(0, 0, 0), side: Float = 1

    struct Place { var latitude: Double, longitude: Double }

    /// `list` is the text of zone.tab: country, ±DDMM[SS]±DDDMM[SS], zone name.
    static func place(zone: TimeZone, list: String?, at date: Date = Date()) -> Place {
        for line in (list ?? "").split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: "\t"); guard f.count >= 3, f[2] == zone.identifier else { continue }
            let c = Array(f[1]); guard let cut = c.lastIndex(where: { $0 == "+" || $0 == "-" }), cut > 0 else { break }
            func degrees(_ s: ArraySlice<Character>, whole: Int) -> Double {
                let d = s.dropFirst().compactMap { $0.wholeNumberValue }.map(Double.init), n = { (r: Range<Int>) in r.reduce(0) { $1 < d.count ? $0 * 10 + d[$1] : $0 } }
                return (s.first == "-" ? -1 : 1) * (n(0..<whole) + n(whole..<whole + 2) / 60 + n(whole + 2..<whole + 4) / 3600)
            }
            return Place(latitude: degrees(c[..<cut], whole: 2), longitude: degrees(c[cut...], whole: 3))
        }
        return Place(latitude: 30, longitude: Double(zone.secondsFromGMT(for: date)) / 240)       // zones without a city: the middle of the zone
    }

    /// The sun's height in degrees, and whether it is still climbing (NOAA's short formulas, good to a few minutes).
    static func sun(at t: Date, _ p: Place) -> (height: Double, rising: Bool) {
        let r = Double.pi / 180, d = (t.timeIntervalSince1970 - 946728000) / 86400                 // days since noon, 1 January 2000
        let g = (357.529 + 0.98560028 * d) * r, l = (280.459 + 0.98564736 * d + 1.915 * sin(g) + 0.020 * sin(2 * g)) * r, tilt = 23.439 * r
        let lift = asin(sin(tilt) * sin(l)), right = atan2(cos(tilt) * sin(l), cos(l)), sidereal = (280.46062 + 360.98564737 * d + p.longitude) * r
        let hour = sidereal - right, phi = p.latitude * r
        return (asin(sin(phi) * sin(lift) + cos(phi) * cos(lift) * cos(hour)) / r, sin(hour) < 0)
    }

    private typealias Key = (height: Double, room: SIMD3<Float>, sun: SIMD3<Float>)
    private static let keys: [Key] = [
        (-14, [0.40, 0.43, 0.49], [0, 0, 0]), (-8, [0.46, 0.47, 0.54], [0, 0, 0]), (-4, [0.60, 0.56, 0.58], [0.10, 0.035, 0.02]),
        (-1, [0.72, 0.64, 0.58], [0.75, 0.30, 0.11]), (2, [0.83, 0.755, 0.665], [1.10, 0.56, 0.23]), (6, [0.95, 0.905, 0.835], [0.72, 0.49, 0.28]), (10, [1, 1, 1], [0, 0, 0])]

    init() {}
    init(height h: Double, rising: Bool) {
        side = rising ? -1 : 1; let n = Float(min(1, max(0, (2 - h) / 12))); night = n * n * (3 - 2 * n)
        guard let hi = Self.keys.firstIndex(where: { $0.height > h }) else { return }
        guard hi > 0 else { ambient = Self.keys[0].room; return }
        let a = Self.keys[hi - 1], b = Self.keys[hi], x = Float((h - a.height) / (b.height - a.height)), k = x * x * (3 - 2 * x)
        ambient = a.room + (b.room - a.room) * k; sun = a.sun + (b.sun - a.sun) * k
    }
    var sunny: Bool { sun.x > 0.004 }
}
