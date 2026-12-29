import AppKit
import Metal
import QuartzCore

struct Params {
    var width: UInt32 = 0, frame: UInt32 = 0, spp: UInt32 = 0
    var moon: Float = 0
    var hour: Float = 0, minute: Float = 0, seconds: Float = 0, date: Float = 0
    var exposure: Float = 1, hideHands: Float = 0, sprite: Float = 0, dateSpan: Float = 0
    var rect = SIMD4<Float>(repeating: 0)
}

/// Simulates light on the dial once, then composites live hands over the result.
final class Renderer {
    let device = MTLCreateSystemDefaultDevice()!
    private let queue: MTLCommandQueue, bakeQueue: MTLCommandQueue
    private let build, trace, resolve: MTLComputePipelineState
    private let quad: MTLRenderPipelineState
    private let art: Artwork, applied: MTLTexture, table: MTLBuffer
    private let reliefSize: Int, bakeSize: Int
    private(set) var base: MTLTexture?
    var exposure: Float = 1.0

    /// Brightness around the horizon, every degree clockwise from 12, read off the
    /// polished bezel in the reference photo and converted from sRGB to linear light.
    private static let horizon: [Float] = [247,247,247,246,247,246,246,246,246,247,246,246,246,247,246,246,246,246,245,245,245,245,245,242,243,243,243,243,244,243,242,242,242,243,242,241,240,239,240,240,241,240,240,240,241,241,240,240,240,240,240,239,237,236,234,234,231,228,225,223,219,214,208,205,199,193,188,183,179,176,169,165,161,158,155,152,149,146,143,142,140,141,140,140,140,139,138,135,136,143,159,22,3,5,6,6,2,3,2,3,3,3,3,3,5,6,6,6,8,9,13,15,20,26,33,41,49,60,73,85,101,114,131,143,155,167,181,190,197,203,211,213,219,224,226,227,229,232,233,233,233,232,232,233,233,233,232,232,232,232,233,233,234,234,233,234,235,235,234,234,234,234,233,232,232,233,234,234,235,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,234,235,236,236,236,236,235,235,235,234,233,234,234,234,233,234,234,233,232,232,232,233,232,231,231,231,233,232,231,232,232,231,232,233,233,233,233,232,231,227,225,221,216,208,199,184,169,153,133,112,90,74,60,49,40,35,29,28,27,27,27,27,26,24,24,23,20,18,15,11,8,6,6,6,6,5,5,7,8,9,11,146,191,186,179,172,168,167,163,162,162,162,162,161,160,161,163,166,169,175,179,184,189,195,201,206,210,214,218,221,222,224,225,226,226,227,227,228,229,229,229,229,231,232,233,234,234,235,236,237,239,239,239,239,240,240,240,240,240,240,241,242,242,241,241,242,242,242,242,242,243,243,243,245,245,245,245,246,246,246,246,246,247,247,247,247,247,247,247,246,246,247]

    init(resources: URL, signature: Signature?, reliefSize: Int = 4096, bakeSize: Int = 2304) throws {
        self.reliefSize = reliefSize; self.bakeSize = bakeSize
        queue = device.makeCommandQueue()!; bakeQueue = device.makeCommandQueue()!
        let lib = try device.makeLibrary(source: String(contentsOf: resources.appendingPathComponent("Dial.metal"), encoding: .utf8), options: nil)
        let dev = device
        func k(_ n: String) throws -> MTLComputePipelineState { try dev.makeComputePipelineState(function: lib.makeFunction(name: n)!) }
        build = try k("buildRelief"); trace = try k("trace"); resolve = try k("resolve")
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "quadV"); d.fragmentFunction = lib.makeFunction(name: "quadF")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        quad = try device.makeRenderPipelineState(descriptor: d)
        art = Artwork(n: reliefSize, signature: signature)
        applied = Self.texture(device, .r32Float, reliefSize, .shaderRead, .shared)
        let sd = art.appliedDistance()
        applied.replace(region: MTLRegionMake2D(0, 0, reliefSize, reliefSize), mipmapLevel: 0, withBytes: sd, bytesPerRow: reliefSize * 4)
        let lin = Self.horizon.map { v -> Float in let c = v / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        table = device.makeBuffer(bytes: lin, length: lin.count * 4)!
    }

