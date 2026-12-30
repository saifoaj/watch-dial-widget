import AppKit
import UniformTypeIdentifiers

let args = CommandLine.arguments
func option(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
let resources = Bundle.main.resourceURL!
let signature = args.contains("--unsigned") ? nil : Signature.load(resources.appendingPathComponent("signature.json"))

let instant: Date? = option("--time").flatMap {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"; f.locale = Locale(identifier: "en_US_POSIX")
    return f.date(from: $0)
}

/// `--sun 3` or `--sun -3,rising` for the light of that solar height, `--lean 0.1,0` for the watch leaning right.
func light(_ r: Renderer, _ m: Movement, samples: Int) {
    if let l = option("--lean")?.split(separator: ",").compactMap({ Float($0) }), l.count == 2 { r.lean = SIMD2(l[0], l[1]) }
    guard let s = option("--sun")?.split(separator: ","), let h = Double(s[0]) else { return }
    r.light = Daylight(height: h, rising: s.count > 1); if r.light.sunny { r.sunDial = r.bakeSun(m, side: r.light.side, samples: samples); r.sunBody = r.bakeBody(sunFrom: r.light.side) }
}
if let out = option("--snapshot") {
    let when = instant ?? Date()
    let size = Int(option("--size") ?? "1500")!, spp = Int(option("--spp") ?? "64")!
    let t0 = Date()
    let r = try Renderer(resources: resources, signature: signature)
    if let e = option("--exposure") { r.exposure = Float(e)! }
    var m = Movement(when)
    if let v = option("--moon") { m.moon = Double(v)! }
    let t1 = Date(); r.use(r.bake(m, samples: spp)); let t2 = Date(); light(r, m, samples: spp)
    writePNG(r.snapshot(m, size: size, hands: !args.contains("--no-hands"), asLit: true), out)
    print(String(format: "setup %.2fs  bake %.2fs  draw %.3fs", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1), Date().timeIntervalSince(t2)))
    exit(0)
}
if let out = option("--body") {
    // the whole watch with its strap, `--size` pixels to a dial unit, `--reach` units up and down
    let r = try Renderer(resources: resources, signature: signature), m = Movement(instant ?? Date()); wear(r); let u = Double(option("--size") ?? "") ?? 185.5, reach = Double(option("--reach") ?? "") ?? 3.2
    let t0 = Date(), b = r.bakeBody(samples: 64); print(String(format: "strap %.2f s", Date().timeIntervalSince(t0))); r.use(r.bake(m, samples: 128)); light(r, m, samples: 256)
    let w = Int(3.5 * u), h = Int(2 * reach * u), side = Int(2.92 * u), strap = r.bodyPicture(b, width: w, height: h, rect: SIMD4(0, 0, 1.75, Float(reach)), asLit: true), face = r.snapshot(m, size: side, asLit: true)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(strap, in: CGRect(x: 0, y: 0, width: w, height: h)); c.draw(face, in: CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side)); writePNG(c.makeImage()!, out); exit(0)
}
/// `--strap black`, `brown`, `navy` or `steel`
func wear(_ r: Renderer) { if let n = option("--strap")?.lowercased(), let s = Strap.allCases.first(where: { $0.rawValue.lowercased().hasPrefix(n) }) { r.strap = s } }

