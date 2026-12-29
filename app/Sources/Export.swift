import AppKit
import SwiftUI
import UniformTypeIdentifiers

func writePNG(_ img: CGImage, _ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil)
    if !CGImageDestinationFinalize(d) { FileHandle.standardError.write(Data("could not write \(path)\n".utf8)); exit(1) }
}

/// Writes the dial as the pictures that Face assembles. Everything is lit by the same simulation.
func exportLayers(_ r: Renderer, to dir: URL) throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let ppu = 1092 / (2 * Layer.view)          // a large widget on a 3x phone
    func save(_ i: CGImage, _ n: String) { writePNG(i, dir.appendingPathComponent(n + ".png").path) }
    func px(_ units: Double) -> Int { Int((units * ppu).rounded()) }
    var m = Movement(Date()); m.moon = 0
    r.use(r.bake(m, samples: 512)); save(r.snapshot(m, size: 1092, hands: false), "plate")
    func patch(_ rect: SIMD4<Float>, _ name: String) {
        r.use(r.bake(m, samples: 256, only: rect))
        save(r.snapshot(m, size: px(Double(rect.z) * 2), height: px(Double(rect.w) * 2), hands: false, rect: rect), name)
    }
    for d in Movement.days { m.day = d; patch(Layer.day, "day-\(d)") }
    for d in Movement.months { m.month = d; patch(Layer.month, "month-\(d)") }
    for i in 0..<Layer.moonSteps { m.moon = Layer.moonAngle(i); patch(Layer.moon, "moon-\(i)") }
    for h in Layer.hands {
        let c = h.atCounter ? Layer.counter : .zero
        let rect = SIMD4<Float>(Float(c.x), Float(c.y), Float(h.half.width), Float(h.half.height))
        for (id, n) in [(h.id, h.name), (h.id + 10, h.name + "-shadow")] {
            save(r.snapshot(m, size: px(h.half.width * 2), height: px(h.half.height * 2), sprite: id, rect: rect), n)
        }
    }
    save(r.snapshot(m, size: 60, height: 60, sprite: 5, rect: SIMD4(0, 0, 0.04, 0.04)), "cap")
}

@MainActor func renderFace(_ m: Movement, layers: URL, moon: Double?, size: Int, widget: Bool = false, to out: String) {
    let f = Face(movement: m, moonAngle: moon, live: widget) { n in
        if n.hasPrefix("plate-"), let q = Int(n.dropFirst(6)), let c = NSImage(contentsOf: layers.appendingPathComponent("plate.png"))?.cgImage(forProposedRect: nil, context: nil, hints: nil)?.cropping(to: Layer.cut(q, of: 1092)) {
            return Image(decorative: c, scale: 1)
        }
        guard let i = NSImage(contentsOf: layers.appendingPathComponent(n + ".png")) else { FileHandle.standardError.write(Data("missing layer \(n)\n".utf8)); exit(1) }
        return Image(nsImage: i)
    }
    let r = ImageRenderer(content: f.frame(width: Double(size), height: Double(size))); r.scale = 1
    writePNG(r.cgImage!, out)
}
