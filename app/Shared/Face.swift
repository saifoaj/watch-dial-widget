import SwiftUI

/// The dial assembled from flat pictures: what the phone shows. All geometry is in dial units
/// (hour-dot ring = 1) and is shared with the exporter, so the two cannot drift apart.
enum Layer {
    static let view = 1.46
    static let counter = CGPoint(x: 0, y: 0.536)
    /// centre x, centre y, half-width, half-height
    static let day = SIMD4<Float>(-0.2505, -0.3095, 0.1310, 0.0820)
    static let month = SIMD4<Float>(0.2505, -0.3095, 0.1310, 0.0820)
    static let moon = SIMD4<Float>(0, 0.372, 0.336, 0.172)
    static let moonSteps = 60

    struct Hand { let name: String, id: Int, half: CGSize, z: Double, atCounter: Bool }
    static let hands = [
        Hand(name: "seconds", id: 4, half: CGSize(width: 0.060, height: 0.400), z: 0.020, atCounter: true),
        Hand(name: "date", id: 1, half: CGSize(width: 0.110, height: 1.120), z: 0.034, atCounter: false),
        Hand(name: "hour", id: 2, half: CGSize(width: 0.120, height: 0.700), z: 0.060, atCounter: false),
        Hand(name: "minute", id: 3, half: CGSize(width: 0.130, height: 1.030), z: 0.088, atCounter: false),
    ]
    static func moonIndex(_ angle: Double) -> Int { min(moonSteps - 1, max(0, Int(((angle + 90) / 180 * Double(moonSteps)).rounded(.down)))) }
    static func moonAngle(_ i: Int) -> Double { -90 + 180 * (Double(i) + 0.5) / Double(moonSteps) }
}

struct Face: View {
    let movement: Movement
    var moonAngle: Double? = nil
    let image: (String) -> Image

    var body: some View {
        GeometryReader { g in
            let u = min(g.size.width, g.size.height) / (2 * Layer.view)
            ZStack {
                image("plate").resizable()
                patch("day-\(movement.day)", Layer.day, u)
                patch("month-\(movement.month)", Layer.month, u)
                patch("moon-\(Layer.moonIndex(moonAngle ?? movement.moon))", Layer.moon, u)
                // every shadow falls on the dial, below every hand
                ForEach(Layer.hands, id: \.id) { h in
                    turned(h, "\(h.name)-shadow", u).offset(x: 0.16 * h.z * u, y: 0.62 * h.z * u)
                }
                ForEach(Layer.hands, id: \.id) { h in turned(h, h.name, u) }
                image("cap").resizable().frame(width: 0.08 * u, height: 0.08 * u)
            }
            .frame(width: 2 * Layer.view * u, height: 2 * Layer.view * u)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func patch(_ name: String, _ r: SIMD4<Float>, _ u: Double) -> some View {
        image(name).resizable().frame(width: Double(r.z) * 2 * u, height: Double(r.w) * 2 * u).offset(x: Double(r.x) * u, y: Double(r.y) * u)
    }
    private func angle(_ h: Layer.Hand) -> Double {
        switch h.id { case 1: movement.date; case 2: movement.hour; case 3: movement.minute; default: movement.seconds }
    }
    private func turned(_ h: Layer.Hand, _ name: String, _ u: Double) -> some View {
        image(name).resizable().frame(width: h.half.width * 2 * u, height: h.half.height * 2 * u).rotationEffect(.degrees(angle(h)))
            .offset(x: h.atCounter ? Layer.counter.x * u : 0, y: h.atCounter ? Layer.counter.y * u : 0)
    }
}
