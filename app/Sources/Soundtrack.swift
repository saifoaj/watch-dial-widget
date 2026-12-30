import Foundation

/// The show's sound, worked out from its own timeline so that every click falls on its picture.
/// Nothing is recorded: each click is a handful of ringing metal modes and a grain of noise.
struct Soundtrack {
    static let rate = 48000.0
    private(set) var left: [Float], right: [Float]
    private var sendL: [Float], sendR: [Float], seed: UInt32 = 20101
    private typealias Mode = (hertz: Double, level: Double, decay: Double)

    /// The film's times of the audible steps from the 1st to the 15th.
    static let days = Quantieme.arrivals.map { Show.lead + $0 }
    /// The movement holds its breath this long before the leap.
    static let hush = 0.34

    /// `beat`: seconds from the start of the film to the next beat of the running seconds. `pan`: where the watch lies, -1 left to 1 right.
    init(show: Show, beat: Double, pan: Double) {
        let n = Int((Show.length + 1.2) * Self.rate)
        left = Array(repeating: 0, count: n); right = left; sendL = left; sendR = left
        guard !show.calm else { ticks(show); movement(beat, close: 0.4); leap(big: false); finish(); return }
        air(from: 0.22, lasting: 1.45, level: 0.050, low: 260, high: 1150, pan: pan, to: 0)
        ticks(show); movement(beat, close: 1); leap(big: true)
        air(from: Show.length - 1.35, lasting: 1.3, level: 0.034, low: 900, high: 240, pan: 0, to: pan)
        strike(Show.length - 0.06, [(172, 0.7, 0.030), (96, 0.7, 0.045), (1150, 0.10, 0.006)], grain: 0.10, 0.002, level: 0.13, pan: pan * 0.6, send: 0.10)
        finish()
    }

    /// The pins drawn back, the old strap sliding off, the new one sliding on, and both its pins springing home.
    init(changeTo new: Strap, from old: Strap, pan: Double) {
        typealias C = StrapChange; let n = Int((C.length + 0.7) * Self.rate); left = Array(repeating: 0, count: n); right = left; sendL = left; sendR = left
        let pin: [Mode] = [(2900, 0.5, 0.006), (4650, 0.5, 0.005), (7300, 0.35, 0.003)], home: [Mode] = [(1750, 0.45, 0.016), (2840, 0.5, 0.020), (4420, 0.45, 0.026), (6650, 0.3, 0.020)]
        strike(0.045, pin, grain: 0.5, 0.0009, level: 0.075, pan: pan - 0.2, send: 0.10); strike(C.release, pin, grain: 0.7, 0.0012, level: 0.13, pan: pan + 0.2, send: 0.12, detune: 0.94)
        func rub(_ s: Strap, _ from: Double, _ to: Double, out: Bool) {
            let steel = s == .steel; air(from: from, lasting: to - from, level: steel ? 0.030 : 0.060, low: out ? 420 : 1900, high: out ? 2100 : 380, pan: pan, to: pan)
            guard steel else { return }                        // links, loose in the hand
            for i in 0..<9 { let x = (Double(i) + random()) / 9; strike(from + (to - from) * x, home, grain: 0.4, 0.0008, level: 0.012 + 0.020 * (out ? 1 - x : x), pan: pan + 0.6 * (random() - 0.5), send: 0.12, detune: 1.15 + 0.5 * random()) }
        }
        rub(old, C.release + 0.05, C.away, out: true); rub(new, C.enter, C.touch + 0.02, out: false)
        strike(C.touch, [(210, 0.7, 0.014), (640, 0.3, 0.007)], grain: 0.35, 0.003, level: 0.10, pan: pan, send: 0.06)
        strike(C.snap, home, grain: 0.9, 0.0014, level: 0.22, pan: pan - 0.25, send: 0.16); strike(C.snap + 0.013, home, grain: 0.8, 0.0014, level: 0.18, pan: pan + 0.25, send: 0.16, detune: 1.07)
        strike(C.snap, [(150, 0.8, 0.026), (320, 0.35, 0.012)], grain: 0.2, 0.002, level: 0.16, pan: pan, send: 0.05); finish()
    }

