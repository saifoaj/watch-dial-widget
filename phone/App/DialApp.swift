import SwiftUI

@main struct DialApp: App {
    var body: some Scene { WindowGroup { Home() } }
}

/// The whole watch, beating as the real one does. Hold it for the date's leap.
struct Home: View {
    @State private var show: (demo: Quantieme, start: Date)?
    var body: some View {
        TimelineView(.animation) { time in
            Face(movement: movement(at: time.date)) { Pictures.image($0) }
                .contentShape(.circle)
                .contextMenu {
                    Button("Quantième à date sautante") { show = (Quantieme(from: Movement(.now).date, today: Movement(.now).date), .now.addingTimeInterval(0.6)) }
                }
                .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ground.midnight, ignoresSafeAreaEdges: .all)
        .preferredColorScheme(.dark)
    }
    private func movement(at t: Date) -> Movement {
        var m = Movement(t)
        if let s = show, let a = s.demo.angle(at: max(0, t.timeIntervalSince(s.start))) { m.date = a.truncatingRemainder(dividingBy: 360) }
        return m
    }
}
