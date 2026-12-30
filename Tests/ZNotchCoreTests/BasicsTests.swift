import Foundation
import Testing
@testable import ZNotchCore

@Suite struct TimerTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    @Test func countdownPausesAndRings() {
        var t = NotchTimer(name: "a", kind: .countdown, length: 60)
        t.start(at: t0); t.pause(at: t0 + 20)
        #expect(t.remaining(at: t0 + 500) == 40)
        t.start(at: t0 + 500)
        #expect(!t.isDue(at: t0 + 539)); #expect(t.isDue(at: t0 + 540))
        t.ring(at: t0 + 545)
        #expect(!t.isRunning && t.remaining(at: t0 + 600) == 0)
    }
    @Test func reminderKeepsRhythmAcrossSleep() {
        var t = NotchTimer(name: "water", kind: .reminder, length: 60)
        t.start(at: t0); t.ring(at: t0 + 190)
        #expect(t.isRunning && t.remaining(at: t0 + 190) == 50)
    }
    @Test func stopwatchNeverRings() {
        var t = NotchTimer(name: "s", kind: .stopwatch); t.start(at: t0)
        #expect(!t.isDue(at: t0 + 1e6)); #expect(t.display(at: t0 + 65.9) == 65)
    }
}

@Suite struct ClipTests {
    @Test(arguments: [("#ff8800", ClipKind.color), ("rgb(1, 2, 3)", .color), ("#hello", .text), ("ff8800", .text), ("https://a.com/x?y=1", .link),
                      ("see https://a.com", .text), ("note: buy milk", .text), ("mailto:a@b.co", .link)])
    func classifies(_ c: (String, ClipKind)) { #expect(ClipClassifier.kind(of: c.0) == c.1) }
    @Test func hex() { #expect(ClipClassifier.color(from: "#f80")?.hex == "#FF8800"); #expect(ClipClassifier.color(from: "rgb(300,0,0)") == nil) }
}

@Suite struct ActivityTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    @Test func streaks() {
        let d = Days.trailing(4, ending: now).map { Days.key($0) }
        #expect(Days.streak(Set(d), today: now) == 4)
        #expect(Days.streak(Set(d.dropLast()), today: now) == 3)
        #expect(Days.streak(Set(d.prefix(2)), today: now) == 0)
    }
    @Test func screenLog() {
        var log = ScreenLog()
        log.add(60, bundle: "a", app: .init(name: "A", category: "Work"), at: now)
        log.add(30, bundle: "b", app: .init(name: "B", category: "Work"), at: now)
        log.add(99, bundle: "b", app: .init(name: "B", category: "Work"), at: now - 40 * 86400)
        #expect(log.byApp([now]).map(\.bundle) == ["a", "b"]); #expect(log.byCategory([now]).first?.seconds == 90)
        log.prune(keeping: 31, now: now); #expect(log.days.count == 1)
        #expect(ScreenLog.category(fromUTI: "public.app-category.developer-tools") == "Developer Tools")
    }
    @Test func clocks() {
        #expect(Format.clock(65) == "1:05"); #expect(Format.clock(3700) == "1:01:40"); #expect(Format.duration(5400) == "1h 30m")
        #expect(Format.compact(1_250_000) == "1.2M" || Format.compact(1_250_000) == "1.3M")
    }
}