    /// The small sounds of the crown, played as they are needed.
    enum Clip: CaseIterable { case pull, push, tick, day }
    init(clip: Clip) {
        let n = Int(0.35 * Self.rate); left = Array(repeating: 0, count: n); right = left; sendL = left; sendR = left
        switch clip {
        case .pull: strike(0, [(1480, 0.5, 0.010), (2720, 0.5, 0.008), (4650, 0.4, 0.006)], grain: 0.7, 0.0012, level: 0.17, pan: 0, send: 0.12); strike(0, [(240, 0.8, 0.012)], grain: 0, 0.001, level: 0.12, pan: 0, send: 0)
        case .push: strike(0, [(980, 0.5, 0.016), (1910, 0.5, 0.013), (3620, 0.45, 0.012), (5900, 0.25, 0.008)], grain: 0.9, 0.0016, level: 0.23, pan: 0, send: 0.16); strike(0, [(150, 0.8, 0.022)], grain: 0, 0.001, level: 0.20, pan: 0, send: 0)
        case .tick: strike(0, [(3900, 0.5, 0.0024), (6100, 0.4, 0.0017)], grain: 0.4, 0.0006, level: 0.045, pan: 0, send: 0.05)
        case .day: strike(0, [(1850, 0.5, 0.008), (3120, 0.5, 0.006), (4680, 0.34, 0.005), (7350, 0.24, 0.003)], grain: 0.5, 0.0010, level: 0.095, pan: 0, send: 0.12)
        }
        finish()
    }

    /// One beat of the balance: the three small knocks of the lever, a shade different either way.
    init(beat k: Int) {
        left = Array(repeating: 0, count: Int(0.3 * Self.rate)); right = left; sendL = left; sendR = left; seed = 20101 &+ UInt32(k + 1) &* 7919
        let d = (k % 2 == 0 ? 1.0 : 0.93) * (0.995 + 0.01 * random()), modes: [Mode] = [(3350, 0.5, 0.0036), (5250, 0.5, 0.0026), (8150, 0.4, 0.0018)]
        for (gap, part) in [(0.0, 0.5), (0.0026, 0.32), (0.0059, 1.0)] { strike(gap, modes, grain: 0.45, 0.0007, level: 0.03 * part, pan: 0, send: 0.08, detune: d) }
        finish()
    }

    /// The watch turned over: a breath of air, and its case set down softly.
    init(turning pan: Double) {
        let down = Flip.hold + Flip.length, n = Int((down + 0.6) * Self.rate); left = Array(repeating: 0, count: n); right = left; sendL = left; sendR = left
        air(from: Flip.hold + 0.16, lasting: 0.74, level: 0.030, low: 280, high: 820, pan: pan - 0.15, to: pan + 0.15)
        strike(down - 0.10, [(205, 0.7, 0.022), (118, 0.6, 0.032), (1640, 0.10, 0.006), (2900, 0.06, 0.004)], grain: 0.12, 0.0016, level: 0.085, pan: pan, send: 0.08)
        finish()
    }

    private mutating func random() -> Double { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return Double(seed) / Double(UInt32.max) }
    private static func sides(_ pan: Double) -> (Float, Float) { let a = (min(1, max(-1, pan)) + 1) * .pi / 4; return (Float(cos(a) * 1.414), Float(sin(a) * 1.414)) }

    private mutating func strike(_ t: Double, _ modes: [Mode], grain: Double, _ grainDecay: Double, level: Double, pan: Double, send: Double, detune: Double = 1) {
        let start = Int((t * Self.rate).rounded()), long = Int((modes.map(\.decay).max() ?? 0.01) * 7 * Self.rate), (gl, gr) = Self.sides(pan); guard start >= 0 else { return }
        for i in 0..<min(long, left.count - start) {
            let s = Double(i) / Self.rate; var v = grain * (random() * 2 - 1) * exp(-s / grainDecay)
            for m in modes { v += m.level * sin(2 * .pi * m.hertz * detune * s) * exp(-s / m.decay) }
            let x = Float(v * level * min(1, s / 0.00015)); left[start + i] += x * gl; right[start + i] += x * gr; sendL[start + i] += x * gl * Float(send); sendR[start + i] += x * gr * Float(send)
        }
    }

