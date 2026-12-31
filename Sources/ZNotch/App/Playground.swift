import SwiftUI

/// Everything in the picture themes that answers to the pointer. The scene moves while you are around and falls asleep a while after you last touched it.
@MainActor final class Playground: ObservableObject {
    /// A value pulled towards a goal, with a little overshoot.
    struct Spring {
        var value: CGFloat = 0, speed: CGFloat = 0, goal: CGFloat = 0
        let stiffness: CGFloat, damping: CGFloat
        init(stiffness: CGFloat, damping: CGFloat) { self.stiffness = stiffness; self.damping = damping }
        mutating func step(_ dt: CGFloat) { speed += ((goal - value) * stiffness - speed * damping) * dt; value += speed * dt }
    }
    /// A spell or a blast, sent to where you clicked.
    struct Shot { let at: CGPoint, style: Int; var age: CGFloat = 0 }

    @Published private(set) var awake = false
    private(set) var x = Spring(stiffness: 170, damping: 22), y = Spring(stiffness: 170, damping: 22), pull = Spring(stiffness: 120, damping: 20)
    private(set) var shots: [Shot] = [], boost: CGFloat = 0
    private var time = 12.0, touched = Date.distantPast, count = 0
    var last: Date?
    weak var back: SceneView?, frost, front: SceneView?
    /// Seconds without the pointer before an open panel stops moving. Shorter in tests.
    var patience = 25.0
    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var lively: Bool { Date().timeIntervalSince(touched) < 1.5 || !shots.isEmpty }
    func wake() { touched = Date(); guard !still, !awake else { return }; last = nil; awake = true }
    func move(_ p: CGPoint, in s: CGSize) {
        guard !still else { return }
        if pull.goal == 0, pull.value < 0.05 { x.value = p.x; y.value = p.y; x.speed = 0; y.speed = 0 }
        x.goal = p.x; y.goal = p.y; pull.goal = 1; wake()
    }
    func leave() { pull.goal = 0; if awake { touched = Date() } }
    func click(_ p: CGPoint, in s: CGSize) {
        guard !still else { return }
        boost = 1; count += 1; spin += way * 2.6; shots = shots.suffix(5) + [Shot(at: p, style: count)]; wake()
    }
    /// Panels showing the scene. While themes or panels change there are two for a moment, and the old one leaving must not stop the new one.
    private(set) var stages = 0 // several for one panel: SwiftUI reports every layer of it
    func enter() { stages += 1 }
    func exit() { stages = max(0, stages - 1); if stages == 0 { reset() } }
    /// Puts everything back for the next opening.
    func reset() { pull.goal = 0; pull.value = 0; pull.speed = 0; boost = 0; shots = []; if awake { awake = false } }

    func step(to now: Date, in size: CGSize) {
        defer { last = now }
        guard awake, let last, now > last else { return }
        let dt = min(now.timeIntervalSince(last), 1 / 20); time += dt
        // Two half steps keep the springs steady when frames are slow.
        for _ in 0..<2 { let h = CGFloat(dt / 2); x.step(h); y.step(h); pull.step(h) }
        boost = max(0, boost - CGFloat(dt) * 0.75)
        for i in shots.indices { shots[i].age += CGFloat(dt) }; shots.removeAll { $0.age > 1.7 }
        if Ink.theme == .potter { rotate(dt, in: size) }
        if let photo = Painter.shared.photos[Ink.theme], size.width > 1 {
            photo.step(Float(dt), time: Float(time), pointer: .init(Float(x.value), Float(y.value)), wind: .init(Float(x.speed), Float(y.speed)), pull: Float(max(0, pull.value)), shots: shots, size)
        }
        if shots.isEmpty, now.timeIntervalSince(touched) > patience { awake = false }
    }
    /// The circle behind the figure: it starts to turn when the pointer is over it, follows a stroke around its middle, and runs out slowly.
    private(set) var angle = 0.0, spin = 0.0
    private var way = 1.0
    private func rotate(_ dt: Double, in s: CGSize) {
        let c = Chart.circle(s), dx = Double(x.value - c.at.x), dy = Double(y.value - c.at.y), r = max(50, (dx * dx + dy * dy).squareRoot()); var goal = 0.03 * way
        if pull.goal == 1, r < Double(c.radius) {
            let stroke = max(-4, min(4, (dx * Double(y.speed) - dy * Double(x.speed)) / (r * r))); if abs(stroke) > 0.25 { way = stroke > 0 ? 1 : -1 }
            goal = 0.45 * way + stroke * 0.9
        }
        spin += (goal - spin) * min(1, dt * 2.2); angle = (angle + spin * dt).truncatingRemainder(dividingBy: 2000 * .pi)
    }
    /// What the shaders read; the order is explained in Shaders.
    func values(_ s: CGSize, scale: Float, samples: Float) -> [SIMD4<Float>] {
        var v = [SIMD4<Float>](repeating: .init(0, 0, -1, 0), count: 9)
        v[0] = .init(Float(s.width), Float(s.height), Float(x.value), Float(y.value)); v[1] = .init(Float(time), scale, Float(min(1, max(0, pull.value))), Float(angle)); v[2] = .init(Float(boost), samples, 0, 0)
        for (i, k) in shots.suffix(6).enumerated() { v[3 + i] = .init(Float(k.at.x), Float(k.at.y), Float(k.age), Float(k.style)) }
        return v
    }
}
