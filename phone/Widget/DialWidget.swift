import SwiftUI
import WidgetKit

@main struct DialWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "dial", provider: Provider()) { DialEntryView(entry: $0) }
            .configurationDisplayName("Dial")
            .description("My watch.")
            .supportedFamilies([.systemSmall, .systemLarge])
            .contentMarginsDisabled()
    }
}

struct Entry: TimelineEntry { let date: Date }

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        #if canImport(ClockHandKit)
        let times = Schedule.moments(from: .now)
        #else
        let times = Schedule.everyMinute(from: .now)
        #endif
        completion(Timeline(entries: times.map(Entry.init), policy: .atEnd))
    }
}

struct DialEntryView: View {
    let entry: Entry
    @Environment(\.displayScale) private var scale
    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height) * Ground.watch * Layer.view / 1.402
            Face(movement: Movement(entry.date), live: true) { Pictures.image($0, watch: side * scale) }
                .frame(width: side, height: side)
                .background { Circle().fill(.black.opacity(0.45)).padding(side * 0.02).blur(radius: side * 0.02).offset(y: side * 0.016) }
                .frame(width: g.size.width, height: g.size.height)
        }
        .containerBackground(for: .widget) { Ground.midnight }
    }
}