    /// The date hand clicking into each day: quick and light, then heavier as it slows; and the days it brushes past on its way up and home.
    private mutating func ticks(_ show: Show) {
        let tick: [Mode] = [(430, 0.34, 0.016), (1850, 0.60, 0.010), (3120, 0.50, 0.007), (4680, 0.34, 0.005), (7350, 0.24, 0.003)]
        for (i, t) in Self.days.enumerated() {
            let weight = i < 10 ? 0.13 : 0.15 + 0.024 * Double(i - 10), pan = 0.35 * sin(Double(i + 1) * 9 * .pi / 180), d = 0.985 + 0.03 * random()
            if i >= 10 { strike(t - 0.105, tick, grain: 0.5, 0.0009, level: weight * 0.22, pan: pan, send: 0.12, detune: 1.16) }      // the click before the clack
            strike(t, tick, grain: 0.55, 0.0012, level: weight, pan: pan, send: 0.14 + 0.012 * Double(i), detune: d)
        }
        let light: [Mode] = [(2350, 0.5, 0.005), (4100, 0.45, 0.004), (6900, 0.3, 0.002)], step = 1 / 2000.0
        var last = floor(show.demo.from / 9 + 0.5), t = Show.lead; let first = Show.lead + Quantieme.firstDay, home = Show.leapEnd + 0.2
        while t < Show.lead + Quantieme.length {
            if t < first || t > home, let a = show.demo.angle(at: t - Show.lead) {
                let k = floor(a / 9 + 0.5); if k != last { if t < first || t > home + 2 * step { strike(t, light, grain: 0.4, 0.0008, level: 0.042, pan: 0.3 * sin(a * .pi / 180), send: 0.10, detune: 0.97 + 0.06 * random()) }; last = k }
            }
            t += step
        }
    }

    /// Eight beats a second, in step with the running seconds, coming up as the camera closes in.
    private mutating func movement(_ beat: Double, close: Double) {
        let leaps = Show.lead + Quantieme.leapStart, near = Show.lead + Quantieme.firstDay; var t = beat, k = 0
        while t < Show.leapEnd + 2.2 {
            let up = min(1, max(0, (t - near + 0.6) / (leaps - near))), after = t - Show.leapEnd
            let level = t < leaps - Self.hush ? 0.006 + 0.036 * up * up * close : after > 0.35 ? 0.020 * close * max(0, 1 - (after - 0.35) / 1.8) : 0
            if t > 1.6, level > 0.0004 {
                let d = (k % 2 == 0 ? 1.0 : 0.93) * (0.995 + 0.01 * random()), modes: [Mode] = [(3350, 0.5, 0.0036), (5250, 0.5, 0.0026), (8150, 0.4, 0.0018)]
                for (gap, part) in [(0.0, 0.5), (0.0026, 0.32), (0.0059, 1.0)] { strike(t + gap, modes, grain: 0.45, 0.0007, level: level * part, pan: 0, send: 0.08, detune: d) }
            }
            t += 1 / Movement.beatsPerSecond; k += 1
        }
    }

    /// Released, a tenth of a second across the dial, and stopped dead.
    private mutating func leap(big: Bool) {
        let go = Show.leapEnd - Quantieme.leap, land = Show.leapEnd, k = big ? 1.0 : 0.6
        strike(go, [(2650, 0.6, 0.004), (5400, 0.5, 0.003)], grain: 0.6, 0.0010, level: 0.17 * k, pan: 0.3, send: 0.10)
        var a = 0.0, b = 0.0; let n = Int(Quantieme.leap * Self.rate), at = Int(go * Self.rate)
        for i in 0..<n {                                       // the hand through the air
            let x = Double(i) / Double(n), f = 2 * sin(.pi * (1400 + 5200 * x) / Self.rate); let h = (random() * 2 - 1) - b * 0.6 - a; b += f * h; a += f * b
            let v = Float(b * 0.085 * k * x * x * min(1, (1 - x) * 25)), (gl, gr) = Self.sides(0.45 - 0.9 * x); left[at + i] += v * gl; right[at + i] += v * gr
        }
        let steel: [Mode] = [(1240, 0.50, 0.050), (2210, 0.45, 0.042), (3390, 0.50, 0.065), (4870, 0.40, 0.085), (6930, 0.32, 0.110), (9410, 0.18, 0.090)]
        strike(land, steel, grain: 1.0, 0.0018, level: 0.24 * k, pan: -0.25, send: 0.34)
        strike(land + 0.0145, steel, grain: 0.6, 0.0012, level: 0.055 * k, pan: -0.25, send: 0.2, detune: 1.03)
        guard big else { return }
        strike(land, [(3390, 0.5, 0.75), (5083, 0.35, 0.60), (6790, 0.22, 0.45)], grain: 0, 0.001, level: 0.020, pan: -0.15, send: 0.7)
        let m = Int(0.55 * Self.rate), from = Int(land * Self.rate); var phase = 0.0
        for i in 0..<m { let s = Double(i) / Self.rate; phase += 2 * .pi * (68 + 95 * exp(-s / 0.030)) / Self.rate; let v = Float(sin(phase) * exp(-s / 0.105) * 0.34 * min(1, s / 0.0012)); left[from + i] += v; right[from + i] += v }
    }

