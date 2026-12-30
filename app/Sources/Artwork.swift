import AppKit
import CoreText

/// Optional maker's signature for the owner's own copy. Lives in personal/, never in git.
struct Signature: Decodable {
    struct Run: Decodable { let text: String; let cap: CGFloat }
    let font: String
    let runs: [Run]
    let width: CGFloat
    let baseline: CGFloat
    let flourish: String          // stroked, relative to the baseline centre
    let flourishWidth: CGFloat
    let emblem: String            // filled, relative to emblemY
    let emblemY: CGFloat
    let back: Inscription?

    static func load(_ url: URL?) -> Signature? {
        guard let url, let d = try? Data(contentsOf: url) else { return nil }
        do { return try JSONDecoder().decode(Signature.self, from: d) }
        catch { FileHandle.standardError.write(Data("signature.json ignored: \(error)\n".utf8)); return nil }
    }
}

/// Everything printed on the dial, and the outlines of the parts applied to it.
/// Drawn in dial units: hour-dot ring = radius 1, x right, y down.
struct Artwork {
    static let view: CGFloat = 1.46
    let n: Int
    let signature: Signature?

    // MARK: text as outlines

    static func path(svg: String) -> CGPath {
        let p = CGMutablePath(); let sc = Scanner(string: svg); var cmd = "M"
        sc.charactersToBeSkipped = CharacterSet(charactersIn: " ,\n\t")
        func f() -> CGFloat { CGFloat(sc.scanDouble() ?? 0) }
        func pt() -> CGPoint { let x = f(); return CGPoint(x: x, y: f()) }
        while !sc.isAtEnd {
            if let c = sc.scanCharacters(from: CharacterSet(charactersIn: "MLCQZ")) { cmd = c }
            switch cmd {
            case "M": p.move(to: pt()); cmd = "L"
            case "L": p.addLine(to: pt())
            case "Q": let a = pt(); p.addQuadCurve(to: pt(), control: a)
            case "C": let a = pt(), b = pt(); p.addCurve(to: pt(), control1: a, control2: b)
            default: p.closeSubpath(); if sc.isAtEnd { return p }; cmd = "M"
            }
        }
        return p
    }

    struct Glyph { let path: CGPath?; let advance: CGFloat }

