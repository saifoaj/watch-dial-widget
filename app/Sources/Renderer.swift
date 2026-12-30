import AppKit
import Metal
import QuartzCore

struct Params {
    var width: UInt32 = 0, frame: UInt32 = 0, spp: UInt32 = 0
    var moon: Float = 0
    var hour: Float = 0, minute: Float = 0, seconds: Float = 0, date: Float = 0
    var exposure: Float = 1, hideHands: Float = 0, sprite: Float = 0, dateSpan: Float = 0
    var rect = SIMD4<Float>(repeating: 0)
    var ambient = SIMD4<Float>(1, 1, 1, 0), sun = SIMD4<Float>(0, 0, 0, 1), lean = SIMD4<Float>(repeating: 0)
    var crown = SIMD4<Float>(repeating: 0), span = SIMD4<Float>(repeating: 0), tilt = SIMD4<Float>(repeating: 0)
}

/// The lit dial, and which way its polished parts face.
struct Dial { let light: MTLTexture, facets: MTLTexture }

/// The camera and the lights of the show, in pixels; mirrors `Stage` in Stage.metal.
struct StageParams {
    var centre = SIMD2<Float>(), size = SIMD2<Float>()
    var unit: Float = 1, roll: Float = 0, dim: Float = 0, key: Float = 1, head: Float = 0, rim: Float = 0, sweep: Float = 0, focus: Float = 0
    var flash: Float = 0, trail: Float = 0, ripple: Float = -1, sparks: Float = -1, strap: Float = 1, exposure: Float = 1
}

/// Simulates light on the dial once, then composites live hands over the result.
final class Renderer {
    let device = MTLCreateSystemDefaultDevice()!
    private let queue: MTLCommandQueue, bakeQueue: MTLCommandQueue
    private let build, trace, resolve, bodyRelief, bodyTrace, facets: MTLComputePipelineState
    private let quad, bodyQuad, swapQuad, stageQuad, sparks, backQuad, turnQuad, tiltDial, tiltBack, tiltBody: MTLRenderPipelineState
    private let carve, backTrace, backFacets, rotorField: MTLComputePipelineState, signature: Signature?
    private let art: Artwork, applied: MTLTexture, table: MTLBuffer
    private let reliefSize: Int, bakeSize: Int
    private(set) var base: Dial?
    /// The light of the hour, and how far the watch leans towards the pointer. Only what is drawn live uses them.
    var light = Daylight(), lean = SIMD2<Float>()
    /// The dial, and the body, under a low sun alone; needed only around sunrise and sunset.
    var sunDial: MTLTexture?, sunBody: MTLTexture?
    /// The crown while it is in the hand: how far out, how far turned, how blurred.
    var crown = SIMD3<Float>()
    /// How it is tipped as it is carried, as in `Sway`; and whether it is by itself, with no strap drawn by another window.
    var tilt = SIMD2<Float>(), alone = false
    private var tipped: Bool { tilt != .zero }
    private func tip(_ P: inout Params, rear: Bool = false, mirrors k: Float) {
        guard tipped else { return }; P.tilt = SIMD4(tilt.x, tilt.y, rear ? 1 : 0, alone ? 1 : 0); let to = tilt / max(0.5, (1 - (tilt * tilt).sum()).squareRoot()) * k; P.lean.x += to.x; P.lean.y += to.y
    }
    private let dark: MTLTexture
    /// Used by every body baked or drawn from now on.
    var strap = Strap.black
    var exposure: Float = 1.0

    /// Brightness around the horizon, every degree clockwise from 12, read off the
    /// polished bezel in the reference photo and converted from sRGB to linear light.
    private static let horizon: [Float] = [247,247,247,246,247,246,246,246,246,247,246,246,246,247,246,246,246,246,245,245,245,245,245,242,243,243,243,243,244,243,242,242,242,243,242,241,240,239,240,240,241,240,240,240,241,241,240,240,240,240,240,239,237,236,234,234,231,228,225,223,219,214,208,205,199,193,188,183,179,176,169,165,161,158,155,152,149,146,143,142,140,141,140,140,140,139,138,135,136,143,159,22,3,5,6,6,2,3,2,3,3,3,3,3,5,6,6,6,8,9,13,15,20,26,33,41,49,60,73,85,101,114,131,143,155,167,181,190,197,203,211,213,219,224,226,227,229,232,233,233,233,232,232,233,233,233,232,232,232,232,233,233,234,234,233,234,235,235,234,234,234,234,233,232,232,233,234,234,235,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,235,236,236,236,236,235,235,235,234,233,234,234,234,233,234,234,233,232,232,232,233,232,231,231,231,233,232,231,232,232,231,232,233,233,233,233,232,231,227,225,221,216,208,199,184,169,153,133,112,90,74,60,49,40,35,29,28,27,27,27,27,26,24,24,23,20,18,15,11,8,6,6,6,6,5,5,7,8,9,11,146,191,186,179,172,168,167,163,162,162,162,162,161,160,161,163,166,169,175,179,184,189,195,201,206,210,214,218,221,222,224,225,226,226,227,227,228,229,229,229,229,231,232,233,234,234,235,236,237,239,239,239,239,240,240,240,240,240,240,241,242,242,241,241,242,242,242,242,242,243,243,243,245,245,245,245,246,246,246,246,246,247,247,247,247,247,247,247,246,246,247]

