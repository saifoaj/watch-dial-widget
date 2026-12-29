import Foundation

/// What the watch is worn on, in the order of the menu.
enum Strap: String, CaseIterable {
    case black = "Black Alligator", brown = "Brown Alligator", navy = "Navy Blue Alligator"
    case tan = "Tan Calfskin", marine = "Navy Blue Calfskin", taupe = "Taupe Calfskin", steel = "Steel Bracelet"

    /// The shader's number for it.
    var index: Float { switch self { case .black: 0; case .brown: 1; case .navy: 2; case .steel: 3; case .tan: 4; case .marine: 5; case .taupe: 6 } }

    /// Days counted by the clock on the wall, so a new one starts at midnight.
    static func day(_ date: Date, in zone: TimeZone = .current) -> Int {
        Int(((date.timeIntervalSinceReferenceDate + Double(zone.secondsFromGMT(for: date))) / 86400).rounded(.down))
    }

    /// The strap of the day: each of them once a week, in a new order every week, and never the same two days running.
    /// Worked out from the date alone, so it survives a restart and is the same on every device.
    static func of(day: Int) -> Strap {
        let n = allCases.count, week = Int((Double(day) / Double(n)).rounded(.down)); var deck = shuffled(week)
        if deck[0] == shuffled(week - 1)[n - 1] { deck.swapAt(0, 1) }
        return deck[day - week * n]
    }
    private static func shuffled(_ week: Int) -> [Strap] {
        var seed = UInt64(bitPattern: Int64(week)), deck = allCases
        func next() -> UInt64 {                                          // splitmix64
            seed &+= 0x9E37_79B9_7F4A_7C15; var z = seed; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31)
        }
        for i in stride(from: deck.count - 1, to: 0, by: -1) { deck.swapAt(i, Int(next() % UInt64(i + 1))) }
        return deck
    }
}