    static func glyphs(_ s: String, font name: String, size: CGFloat, xScale: CGFloat = 1) -> [Glyph] {
        let font = CTFontCreateWithName(name as CFString, 1000, nil)
        return s.unicodeScalars.map { u in
            var ch = Array(String(u).utf16), g = [CGGlyph](repeating: 0, count: ch.count)
            CTFontGetGlyphsForCharacters(font, &ch, &g, ch.count)
            var adv = CGSize.zero; CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &adv, 1)
            var t = CGAffineTransform(scaleX: size / 1000 * xScale, y: -size / 1000)
            return Glyph(path: CTFontCreatePathForGlyph(font, g[0], &t), advance: adv.width * size / 1000 * xScale)
        }
    }

    /// Straight line of text centred on the origin, baseline at y = 0.
    static func line(_ g: [Glyph], fit width: CGFloat? = nil) -> CGPath {
        let natural = g.reduce(0) { $0 + $1.advance }
        let track = width.map { ($0 - natural) / CGFloat(max(g.count - 1, 1)) } ?? 0
        let p = CGMutablePath(); var x = -(natural + track * CGFloat(g.count - 1)) / 2
        for q in g { if let o = q.path { p.addPath(o, transform: .init(translationX: x, y: 0)) }; x += q.advance + track }
        return p
    }

    /// Text along the bottom of a circle, reading left to right, feet outward.
    static func bottomArc(_ g: [Glyph], radius: CGFloat, from a0: CGFloat, to a1: CGFloat) -> CGPath {
        let natural = g.reduce(0) { $0 + $1.advance }, span = (a0 - a1) * .pi / 180 * radius
        let track = (span - natural) / CGFloat(max(g.count - 1, 1))
        let p = CGMutablePath(); var s: CGFloat = 0
        for q in g {
            let a = a0 * .pi / 180 - (s + q.advance / 2) / radius
            if let o = q.path {
                let t = CGAffineTransform(translationX: sin(a) * radius, y: -cos(a) * radius).rotated(by: a - .pi).translatedBy(x: -q.advance / 2, y: 0)
                p.addPath(o, transform: t)
            }
            s += q.advance + track
        }
        return p
    }

    /// Text along the top of a circle, reading left to right, feet inward; degrees clockwise from 12.
    static func topArc(_ g: [Glyph], radius: CGFloat, from a0: CGFloat, to a1: CGFloat) -> CGPath {
        let natural = g.reduce(0) { $0 + $1.advance }, span = (a1 - a0) * .pi / 180 * radius, track = (span - natural) / CGFloat(max(g.count - 1, 1))
        let p = CGMutablePath(); var s: CGFloat = 0
        for q in g {
            let a = a0 * .pi / 180 + (s + q.advance / 2) / radius
            if let o = q.path { p.addPath(o, transform: CGAffineTransform(translationX: sin(a) * radius, y: -cos(a) * radius).rotated(by: a).translatedBy(x: -q.advance / 2, y: 0)) }
            s += q.advance + track
        }
        return p
    }

    // MARK: canvas

    private func context(gray: Bool) -> CGContext {
        let c = gray
            ? CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            : CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let k = CGFloat(n) / (2 * Self.view)
        c.translateBy(x: 0, y: CGFloat(n)); c.scaleBy(x: k, y: -k); c.translateBy(x: Self.view, y: Self.view)
        return c
    }

    private static let serif = "TimesNewRomanPSMT"
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    /// Printed inks, including the calendar discs showing through their windows and the moon disc's stars.
    func ink(day: String, month: String, moon: Double) -> CGContext {
        let c = context(gray: false)
        let black = Self.rgb(0.10, 0.105, 0.115), red = Self.rgb(0.70, 0.07, 0.17)
        c.setLineCap(.butt)

        func ticks(_ count: Int, centre: CGPoint, r0: CGFloat, r1: CGFloat, w: CGFloat, where ok: (Int) -> Bool) {
            for i in 0..<count where ok(i) {
                let a = CGFloat(i) / CGFloat(count) * 2 * .pi
                c.setLineWidth(w); c.move(to: CGPoint(x: centre.x + sin(a) * r0, y: centre.y - cos(a) * r0))
                c.addLine(to: CGPoint(x: centre.x + sin(a) * r1, y: centre.y - cos(a) * r1)); c.strokePath()
            }
        }
        c.setStrokeColor(black)
        ticks(60, centre: .zero, r0: 0.974, r1: 1.028, w: 0.0054) { $0 % 5 != 0 && $0 != 29 && $0 != 31 }
        let sub = CGPoint(x: 0, y: 0.536)
        ticks(60, centre: sub, r0: 0.350, r1: 0.381, w: 0.0050) { $0 % 5 != 0 }
        ticks(60, centre: sub, r0: 0.343, r1: 0.387, w: 0.0064) { $0 % 5 == 0 }

        // the hairline where the date ring meets the dial
        c.setStrokeColor(Self.rgb(0.2, 0.2, 0.21, 0.42)); c.setLineWidth(0.0030)
        c.strokeEllipse(in: CGRect(x: -1.0515, y: -1.0515, width: 2.103, height: 2.103)); c.setStrokeColor(black)

        // date ring
        for d in 1...31 {
            let deg = CGFloat(Movement.dateAngle(d)), flip = deg > 90.5 && deg < 269.5
            let a = deg * .pi / 180
            let p = Self.line(Self.glyphs("\(d)", font: Self.serif, size: 0.0950)), ink = p.boundingBoxOfPath      // centred by what is printed, not by the type's spacing
            let t = CGAffineTransform(translationX: sin(a) * 1.107, y: -cos(a) * 1.107).rotated(by: flip ? a - .pi : a).translatedBy(x: -ink.midX, y: 0.032)
            c.setFillColor(d == 31 ? red : black); c.addPath(p.copy(using: [t])!); c.fillPath()
        }
        c.setFillColor(black)
        c.addPath(Self.bottomArc(Self.glyphs("QUANTIEME à DATE SAUTANTE", font: Self.serif, size: 0.0765), radius: 1.1340, from: 208.4, to: 151.6)); c.fillPath()
        c.addPath(Self.bottomArc(Self.glyphs("SWISS", font: Self.serif, size: 0.0400), radius: 1.0260, from: 189.3, to: 183.1)); c.fillPath()
        c.addPath(Self.bottomArc(Self.glyphs("MADE", font: Self.serif, size: 0.0400), radius: 1.0260, from: 176.9, to: 170.9)); c.fillPath()

        // the arrows that mark the jump, pointing the way the hand travels
        c.setFillColor(red)
        for (deg, s) in [(143.6, 0.017), (146.9, 0.026), (214.0, 0.017), (217.3, 0.026)] as [(CGFloat, CGFloat)] {
            let a = deg * .pi / 180
            c.saveGState(); c.translateBy(x: sin(a) * 1.111, y: -cos(a) * 1.111); c.rotate(by: a)
            c.move(to: CGPoint(x: s * 0.95, y: 0)); c.addLine(to: CGPoint(x: -s * 0.85, y: -s * 0.95))
            c.addLine(to: CGPoint(x: -s * 0.25, y: 0)); c.addLine(to: CGPoint(x: -s * 0.85, y: s * 0.95)); c.closePath(); c.fillPath()
            c.restoreGState()
        }


        // calendar discs
        let navy = Self.rgb(0.17, 0.20, 0.31)
        for (s, x) in [(day, -0.2505), (month, 0.2505)] as [(String, CGFloat)] {
            c.setFillColor(navy)
            c.addPath(Self.line(Self.glyphs(s, font: Self.serif, size: 0.1110, xScale: 0.70)).copy(using: [.init(translationX: x, y: -0.3095 + 0.0375)])!); c.fillPath()
            c.setStrokeColor(black); c.setLineWidth(0.0046); c.stroke(CGRect(x: x - 0.1290, y: -0.3095 - 0.0800, width: 0.2580, height: 0.1600))
        }

        // stars, printed on the turning moon disc: big five-pointed ones among dust
        c.saveGState()
        c.addEllipse(in: CGRect(x: sub.x - 0.325, y: sub.y - 0.325, width: 0.65, height: 0.65)); c.clip()
        c.translateBy(x: sub.x, y: sub.y); c.rotate(by: CGFloat(moon) * .pi / 180)
        var seed: UInt64 = 866
        func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((seed >> 33) & 0xFFFFFF) / CGFloat(0x1000000) }
        func moonClear(_ p: CGPoint, _ m: CGFloat) -> Bool { hypot(p.x, abs(p.y) - 0.194) > 0.117 + m }
        var placed: [CGPoint] = []
        for i in 0..<520 where placed.count < 210 {
            let r = 0.055 + 0.265 * sqrt(rnd()), a = rnd() * 2 * .pi, p = CGPoint(x: cos(a) * r, y: sin(a) * r)
            let big = placed.count < 26, size: CGFloat = big ? 0.0085 + 0.0055 * rnd() : 0.0011 + 0.0020 * rnd()
            _ = i
            guard moonClear(p, size + 0.003), placed.allSatisfy({ hypot($0.x - p.x, $0.y - p.y) > (big ? 0.050 : 0.012) }) else { continue }
            placed.append(p)
            let warm = rnd() < 0.18
            c.setFillColor(warm ? Self.rgb(0.96, 0.82, 0.80) : Self.rgb(0.92, 0.94, 0.97))
            if big {
                let tilt = rnd() * 2 * .pi
                for k in 0..<10 {
                    let q = tilt + CGFloat(k) * .pi / 5, rr = k % 2 == 0 ? size : size * 0.42
                    let v = CGPoint(x: p.x + cos(q) * rr, y: p.y + sin(q) * rr); k == 0 ? c.move(to: v) : c.addLine(to: v)
                }
                c.closePath(); c.fillPath()
            } else { c.fillEllipse(in: CGRect(x: p.x - size, y: p.y - size, width: 2 * size, height: 2 * size)) }
        }
        c.restoreGState()

        c.saveGState()
        c.addEllipse(in: CGRect(x: sub.x - 0.327, y: sub.y - 0.327, width: 0.654, height: 0.654)); c.clip()
        c.setBlendMode(.clear)
        c.fill(CGRect(x: sub.x - 0.33, y: sub.y - 0.004, width: 0.66, height: 0.34))
        for (x, y, r) in [(-0.197, -0.010, 0.131), (0.197, -0.010, 0.131), (0, 0, 0.052)] as [(CGFloat, CGFloat, CGFloat)] {
            c.fillEllipse(in: CGRect(x: sub.x + x - r, y: sub.y + y - r, width: 2 * r, height: 2 * r))
        }
        c.restoreGState()
        // counter
        c.setFillColor(black)
        c.addPath(Self.line(Self.glyphs("AUTOMATIQUE", font: Self.serif, size: 0.0480), fit: 0.300).copy(using: [.init(translationX: 0, y: 0.716)])!); c.fillPath()

        if let s = signature {
            c.setFillColor(black); c.setStrokeColor(black)
            var g: [Glyph] = []
            for r in s.runs {
                let f = CTFontCreateWithName(s.font as CFString, 1000, nil)
                g += Self.glyphs(r.text, font: s.font, size: r.cap / (CTFontGetCapHeight(f) / 1000))
            }
            let t = CGAffineTransform(translationX: 0, y: s.baseline)
            c.addPath(Self.line(g, fit: s.width).copy(using: [t])!); c.fillPath()
            c.setLineWidth(s.flourishWidth); c.setLineCap(.round); c.setLineJoin(.round)
            c.addPath(Self.path(svg: s.flourish).copy(using: [t])!); c.strokePath()
        }
        return c
    }

    // MARK: applied parts

    /// Signed distance, in dial units, to the applied numerals and emblem. Negative inside.
    func appliedDistance() -> [Float] {
        let c = context(gray: true); let w: CGFloat = 0.0262
        c.setFillColor(gray: 1, alpha: 1); c.setStrokeColor(gray: 1, alpha: 1); c.setLineWidth(w); c.setLineJoin(.round)
        func u(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 749) / 500, y: (y - 749) / 500) }
        func stroke(_ build: (CGMutablePath) -> Void) { let p = CGMutablePath(); build(p); c.addPath(p); c.setLineCap(.butt); c.strokePath() }
        // 12
        stroke { $0.move(to: u(708, 299.5)); $0.addLine(to: u(708, 397)) }
        stroke { p in
            p.move(to: u(739.2, 329)); p.addArc(center: u(764, 329), radius: 24.8 / 500, startAngle: .pi, endAngle: .pi * 0.20, clockwise: false)
            p.addCurve(to: u(739, 384), control1: u(773, 359), control2: u(741, 372)); p.addLine(to: u(739, 391)); p.addLine(to: u(795, 391))
        }
        // 3
        stroke { p in
            p.move(to: u(1133.6, 720)); p.addArc(center: u(1157, 720), radius: 23 / 500, startAngle: .pi * 1.03, endAngle: .pi * 2.24, clockwise: false)
            p.addQuadCurve(to: u(1173, 739), control: u(1172, 737))
        }
        stroke { p in
            p.move(to: u(1159, 739)); p.addCurve(to: u(1185, 767), control1: u(1175, 739), control2: u(1185, 751))
            p.addArc(center: u(1156.5, 767), radius: 28.5 / 500, startAngle: 0, endAngle: .pi * 0.94, clockwise: false)
        }
        // 9
        stroke { p in p.addEllipse(in: CGRect(origin: u(309, 696), size: CGSize(width: 54.0 / 500, height: 54.0 / 500))) }
        stroke { p in
            p.move(to: u(363, 720)); p.addLine(to: u(363, 767))
            p.addArc(center: u(336, 767), radius: 27 / 500, startAngle: 0, endAngle: .pi * 0.86, clockwise: false)
        }
        if let s = signature {
            c.addPath(Self.path(svg: s.emblem).copy(using: [.init(translationX: 0, y: s.emblemY)])!); c.fillPath()
        }
        let data = c.data!.bindMemory(to: UInt8.self, capacity: n * n), unit = Float(2 * Self.view) / Float(n)
        var out = [Float](repeating: 1, count: n * n)
        // the transform only has to run around each part, not over the whole dial
        for box in [CGRect(x: -0.13, y: -0.93, width: 0.26, height: 0.26), CGRect(x: 0.72, y: -0.15, width: 0.20, height: 0.30),
                    CGRect(x: -0.92, y: -0.15, width: 0.20, height: 0.30), CGRect(x: -0.10, y: -0.66, width: 0.20, height: 0.15)] {
            let x0 = Int((box.minX + Self.view) / CGFloat(unit)), y0 = Int((box.minY + Self.view) / CGFloat(unit))
            let bw = Int(box.width / CGFloat(unit)), bh = Int(box.height / CGFloat(unit))
            var ins = [Float](repeating: 0, count: bw * bh), outs = ins
            for y in 0..<bh { for x in 0..<bw {
                let a = Float(data[(y + y0) * n + x + x0]) / 255
                // sub-pixel edge position from antialiased coverage
                outs[y * bw + x] = a >= 1 ? 0 : a <= 0 ? 1e9 : pow(max(0, 0.5 - a), 2)
                ins[y * bw + x] = a <= 0 ? 0 : a >= 1 ? 1e9 : pow(max(0, a - 0.5), 2)
            } }
            Self.edt(&ins, bw, bh); Self.edt(&outs, bw, bh)
            for y in 0..<bh { for x in 0..<bw { out[(y + y0) * n + x + x0] = (outs[y * bw + x].squareRoot() - ins[y * bw + x].squareRoot()) * unit } }
        }
        return out
    }

    /// Exact squared Euclidean distance transform (Felzenszwalb & Huttenlocher).
    private static func edt(_ g: inout [Float], _ w: Int, _ h: Int) {
        func pass(_ f: [Float]) -> [Float] {
            let n = f.count; var v = [Int](repeating: 0, count: n), z = [Float](repeating: 0, count: n + 1), d = f, k = 0
            z[0] = -.infinity; z[1] = .infinity
            for q in 1..<n {
                var s: Float
                repeat { let r = v[k]; s = ((f[q] + Float(q * q)) - (f[r] + Float(r * r))) / Float(2 * q - 2 * r); if s <= z[k] { k -= 1 } else { break } } while k >= 0
                k += 1; v[k] = q; z[k] = s; z[k + 1] = .infinity
            }
            k = 0
            for q in 0..<n { while z[k + 1] < Float(q) { k += 1 }; let r = v[k]; d[q] = Float((q - r) * (q - r)) + f[r] }
            return d
        }
        for x in 0..<w { let r = pass((0..<h).map { g[$0 * w + x] }); for y in 0..<h { g[y * w + x] = r[y] } }
        for y in 0..<h { let r = pass(Array(g[y * w..<(y + 1) * w])); for x in 0..<w { g[y * w + x] = r[x] } }
    }
}

extension CGPath {
    func copy(using t: [CGAffineTransform]) -> CGPath? { var m = t[0]; return copy(using: &m) }
}