    private mutating func air(from t: Double, lasting d: Double, level: Double, low: Double, high: Double, pan: Double, to: Double) {
        let n = Int(d * Self.rate), at = Int(t * Self.rate); var a = 0.0, b = 0.0, c = 0.0, e = 0.0
        for i in 0..<min(n, left.count - at) {
            let x = Double(i) / Double(n), f = 2 * sin(.pi * low * pow(high / low, x) / Self.rate)
            let h = (random() * 2 - 1) - b * 1.1 - a; b += f * h; a += f * b; let h2 = b - e * 1.1 - c; e += f * h2; c += f * e
            let v = Float(e * level * pow(sin(.pi * x), 2) * 3), (gl, gr) = Self.sides(pan + (to - pan) * x); left[at + i] += v * gl; right[at + i] += v * gr; sendL[at + i] += v * gl * 0.2; sendR[at + i] += v * gr * 0.2
        }
    }

    /// A small dark room round it all, and a ceiling.
    private mutating func finish() {
        func room(_ x: [Float], _ spread: Int) -> [Float] {
            var out = [Float](repeating: 0, count: x.count)
            for length in [1695, 1760, 1623, 1548] {
                var line = [Float](repeating: 0, count: length + spread), i = 0, soft: Float = 0
                for n in 0..<x.count { let y = line[i]; soft = y * 0.62 + soft * 0.38; line[i] = x[n] + soft * 0.80; out[n] += y * 0.25; i = i + 1 == line.count ? 0 : i + 1 }
            }
            for length in [605, 480] {
                var line = [Float](repeating: 0, count: length + spread), i = 0
                for n in 0..<x.count { let y = line[i], v = out[n] + y * 0.5; line[i] = v; out[n] = y - v * 0.5; i = i + 1 == line.count ? 0 : i + 1 }
            }
            return out
        }
        let l = room(sendL, 0), r = room(sendR, 25); sendL = []; sendR = []; var peak: Float = 0; let end = left.count, fade = Int(0.25 * Self.rate)
        for i in 0..<end { let k = min(1, Float(end - 1 - i) / Float(fade)); left[i] = (left[i] + l[i]) * k; right[i] = (right[i] + r[i]) * k; peak = max(peak, abs(left[i]), abs(right[i])) }
        if peak > 0.7 { let k = 0.7 / peak; for i in 0..<end { left[i] *= k; right[i] *= k } }
    }

    /// A 16-bit WAV file, to listen to or measure.
    var wav: Data {
        var d = Data(); func put<T>(_ v: T) { withUnsafeBytes(of: v) { d.append(contentsOf: $0) } }
        let bytes = UInt32(left.count * 4); d.append(contentsOf: Array("RIFF".utf8)); put(bytes + 36); d.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(2)); put(UInt32(Self.rate)); put(UInt32(Self.rate) * 4); put(UInt16(4)); put(UInt16(16)); d.append(contentsOf: Array("data".utf8)); put(bytes)
        for i in left.indices { put(Int16(max(-1, min(1, left[i])) * 32767)); put(Int16(max(-1, min(1, right[i])) * 32767)) }
        return d
    }
}
