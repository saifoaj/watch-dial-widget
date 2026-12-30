import Foundation

/// The watch in the hand: it tips the way it is being carried, the more the faster, and rocks back to level when it is held still or let go.
struct Sway {
    /// The way its face is tipped, right and down, as long as the sine of the angle.
    private(set) var tilt = SIMD2<Double>.zero
    private var rate = SIMD2<Double>.zero, speed = SIMD2<Double>.zero
    /// The furthest it tips; the speed, in points a second, that takes it three quarters of the way; how quickly it answers, in swings a second; and how soon that dies down.
    static let most = sin(19 * Double.pi / 180), brisk = 950.0, hertz = 2.3, damping = 0.46
    var level: Bool { tilt == .zero && rate == .zero && speed == .zero }

    /// `moved`: how far it has been carried, right and down in points, in the last `dt` seconds.
    mutating func step(_ dt: Double, moved: SIMD2<Double> = .zero) {
        guard dt > 0 else { return }
        let gone = min(dt, 0.1), n = max(1, Int((gone * 480).rounded(.up))), h = gone / Double(n), w = 2 * .pi * Self.hertz, now = moved / dt
        for _ in 0..<n {
            speed += (now - speed) * (1 - exp(-h / 0.040)); let v = (speed * speed).sum().squareRoot(), to = v > 1 ? speed / v * Self.most * tanh(v / Self.brisk) : .zero
            rate += (w * w * (to - tilt) - 2 * Self.damping * w * rate) * h; tilt += rate * h
        }
        let far = (tilt * tilt).sum().squareRoot(), limit = Self.most * 1.15; if far > limit { tilt *= limit / far }
        if far < 0.0006, (rate * rate).sum() < 0.0001, (speed * speed).sum() < 4 { self = Sway() }
    }
}
