import AppKit
import ZNotchCore

/// Developer aid: `Z Notch --no-mouse --perf` opens every screen and prints the longest time the main thread was stuck, which is what lag feels like.
@MainActor enum Perf {
    private final class Watch: @unchecked Sendable {
        private let lock = NSLock(); private var worst = 0.0, stuck = 0.0
        func start() {
            Thread.detachNewThread { while true {
                let t = CACurrentMediaTime(), s = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { s.signal() }; s.wait()
                let d = CACurrentMediaTime() - t
                self.lock.lock(); self.worst = max(self.worst, d); if d > 0.034 { self.stuck += d }; self.lock.unlock()
                usleep(3000)
            } }
        }
        func take() -> (Double, Double) { lock.lock(); defer { worst = 0; stuck = 0; lock.unlock() }; return (worst * 1000, stuck * 1000) }
    }
    static func run() {
        guard ProcessInfo.processInfo.environment["PERCH_DATA_DIR"] != nil else { print("Set PERCH_DATA_DIR to a temporary folder first."); return }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        let m = Model(), n = NotchController(m), w = Watch(); m.settings.p.welcomed = true; w.start(); wait(0.5); _ = w.take()
        func note(_ name: String) { let r = w.take(); print(String(format: "%-26@ worst %6.0f ms   over a frame or two %6.0f ms", name as NSString, r.0, r.1)) }
        n.expand(); wait(1); note("open panel (Home)"); wait(3); note("Home settles")
        for pass in ["first", "again"] { for t in Tool.allCases where t != .home { m.open(t); wait(0.7); note("\(pass): \(t.title)") } }
        n.close(); wait(0.7); m.open(.home); _ = w.take(); n.expand(); wait(0.8); note("open panel again")
        let end = Date().addingTimeInterval(20); while m.usage.loading, Date() < end { wait(0.1) }; note("while logs load")
        m.open(.usage); wait(1); _ = w.take()
        for _ in 0..<10 { m.usage.objectWillChange.send(); wait(0.05) }; note("AI usage, 10 redraws")
        m.open(.home); wait(0.6); _ = w.take(); for _ in 0..<10 { m.todos.objectWillChange.send(); wait(0.05) }; note("Home, 10 redraws")
        n.close(); wait(0.6); note("close panel")
    }
}