    private static func texture(_ d: MTLDevice, _ f: MTLPixelFormat, _ n: Int, _ u: MTLTextureUsage, _ s: MTLStorageMode, mips: Bool = false) -> MTLTexture {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: n, height: n, mipmapped: mips)
        t.usage = u; t.storageMode = s; return d.makeTexture(descriptor: t)!
    }

    private func run(_ cb: MTLCommandBuffer, _ p: MTLComputePipelineState, _ n: Int, _ tex: [MTLTexture], _ P: Params) {
        var P = P; let e = cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(p); for (i, t) in tex.enumerated() { e.setTexture(t, index: i) }
        e.setBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setBuffer(table, offset: 0, index: 1)
        e.dispatchThreads(MTLSize(width: n, height: n, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding()
    }

    /// Path-trace the dial for a given calendar state. Slow (seconds); call off the main thread.
    func bake(_ m: Movement, samples: Int, only rect: SIMD4<Float> = .zero) -> MTLTexture {
        let ctx = art.ink(day: m.day, month: m.month, moon: m.moon)
        let ink = Self.texture(device, .rgba8Unorm_srgb, reliefSize, .shaderRead, .shared)
        ink.replace(region: MTLRegionMake2D(0, 0, reliefSize, reliefSize), mipmapLevel: 0, withBytes: ctx.data!, bytesPerRow: reliefSize * 4)
        let H = Self.texture(device, .r32Float, reliefSize, [.shaderRead, .shaderWrite], .private)
        let M = Self.texture(device, .r8Uint, reliefSize, [.shaderRead, .shaderWrite], .private)
        let acc = Self.texture(device, .rgba32Float, bakeSize, [.shaderRead, .shaderWrite, .renderTarget], .private)
        let out = Self.texture(device, .rgba16Float, bakeSize, [.shaderRead, .shaderWrite, .renderTarget], .private, mips: true)
        var P = Params(); P.moon = Float(m.moon); P.width = UInt32(bakeSize); P.rect = rect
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
        run(cb, resolve, bakeSize, [acc, out], P)
        let b = cb.makeBlitCommandEncoder()!; b.generateMipmaps(for: out); b.endEncoding()
        cb.commit(); cb.waitUntilCompleted()
        if let e = cb.error { FileHandle.standardError.write(Data("bake failed: \(e)\n".utf8)) }
        return out
    }

    func use(_ t: MTLTexture) { base = t }

    private(set) var cost = 0.0        // seconds of graphics time for the last awaited frame

    /// `sweep` is how far the date hand has come since the previous frame; it is drawn blurred over half
    /// that arc, as a film camera would show it: smooth, yet still plainly a hand.
    func draw(_ m: Movement, date: Double, sweep: Double = 0, from other: MTLTexture? = nil, to target: MTLTexture, present: CAMetalDrawable? = nil, wait: Bool = false, hands: Bool = true, sprite: Int = 0, rect: SIMD4<Float> = .zero) {
        guard let base = other ?? base else { return }
        var P = Params(); P.hour = Float(m.hour); P.minute = Float(m.minute); P.seconds = Float(m.seconds); P.date = Float(date - sweep / 4); P.dateSpan = Float(sweep / 2); P.exposure = exposure
        P.hideHands = hands ? 0 : 1; P.sprite = Float(sprite); P.rect = rect
        let cb = queue.makeCommandBuffer()!, r = MTLRenderPassDescriptor()
        r.colorAttachments[0].texture = target; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].storeAction = .store
        r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let e = cb.makeRenderCommandEncoder(descriptor: r)!
        e.setRenderPipelineState(quad); e.setVertexBytes(&P, length: MemoryLayout<Params>.stride, index: 0); e.setFragmentTexture(base, index: 0)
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

    func snapshot(_ m: Movement, size: Int, sweep: Double = 0, height: Int? = nil, hands: Bool = true, sprite: Int = 0, rect: SIMD4<Float> = .zero, from other: MTLTexture? = nil) -> CGImage {
        let h = height ?? size
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: h, mipmapped: false)
        t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        let tex = device.makeTexture(descriptor: t)!
        draw(m, date: m.date, sweep: sweep, from: other, to: tex, wait: true, hands: hands, sprite: sprite, rect: rect)
        var px = [UInt8](repeating: 0, count: size * h * 4)
        tex.getBytes(&px, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, h), mipmapLevel: 0)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGContext(data: &px, width: size, height: h, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!.makeImage()!
    }
}
