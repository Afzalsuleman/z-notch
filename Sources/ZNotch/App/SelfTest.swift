import AppKit
import ZNotchCore
import SwiftUI

/// Drives the real window and services: scripts/selftest.sh. Uses a private pasteboard and a temporary data folder.
@MainActor enum SelfTest {
    static func run() -> Bool {
        guard ProcessInfo.processInfo.environment["PERCH_DATA_DIR"] != nil else { print("Set PERCH_DATA_DIR to a temporary folder first."); return false }
        var ok = true
        func check(_ name: String, _ pass: Bool) { print(pass ? "ok   " : "FAIL ", name); if !pass { ok = false } }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

        let m = Model(), board = NSPasteboard(name: .init("local.perch.selftest")); defer { board.releaseGlobally() }
        m.clipboard = Clipboard(m.settings, board: board)
        let n = NotchController(m), s = n.screenFrame
        let edge = NSPoint(x: s.midX, y: s.maxY - 1), away = NSPoint(x: s.midX, y: s.minY + 50)

        check("closed window hugs the notch", n.windowFrame.size == RootView.closedSize(m) && n.windowFrame.maxY == s.maxY && abs(n.windowFrame.midX - s.midX) <= 1)
        n.pointer = { nil } // the real pointer must not change the results
        n.track(at: away, pressed: false); wait(0.3); check("stays closed when the pointer is elsewhere", !m.panel.expanded)
        n.track(at: edge, pressed: false); wait(0.05); n.track(at: away, pressed: false); wait(0.3); check("brushing past does not open it", !m.panel.expanded)
        n.track(at: edge, pressed: false); wait(0.3); check("pointing at the notch opens it", m.panel.expanded && n.windowFrame.size == NotchController.open(m))
        m.panel.pinned = true; n.track(at: away, pressed: false); wait(0.6); check("pin keeps it open", m.panel.expanded)
        m.panel.pinned = false; n.track(at: away, pressed: true); wait(0.6); check("dragging something out keeps it open", m.panel.expanded)
        n.track(at: away, pressed: false); wait(0.9); check("moving away closes it", !m.panel.expanded && n.windowFrame.size == RootView.closedSize(m))
        m.settings.p.openOnHover = false; n.track(at: edge, pressed: false); wait(0.3); check("hover can be turned off", !m.panel.expanded); m.settings.p.openOnHover = true

        let narrow = n.windowFrame.width
        m.timers.add(NotchTimer(name: "test", kind: .countdown, length: 1)); wait(0.2); check("a timer widens the closed notch", n.windowFrame.width > narrow)
        wait(1.7); check("a finished timer stops and announces itself", m.timers.running.isEmpty && m.panel.ticker?.text == "test is done" && n.windowFrame.height > m.panel.notch.height)
        m.panel.ticker = nil; wait(0.2); check("and the notch returns to size", n.windowFrame.width == narrow && n.windowFrame.height == m.panel.notch.height)

        func copy(_ text: String, _ extra: String? = nil) { board.clearContents(); board.setString(text, forType: .string); if let extra { board.setString("", forType: .init(extra)) }; m.clipboard.poll() }
        copy("hello"); copy("https://example.com"); copy("hello"); check("clipboard keeps copies without duplicates", m.clipboard.clips.map(\.text) == ["hello", "https://example.com"])
        copy("secret", "org.nspasteboard.ConcealedType"); m.settings.p.clipboardPaused = true; copy("paused"); m.settings.p.clipboardPaused = false; m.clipboard.poll()
        m.settings.p.off = [.clipboard]; copy("off"); m.settings.p.off = []; m.clipboard.poll()
        check("passwords, paused and switched-off copies are not kept", m.clipboard.clips.count == 2)
        let back = m.clipboard.clips[1]; m.open(.clipboard); m.clipboard.pick(back); check("a clicked clip is copied and its tile says so", board.string(forType: .string) == "https://example.com" && m.clipboard.copied == back.id && m.clipboard.current == back.id)
        wait(1.6); m.clipboard.poll(); check("then it is the first one, still marked", m.clipboard.copied == nil && m.clipboard.clips.first?.id == back.id && m.clipboard.clips.count == 2 && m.clipboard.current == back.id)
        let lost = Clip(kind: .image, text: "1 × 1", image: "gone.png"); m.clipboard.clips.append(lost); m.clipboard.pick(lost); check("a lost picture is not called copied", m.clipboard.failed && board.string(forType: .string) == "https://example.com" && m.clipboard.current == back.id)
        wait(1.9); m.clipboard.delete(lost); check("and it stays where it was", m.clipboard.clips.first?.id == back.id && m.clipboard.clips.count == 2)
        copy("new"); check("a new copy takes the mark over", m.clipboard.current == m.clipboard.clips.first?.id && m.clipboard.clips.first?.text == "new"); m.open(.home)

        let t = Todos(); t.add("  write tests "); t.add(" "); check("to-dos survive a restart", Todos().items.map(\.title) == ["write tests"])
        var now = Date(); let begin = now.addingTimeInterval(400), call = Meeting(id: "x", title: "Standup", start: begin, end: begin.addingTimeInterval(900), link: URL(string: "https://zoom.us/j/1"))
        var said: [String] = []; m.meetings.say = { said.append($0) }
        m.settings.p.meetingSound = false; m.meetings.update([call], now: now); wait(0.2); check("a meeting is quiet until 5 minutes before", m.panel.flag == nil && m.panel.soon == nil && m.meetings.next == call)
        now = begin.addingTimeInterval(-299); m.meetings.update([call], now: now); wait(0.2); check("then a flag drops from the notch", m.panel.flag?.lead == 5 && n.windowFrame.height == m.panel.notch.height + RootView.flagHeight)
        n.track(at: NSPoint(x: s.midX, y: s.maxY - 50), pressed: false); wait(0.3); check("pointing at the flag keeps its buttons usable", !m.panel.expanded)
        m.meetings.dismiss(); wait(0.2); check("after dismissing, the countdown stays beside the notch", m.panel.flag == nil && m.panel.soon == call && n.windowFrame.height == m.panel.notch.height && n.windowFrame.width > narrow)
        m.meetings.update([call], now: begin.addingTimeInterval(-119)); check("2 minute flag, spoken once", m.panel.flag?.lead == 2 && (said == ["Hey boss, there is an upcoming meeting in 2 minutes. Standup."] || Voice.microphoneInUse)); m.meetings.dismiss()
        m.meetings.update([call], now: begin.addingTimeInterval(1)); check("start flag", m.panel.flag?.lead == 0); m.meetings.dismiss()
        m.meetings.update([], now: begin.addingTimeInterval(120)); wait(0.2); check("and the notch is itself again", n.windowFrame.width == narrow)
        do { // the made-up meeting takes the same way as a real one
            let t0 = Date(); said = []; m.meetings.rehearse(now: t0); check("test meeting: a flag at once", m.panel.flag?.meeting.id == "trial" && m.panel.flag?.lead == 5 && said.isEmpty); m.meetings.dismiss()
            m.meetings.update([], now: t0.addingTimeInterval(29)); check("test meeting: no voice before its time", said.isEmpty && m.panel.flag == nil)
            m.meetings.update([], now: t0.addingTimeInterval(31)); check("test meeting: the voice 2 minutes before, with a flag", (said == ["Hey boss, there is an upcoming meeting in 2 minutes. Test meeting."] || Voice.microphoneInUse) && m.panel.flag?.lead == 2); m.meetings.dismiss()
            m.meetings.update([], now: t0.addingTimeInterval(151)); m.meetings.dismiss(); m.meetings.update([], now: t0.addingTimeInterval(212)); wait(0.2)
            check("test meeting: gone afterwards", m.meetings.trial == nil && m.panel.flag == nil && m.panel.soon == nil)
        }
        do { // needs the internet; without it the older search answers with an error instead
            let had = m.settings.p.place; m.settings.p.place = nil; m.weather.suggest("beng"); for _ in 0..<60 where m.weather.cities.isEmpty && m.weather.error == nil { wait(0.1) }
            check("cities are suggested from the first letters (\(m.weather.cities.first?.name ?? m.weather.error ?? "nothing"))", m.weather.cities.contains { $0.name.hasPrefix("Beng") } || m.weather.error?.contains("didn't work") == true)
            if let c = m.weather.cities.first { var done: Bool?; Task { done = await m.weather.pick(c) }; for _ in 0..<80 where done == nil { wait(0.1) }; check("picking one sets the city", done == true && m.settings.p.place.map { c.name.hasPrefix($0.name) && abs($0.latitude) > 0 && $0.auto == nil } == true) }
            m.weather.locate(); check("tests never ask for the location", !m.weather.locating); m.weather.suggest(""); m.settings.p.place = had
        }
        check("chirp sound is playable", NSSound(data: Chirp.wav(count: 2)) != nil)

        // Claude and Copilot, with made-up status files that belong to this test's own process.
        let fake = Disk.folder.appendingPathComponent("home"), pid = getpid(), claude = fake.appendingPathComponent(".claude/sessions"), copilot = fake.appendingPathComponent(".copilot/session-state/s1")
        for d in [claude, copilot] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        m.settings.p.agentSound = false; m.agents = Agents(m.settings, m.panel, home: fake, anyProcess: true); m.agents.watching = { _ in false }
        func state(_ s: String) { let at = Int(Date().addingTimeInterval(-1).timeIntervalSince1970 * 1000); try? Data(#"{"pid":\#(pid),"sessionId":"c","cwd":"/x/shop","status":"\#(s)","waitingFor":"permission prompt","statusUpdatedAt":\#(at)}"#.utf8).write(to: claude.appendingPathComponent("\(pid).json")) }
        func agents() { m.agents.check(); wait(0.3) }
        state("busy"); agents(); check("a working Claude is quiet", m.panel.calls.isEmpty)
        state("waiting"); agents(); check("a waiting Claude drops a flag", m.panel.callOpen && m.panel.calls.first?.folderName == "shop" && n.windowFrame.height == m.panel.notch.height + RootView.flagHeight)
        n.track(at: NSPoint(x: s.midX, y: s.maxY - 50), pressed: false); wait(0.3); check("its button stays usable", !m.panel.expanded)
        m.panel.callOpen = false; wait(0.2); check("then stays as a mark beside the notch", n.windowFrame.height == m.panel.notch.height && n.windowFrame.width > narrow)
        state("busy"); agents(); check("answering clears it", m.panel.calls.isEmpty && n.windowFrame.width == narrow)
        let requested = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3)).replacingOccurrences(of: "Z", with: ".000Z")
        try? Data().write(to: copilot.appendingPathComponent("inuse.\(pid).lock")); try? Data("cwd: /x/web\n".utf8).write(to: copilot.appendingPathComponent("workspace.yaml"))
        try? Data((#"{"type":"permission.requested","timestamp":"\#(requested)","data":{"requestId":"r"}}"# + "\n").utf8).write(to: copilot.appendingPathComponent("events.jsonl"))
        m.agents = Agents(m.settings, m.panel, home: fake, anyProcess: true); m.agents.watching = { _ in true }; agents(); check("no alert while you are looking at that terminal", m.panel.calls.isEmpty)
        m.agents.watching = { _ in false }; agents(); check("a waiting Copilot drops a flag too", m.panel.calls.map(\.folderName) == ["web"])
        if let c = m.panel.calls.first { m.agents.dismiss(c) }; agents(); check("a dismissed one does not come back", m.panel.calls.isEmpty && !m.panel.callOpen)

        // The camera hides everything in the top strip, so with nothing else running it has to stay black.
        let camera = m.panel.notch.height
        for (name, set) in [("message", { m.panel.ticker = Ticker(text: "Back in five minutes", style: .bounce, until: .distantFuture) }), ("meeting flag", { m.panel.ticker = nil; m.panel.flag = .init(meeting: call, lead: 0) })] as [(String, () -> Void)] {
            set(); let hidden = Snapshots.brightest(m, rows: 0..<(camera - 1)), below = Snapshots.brightest(m, rows: camera..<(RootView.closedSize(m).height - 2))
            check("a \(name) shows below the camera, not behind it", hidden >= 0 && hidden < 0.05 && below > 0.5)
        }
        m.panel.flag = nil; m.panel.ticker = nil

        n.expand(); for t in Tool.allCases { m.open(t); wait(0.06) }; wait(0.6); check("the open panel fits the screen it shows", n.windowFrame.size == NotchController.open(m) && n.windowFrame.maxY == s.maxY)
        m.open(.timers); wait(0.6); let big = n.windowFrame.height; m.open(.tasks); wait(0.6); check("screens have their own heights", big > n.windowFrame.height)
        for t in Theme.allCases { m.settings.p.theme = t; wait(0.4); check("the \(t.rawValue) theme opens at the right size", Ink.theme == t && n.windowFrame.size == NotchController.open(m)) }
        // Switching the theme must never change the size of a screen.
        func sizes(_ t: Theme) -> [CGSize] {
            m.settings.p.theme = t; var all = Tool.allCases.map { m.open($0); return NotchController.open(m) }
            m.panel.showSettings = true; all.append(NotchController.open(m)); m.panel.showSettings = false; return all
        }
        let plain = sizes(.dock); for t in Theme.allCases where t != .dock { check("\(t.title): every screen is as big as in Dock", sizes(t) == plain) }
        m.settings.p.theme = .dock; m.open(.timers); wait(0.6); let dockSize = n.windowFrame.size
        for t in Theme.allCases where t != .dock { m.settings.p.theme = t; wait(0.4); check("\(t.title): the open window keeps its size", n.windowFrame.size == dockSize) }
        // Clicking and leaving: Z Notch must not hold on to the keyboard, must notice that the pointer left without being told, and must fold away once.
        n.close(); wait(0.6)
        if let w = NSApp.windows.first(where: { $0 is NotchPanel && $0.isVisible }) {
            func press(_ x: CGFloat, _ y: CGFloat) { for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { if let e = NSEvent.mouseEvent(with: k, location: NSPoint(x: x, y: w.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) } }; wait(0.4) }
            /// Watches the panel on screen until it is closed: how long it took, and whether it only ever got smaller.
            func leave() -> (time: Double, once: Bool, trail: [Int]) {
                n.pointer = { away }; let t = Date(); var low = CGFloat.infinity, once = true, trail: [Int] = [], shut = 0.0
                while Date().timeIntervalSince(t) < 2.6 { wait(0.012); let h = Snapshots.reach(w); if trail.last != Int(h) { trail.append(Int(h)) }; if h > low + 3 || h < m.panel.notch.height - 2 { once = false }; low = min(low, h); if !m.panel.expanded, shut == 0 { shut = Date().timeIntervalSince(t) } }
                n.pointer = { nil }; return (shut, once, trail)
            }
            m.open(.home); n.expand(); wait(0.6); let row: CGFloat = 340 - (Ink.theme == .dock ? 244 : 230) // the drawn themes have no light look, so no button for it
            press(row + 31, NotchController.open(m).height - 34)
            check("a click on a button leaves the keyboard where it was", m.panel.tool == .tasks && !w.isKeyWindow && !NSApp.isActive)
            var r = leave(); check("then leaving closes it by itself, once \(String(format: "(%.1fs)", r.time))", r.time > 0 && r.time < 1 && r.once); if !r.once { print(r.trail) }
            m.open(.home); n.expand(); wait(0.6); press(200, 60); check("the search field can still be typed in", w.isKeyWindow && w.firstResponder is NSTextView)
            r = leave(); check("leaving after typing closes it once too \(String(format: "(%.1fs)", r.time))", r.time > 0 && r.time < 2 && r.once); if !r.once { print(r.trail) }
            check("and gives the keyboard back", !w.isKeyWindow && !NSApp.isActive)
            // A click on the wallpaper reveals the desktop; the window must not change size until that is over.
            n.showingDesktop = { true }; n.expand(); wait(0.6); let tall = n.windowFrame.height; n.close(); wait(1.2)
            check("while the desktop is revealed it only folds, and lets clicks through", n.windowFrame.height == tall && w.ignoresMouseEvents && abs(Snapshots.reach(w) - m.panel.notch.height) < 2)
            n.expand(); wait(0.5); check("it can be opened meanwhile", m.panel.expanded && !w.ignoresMouseEvents); n.close(); wait(0.8)
            n.showingDesktop = { false }; wait(1.5); check("and shrinks when the windows are back", n.windowFrame.size == RootView.closedSize(m) && !w.ignoresMouseEvents)
            n.pointer = { away }; n.expand(focus: true); wait(1.8); check("opened from the keyboard it waits for the pointer", m.panel.expanded)
            n.pointer = { edge }; wait(0.4); n.pointer = { away }; wait(1.8); check("and closes once the pointer came and went", !m.panel.expanded && !w.isKeyWindow); n.pointer = { nil }
        }
        n.expand(); wait(0.5)

        do { // An old screen that leaves late must not wipe what happens in the new one, and a closed notch puts everything back.
            let p = Playground(); p.enter(); p.enter(); p.click(.zero, in: CGSize(width: 9, height: 9)); p.exit(); check("a screen that leaves late keeps the click", p.shots.count == 1 && p.awake); p.exit(); check("the last one puts everything back", p.shots.isEmpty && !p.awake)
            if let t = Theme.offered.first(where: { $0 != .dock && !$0.isFilm }) {
                let before = m.settings.p.theme; m.settings.p.theme = t; n.close(); let from = Date(); wait(0.5); while m.play.stages > 0, Date().timeIntervalSince(from) < 5 { wait(0.1) }; let none = m.play.stages, took = String(format: "%.1fs", Date().timeIntervalSince(from)) // the old theme fades out first
                n.expand(); wait(0.8); let open = m.play.stages; m.play.click(CGPoint(x: 300, y: 370), in: NotchController.open(m)); n.close(); wait(1)
                check("closing the notch stops the scene (ready after \(took), \(none) \(open) \(m.play.stages), awake \(m.play.awake), \(m.play.shots.count) clicks, open \(m.panel.expanded))", none == 0 && open > 0 && m.play.stages == 0 && !m.play.awake && m.play.shots.isEmpty); m.settings.p.theme = before; n.expand(); wait(0.6)
            }
        }
        do { // Real drags in Settings: the row follows, Home stays first.
            let before = m.settings.p; m.settings.p.welcomed = true; m.settings.p.theme = .dock; m.settings.p.order = []; m.panel.showSettings = true; wait(0.8); let w = NSApp.windows.first { $0 is NotchPanel && $0.isVisible }
            func send(_ k: NSEvent.EventType, _ p: CGPoint) { if let w, let e = NSEvent.mouseEvent(with: k, location: NSPoint(x: p.x, y: w.frame.height - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) } }
            func drag(_ a: CGPoint, _ b: CGPoint) { send(.leftMouseDown, a); for i in 1...12 { let f = CGFloat(i) / 12; send(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)); wait(0.02) }; send(.leftMouseUp, b); wait(0.5) }
            func slot(_ i: Int) -> CGPoint { CGPoint(x: i % 2 == 0 ? 120 : 318, y: 89 + CGFloat(i / 2) * 36) }
            let usual = Tool.allCases
            send(.leftMouseDown, slot(1)); for i in 1...12 { send(.leftMouseDragged, CGPoint(x: slot(1).x, y: slot(1).y + CGFloat(i) * 6)); wait(0.02) }; check("nothing moves while a tile is in the air", m.settings.tools == usual)
            send(.leftMouseUp, slot(5)); wait(0.5); let one: [Tool] = [.home, .stats, .timers, .calendar, .weather, .tasks] + usual.dropFirst(6)
            check("a tile lands where it is dropped and swaps places (\(m.settings.tools.prefix(7).map(\.rawValue).joined(separator: " ")))", m.settings.tools == one)
            check("a drag does not switch the tool off", m.settings.p.off.isEmpty)
            check("the order survives a restart", Settings().arranged == m.settings.arranged && !m.settings.p.order.isEmpty)
            var two = one; two.swapAt(12, 3); drag(slot(12), slot(3)); check("a second drag leaves the first one alone", m.settings.tools == two)
            drag(slot(4), slot(0)); check("nothing gets in front of Home", m.settings.tools == two)
            drag(slot(0), slot(6)); check("Home cannot be moved", m.settings.tools == two)
            drag(slot(4), CGPoint(x: 120, y: 420)); check("letting go outside changes nothing", m.settings.tools == two)
            drag(slot(3), slot(12)); drag(slot(5), slot(1)); check("swapping back gives the usual order", m.settings.tools == usual && m.settings.p.order.isEmpty)
            send(.leftMouseDown, slot(2)); send(.leftMouseUp, slot(2)); wait(0.5); check("a click still switches a tool off", m.settings.p.off == [.timers] && !m.settings.tools.contains(.timers)); m.settings.p.off = []
            m.panel.showSettings = false; m.settings.p = before; wait(0.4)
        }
        do { // an order from another version: unknown, double and missing names
            let had = m.settings.p, read = try? JSONDecoder().decode(Preferences.self, from: Data(#"{"order":["notes","units","home","notes","files"]}"#.utf8)); m.settings.p.order = read?.order ?? []
            check("a saved order from another version still works", m.settings.arranged.prefix(3) == [.home, .notes, .files] && Set(m.settings.arranged) == Set(Tool.allCases) && m.settings.arranged.count == Tool.allCases.count)
            m.settings.p.off = [.notes]; m.settings.place(.files, at: 1); m.settings.place(.files, at: 0); check("a hidden tool keeps its place", m.settings.arranged.prefix(3) == [.home, .files, .notes] && m.settings.tools.prefix(2) == [.home, .files]); m.settings.p = had
        }

        // Real clicks through the window: empty spots play, buttons still work, and it all goes back to sleep.
        for t in Theme.offered where t != .dock && !t.isFilm {
            Painter.shared.prepareNow(t); check("\(t.title): the scene compiles and has its own icon", Painter.shared.pipes[t] != nil && Painter.shared.icon(t, size: 18) != nil)
            check("\(t.title): every app tile has a symbol", Tool.allCases.allSatisfy { NSImage(systemSymbolName: $0.symbol(in: t), accessibilityDescription: nil) != nil })
            m.settings.p.theme = t; m.open(.notes); wait(0.7); m.play.patience = 1;
            let w = NSApp.windows.first { $0 is NotchPanel && $0.isVisible }, size = NotchController.open(m)
            func click(_ x: CGFloat, _ y: CGFloat) { for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { if let w, let e = NSEvent.mouseEvent(with: k, location: NSPoint(x: x, y: w.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) } }; wait(0.5) }
            click(size.width / 2, size.height - 62); check("\(t.title): a click on an empty spot plays", m.play.shots.count == 1 && m.play.awake)
            let before = m.play.shots.count; click(size.width / 2 - 230, size.height - 34); check("\(t.title): the app row still works", m.panel.tool == .home && m.play.shots.count <= before)
            m.panel.showSettings = false; click(size.width / 2 + (size.width / 2 - 340) + 231, 18); check("\(t.title): the gear still works", m.panel.showSettings); m.panel.showSettings = false; wait(0.3)
            func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
            let c0 = cpu(), t0 = Date(); while Date().timeIntervalSince(t0) < 2 { let a = Date().timeIntervalSince(t0) * 3; m.play.move(CGPoint(x: size.width * (0.5 + 0.4 * cos(a)), y: size.height * (0.5 + 0.4 * sin(a))), in: size); wait(0.016) }
            let used = (cpu() - c0) / Date().timeIntervalSince(t0) * 100; check("\(t.title): moving the pointer stays light (\(Int(used))% of one core)", used < 60)
            check("\(t.title): its light follows the pointer and it is drawn", m.play.pull.value > 0.5 && Snapshots.colours(w) > 60)
            if t == .potter {
                func turned(_ p: CGPoint) -> Double { // a hand is never quite still
                    func hold(_ t: Double) { let from = Date(); while Date().timeIntervalSince(from) < t { m.play.move(p, in: size); wait(0.05) } }
                    hold(1.6); let a = m.play.angle; hold(0.8); return abs(m.play.angle - a)
                }
                let over = turned(CGPoint(x: size.width - 60, y: size.height - 120)), off = turned(CGPoint(x: 8, y: 40)); check("the circle turns under the pointer and calms down elsewhere (\(String(format: "%.2f, %.2f", over, off)))", over > 0.25 && off < over * 0.6)
            }
            m.play.move(CGPoint(x: 80, y: 90), in: size); m.play.leave(); let from = Date(); while m.play.awake, Date().timeIntervalSince(from) < 9 { wait(0.1) }
            check("\(t.title): it goes back to sleep \(String(format: "(%.1fs)", Date().timeIntervalSince(from)))", !m.play.awake)
        }
        // The theme's music, without a sound: 36 seconds in a loop, only while the panel is open.
        if ThemeMusic.file(.potter) != nil {
            m.media.head = nil; m.settings.p.theme = .potter; m.music.start(); n.expand(); let t0 = Date(); while !m.music.isPlaying, Date().timeIntervalSince(t0) < 6 { wait(0.05) }
            let p = m.music.player; check("the theme music plays while the panel is open, 36 seconds long", m.music.isPlaying && abs((p?.duration ?? 0) - 36) < 0.05)
            wait(0.5); check("it starts at the beginning", (p?.currentTime ?? 99) < 3); p?.currentTime = 35.5; wait(1.2); check("it starts again after 36 seconds", m.music.isPlaying && (p?.currentTime ?? 99) < 3)
            n.close(); wait(1); check("a closed panel is silent", !m.music.isPlaying && m.music.player == nil)
            n.expand(); wait(0.8); check("opening it again starts from the beginning", m.music.isPlaying && (m.music.player?.currentTime ?? 99) < 2)
            m.settings.p.themeMusic = false; wait(0.8); check("the switch in Settings turns it off", m.music.player == nil); m.settings.p.themeMusic = true; wait(0.5)
            let had = m.music.isPlaying, t1 = Date(); m.settings.p.theme = .dock; var quiet = 0.0
            while Date().timeIntervalSince(t1) < 4 { wait(0.05); if quiet == 0, !m.music.isPlaying { quiet = Date().timeIntervalSince(t1) }; if m.music.player == nil { break } }
            let gone = Date().timeIntervalSince(t1); wait(0.5); check("other themes have no music \(String(format: "(fading after %.2fs, gone after %.2fs)", quiet, gone))", had && quiet > 0 && quiet < 1.5 && m.music.player == nil)
        }
        // The video theme, with a small clip made here.
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("perch-\(UUID().uuidString).mov"); var took: Bool?
        Task { took = await Sample.clip(at: made) ? await Film.mine.use(made) : false }; let t0 = Date(); while took == nil, Date().timeIntervalSince(t0) < 15 { wait(0.1) }
        check("a chosen video is taken over", took == true && Film.mine.still != nil && Film.mine.clip.map { $0.path.hasPrefix(Disk.folder.path) } == true); check("the video theme takes its colour from the clip", abs((Ink.clipHues[.film] ?? 0) - 0.6) < 0.06)
        if Photo.exists(.iron) { check("the Iron Man clip in Assets is untouched by that", Film.iron.clip?.path.contains("/Assets/iron/") == true && Photo.exists(.iron)) }
        if Photo.exists(.potter) { check("pictures and music come from Assets", ThemeMusic.file(.potter)?.path.contains("/Assets/potter/") == true) }
        check("a theme is offered when its files are there", Theme.offered == Theme.allCases.filter { $0 == .dock || $0 == .film || Photo.exists($0) })
        m.settings.p.theme = .film; m.open(.notes); wait(1)
        func film(_ v: NSView?) -> FilmView? { guard let v else { return nil }; if let f = v as? FilmView { return f }; for s in v.subviews { if let f = film(s) { return f } }; return nil }
        m.settings.p.theme = .iron; let t2 = Date(); while Photo.exists(.iron), Film.iron.still == nil, Date().timeIntervalSince(t2) < 6 { wait(0.1) }; wait(0.8)
        if Photo.exists(.iron) { check("Iron Man plays its own clip, with its own icon", film(NSApp.windows.first { $0 is NotchPanel && $0.isVisible }?.contentView)?.isPlaying == true && Painter.shared.icon(.iron, size: 18) != nil) }; m.settings.p.theme = .film; wait(0.8)
        let shown = film(NSApp.windows.first { $0 is NotchPanel && $0.isVisible }?.contentView); check("the video plays behind the panel", shown?.isPlaying == true)
        wait(2); check("it starts again at its end", shown?.isPlaying == true)
        check("every app tile has a symbol in the video theme", Tool.allCases.allSatisfy { NSImage(systemSymbolName: $0.symbol(in: .film), accessibilityDescription: nil) != nil })
        var bad: Bool?; let junk = FileManager.default.temporaryDirectory.appendingPathComponent("perch-\(UUID().uuidString).mp4"); try? Data("no video".utf8).write(to: junk)
        Task { bad = await Film.mine.use(junk) }; let t1 = Date(); while bad == nil, Date().timeIntervalSince(t1) < 8 { wait(0.1) }
        check("a broken file is refused and the old clip stays", bad == false && Film.mine.problem != nil && Film.mine.clip.map { FileManager.default.fileExists(atPath: $0.path) } == true)
        n.close(); wait(1); check("a closed panel stops the video", shown?.window == nil || shown?.isPlaying == false); for u in [made, junk] { try? FileManager.default.removeItem(at: u) }; n.expand(); wait(0.4)
        m.play.patience = 25; m.settings.p.theme = .dock; wait(0.3); n.close(); wait(0.6)
        check("a theme saved by an older version is still there", (try? JSONDecoder().decode(Preferences.self, from: Data(#"{"theme":"Doom"}"#.utf8)))?.theme == .doom)
        check("a removed theme falls back to Dock and keeps the rest", ["Spider", "Slayer"].allSatisfy { let p = try? JSONDecoder().decode(Preferences.self, from: Data("{\"theme\":\"\($0)\",\"tall\":true}".utf8)); return p?.theme == .dock && p?.tall == true })
        let old = try? JSONDecoder().decode(Preferences.self, from: Data(#"{"theme":"Perch","welcomed":true}"#.utf8)); check("settings saved with the removed theme still load", old?.theme == .dock && old?.welcomed == true)
        m.todos.add("Buy oat milk"); check("search finds a task", SearchResults.hits("oat", m).first?.title == "Buy oat milk" && SearchResults.hits("weather", m).first?.tool == .weather && SearchResults.hits(" ", m).isEmpty)

        var seen = UsageEvent(id: "u", kind: .reply, time: Date()); seen.output = 1234; m.usage.reports = [.claude: .init(events: [seen], found: true)]
        m.open(.usage); n.expand(); let asked = Date(); while m.usage.shown[.claude]?.now.tokens ?? 0 == 0, Date().timeIntervalSince(asked) < 5 { wait(0.02) }
        check("AI usage shows its totals \(String(format: "(%.2fs)", Date().timeIntervalSince(asked)))", m.usage.shown[.claude]?.now.tokens ?? 0 > 0); n.close(); wait(0.6)
        m.media.track = .init(title: "Song", artist: "A", album: "", playing: false, app: "Music"); m.media.head = Playhead(position: 60, duration: 200, playing: false, at: Date())
        let home = Snapshots.brightest(m, rows: 0..<4); m.media.track = nil; m.media.head = nil; check("a song without a cover still draws", home >= 0)
        let odd = Data(#"{"look":"nonsense","off":["notes","units"],"focusMinutes":45}"#.utf8), p = try? JSONDecoder().decode(Preferences.self, from: odd)
        check("one bad preference does not reset the rest", p?.look == .system && p?.off == [.notes] && p?.focusMinutes == 45 && p?.hud == true)
        var full = Preferences(); full.off = [.emoji]; full.look = .dark; full.place = Place(name: "X", latitude: 1, longitude: 2); full.welcomed = true
        check("preferences survive a restart", (try? JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(full))) == full)
        m.stats.watching = true; wait(2.6)
        check("machine stats read real values", m.stats.memoryUsed > 1e9 && m.stats.memoryUsed < m.stats.memoryTotal && m.stats.diskFree > 0 && !m.stats.busy.isEmpty && (0...1).contains(m.stats.cpu))
        if let b = m.stats.battery { check("battery health \(b.health.map { "\(Int($0 * 100))%" } ?? "missing")", b.health != nil) }
        m.stats.watching = false
        let mode = (try? FileManager.default.attributesOfItem(atPath: Disk.folder.appendingPathComponent("clips.json").path)[.posixPermissions] as? Int) ?? 0
        check("clipboard file is private to you", mode == 0o600)
        print(ok ? "All checks passed" : "Some checks failed"); return ok
    }

    /// Reads the real player, without changing what it plays. Prints no titles.
    static func player() {
        let p = NowPlaying(), start = Date(); p.refresh()
        while Date().timeIntervalSince(start) < 8, p.cover == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        print("song", p.track != nil, "playing", p.track?.playing ?? false, "position", p.head?.now(Date()) ?? -1, "of", p.head?.duration ?? -1, "cover", p.cover?.size ?? .zero, "error", p.error ?? "none", String(format: "read in %.2fs", Date().timeIntervalSince(start)))
    }

    /// Lists real sessions that are waiting, for twelve seconds. Starts nothing.
    static func agents() {
        let m = Model(), start = Date(); m.settings.p.agentSound = false; m.agents.watching = { _ in false }; m.agents.start(); var last: [AgentSession] = []
        while Date().timeIntervalSince(start) < 45 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)); if m.panel.calls != last { last = m.panel.calls; print(String(format: "%.1f", Date().timeIntervalSince(start)), last.map { "\($0.tool.rawValue) \($0.need!) \(TerminalApp.tty($0.pid) ?? "-") after \(String(format: "%.1f", Date().timeIntervalSince($0.since)))s" }) } }
    }

    /// Asks the real tools what is left.
    static func plans() {
        let p = Plans(), start = Date(); p.refresh(force: true)
        while !p.busy.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        for s in Plans.Service.allCases { let r = p.readings[s]; print(s.rawValue, r?.problem ?? "", r?.windows.map { "\($0.name): \($0.leftPercent(at: Date()))% left, used \($0.used ?? -1) of \($0.total ?? -1), resets \($0.resetsAt?.description ?? "?")" } ?? []) }
        print(String(format: "read in %.1fs", Date().timeIntervalSince(start)))
    }

    /// Prints totals only, for comparing with an independent count.
    static func usage() {
        let u = Usage(); var done = false
        Task { await u.refresh(); done = true }
        let start = Date(); while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        for s in Usage.Source.allCases { let x = UsageSummary(u.reports[s]?.events ?? []); print(s.rawValue, "tokens", x.tokens, "prompts", x.prompts, "tools", x.tools, "cost", String(format: "%.4f", x.cost), "credits", String(format: "%.4f", x.credits), "unpriced", x.unpricedReplies) }
        print(String(format: "read in %.1fs", Date().timeIntervalSince(start)))
    }
}
