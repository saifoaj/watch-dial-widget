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

if let out = option("--snapshot") {
    let when = instant ?? Date()
    let size = Int(option("--size") ?? "1500")!, spp = Int(option("--spp") ?? "64")!
    let t0 = Date()
    let r = try Renderer(resources: resources, signature: signature)
    if let e = option("--exposure") { r.exposure = Float(e)! }
    var m = Movement(when)
    if let v = option("--moon") { m.moon = Double(v)! }
    let t1 = Date(); r.use(r.bake(m, samples: spp)); let t2 = Date()
    writePNG(r.snapshot(m, size: size, hands: !args.contains("--no-hands")), out)
    print(String(format: "setup %.2fs  bake %.2fs  draw %.3fs", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1), Date().timeIntervalSince(t2)))
    exit(0)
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
