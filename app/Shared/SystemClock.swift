import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Whether the system will turn the hands for us. ClockHandKit borrows a private WidgetKit effect and, if an
/// update changes it, silently leaves every hand at 12. So the same steps are tried here first: when they
/// fail, the widget draws the right time once a minute instead of showing a wrong one.
enum SystemClock {
    static let turnsHands: Bool = {
        #if canImport(ClockHandKit)
        return effectWorks
        #else
        return false
        #endif
    }()
    static var effectWorks: Bool {
        struct Probe: Encodable { let period = 60.0, timeZone = TimeZone.current, anchor = [0.5, 0.5], honorIdealizedDate = false }
        guard let type = _typeByName("9WidgetKit24_ClockHandRotationEffectV") as? any Decodable.Type, let json = try? JSONEncoder().encode(Probe()) else { return false }
        return (try? JSONDecoder().decode(type, from: json)) != nil
    }
}