if let dir = option("--swap") {
    // a change from `--strap` to `--to`, frames at `--at`, `--size` pixels to a dial unit, and what the frames cost at the size of the desktop
    let r = try Renderer(resources: resources, signature: signature), m = Movement(instant ?? Date()); wear(r); let old = r.strap, new = Strap.allCases.first { $0.rawValue.lowercased().hasPrefix(option("--to") ?? "tan") }!
    let u = Double(option("--size") ?? "") ?? 185.5, reach = Double(option("--reach") ?? "") ?? 3.2, change = StrapChange(reach: 6); r.use(r.bake(m, samples: 128)); light(r, m, samples: 128); let t0 = Date()
    let low = r.sunDial == nil ? nil : r.light.side, a = r.pieces(width: Int(3.5 * u), strap: old, sunFrom: low), b = r.pieces(width: Int(3.5 * u), strap: new, sunFrom: low, casing: (a.casing, a.casingSun)); print(String(format: "both straps in pieces: %.0f ms", Date().timeIntervalSince(t0) * 1000))
    let w = Int(3.5 * u), h = Int(2 * reach * u), side = Int(2.92 * u), face = r.snapshot(m, size: side, asLit: true)
    for t in (option("--at") ?? "").split(separator: ",").compactMap({ Double($0) }) {
        let now = change.at(t)!, c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(r.swapPicture(now.next ? b : a, now.next ? new : old, now, width: w, height: h, rect: SIMD4(0, 0, 1.75, Float(reach))), in: CGRect(x: 0, y: 0, width: w, height: h)); c.draw(face, in: CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side))
        writePNG(c.makeImage()!, "\(dir)/swap-\(String(format: "%.2f", t)).png"); print(String(format: "%.2f s: out %.3f, whole %.2f", t, now.out, now.whole), now.next ? new.rawValue : old.rawValue)
    }
    var costs = [Double](); for i in 0..<Int(StrapChange.length * 120) { let now = change.at(Double(i) / 120)!; _ = r.swapPicture(now.next ? b : a, now.next ? new : old, now, width: 890, height: 3928, rect: SIMD4(0, 0, 1.75, 7.73)); costs.append(r.cost * 1000) }
    costs.sort(); print(String(format: "%d frames at 890 x 3928: graphics time median %.2f ms, slowest %.2f ms", costs.count, costs[costs.count / 2], costs.last!)); exit(0)
}
if let out = option("--turned"), let to = option("--to").flatMap({ s -> Date? in let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"; f.locale = Locale(identifier: "en_US_POSIX"); return f.date(from: s) }) {
    // the watch at `--time` turned by its crown to `--to`; `--crown out,angle,blur`, `--run` seconds covered in the frame. Also what the dial would be if traced whole
    let r = try Renderer(resources: resources, signature: signature), m = Movement(instant ?? Date()), n = Movement(to), u = Double(option("--size") ?? "") ?? 330, reach = Double(option("--reach") ?? "") ?? 2.0; wear(r); r.use(r.bake(m, samples: 256)); light(r, m, samples: 128)
    let whole = r.bake(n, samples: 256), side = Int(2.92 * u), w = Int(3.5 * u), h = Int(2 * reach * u), plain = r.snapshot(n, size: side, from: whole, asLit: true), t0 = Date()
    r.beginTurning(m); for p in Renderer.Part.allCases { let t = Date(), x = r.trace(p, at: n, samples: p == .moon ? 72 : 96); r.lay(p, x); print(String(format: "%@ %.0f ms", "\(p)", Date().timeIntervalSince(t) * 1000)) }; print(String(format: "turned in %.0f ms", Date().timeIntervalSince(t0) * 1000))
    let k = (option("--crown") ?? "0,0,0").split(separator: ",").map { Float($0)! }; r.crown = SIMD3(k[0] * 0.062, k[1], k[2]); let body = r.bakeBody()
    func put(_ face: CGImage, _ path: String) {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(r.bodyPicture(body, width: w, height: h, rect: SIMD4(0, 0, 1.75, Float(reach)), asLit: true), in: CGRect(x: 0, y: 0, width: w, height: h)); c.draw(face, in: CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side)); writePNG(c.makeImage()!, path)
    }
    put(r.snapshot(n, size: side, run: Double(option("--run") ?? "") ?? 0, asLit: true), out); print(String(format: "drawn in %.2f ms", r.cost * 1000)); r.crown = .zero; put(plain, out.replacingOccurrences(of: ".png", with: "-whole.png")); exit(0)
}
if let out = option("--back") {
    // the back of the watch; `--rotor` and `--balance` in degrees, `--rect x,y,half` for a part of it
    let r = try Renderer(resources: resources, signature: signature), t0 = Date(), b = r.bakeBack(samples: Int(option("--spp") ?? "64")!); print(String(format: "back %.2f s", Date().timeIntervalSince(t0))); light(r, Movement(instant ?? Date()), samples: 16)
    var at = Renderer.Beating(); at.rotor = Float(option("--rotor") ?? "0")! * .pi / 180; at.balance = Float(option("--balance") ?? "0")! * .pi / 180; at.swing = Float(option("--swing") ?? "0")! * .pi / 180
    let k = (option("--rect") ?? "").split(separator: ",").compactMap { Float($0) }; let size = Int(option("--size") ?? "1500")!, face = r.backPicture(b, at, size: size, rect: k.count == 3 ? SIMD4(k[0], k[1], k[2], k[2]) : .zero); print(String(format: "drawn in %.2f ms", r.cost * 1000))
    guard let reach = option("--reach").flatMap(Float.init) else { writePNG(face, out); exit(0) }
    wear(r); r.lean = .zero; let u = Float(size) / 2.92, w = Int(3.5 * u), h = Int(2 * reach * u), t1 = Date(), behind = r.bakeBody(width: w, piece: .behind); print(String(format: "body from behind %.0f ms", Date().timeIntervalSince(t1) * 1000))
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(r.bodyPicture(behind, width: w, height: h, rect: SIMD4(0, 0, 1.75, reach)), in: CGRect(x: 0, y: 0, width: w, height: h)); c.draw(face, in: CGRect(x: (w - size) / 2, y: (h - size) / 2, width: size, height: size)); writePNG(c.makeImage()!, out); exit(0)
}
if let dir = option("--turn") {
    // the watch turning over, frames at `--at` degrees, `--size` pixels to a dial unit, and what the frames cost at the size of the desktop
    let r = try Renderer(resources: resources, signature: signature), m = Movement(instant ?? Date()); wear(r); r.use(r.bake(m, samples: 128)); let b = r.bakeBack(samples: 64), u = Double(option("--size") ?? "") ?? 127, reach = Double(option("--reach") ?? "") ?? 2.4, w = Int(3.5 * u), h = Int(2 * reach * u), bare = args.contains("--bare")
    let s = Renderer.Sides(front: bare ? nil : r.bakeBody(width: w), behind: bare ? nil : r.bakeBody(width: w, piece: .behind)); var at = Renderer.Beating(); at.balance = 0.6
    for d in (option("--at") ?? "").split(separator: ",").compactMap({ Double($0) }) { let a = d * .pi / 180; writePNG(r.turnPicture(m, b, at, s, angle: (a, a), disc: Int(2.92 * u), width: w, height: h, rect: SIMD4(0, 0, 1.75, Float(reach))), "\(dir)/turn-\(Int(d)).png") }
    if !bare {          // at rest it must look as the two windows do together, or the change between them shows
        let f = Renderer.Sides(front: r.bakeBody(width: 890), behind: r.bakeBody(width: 890, piece: .behind)), W = 890, H = 1300, D = 742, rect = SIMD4<Float>(0, 0, 1.75, Float(H) / Float(W) * 1.75)
        func bytes(_ i: [CGImage]) -> [UInt8] {
            var d = [UInt8](repeating: 0, count: W * H * 4); d.withUnsafeMutableBytes { let c = CGContext(data: $0.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.setFillColor(red: 0.45, green: 0.55, blue: 0.7, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: W, height: H)); for x in i { c.draw(x, in: CGRect(x: (W - x.width) / 2, y: (H - x.height) / 2, width: x.width, height: x.height)) } }; return d
        }
        for (name, a, still) in [("dial up", 0.0, [r.bodyPicture(f.front!, width: W, height: H, rect: rect), r.snapshot(m, size: D)]), ("dial down", Double.pi, [r.bodyPicture(f.behind!, width: W, height: H, rect: rect), r.backPicture(b, at, size: D)])] {
            let x = bytes([r.turnPicture(m, b, at, f, angle: (a, a), disc: D, width: W, height: H, rect: rect)]), y = bytes(still), d = zip(x, y).map { abs(Int($0) - Int($1)) }
            print(String(format: "at rest, %@: differs by %.2f on average, %d at most, %d of %d pixels by more than 12", name, Double(d.reduce(0, +)) / Double(d.count), d.max()!, stride(from: 0, to: d.count, by: 4).filter { max(d[$0], d[$0 + 1], d[$0 + 2]) > 12 }.count, W * H))
        }
    }
    let film = Flip(toBack: true); var costs = [Double](), last = 0.0; for i in 0..<Int((Flip.length + 2 * Flip.hold) * 120) { let a = film.angle(at: Double(i) / 120)!; _ = r.turnPicture(m, b, at, s, angle: (a, a + (a - last) / 2), disc: 742, width: 890, height: 3928, rect: SIMD4(0, 0, 1.75, 7.73)); last = a; costs.append(r.cost * 1000) }
    let sorted = costs.sorted(); print(String(format: "%d frames at 890 x 3928: graphics time median %.2f ms, slowest %.2f ms", costs.count, sorted[costs.count / 2], sorted.last!)); exit(0)
}
if let dir = option("--tilt") {
    // the watch tipped by `--at x,y;x,y` degrees, right and down, on its strap, by itself and from behind; and what the frames cost at the size of the desktop
    let r = try Renderer(resources: resources, signature: signature), m = Movement(instant ?? Date()), u = Double(option("--size") ?? "") ?? 254, half = 2.2, w = Int(3.5 * u), h = Int(2 * half * u), d = Int(2.92 * u); wear(r); r.use(r.bake(m, samples: 256))
    let back = r.bakeBack(samples: 96), front = r.bakeBody(width: w), behind = r.bakeBody(width: w, piece: .behind); light(r, m, samples: 64); r.lean = .zero; var beat = Renderer.Beating(); beat.balance = 0.6
    func picture(_ kind: String) -> CGImage {
        r.alone = kind == "alone"; let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.setFillColor(CGColor(srgbRed: 0.42, green: 0.46, blue: 0.52, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        if kind != "alone" { c.draw(r.bodyPicture(kind == "back" ? behind : front, width: w, height: h, rect: SIMD4(0, 0, 1.75, Float(half)), asLit: true, rear: kind == "back"), in: CGRect(x: 0, y: 0, width: w, height: h)) }
        c.draw(kind == "back" ? r.backPicture(back, beat, size: d) : r.snapshot(m, size: d, asLit: true), in: CGRect(x: (w - d) / 2, y: (h - d) / 2, width: d, height: d)); return c.makeImage()!
    }
    for (i, a) in (option("--at") ?? "0,0").split(separator: ";").map({ $0.split(separator: ",").map { Double($0)! * .pi / 180 } }).enumerated() {
        r.tilt = SIMD2(Float(sin(a[0])), Float(sin(a[1]))); for k in (option("--kinds") ?? "strap").split(separator: ",").map(String.init) { writePNG(picture(k), "\(dir)/tilt-\(k)-\(i).png") }
    }
    if !args.contains("--measure") { exit(0) }
    // hardly tipped at all it must look as it does lying flat, or its picture would jump as it is picked up
    func bytes(_ i: CGImage) -> [UInt8] { var d = [UInt8](repeating: 0, count: w * h * 4); d.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) }; return d }
    for k in ["strap", "alone", "back"] {
        r.tilt = .zero; let flat = bytes(picture(k)); r.tilt = SIMD2(0.0003, 0.0003); let near = picture(k); if args.contains("--keep") { r.tilt = .zero; writePNG(picture(k), "\(dir)/flat-\(k).png"); writePNG(near, "\(dir)/near-\(k).png") }; let x = zip(flat, bytes(near)).map { abs(Int($0) - Int($1)) }
        print(String(format: "%@, all but level: differs by %.2f on average, %d at most, %d of %d pixels by more than 12", k, Double(x.reduce(0, +)) / Double(x.count), x.max()!, stride(from: 0, to: x.count, by: 4).filter { max(x[$0], x[$0 + 1], x[$0 + 2]) > 12 }.count, w * h))
    }
    for k in ["dial", "strap", "back", "strap from behind"] {
        var t = [[Double]](repeating: [], count: 2); for i in 0..<60 { for (j, s) in [Float(0), 0.3].enumerated() {
            r.alone = false; r.tilt = SIMD2(s * cos(Float(i) / 9), s * sin(Float(i) / 9))
            switch k { case "dial": _ = r.snapshot(m, size: 742, asLit: true); case "back": _ = r.backPicture(back, beat, size: 742); default: _ = r.bodyPicture(k == "strap" ? front : behind, width: 890, height: 3928, rect: SIMD4(0, 0, 1.75, 1.75 * 3928 / 890), asLit: true, rear: k != "strap") }; t[j].append(r.cost * 1000)
        } }
        print(String(format: "%@: %.2f ms a frame lying flat, %.2f ms tipped, %.2f at most", k, t[0].sorted()[30], t[1].sorted()[30], t[1].max()!))
    }
    exit(0)
}
if let out = option("--demo") {
    // a film of the clock in use, over the desktop picture `--wall`; `--at 1,2.5` for single moments
    guard let w = option("--wall").flatMap({ NSImage(contentsOfFile: $0) })?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("--wall needs a picture of the desktop"); exit(1) }
    try makeDemo(Renderer(resources: resources, signature: signature), to: out, base: instant ?? Date(), wall: w, at: (option("--at") ?? "").split(separator: ",").compactMap { Double($0) }); exit(0)
}
if let out = option("--strap-track") { let t = Soundtrack(changeTo: Strap(rawValue: option("--strap") ?? "") ?? .tan, from: .black, pan: 0.2); try t.wav.write(to: URL(fileURLWithPath: out)); exit(0) }
if let out = option("--track") {
    let m = Movement(instant ?? Date()), t0 = Date(), t = Soundtrack(show: Show(demo: Quantieme(from: m.date, today: m.date), x: 1200, y: 400, unit: 120, width: 1512, height: 982, strap: true), beat: 0.05, pan: 0.5)
    print(String(format: "sound worked out in %.0f ms", Date().timeIntervalSince(t0) * 1000)); try t.wav.write(to: URL(fileURLWithPath: out)); exit(0)
}
if let dir = option("--show") {
    // the show at the size of a 1512 x 982 point screen: frames at `--at 0.5,1.2`, and what every frame costs to draw
    let r = try Renderer(resources: resources, signature: signature); wear(r); var m = Movement(instant ?? Date()); r.use(r.bake(m, samples: 128)); light(r, m, samples: 128); let t0 = Date(), body = r.bakeBody(), fine = r.bakeCloseUp()
    print(String(format: "strap, both sizes: %.2f s", Date().timeIntervalSince(t0)))
    let show = Show(demo: Quantieme(from: m.date, today: m.date), x: 186, y: 221, unit: 310 / 2.804, width: 1512, height: 982, strap: !args.contains("--bare"), leanX: Double(r.lean.x), leanY: Double(r.lean.y)), wanted = (option("--at") ?? "").split(separator: ",").compactMap { Double($0) }
    var costs = [(Double, Double)](), last = m.date, i = 0, k = 0; let start = m.seconds
    while let s = show.scene(at: Double(i) / 120) {
        let t = Double(i) / 120, keep = k < wanted.count && t >= wanted[k] - 1e-6; m.seconds = start + (t * 8).rounded(.down) * 0.75
        if let im = r.stagePicture(m, s, sweep: max(0, s.hand - last), body: body, fine: fine, scale: 2, width: 3024, height: 1964, picture: keep) { writePNG(im, "\(dir)/show-\(String(format: "%05.2f", wanted[k])).png"); print(String(format: "%.2f s: hand %.1f, %.0f pt across, blur %.2f, dim %.2f", t, s.hand.truncatingRemainder(dividingBy: 360), s.unit * 2.804, s.blur, s.dim)); k += 1 }
        costs.append((r.cost * 1000, t)); last = s.hand; i += 1
    }
    let c = costs.map(\.0).sorted(), w = costs.max { $0.0 < $1.0 }!
    print(String(format: "%d frames, %.2f s; graphics time per frame: median %.1f ms, 99%% under %.1f ms, slowest %.1f ms (at %.2f s); %d over 8.3 ms", i, Double(i) / 120, c[c.count / 2], c[c.count * 99 / 100], w.0, w.1, c.filter { $0 > 8.3 }.count)); exit(0)
}
if let dir = option("--film") {
    // the demonstration frame by frame, at 120 a second; keeps the frames around the leap
    let r = try Renderer(resources: resources, signature: signature); var m = Movement(instant ?? Date()); r.use(r.bake(m, samples: 128))
    let q = Quantieme(from: m.date, today: m.date); var last = m.date, i = 0, costs = [Double](), kept = 0
    while let a = q.angle(at: Double(i) / 120) {
        m.date = a; let t = Double(i) / 120, im = r.snapshot(m, size: option("--size").flatMap { Int($0) } ?? 920, sweep: a - last); costs.append(r.cost); last = a; i += 1
        if t > Quantieme.leapStart - 0.012 && t < Quantieme.leapStart + Quantieme.leap + 0.012 { writePNG(im, "\(dir)/leap\(String(format: "%02d", kept)).png"); kept += 1; print(String(format: "%.3f s  %.1f", t, (a - 0.0).truncatingRemainder(dividingBy: 360))) }
    }
    costs.sort(); print(String(format: "%d frames, %.2f s; graphics time per frame: median %.1f ms, slowest %.1f ms", i, Double(i) / 120, costs[costs.count / 2] * 1000, costs.last! * 1000)); exit(0)
}
if let dir = option("--guide-test") {
    let r = try Renderer(resources: resources, signature: signature); MainActor.assumeIsolated { guideTest(r, at: instant ?? Date(), to: dir, dark: args.contains("--dark")) }; exit(0)
}
if let dir = option("--export") {
    try exportLayers(Renderer(resources: resources, signature: signature), to: URL(fileURLWithPath: dir)); exit(0)
}
if let out = option("--face"), let dir = option("--layers") {
    MainActor.assumeIsolated { renderFace(Movement(instant ?? Date()), layers: URL(fileURLWithPath: dir), moon: option("--moon").flatMap(Double.init), size: Int(option("--size") ?? "1092")!, widget: args.contains("--widget"), to: out) }
    exit(0)
}
runDesktopClock(resources: resources, signature: signature, offset: instant?.timeIntervalSinceNow ?? 0, stats: args.contains("--stats"))
