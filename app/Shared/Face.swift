import SwiftUI
#if canImport(ClockHandKit)
import ClockHandKit
#endif
#if os(iOS)
import WidgetKit
#endif

/// The dial assembled from flat pictures: what the phone shows. All geometry is in dial units
/// (hour-dot ring = 1) and is shared with the exporter, so the two cannot drift apart.
enum Layer {
    static let view = 1.46
    /// Width of each quarter of the plate, as a share of the whole: a little over half.
    static let quarter = 552.0 / 1092
    static let counter = CGPoint(x: 0, y: 0.536)
    /// centre x, centre y, half-width, half-height
    static let day = SIMD4<Float>(-0.2505, -0.3095, 0.1310, 0.0820)
    static let month = SIMD4<Float>(0.2505, -0.3095, 0.1310, 0.0820)
    static let moon = SIMD4<Float>(0, 0.372, 0.336, 0.172)
    static let moonSteps = Schedule.moonSteps

    struct Hand { let name: String, id: Int, half: CGSize, z: Double, atCounter: Bool }
    static let hands = [
        Hand(name: "seconds", id: 4, half: CGSize(width: 0.060, height: 0.400), z: 0.020, atCounter: true),
        Hand(name: "date", id: 1, half: CGSize(width: 0.110, height: 1.120), z: 0.034, atCounter: false),
        Hand(name: "hour", id: 2, half: CGSize(width: 0.120, height: 0.700), z: 0.060, atCounter: false),
        Hand(name: "minute", id: 3, half: CGSize(width: 0.130, height: 1.030), z: 0.088, atCounter: false),
    ]
    /// The part of the plate that quarter `q` shows, in pixels.
    static func cut(_ q: Int, of side: Double) -> CGRect {
        let w = side * quarter; return CGRect(x: q % 2 == 0 ? 0 : side - w, y: q < 2 ? 0 : side - w, width: w, height: w)
    }
    static func moonIndex(_ angle: Double) -> Int { Schedule.moonStep(angle) }
    static func moonAngle(_ i: Int) -> Double { -90 + 180 * (Double(i) + 0.5) / Double(moonSteps) }
}

struct Face: View {
    let movement: Movement
    var moonAngle: Double? = nil
    /// In a widget the system keeps the hands turning between pictures.
    var live = false
    let image: (String) -> Image

    var body: some View {
        GeometryReader { g in
            let u = min(g.size.width, g.size.height) / (2 * Layer.view)
            ZStack {
                if live {                       // widgets refuse single pictures as large as the whole dial
                    // cut at the rim: the soft shadow outside it would show twice where the quarters overlap
                    ZStack { ForEach(0..<4, id: \.self) { q in quarter(q, 2 * Layer.view * u) } }
                        .frame(width: 2 * Layer.view * u, height: 2 * Layer.view * u).clipShape(Circle().inset(by: (Layer.view - 1.400) * u))
                } else { image("plate").photographic() }
                patch("day-\(movement.day)", Layer.day, u)
                patch("month-\(movement.month)", Layer.month, u)
                patch("moon-\(Layer.moonIndex(moonAngle ?? movement.moon))", Layer.moon, u)
                // every shadow falls on the dial, below every hand
                ForEach(hands, id: \.id) { h in
                    turned(h, "\(h.name)-shadow", u).offset(x: 0.16 * h.z * u, y: 0.62 * h.z * u)
                }
                ForEach(hands, id: \.id) { h in turned(h, h.name, u) }
                image("cap").photographic().frame(width: 0.08 * u, height: 0.08 * u)
            }
            .frame(width: 2 * Layer.view * u, height: 2 * Layer.view * u)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// The quarters overlap a little, so no seam can show.
    private func quarter(_ q: Int, _ side: Double) -> some View {
        let w = side * Layer.quarter, d = (side - w) / 2
        return image("plate-\(q)").photographic().frame(width: w, height: w).offset(x: q % 2 == 0 ? -d : d, y: q < 2 ? -d : d)
    }
    private func patch(_ name: String, _ r: SIMD4<Float>, _ u: Double) -> some View {
        image(name).photographic().frame(width: Double(r.z) * 2 * u, height: Double(r.w) * 2 * u).offset(x: Double(r.x) * u, y: Double(r.y) * u)
    }
    /// A widget that is redrawn once a minute leaves the seconds hand out, rather than show it stopped.
    private var hands: [Layer.Hand] { live && !SystemClock.turnsHands ? Layer.hands.filter { $0.name != "seconds" } : Layer.hands }
    private func angle(_ h: Layer.Hand) -> Double {
        switch h.id { case 1: movement.date; case 2: movement.hour; case 3: movement.minute; default: movement.seconds }
    }
    private func turned(_ h: Layer.Hand, _ name: String, _ u: Double) -> some View {
        image(name).photographic().frame(width: h.half.width * 2 * u, height: h.half.height * 2 * u).modifier(Turning(id: h.id, angle: angle(h), live: live))
            .offset(x: h.atCounter ? Layer.counter.x * u : 0, y: h.atCounter ? Layer.counter.y * u : 0)
    }
}

/// Turns one hand: by its angle, or by the system's own clock where that is available.
private struct Turning: ViewModifier {
    let id: Int, angle: Double, live: Bool
    func body(content: Content) -> some View {
        #if canImport(ClockHandKit)
        if live, id != 1, SystemClock.turnsHands {
            content.clockHandRotationEffect(period: id == 2 ? .hourHand : id == 3 ? .minuteHand : .secondHand)
        } else { still(content) }
        #else
        still(content)
        #endif
    }
    /// The date hand leaps to the 16th in a tenth of a second; every other change is too small to animate.
    private func still(_ content: Content) -> some View {
        content.rotationEffect(.degrees(angle)).animation(live && id == 1 && angle == Movement.dateAngle(16) ? .linear(duration: Quantieme.leap) : nil, value: angle)
    }
}

private extension Image {
    /// Keeps its own colours on tinted and clear Home Screens.
    @ViewBuilder func photographic() -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) { resizable().widgetAccentedRenderingMode(.fullColor) } else { resizable() }
        #else
        resizable()
        #endif
    }
}
