import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Compiles the scenes and draws them on the graphics chip. Compiling happens away from the main thread; until it is done the panel shows its plain colour.
@MainActor final class Painter: ObservableObject {
    struct Pipes { let back: MTLRenderPipelineState, front: MTLRenderPipelineState, bits: MTLRenderPipelineState? }
    static let shared = Painter()
    /// Close-ups of each hero, for Settings, the top bar, the menu bar and the app icon.
    @Published private(set) var marks: [Theme: NSImage] = [:]
    let device = MTLCreateSystemDefaultDevice()
    private(set) lazy var queue = device?.makeCommandQueue()
    private(set) var pipes: [Theme: Pipes] = [:]
    private(set) var photos: [Theme: Photo] = [:], charts: [Theme: Chart] = [:]
    private var waiting: [Theme: [() -> Void]] = [:]

    func prepare(_ t: Theme, then: @escaping () -> Void = {}) {
        if t.isFilm { _ = Film.of(t); return then() } // reads its clip by itself
        guard let device, let source = Shaders.source(t) else { return }
        if pipes[t] != nil { return then() }
        waiting[t, default: []].append(then); guard waiting[t]?.count == 1 else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Self.compile(source, device)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.finish(t, p); self.waiting.removeValue(forKey: t)?.forEach { $0() } } }
        }
    }
    /// For tests and snapshots, which cannot wait.
    func prepareNow(_ t: Theme) { guard pipes[t] == nil, let device, let s = Shaders.source(t) else { return }; finish(t, Self.compile(s, device)) }
    func setMark(_ t: Theme, _ i: NSImage) { marks[t] = i }
    private func finish(_ t: Theme, _ p: Pipes?) {
        guard let p, let device else { return }
        if p.bits != nil { guard let photo = Photo(t, device) else { return }; photos[t] = photo; marks[t] = photo.face } // without its files a photo theme stays plain
        if t == .potter { guard let c = Chart(t, device) else { return }; charts[t] = c; marks[t] = c.face }
        pipes[t] = p
    }

    nonisolated private static func compile(_ source: String, _ device: MTLDevice) -> Pipes? {
        do {
            let lib = try device.makeLibrary(source: source, options: nil)
            func pipe(_ name: String, _ corner: String = "whole") throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: corner); d.fragmentFunction = lib.makeFunction(name: name); d.colorAttachments[0].pixelFormat = .bgra8Unorm
                if corner != "whole", let c = d.colorAttachments[0] { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha }
                return try device.makeRenderPipelineState(descriptor: d)
            }
            return Pipes(back: try pipe("backdrop"), front: try pipe("effects"), bits: lib.functionNames.contains("bitPixel") ? try pipe("bitPixel", "bitCorner") : nil)
        } catch { NSLog("Z Notch: the scene could not be compiled: \(error)"); return nil }
    }
    func encode(_ pipe: MTLRenderPipelineState, _ values: [SIMD4<Float>], into texture: MTLTexture, _ buffer: MTLCommandBuffer, photo: Photo? = nil, bits: MTLRenderPipelineState? = nil, chart: Chart? = nil) {
        let r = MTLRenderPassDescriptor(), a = r.colorAttachments[0]!; a.texture = texture; a.loadAction = .dontCare; a.storeAction = .store
        guard let e = buffer.makeRenderCommandEncoder(descriptor: r) else { return }
        values.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
        e.setRenderPipelineState(pipe); if let photo { e.setFragmentTexture(photo.plate, index: 0) }; if let chart { for (i, l) in chart.layers.enumerated() { e.setFragmentTexture(l, index: i) } }
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let photo, let bits, !photo.bits.isEmpty, let device, let b = photo.buffer(device) {
            e.setRenderPipelineState(bits); e.setFragmentTexture(photo.sheet, index: 0); values.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }; e.setVertexBuffer(b, offset: 0, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: photo.bits.count)
        }
        e.endEncoding()
    }
    /// The same picture with round corners: `margin` leaves the space macOS keeps around app icons.
    func icon(_ t: Theme, size: CGFloat, margin: CGFloat = 0) -> NSImage? {
        guard let m = marks[t] else { return nil }
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let box = r.insetBy(dx: size * margin, dy: size * margin); NSBezierPath(roundedRect: box, xRadius: box.width * 0.225, yRadius: box.width * 0.225).addClip()
            NSGraphicsContext.current?.imageInterpolation = .high; m.draw(in: box); return true
        }
    }
}

/// One of the moving pictures. The one behind the cards also keeps time for the others: the effects in front, and the small copy that is blurred for the glass.
final class SceneView: NSView {
    enum Kind { case back, front, frost }
    private let play: Playground, kind: Kind, isFront: Bool, metal = CAMetalLayer()
    private var link: CADisplayLink?, busy = 0, slow = 0, rate: Float = 0, samples: Float = 4, detail: CGFloat = 2