    var engraving: Signature? { signature }
    init(resources: URL, signature: Signature?, reliefSize: Int = 4096, bakeSize: Int = 2304) throws {
        self.reliefSize = reliefSize; self.bakeSize = bakeSize
        dark = Self.texture(device, .rgba8Unorm, 1, .shaderRead, .shared); dark.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt32(0)], bytesPerRow: 4)
        queue = device.makeCommandQueue()!; bakeQueue = device.makeCommandQueue()!
        let source = try ["Dial", "Body", "Stage", "Back", "Tilt"].map { try String(contentsOf: resources.appendingPathComponent($0 + ".metal"), encoding: .utf8) }.joined(separator: "\n")
        let lib = try device.makeLibrary(source: source, options: nil)
        let dev = device
        func k(_ n: String) throws -> MTLComputePipelineState { try dev.makeComputePipelineState(function: lib.makeFunction(name: n)!) }
        build = try k("buildRelief"); facets = try k("facets"); trace = try k("trace"); resolve = try k("resolve"); bodyRelief = try k("bodyRelief"); bodyTrace = try k("bodyTrace")
        func q(_ n: String, vertex: String = "quadV", adds: Bool = false) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: vertex); d.fragmentFunction = lib.makeFunction(name: n)
            let c = d.colorAttachments[0]!; c.pixelFormat = .bgra8Unorm
            if adds { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one }
            return try dev.makeRenderPipelineState(descriptor: d)
        }
        quad = try q("quadF"); bodyQuad = try q("bodyF"); swapQuad = try q("swapF"); stageQuad = try q("stageF"); sparks = try q("sparkF", vertex: "sparkV", adds: true); backQuad = try q("backF"); turnQuad = try q("turnF"); tiltDial = try q("tiltDialF"); tiltBack = try q("tiltBackF"); tiltBody = try q("tiltBodyF")
        carve = try k("carve"); backTrace = try k("backTrace"); backFacets = try k("backFacets"); rotorField = try k("rotorField"); self.signature = signature
        art = Artwork(n: reliefSize, signature: signature)
        applied = Self.texture(device, .r32Float, reliefSize, .shaderRead, .shared)
        let sd = art.appliedDistance()
        applied.replace(region: MTLRegionMake2D(0, 0, reliefSize, reliefSize), mipmapLevel: 0, withBytes: sd, bytesPerRow: reliefSize * 4)
        let lin = Self.horizon.map { v -> Float in let c = v / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        table = device.makeBuffer(bytes: lin, length: lin.count * 4)!
    }

    private static func texture(_ d: MTLDevice, _ f: MTLPixelFormat, _ n: Int, _ u: MTLTextureUsage, _ s: MTLStorageMode, mips: Bool = false, height: Int? = nil) -> MTLTexture {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: n, height: height ?? n, mipmapped: mips)
        t.usage = u; t.storageMode = s; return d.makeTexture(descriptor: t)!
    }

    private func run(_ cb: MTLCommandBuffer, _ p: MTLComputePipelineState, _ n: Int, _ tex: [MTLTexture], _ P: Params, height: Int? = nil) {
        var P = P; let e = cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(p); for (i, t) in tex.enumerated() { e.setTexture(t, index: i) }
        e.setBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setBuffer(table, offset: 0, index: 1)
        e.dispatchThreads(MTLSize(width: n, height: height ?? n, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding()
    }

    /// Path-trace the dial for a given calendar state. Slow (seconds); call off the main thread.
    func bake(_ m: Movement, samples: Int, only rect: SIMD4<Float> = .zero) -> Dial { bake(m, samples: samples, only: rect, sunFrom: nil) }
    /// The same dial lit by nothing but a low sun from the right, 1, or the left, -1.
    func bakeSun(_ m: Movement, side: Float, samples: Int, size: Int? = nil) -> MTLTexture { bake(m, samples: samples, only: .zero, sunFrom: side, size: size).light }

    private func bake(_ m: Movement, samples: Int, only rect: SIMD4<Float>, sunFrom side: Float?, size: Int? = nil) -> Dial {
        let bakeSize = size ?? bakeSize
        let ctx = art.ink(day: m.day, month: m.month, moon: m.moon)
        let ink = Self.texture(device, .rgba8Unorm_srgb, reliefSize, .shaderRead, .shared)
        ink.replace(region: MTLRegionMake2D(0, 0, reliefSize, reliefSize), mipmapLevel: 0, withBytes: ctx.data!, bytesPerRow: reliefSize * 4)
        let H = Self.texture(device, .r32Float, reliefSize, [.shaderRead, .shaderWrite], .private)
        let M = Self.texture(device, .r8Uint, reliefSize, [.shaderRead, .shaderWrite], .private)
        let acc = Self.texture(device, .rgba32Float, bakeSize, [.shaderRead, .shaderWrite, .renderTarget], .private)
        let out = Self.texture(device, .rgba16Float, bakeSize, [.shaderRead, .shaderWrite, .renderTarget], .private, mips: true)
        var P = Params(); P.moon = Float(m.moon); P.width = UInt32(bakeSize); P.rect = rect; if let side { P.sun.w = side; P.lean.z = 1 }
        let F = Self.texture(device, .rgba8Snorm, side == nil ? bakeSize : 1, [.shaderRead, .shaderWrite], .private, mips: side == nil)
        var cb = bakeQueue.makeCommandBuffer()!
        let r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = acc; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store
        r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        cb.makeRenderCommandEncoder(descriptor: r)!.endEncoding()
        run(cb, build, reliefSize, [H, M, applied], P); cb.commit()
        let per = 4, frames = max(1, samples / per); P.spp = UInt32(per)
        for f in 1...frames {
            cb = bakeQueue.makeCommandBuffer()!; P.frame = UInt32(f)
            run(cb, trace, bakeSize, [acc, H, M, ink], P); cb.commit()
            if f % 4 == 0 { cb.waitUntilCompleted() }     // keep the desktop responsive
        }
        cb = bakeQueue.makeCommandBuffer()!; P.frame = UInt32(frames)
        run(cb, resolve, bakeSize, [acc, out], P); if side == nil { run(cb, facets, bakeSize, [H, M, F], P) }
        let b = cb.makeBlitCommandEncoder()!; b.generateMipmaps(for: out); if side == nil { b.generateMipmaps(for: F) }; b.endEncoding()
        cb.commit(); cb.waitUntilCompleted()
        if let e = cb.error { FileHandle.standardError.write(Data("bake failed: \(e)\n".utf8)) }
        return Dial(light: out, facets: F)
    }

    func use(_ t: Dial) { if live == nil { base = t } else { live!.home = t } }

    // MARK: turning the calendar

    /// The parts of the dial that show the calendar, and what each says on a given day.
    enum Part: CaseIterable { case day, month, moon
        var rect: SIMD4<Float> { self == .day ? Layer.day : self == .month ? Layer.month : Layer.moon }
        func says(_ m: Movement) -> String { self == .day ? m.day : self == .month ? m.month : "\(Int(m.moon.rounded()))" }
    }
    /// While the crown is out the dial is a copy whose calendar can be exchanged part by part.
    private var live: (home: Dial, H: MTLTexture, M: MTLTexture, sum: MTLTexture, out: MTLTexture)?
    var turning: Bool { live != nil }
    func beginTurning(_ m: Movement) {
        guard live == nil, let home = base else { return }
        func t(_ f: MTLPixelFormat, _ n: Int) -> MTLTexture { Self.texture(device, f, n, [.shaderRead, .shaderWrite, .renderTarget], .private) }
        let l = (home: home, H: t(.r32Float, reliefSize), M: t(.r8Uint, reliefSize), sum: t(.rgba32Float, bakeSize), out: t(.rgba16Float, bakeSize)), copy = Self.texture(device, .rgba16Float, bakeSize, [.shaderRead], .private, mips: true)
        let cb = queue.makeCommandBuffer()!, b = cb.makeBlitCommandEncoder()!; b.copy(from: home.light, to: copy); b.endEncoding(); var P = Params(); P.moon = Float(m.moon); run(cb, build, reliefSize, [l.H, l.M, applied], P); cb.commit()
        live = l; base = Dial(light: copy, facets: home.facets)
    }
    func endTurning() { if let l = live { live = nil; base = l.home } }
    /// Where a part lies on the baked dial, in pixels.
    private func region(_ r: SIMD4<Float>) -> MTLRegion {
        let k = Float(bakeSize) / 2.92, x = Int((r.x - r.z + 1.46) * k), y = Int((r.y - r.w + 1.46) * k); return MTLRegionMake2D(x, y, Int(r.z * 2 * k), Int(r.w * 2 * k))
    }
    /// One part of the calendar as it is at `m`, traced by itself. Off the main thread.
    func trace(_ part: Part, at m: Movement, samples: Int) -> MTLTexture? {
        guard let l = live else { return nil }
        let ctx = art.ink(day: m.day, month: m.month, moon: m.moon), ink = Self.texture(device, .rgba8Unorm_srgb, reliefSize, .shaderRead, .shared); ink.replace(region: MTLRegionMake2D(0, 0, reliefSize, reliefSize), mipmapLevel: 0, withBytes: ctx.data!, bytesPerRow: reliefSize * 4)
        var P = Params(); P.moon = Float(m.moon); P.width = UInt32(bakeSize); P.rect = part.rect; P.spp = 2
        var cb = bakeQueue.makeCommandBuffer()!; let r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = l.sum; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store; r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        cb.makeRenderCommandEncoder(descriptor: r)!.endEncoding(); if part == .moon { run(cb, build, reliefSize, [l.H, l.M, applied], P) }; cb.commit()
        for f in 1...max(1, samples / 2) { cb = bakeQueue.makeCommandBuffer()!; P.frame = UInt32(f); run(cb, trace, bakeSize, [l.sum, l.H, l.M, ink], P); cb.commit() }
        cb = bakeQueue.makeCommandBuffer()!; P.frame = UInt32(max(1, samples / 2)); run(cb, resolve, bakeSize, [l.sum, l.out], P)
        let g = region(part.rect), out = Self.texture(device, .rgba16Float, g.size.width, .shaderRead, .private, height: g.size.height), b = cb.makeBlitCommandEncoder()!
        b.copy(from: l.out, sourceSlice: 0, sourceLevel: 0, sourceOrigin: g.origin, sourceSize: g.size, to: out, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin()); b.endEncoding(); cb.commit(); cb.waitUntilCompleted(); return out
    }
    /// Puts a traced part into the dial, or with nil the one that was there before.
    func lay(_ part: Part, _ t: MTLTexture?) {
        guard let l = live, let base else { return }
        let g = region(part.rect), cb = queue.makeCommandBuffer()!, b = cb.makeBlitCommandEncoder()!
        b.copy(from: t ?? l.home.light, sourceSlice: 0, sourceLevel: 0, sourceOrigin: t == nil ? g.origin : MTLOrigin(), sourceSize: g.size, to: base.light, destinationSlice: 0, destinationLevel: 0, destinationOrigin: g.origin); b.generateMipmaps(for: base.light); b.endEncoding(); cb.commit()
    }
    private func shine(_ P: inout Params, _ day: Float = 1) {
        P.ambient = SIMD4(SIMD3(repeating: 1) + (light.ambient - SIMD3(repeating: 1)) * day, light.night * day); P.lean = SIMD4(lean.x, lean.y, 0, strap.index); P.crown = SIMD4(crown, live == nil ? 0 : 1)
        if sunDial != nil { P.sun = SIMD4(light.sun * day, light.side) }
    }

    enum Piece: Float { case whole = 0, casing, strap, behind }
    /// What a change of strap is drawn from, the low sun's share of each last.
    struct Pieces { var whole, strap, casing: MTLTexture; var wholeSun, strapSun, casingSun: MTLTexture? }
    func pieces(width: Int, strap s: Strap, sunFrom side: Float?, casing: (MTLTexture, MTLTexture?)? = nil) -> Pieces {
        let c = casing ?? (bakeBody(width: width, tall: 1, strap: s, piece: .casing), side.map { bakeBody(width: width, tall: 1, sunFrom: $0, strap: s, piece: .casing) })
        return Pieces(whole: bakeBody(width: width, strap: s), strap: bakeBody(width: width, strap: s, piece: .strap), casing: c.0,
                      wholeSun: side.map { bakeBody(width: width, sunFrom: $0, strap: s) }, strapSun: side.map { bakeBody(width: width, sunFrom: $0, strap: s, piece: .strap) }, casingSun: c.1)
    }
    /// Lugs, crown and strap, lit once. `width` pixels span 3.5 dial units; `tall` is height over width, and from 4 up the strap can be repeated beyond.
    func bakeBody(width: Int = 1400, tall: Double = 4, samples: Int = 64, sunFrom side: Float? = nil, strap worn: Strap? = nil, piece: Piece = .whole) -> MTLTexture {
        let h = Int(Double(width) * tall), acc = Self.texture(device, .rgba32Float, width, [.shaderRead, .shaderWrite, .renderTarget], .private, height: h)
        let out = Self.texture(device, .rgba8Unorm_srgb, width, [.shaderRead, .shaderWrite, .renderTarget], .private, mips: true, height: h)
        var cb = bakeQueue.makeCommandBuffer()!; let r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = acc; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store
        r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0); cb.makeRenderCommandEncoder(descriptor: r)!.endEncoding(); cb.commit()
        let fine = width * 3 / 2, high = h * 3 / 2, Z = Self.texture(device, .r32Float, fine, [.shaderRead, .shaderWrite], .private, height: high), K = Self.texture(device, .rgba8Unorm, fine, [.shaderRead, .shaderWrite], .private, height: high)
        var P = Params(); P.spp = 4; P.sprite = piece.rawValue; P.lean.w = (worn ?? strap).index; if let side { P.sun.w = side; P.lean.z = 1 }; let frames = max(1, samples / 4)
        cb = bakeQueue.makeCommandBuffer()!; run(cb, bodyRelief, fine, [Z, K], P, height: high); cb.commit()
        for f in 1...frames { cb = bakeQueue.makeCommandBuffer()!; P.frame = UInt32(f); run(cb, bodyTrace, width, [acc, Z, K], P, height: h); cb.commit(); cb.waitUntilCompleted() }
        cb = bakeQueue.makeCommandBuffer()!; P.frame = UInt32(frames); run(cb, resolve, width, [acc, out], P, height: h)
        let b = cb.makeBlitCommandEncoder()!; b.generateMipmaps(for: out); b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        if let e = cb.error { FileHandle.standardError.write(Data("strap failed: \(e)\n".utf8)) }
        return out
    }
    /// A picture of the lugs and strap alone; `rect` as in `snapshot`.
    func bodyPicture(_ body: MTLTexture, width: Int, height: Int, rect: SIMD4<Float>, asLit: Bool = false, rear: Bool = false) -> CGImage {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false); t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        let tex = device.makeTexture(descriptor: t)!; drawBody(body, behind: rear, to: tex, rect: rect, wait: true, asLit: asLit); return Self.image(tex)
    }
    func drawBody(_ body: MTLTexture, behind: Bool = false, sun: MTLTexture? = nil, to tex: MTLTexture, present: CAMetalDrawable? = nil, rect: SIMD4<Float>, wait: Bool = false, asLit: Bool = true) {
        let sunBody = behind ? sun : self.sunBody
        var P = Params(); P.exposure = exposure; P.rect = rect; P.lean.w = strap.index; if asLit { shine(&P); if sunBody == nil { P.sun.x = 0 } else { P.sun = SIMD4(light.sun, light.side) }; if behind { P.lean.x = 0; P.lean.y = 0; P.crown = .zero }; tip(&P, rear: behind, mirrors: behind ? 0 : 0.6) }
        let cb = queue.makeCommandBuffer()!, r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = tex; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store
        let e = cb.makeRenderCommandEncoder(descriptor: r)!; e.setRenderPipelineState(asLit && tipped ? tiltBody : bodyQuad); e.setVertexBytes(&P, length: MemoryLayout<Params>.stride, index: 0)
        e.setFragmentBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentBuffer(table, offset: 0, index: 1); e.setFragmentTexture(body, index: 1); e.setFragmentTexture(sunBody ?? dark, index: 3); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding()
        if let present { cb.present(present) }
        cb.commit(); if wait { cb.waitUntilCompleted(); cost = cb.gpuEndTime - cb.gpuStartTime }
    }

    /// One frame of a change of strap; `s` is the strap that is on its way.
    func drawSwap(_ x: Pieces, _ s: Strap, _ at: StrapChange.Moment, to tex: MTLTexture, present: CAMetalDrawable? = nil, rect: SIMD4<Float>, wait: Bool = false) {
        var P = Params(); P.exposure = exposure; P.rect = rect; shine(&P); P.lean.w = s.index; if x.wholeSun == nil { P.sun.x = 0 }
        var S = SIMD2(Float(at.out), Float(at.whole)); let cb = queue.makeCommandBuffer()!, r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = tex; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store
        let e = cb.makeRenderCommandEncoder(descriptor: r)!; e.setRenderPipelineState(swapQuad); e.setVertexBytes(&P, length: MemoryLayout<Params>.stride, index: 0)
        e.setFragmentBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentBytes(&S, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
        for (i, t) in [(1, x.whole), (3, x.wholeSun ?? dark), (4, x.casing), (5, x.casingSun ?? dark), (6, x.strap), (7, x.strapSun ?? dark)] { e.setFragmentTexture(t, index: i) }
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding(); if let present { cb.present(present) }
        cb.commit(); if wait { cb.waitUntilCompleted(); cost = cb.gpuEndTime - cb.gpuStartTime }
    }
    func swapPicture(_ x: Pieces, _ s: Strap, _ at: StrapChange.Moment, width: Int, height: Int, rect: SIMD4<Float>) -> CGImage {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false); t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        let tex = device.makeTexture(descriptor: t)!; drawSwap(x, s, at, to: tex, rect: rect, wait: true); return Self.image(tex)
    }

    /// One frame of the show, over whatever is behind the window. `scale` is pixels to a point.
    func drawStage(_ m: Movement, _ s: Scene, sweep: Double, body: MTLTexture, fine: MTLTexture, scale: Double, to target: MTLTexture, present: CAMetalDrawable? = nil, wait: Bool = false) {
        guard let base else { return }
        var P = Params(); P.hour = Float(m.hour); P.minute = Float(m.minute); P.seconds = Float(m.seconds); P.exposure = exposure
        shine(&P, Float(s.day)); P.lean = SIMD4(Float(s.leanX), Float(s.leanY), 0, strap.index)
        P.date = Float((s.hand - sweep / 4).truncatingRemainder(dividingBy: 360)); P.dateSpan = Float(sweep / 2)
        var S = StageParams(); S.centre = SIMD2(Float(s.x * scale), Float(s.y * scale)); S.size = SIMD2(Float(target.width), Float(target.height)); S.unit = Float(s.unit * scale)
        S.roll = Float(s.roll); S.dim = Float(s.dim); S.key = Float(s.key); S.head = Float(s.head); S.rim = Float(s.rim); S.sweep = Float(s.sweep); S.focus = Float(s.focus)
        S.flash = Float(s.flash); S.trail = Float(s.trail); S.ripple = Float(s.ripple); S.sparks = Float(s.sparks); S.strap = Float(s.strap); S.exposure = exposure
        let cb = queue.makeCommandBuffer()!, r = MTLRenderPassDescriptor()
        r.colorAttachments[0].texture = target; r.colorAttachments[0].loadAction = .dontCare; r.colorAttachments[0].storeAction = .store
        let e = cb.makeRenderCommandEncoder(descriptor: r)!
        e.setRenderPipelineState(stageQuad); e.setVertexBytes(&P, length: MemoryLayout<Params>.stride, index: 0)
        e.setFragmentTexture(base.light, index: 0); e.setFragmentTexture(body, index: 1); e.setFragmentTexture(fine, index: 2)
        e.setFragmentTexture(sunDial ?? dark, index: 3); e.setFragmentTexture(base.facets, index: 4); e.setFragmentTexture(sunBody ?? dark, index: 5)
        e.setFragmentBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentBuffer(table, offset: 0, index: 1); e.setFragmentBytes(&S, length: MemoryLayout<StageParams>.stride, index: 2)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        if s.sparks >= 0 { e.setRenderPipelineState(sparks); e.setVertexBytes(&S, length: MemoryLayout<StageParams>.stride, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 90) }
        e.endEncoding(); if let present { cb.present(present) }
        cb.commit(); if wait { cb.waitUntilCompleted(); cost = cb.gpuEndTime - cb.gpuStartTime }
    }
    /// The body as sharp as the close-ups need it, above and below the case only.
    func bakeCloseUp() -> MTLTexture { bakeBody(width: 2800, tall: 2.1 / 1.75) }
    func stagePicture(_ m: Movement, _ s: Scene, sweep: Double, body: MTLTexture, fine: MTLTexture, scale: Double, width: Int, height: Int, picture: Bool = true) -> CGImage? {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false); t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        let tex = device.makeTexture(descriptor: t)!; drawStage(m, s, sweep: sweep, body: body, fine: fine, scale: scale, to: tex, wait: true); return picture ? Self.image(tex) : nil
    }
    private static func image(_ tex: MTLTexture) -> CGImage {
        let w = tex.width, h = tex.height; var px = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!.makeImage()!
    }

    private(set) var cost = 0.0        // seconds of graphics time for the last awaited frame

    /// `sweep` is how far the date hand has come since the previous frame; it is drawn blurred over half
    /// that arc, as a film camera would show it: smooth, yet still plainly a hand.
    /// `run` is how many seconds the hands have come, forwards or back, since the previous frame.
    func draw(_ m: Movement, date: Double, sweep: Double = 0, run: Double = 0, from other: Dial? = nil, to target: MTLTexture, present: CAMetalDrawable? = nil, wait: Bool = false, hands: Bool = true, sprite: Int = 0, rect: SIMD4<Float> = .zero, asLit: Bool = true) {
        guard let base = other ?? base else { return }
        var P = Params(); P.hour = Float(m.hour); P.minute = Float(m.minute); P.seconds = Float(m.seconds); P.date = Float(date - sweep / 4); P.dateSpan = Float(abs(sweep) / 2); P.exposure = exposure
        if abs(run) > 2 { P.hour -= Float(run / 480); P.minute -= Float(run / 40); P.span = SIMD4(Float(abs(run) / 240), Float(min(720, abs(run) / 20)), 0, 0) }          // hands spread out over half the frame, like the date hand
        P.hideHands = hands ? 0 : 1; P.sprite = Float(sprite); P.rect = rect; if asLit { shine(&P); tip(&P, mirrors: 1) }
        let cb = queue.makeCommandBuffer()!, r = MTLRenderPassDescriptor()
        r.colorAttachments[0].texture = target; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store
        r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let e = cb.makeRenderCommandEncoder(descriptor: r)!
        e.setRenderPipelineState(asLit && tipped ? tiltDial : quad); e.setVertexBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentTexture(base.light, index: 0); e.setFragmentTexture(sunDial ?? dark, index: 3); e.setFragmentTexture(base.facets, index: 4)
        e.setFragmentBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentBuffer(table, offset: 0, index: 1)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding()
        if let present { cb.present(present) }
        cb.commit(); if wait { cb.waitUntilCompleted(); cost = cb.gpuEndTime - cb.gpuStartTime }
    }

    /// The small-seconds counter with its moon at a given angle, for the setting guide.
    func moonPicture(angle: Double, size: Int) -> CGImage {
        var m = Movement(Date()); m.moon = angle
        m.hour = 90; m.minute = 270; m.date = 0; m.seconds = 180        // hands parked clear of the moon
        let r = SIMD4<Float>(0, 0.536, 0.405, 0.405)
        return snapshot(m, size: size, rect: r, from: bake(m, samples: 256, only: r))
    }

    func snapshot(_ m: Movement, size: Int, sweep: Double = 0, run: Double = 0, height: Int? = nil, hands: Bool = true, sprite: Int = 0, rect: SIMD4<Float> = .zero, from other: Dial? = nil, asLit: Bool = false) -> CGImage {
        let h = height ?? size
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: h, mipmapped: false)
        t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        let tex = device.makeTexture(descriptor: t)!
        draw(m, date: m.date, sweep: sweep, run: run, from: other, to: tex, wait: true, hands: hands, sprite: sprite, rect: rect, asLit: asLit)
        return Self.image(tex)
    }

    // MARK: the back

    /// The back of the watch with its light traced, all but what moves.
    struct Back { let light: MTLTexture, facets: MTLTexture, over: MTLTexture, rotor: MTLTexture; var sun: MTLTexture? = nil, side: Float = 0 }
    /// How the moving parts stand; angles in radians, `blur` and `swing` what the rotor and the balance cross during the frame. Mirrors `Beating` in Back.metal.
    struct Beating { var rotor: Float = 0, blur: Float = 0, balance: Float = 0, swing: Float = 0, wheel: Float = 0, spare: Float = 0, spare2 = SIMD2<Float>() }
    private struct Relief { let H: MTLTexture, M: MTLTexture, stamps: MTLBuffer, lines: MTLBuffer }
    private func relief() -> Relief {
        let w = Works(signature), n = reliefSize, H = Self.texture(device, .r32Float, n, [.shaderRead, .shaderWrite], .private), M = Self.texture(device, .r16Uint, n, [.shaderRead, .shaderWrite], .private)
        let stamps = device.makeBuffer(bytes: w.stamps, length: w.stamps.count * MemoryLayout<Stamp>.stride)!, lines = device.makeBuffer(bytes: w.lines, length: w.lines.count * 16)!, k = Float(n) / 2.92
        let cb = bakeQueue.makeCommandBuffer()!, e = cb.makeComputeCommandEncoder()!; e.setComputePipelineState(carve); e.setTexture(H, index: 0); e.setTexture(M, index: 1); e.setBuffer(lines, offset: 0, index: 1)
        for (i, s) in w.stamps.enumerated() {
            let x = max(0, Int((s.box.x + 1.46) * k) - 2), y = max(0, Int((s.box.y + 1.46) * k) - 2), wide = Int((s.box.z - s.box.x) * k) + 5, high = Int((s.box.w - s.box.y) * k) + 5; var at = SIMD4<UInt32>(UInt32(x), UInt32(y), UInt32(i), 0)
            e.setBuffer(stamps, offset: i * MemoryLayout<Stamp>.stride, index: 0); e.setBytes(&at, length: 16, index: 2); e.dispatchThreads(MTLSize(width: wide, height: high, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        }
        e.endEncoding(); cb.commit(); return Relief(H: H, M: M, stamps: stamps, lines: lines)
    }
    private var carved: Relief?
    /// The relief is large and wanted only while light is traced over it.
    func forgetRelief() { carved = nil }
    /// Slow, like `bake`; call off the main thread. `gently` leaves the graphics chip free between short pieces of work.
    func bakeBack(samples: Int, sunFrom side: Float? = nil, gently: Bool = false) -> Back {
        let r = carved ?? relief(); carved = r; let n = bakeSize, acc = Self.texture(device, .rgba32Float, n, [.shaderRead, .shaderWrite, .renderTarget], .private), out = Self.texture(device, .rgba16Float, n, [.shaderRead, .shaderWrite], .private, mips: true)
        let F = Self.texture(device, .rgba8Snorm, n, [.shaderRead, .shaderWrite], .private, mips: true), O = Self.texture(device, .r8Unorm, n, [.shaderRead, .shaderWrite], .private, mips: true), R = Self.texture(device, .rgba16Float, 1024, [.shaderRead, .shaderWrite], .private)
        let per = gently ? 1 : 4; var P = Params(); P.spp = UInt32(per); if let side { P.sun.w = side; P.lean.z = 1 }
        let clear = MTLRenderPassDescriptor(); clear.colorAttachments[0].texture = acc; clear.colorAttachments[0].loadAction = .clear; clear.colorAttachments[0].storeAction = .store; clear.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        var cb = bakeQueue.makeCommandBuffer()!; cb.makeRenderCommandEncoder(descriptor: clear)!.endEncoding()
        func go(_ p: MTLComputePipelineState, _ t: [MTLTexture], _ n: Int) {
            let e = cb.makeComputeCommandEncoder()!; e.setComputePipelineState(p); for (i, x) in t.enumerated() { e.setTexture(x, index: i) }; e.setBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setBuffer(r.stamps, offset: 0, index: 1)
            e.dispatchThreads(MTLSize(width: n, height: n, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding()
        }
        if side == nil {
            go(backFacets, [r.H, r.M, F, O], n); let shape = Self.rotorLines(signature), lines = device.makeBuffer(bytes: shape.0 + shape.1, length: (shape.0.count + shape.1.count) * 16)!; var at = SIMD4<UInt32>(0, UInt32(shape.0.count), UInt32(shape.0.count), UInt32(shape.1.count))
            let e = cb.makeComputeCommandEncoder()!; e.setComputePipelineState(rotorField); e.setTexture(R, index: 0); e.setBuffer(lines, offset: 0, index: 1); e.setBytes(&at, length: 16, index: 2); e.dispatchThreads(MTLSize(width: 1024, height: 1024, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding()
        }
        cb.commit(); let frames = max(1, samples / per)
        for f in 1...frames { cb = bakeQueue.makeCommandBuffer()!; P.frame = UInt32(f); go(backTrace, [acc, r.H, r.M], n); cb.commit(); if gently || f % 2 == 0 { cb.waitUntilCompleted() }; if gently { usleep(2000) } }
        cb = bakeQueue.makeCommandBuffer()!; P.frame = UInt32(frames); go(resolve, [acc, out], n); let b = cb.makeBlitCommandEncoder()!; b.generateMipmaps(for: out); if side == nil { b.generateMipmaps(for: F); b.generateMipmaps(for: O) }; b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        if let e = cb.error { FileHandle.standardError.write(Data("back failed: \(e)\n".utf8)) }
        return Back(light: out, facets: F, over: O, rotor: R)
    }
    private static func rotorLines(_ s: Signature?) -> ([SIMD4<Float>], [SIMD4<Float>]) { let r = Works.rotor(s); return (r.body, r.windows) }
    func drawBack(_ b: Back, _ at: Beating, to tex: MTLTexture, present: CAMetalDrawable? = nil, rect: SIMD4<Float> = .zero, wait: Bool = false) {
        var P = Params(), B = at; P.exposure = exposure; P.rect = rect; shine(&P); if b.sun == nil || b.side != light.side { P.sun.x = 0 } else { P.sun = SIMD4(light.sun, light.side) }; tip(&P, rear: true, mirrors: 0.35)
        let cb = queue.makeCommandBuffer()!, r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = tex; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store; r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let e = cb.makeRenderCommandEncoder(descriptor: r)!; e.setRenderPipelineState(tipped ? tiltBack : backQuad); e.setVertexBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentBytes(&B, length: MemoryLayout<Beating>.stride, index: 1)
        for (i, t) in [b.light, b.sun ?? dark, b.facets, b.over, b.rotor].enumerated() { e.setFragmentTexture(t, index: i) }
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding(); if let present { cb.present(present) }
        cb.commit(); if wait { cb.waitUntilCompleted(); cost = cb.gpuEndTime - cb.gpuStartTime }
    }
    /// Nothing at all, so that what lies below is seen.
    func blank(_ d: CAMetalDrawable) {
        let cb = queue.makeCommandBuffer()!, r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = d.texture; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store; r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        cb.makeRenderCommandEncoder(descriptor: r)!.endEncoding(); cb.present(d); cb.commit()
    }
    /// What a turn is drawn from: the body from the front and from behind, the low sun's share of each last.
    struct Sides { var front: MTLTexture?, frontSun: MTLTexture?, behind: MTLTexture?, behindSun: MTLTexture? }
    private var faces: (dial: MTLTexture, movement: MTLTexture)?
    /// One frame of the watch turning over, `angle` as the frame opens and closes. `disc` is how many pixels the dial's own canvas is wide.
    func drawTurn(_ m: Movement, date: Double, _ b: Back, _ at: Beating, _ s: Sides, angle: (Double, Double), disc: Int, shadow: Bool = true, to tex: MTLTexture, present: CAMetalDrawable? = nil, rect: SIMD4<Float> = .zero, wait: Bool = false) {
        if faces?.dial.width != disc { func t() -> MTLTexture { Self.texture(device, .bgra8Unorm, disc, [.renderTarget, .shaderRead], .private, mips: true) }; faces = (t(), t()) }
        let f = faces!, mid = (angle.0 + angle.1) / 2, resting = lean; var spent = 0.0; defer { lean = resting }
        func slide(_ most: Double) -> SIMD2<Float> { SIMD2(resting.x + Float(min(most, max(-most, abs(cos(mid)) < 0.01 ? 0 : tan(mid)))), resting.y) }; lean = slide(0.45)          // what it mirrors slides as it turns
        if cos(angle.0) > -0.05 || cos(angle.1) > -0.05 { draw(m, date: date, to: f.dial, wait: wait); if wait { spent += cost } }; if cos(angle.0) < 0.05 || cos(angle.1) < 0.05 { lean = slide(0.12); drawBack(b, at, to: f.movement, wait: wait); if wait { spent += cost } }; lean = slide(0.30)
        var P = Params(), S = SIMD4(Float(angle.0), Float(angle.1), s.front == nil ? 1 : 0, shadow ? 1 : 0); P.exposure = exposure; P.rect = rect; shine(&P); P.crown = .zero
        P.sun = s.frontSun == nil && s.behindSun == nil ? SIMD4(0, 0, 0, 1) : SIMD4(light.sun, light.side)
        let cb = queue.makeCommandBuffer()!, mip = cb.makeBlitCommandEncoder()!; mip.generateMipmaps(for: f.dial); mip.generateMipmaps(for: f.movement); mip.endEncoding()
        let r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = tex; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store; r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let e = cb.makeRenderCommandEncoder(descriptor: r)!; e.setRenderPipelineState(turnQuad); e.setVertexBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentBytes(&S, length: 16, index: 1)
        for (i, t) in [f.dial, s.front ?? dark, s.frontSun ?? dark, f.movement, s.behind ?? dark, s.behindSun ?? dark].enumerated() { e.setFragmentTexture(t, index: i) }
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding(); if let present { cb.present(present) }
        cb.commit(); if wait { cb.waitUntilCompleted(); cost = cb.gpuEndTime - cb.gpuStartTime + spent }
    }
    func turnPicture(_ m: Movement, _ b: Back, _ at: Beating, _ s: Sides, angle: (Double, Double), disc: Int, width: Int, height: Int, rect: SIMD4<Float>) -> CGImage {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false); t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        let tex = device.makeTexture(descriptor: t)!; drawTurn(m, date: m.date, b, at, s, angle: angle, disc: disc, to: tex, rect: rect, wait: true); return Self.image(tex)
    }
    func backPicture(_ b: Back, _ at: Beating, size: Int, rect: SIMD4<Float> = .zero) -> CGImage {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false); t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        let tex = device.makeTexture(descriptor: t)!; drawBack(b, at, to: tex, rect: rect, wait: true); return Self.image(tex)
    }
}
