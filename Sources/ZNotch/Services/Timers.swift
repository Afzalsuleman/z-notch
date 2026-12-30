import AppKit
import ZNotchCore

@MainActor final class Timers: ObservableObject {
    @Published var items: [NotchTimer] { didSet { Disk.save("timers", items) } }
    var onRing: (NotchTimer) -> Void = { _ in }
    private var tick: Timer?

    init() {
        items = Disk.load("timers", [])
        tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        tick?.tolerance = 0.1
    }
    var running: [NotchTimer] { items.filter(\.isRunning) }

    private func check() {
        let now = Date()
        for i in items.indices where items[i].isDue(at: now) {
            items[i].ring(at: now)
            NSSound(named: "Glass")?.play()
            onRing(items[i])
        }
    }
    func add(_ t: NotchTimer) { var t = t; t.hue = items.count; t.start(at: Date()); items.insert(t, at: 0) }
    func toggle(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let now = Date()
        if items[i].isRunning { items[i].pause(at: now); return }
        if items[i].kind == .countdown, items[i].remaining(at: now) <= 0 { items[i].reset() }
        items[i].start(at: now)
    }
    func extend(_ id: UUID, _ seconds: Double) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].length += seconds } }
    func reset(_ id: UUID) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].reset() } }
    func remove(_ id: UUID) { items.removeAll { $0.id == id } }
}
