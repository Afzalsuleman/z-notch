import AppKit
import Metal
import MetalKit

/// A picture whose loose debris was cut out by scripts/scene.py, so each piece can move on its own. The files are in Assets.
@MainActor final class Photo {
    /// One piece as the shader reads it.
    struct Bit { var box: SIMD4<Float>, at: SIMD4<Float> }
    static let scale: Float = 0.37, top: Float = -34
    let plate: MTLTexture, sheet: MTLTexture, picture: CGImage
    private let source: [SIMD8<Float>]
    private(set) var bits: [Bit] = []
    private var home: [SIMD2<Float>] = [], offset: [SIMD2<Float>] = [], speed: [SIMD2<Float>] = [], spin: [Float] = [], turn: [Float] = [], weight: [Float] = [], size = CGSize.zero
    private var buffers: [MTLBuffer] = [], next = 0

    /// The pictures, clips and music from the repo's Assets folder: inside the built app, or straight from the repo when started from there.
    nonisolated static let assets: URL = {
        let f = FileManager.default; if let r = Bundle.main.resourceURL?.appendingPathComponent("Assets"), f.fileExists(atPath: r.path) { return r }
        var up = (Bundle.main.executableURL ?? URL(fileURLWithPath: f.currentDirectoryPath)).resolvingSymlinksInPath()
        for _ in 0..<8 { up.deleteLastPathComponent(); if f.fileExists(atPath: up.appendingPathComponent("Package.swift").path) { break } }
        return up.appendingPathComponent("Assets")
    }()
    nonisolated static func folder(_ t: Theme) -> URL { assets.appendingPathComponent(t.rawValue.lowercased()) }
    nonisolated static func exists(_ t: Theme) -> Bool { FileManager.default.fileExists(atPath: folder(t).appendingPathComponent(t == .potter ? "figure.png" : t == .iron ? "clip.mp4" : "bits.bin").path) }

    init?(_ t: Theme, _ device: MTLDevice) {
        let f = Self.folder(t), loader = MTKTextureLoader(device: device), o: [MTKTextureLoader.Option: Any] = [.SRGB: false, .textureUsage: MTLTextureUsage.shaderRead.rawValue]
        guard let image = NSImage(contentsOf: f.appendingPathComponent("plate.jpg"))?.cgImage(forProposedRect: nil, context: nil, hints: nil), let data = try? Data(contentsOf: f.appendingPathComponent("bits.bin")),
              let a = try? loader.newTexture(URL: f.appendingPathComponent("plate.jpg"), options: o), let b = try? loader.newTexture(URL: f.appendingPathComponent("bits.png"), options: o) else { return nil }
        plate = a; sheet = b; picture = image
        source = (0..<data.count / 32).map { i in data.withUnsafeBytes { p in var v = SIMD8<Float>(); for k in 0..<8 { v[k] = p.loadUnaligned(fromByteOffset: i * 32 + k * 4, as: Float.self) }; return v } }
    }
    /// Puts every piece where it was in the picture. The sky beyond the picture's edges is its mirror image, so its debris is mirrored too.
    func lay(_ s: CGSize) {
        guard s != size else { return }; size = s; bits = []; home = []; weight = []; let w = Float(s.width), h = Float(s.height)
        func add(_ v: SIMD8<Float>, _ cx: Float, _ cy: Float) {
            let x = w / 2 + (cx - 800) * Self.scale, y = Self.top + cy * Self.scale; guard x > -30, x < w + 30, y < h + 30 else { return }
            home.append(.init(x, y)); weight.append(1 + max(v[2], v[3]) / 16); bits.append(Bit(box: .init(v[4], v[5], v[2], v[3]), at: .init(x, y, 0, 1)))
        }
        for v in source {
            let x = v[0] + v[2] / 2, y = v[1] + v[3] / 2
            for px in [x, -x, 3200 - x] { for py in [y, 2000 - y] { add(v, px, py) } }
        }
        offset = .init(repeating: .zero, count: bits.count); speed = offset; spin = .init(repeating: 0, count: bits.count); turn = spin
    }
    /// Pushed aside by the pointer, carried along by its wind, thrown by a click, and always floating back home.
    func step(_ dt: Float, time: Float, pointer p: SIMD2<Float>, wind: SIMD2<Float>, pull: Float, shots: [Playground.Shot], _ s: CGSize) {
        lay(s)
        let blasts = shots.filter { $0.age < 0.45 }.map { (SIMD2(Float($0.at.x), Float($0.at.y)), Float($0.age)) }
        for i in bits.indices {
            let here = home[i] + offset[i], m = weight[i]; var force = offset[i] * -5.5 - speed[i] * 2.1
            let d = here - p, r2 = (d * d).sum()
            if pull > 0.02, r2 < 14400 { let r = max(6, r2.squareRoot()), near = 1 - r / 120; force += (d / r * near * 1500 + wind * near * 4.2 + SIMD2(-d.y, d.x) / r * near * 420) * pull / m; spin[i] += near * dt * 16 * (i % 2 == 0 ? 1 : -1) / m }
            for (at, age) in blasts { let e = here - at, r = max(8, (e * e).sum().squareRoot()), ring = r - age * 560; if abs(ring) < 60 { force += e / r * (1 - abs(ring) / 60) * 5200 / m; spin[i] += dt * 30 / m } }
            speed[i] += force * dt; offset[i] += speed[i] * dt; spin[i] *= 1 - 1.3 * dt; turn[i] += spin[i] * dt
            // Nothing in a storm hangs quite still.
            let a = Float(i) * 2.399, f = 3.2 / m + 1.2; bits[i].at = .init(here.x + sin(time * 0.7 + a) * f, here.y + cos(time * 0.53 + a * 1.7) * f, turn[i] + sin(time * 0.3 + a) * 0.25, 0.9 + 0.35 * max(0, sin(time * 2 + a * 3)))
        }
    }
    /// Three buffers take turns, so the chip never reads one that is being written.
    func buffer(_ device: MTLDevice) -> MTLBuffer? {
        let n = max(1, bits.count) * MemoryLayout<Bit>.stride
        if buffers.first.map({ $0.length < n }) ?? true { buffers = (0..<4).compactMap { _ in device.makeBuffer(length: n, options: .storageModeShared) } }
        guard buffers.count == 4 else { return nil }; next = (next + 1) % 4; bits.withUnsafeBytes { buffers[next].contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }; return buffers[next]
    }
    /// His mask, for the icons.
    var face: NSImage? { picture.cropping(to: CGRect(x: 762, y: 288, width: 290, height: 290)).map { NSImage(cgImage: $0, size: NSSize(width: 512, height: 512)) } }
}

/// A picture that scripts/rings.py took apart into paper, a circle and a figure, so the circle can turn behind the figure.
@MainActor final class Chart {
    let layers: [MTLTexture], face: NSImage?
    init?(_ t: Theme, _ device: MTLDevice) {
        let f = Photo.folder(t), loader = MTKTextureLoader(device: device), o: [MTKTextureLoader.Option: Any] = [.SRGB: false, .textureUsage: MTLTextureUsage.shaderRead.rawValue]
        layers = ["paper.jpg", "disc.jpg", "figure.png"].compactMap { try? loader.newTexture(URL: f.appendingPathComponent($0), options: o) }; face = NSImage(contentsOf: f.appendingPathComponent("face.jpg"))
        guard layers.count == 3 else { return nil }
    }
    /// Where the circle sits on the panel; the shader uses the same numbers.
    static func circle(_ s: CGSize) -> (at: CGPoint, radius: CGFloat) { (CGPoint(x: s.width / 2 + 85, y: 333.5), 327) }
}