    init(_ play: Playground, kind: Kind) {
        let front = kind == .front
        self.play = play; self.kind = kind; isFront = front; if kind == .frost { detail = 0.5; samples = 1 }; super.init(frame: .zero)
        wantsLayer = true; metal.device = Painter.shared.device; metal.pixelFormat = .bgra8Unorm; metal.framebufferOnly = true; metal.isOpaque = !front; metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.allowsNextDrawableTimeout = true; metal.isHidden = true; layer?.addSublayer(metal)
        switch kind { case .front: play.front = self; case .back: play.back = self; case .frost: play.frost = self }
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout(); guard bounds.width > 1, bounds.height > 1 else { return }
        let k = min(detail, window?.backingScaleFactor ?? 2), size = CGSize(width: (bounds.width * k).rounded(), height: (bounds.height * k).rounded())
        CATransaction.begin(); CATransaction.setDisableActions(true); metal.frame = bounds; metal.contentsScale = k
        if metal.drawableSize != size { metal.drawableSize = size }
        CATransaction.commit(); if !isFront { draw() }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); link?.invalidate(); link = nil
        guard window != nil, kind == .back else { if window != nil, kind == .frost { draw() }; return }
        let t = Ink.theme; Painter.shared.prepare(t) { [weak self] in self?.draw(); self?.play.frost?.draw() }
        let l = displayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l; play.wake(); follow()
    }
    /// Runs while something moves: quick under the pointer, calmer when nobody touches it, not at all once it sleeps.
    func follow() {
        guard let link else { return }; if link.isPaused == play.awake { link.isPaused = !play.awake; if play.awake { play.last = nil } }
        let want: Float = play.lively ? 60 : 30; if want != rate { rate = want; link.preferredFrameRateRange = .init(minimum: want / 2, maximum: want, preferred: want) }
    }
    @objc func tick() { play.step(to: Date(), in: bounds.size); draw(); play.frost?.draw(); play.front?.draw(); follow() }

    func draw() {
        let painter = Painter.shared; guard bounds.width > 1, busy < 2, let pipes = painter.pipes[Ink.theme], window != nil else { return }
        let needed = !isFront || !play.shots.isEmpty || play.pull.value > 0.01
        if isFront, !needed { if !metal.isHidden { metal.isHidden = true }; return }
        if !isFront { painter.photos[Ink.theme]?.lay(bounds.size) }
        guard let d = metal.nextDrawable(), let b = painter.queue?.makeCommandBuffer() else { return }
        painter.encode(isFront ? pipes.front : pipes.back, play.values(bounds.size, scale: Float(metal.contentsScale), samples: samples), into: d.texture, b, photo: isFront ? nil : painter.photos[Ink.theme], bits: isFront ? nil : pipes.bits, chart: isFront ? nil : painter.charts[Ink.theme])
        busy += 1; b.addCompletedHandler { b in let ms = (b.gpuEndTime - b.gpuStartTime) * 1000; DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.finished(ms) } } }
        b.present(d); b.commit(); if metal.isHidden { CATransaction.begin(); CATransaction.setDisableActions(true); metal.isHidden = false; CATransaction.commit() }
    }
    /// Older graphics chips get a simpler picture instead of a stuttering one.
    private func finished(_ ms: Double) {
        busy -= 1; guard kind != .frost else { return }; slow = ms > 14 ? slow + 1 : max(0, slow - 1); guard slow > 12 else { return }; slow = 0
        if samples > 1 { samples = 1 } else if detail > 1 { detail = max(1, detail - 0.5); needsLayout = true }
    }
}
struct ScenePicture: NSViewRepresentable {
    @ObservedObject var play: Playground
    let kind: SceneView.Kind
    func makeNSView(context: Context) -> SceneView { SceneView(play, kind: kind) }
    func updateNSView(_ v: SceneView, context: Context) { v.follow(); if kind != .front, !play.awake { v.draw() } }
}

/// Puts a scene behind the panel and its effects in front, and passes the pointer to it. Buttons and fields still get their clicks first.
struct Living: ViewModifier {
    @ObservedObject var play: Playground
    let size: CGSize
    func body(content: Content) -> some View {
        if Ink.theme == .dock { content } else if Ink.theme.isFilm {
            content.backgroundPreferenceValue(Panes.self, alignment: .top) { p in if !p.isEmpty { Frost(panes: p, play: play, size: size) } }
                .background(alignment: .top) { FilmPicture().frame(width: size.width, height: size.height).accessibilityHidden(true).allowsHitTesting(false) }
        } else {
            content
                .backgroundPreferenceValue(Panes.self, alignment: .top) { p in if !p.isEmpty { Frost(panes: p, play: play, size: size) } }
                .background(alignment: .top) { ScenePicture(play: play, kind: .back).frame(width: size.width, height: size.height).accessibilityHidden(true).allowsHitTesting(false) }
                .overlay(alignment: .top) { ScenePicture(play: play, kind: .front).frame(width: size.width, height: size.height).accessibilityHidden(true).allowsHitTesting(false) }
                .contentShape(Rectangle())
                .onContinuousHover(coordinateSpace: .local) { if case .active(let p) = $0 { play.move(p, in: size) } else { play.leave() } }
                .onTapGesture(coordinateSpace: .local) { play.click($0, in: size) }
                .onAppear { play.enter() }.onDisappear { play.exit() }
        }
    }
}
