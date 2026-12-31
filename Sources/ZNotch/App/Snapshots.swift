import AppKit
import ZNotchCore
import SwiftUI

/// Developer aid: renders every screen to PNG with made-up data, and draws the app icon.
/// Refuses to run against real data; scripts/snapshots.sh sets a temporary PERCH_DATA_DIR.
@MainActor enum Snapshots {
    private static func sampleFilm() {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("perch-\(UUID().uuidString).mov"); var done = false
        Task { if await Sample.clip(at: u) { _ = await Film.mine.use(u) }; done = true }; let t = Date(); while !done, Date().timeIntervalSince(t) < 15 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
    static func run(to dir: URL, dark: Bool, theme: Theme) {
        guard ProcessInfo.processInfo.environment["PERCH_DATA_DIR"] != nil else { print("Set PERCH_DATA_DIR to a temporary folder first."); exit(1) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let m = Model(); m.settings.p.theme = theme; seed(m); if theme == .film { sampleFilm() }; if theme == .iron { _ = Film.iron; let t = Date(); while Film.iron.still == nil, Date().timeIntervalSince(t) < 10 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) } }; Painter.shared.prepareNow(theme); Theme.allCases.forEach(Painter.shared.prepareNow)
        do {
            for t in Tool.allCases { m.open(t); m.panel.expanded = true; shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("\(t.rawValue)-\(dark ? "dark" : "light").png")) }
            m.panel.showSettings = true; shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("settings-\(dark ? "dark" : "light").png"))
            // Rearranged, with one tile in the air.
            m.settings.p.order = [.clipboard, .notes, .weather, .tasks]; Arranger.sample = .init(tool: .weather, corner: CGPoint(x: 150, y: 128), grab: .zero, target: 9)
            shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("settings-moving-\(dark ? "dark" : "light").png")); Arranger.sample = nil; m.settings.p.order = []; m.panel.showSettings = false
        }
        do { // a clip that was just clicked, and the one on the clipboard afterwards
            m.open(.clipboard); let c = m.clipboard.clips, mode = dark ? "dark" : "light"
            for (n, name) in [(1, "text"), (2, "copied")] where c.count > n { m.clipboard.copied = c[n].id; shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("clipboard-\(name)-\(mode).png")) }
            m.clipboard.copied = nil; if c.count > 2 { m.clipboard.mark(c[2].id) }; shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("clipboard-current-\(mode).png")); m.clipboard.mark(nil)
        }
        do { // the city search, with made-up answers
            let place = m.settings.p.place; m.settings.p.place = nil; m.open(.weather)
            m.weather.cities = [("Sampleton", "Example State, Sampleland"), ("Samplebury", "North Sampleland"), ("Sample Falls", "Sampleland")].map { .init(id: $0.0, name: $0.0, detail: $0.1, place: nil, found: nil) }
            shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("weather-search-\(dark ? "dark" : "light").png")); m.weather.cities = []; m.settings.p.place = place
        }
        m.open(.calendar); m.calendar.events = true
        m.calendar.items = [agenda("Invoice deadline", 0, 24, Ink.plum), agenda("Team standup", 9.5, 0.25, Ink.sky), agenda("Design review", 11, 1, Ink.sky), agenda("Lunch with Sam", 13, 1, Ink.coral)]
        for (i, c) in [2, 3, 5, 9].enumerated() { m.calendar.marks[Days.key(Date().addingTimeInterval(Double(c - 4) * 86400))] = [Ink.hue(i + 2)] }
        m.calendar.accounts = [.init(name: "Google", calendars: [.init(id: "1", name: "Personal", color: Ink.coral), .init(id: "2", name: "Family", color: Ink.plum)]), .init(name: "Exchange", calendars: [.init(id: "3", name: "Work", color: Ink.sky)])]
        let mode = dark ? "dark" : "light"
        shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("calendar-full-\(mode).png"))
        m.panel.calendarSetup = true; shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("calendar-setup-\(mode).png")); m.panel.calendarSetup = false
        m.open(.usage); m.usage.source = .copilot; shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("usage-copilot-\(mode).png")); m.usage.source = .claude; m.open(.calendar)
        do { m.panel.calendarMonth = true; shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("calendar-month-\(mode).png")); m.panel.calendarMonth = false }
        if theme != .dock {
            // Mid-play: the pointer near a web, and a click on an empty spot.
            m.open(.home); let s = NotchController.open(m)
            shoot(m, s, dark, dir.appendingPathComponent("play-pointer-\(mode).png")) { m.play.move(CGPoint(x: s.width - 110, y: 110), in: s) }
            if theme == .potter { // the circle after the pointer has been over it for three seconds
                m.open(.emoji); let e = NotchController.open(m)
                shoot(m, e, dark, dir.appendingPathComponent("play-turned-\(mode).png")) { m.play.move(CGPoint(x: e.width - 60, y: 90), in: e); let t = Date(); for k in 0..<180 { m.play.step(to: t.addingTimeInterval(Double(k) / 60), in: e) } }
            }
            m.open(.notes); let n = NotchController.open(m); shoot(m, n, dark, dir.appendingPathComponent("play-click-\(mode).png")) { m.play.move(CGPoint(x: 330, y: 330), in: n); m.play.click(CGPoint(x: n.width / 2, y: 100), in: n); m.play.click(CGPoint(x: 330, y: 360), in: n) }; m.play.reset()
        }
        guard dark else { return }
        m.panel.expanded = false
        shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-timer.png"))
        m.hud.level = .init(symbol: "speaker.wave.3.fill", label: "Volume", value: 0.6); shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-hud.png")); m.hud.level = nil
        let start = Date().addingTimeInterval(299), sample = Meeting(id: "s", title: "Design review", start: start, end: start.addingTimeInterval(1800), link: URL(string: "https://meet.google.com/abc"), calendar: "Work")
        m.panel.flag = .init(meeting: sample, lead: 5); shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-flag.png")); m.panel.flag = nil
        let running = m.timers.items; m.timers.items = []; m.panel.soon = sample; shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-soon.png")); m.panel.soon = nil; m.timers.items = running
        m.panel.ticker = Ticker(text: "Back in five", style: .bounce, until: .distantFuture); shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-ticker.png"))
        // With nothing else running the row beside the camera is empty, and the text must still start below it.
        m.timers.items = []; shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-ticker-alone.png"))
        m.panel.ticker = nil; m.panel.calls = [AgentSession(tool: .claude, id: "a", pid: 0, folder: "/x/order-service", need: .permission, since: Date()), AgentSession(tool: .copilot, id: "b", pid: 0, folder: "/x/web", need: .answer, since: Date())]
        shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-agent-small.png")); m.panel.callOpen = true; shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-agent.png"))
        m.open(.home); m.panel.expanded = true; shoot(m, NotchController.open(m), dark, dir.appendingPathComponent("home-agent-\(mode).png")); m.panel.expanded = false; m.panel.calls = []; m.panel.callOpen = false
        m.panel.flag = .init(meeting: sample, lead: 0); shoot(m, RootView.closedSize(m), true, dir.appendingPathComponent("closed-flag-alone.png"))
    }

    private static func agenda(_ title: String, _ hour: Double, _ hours: Double, _ color: Color) -> Agenda {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(hour * 3600)
        return Agenda(id: title, title: title, start: start, end: start.addingTimeInterval(hours * 3600), allDay: hours == 24, color: color, reminder: nil)
    }

    /// Brightest pixel in a strip of the closed notch: `top` 0 is the screen edge. Text behind the camera shows up here.
    static func brightest(_ m: Model, rows: Range<CGFloat>) -> CGFloat {
        let size = RootView.closedSize(m); var best: CGFloat = 0
        render(m, size, true) { w in
            guard let image = capture(w) else { best = -1; return }
            let r = NSBitmapImageRep(cgImage: image), k = CGFloat(r.pixelsHigh) / size.height, side = 30 * k
            for y in stride(from: Int(rows.lowerBound * k), to: Int(rows.upperBound * k), by: 1) { for x in stride(from: Int(side), to: r.pixelsWide - Int(side), by: 2) { best = max(best, r.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0) } }
        }
        return best
    }
    private static func shoot(_ m: Model, _ size: CGSize, _ dark: Bool, _ url: URL, playing: (() -> Void)? = nil) {
        render(m, size, dark) { w in
            if let playing { playing(); for _ in 0..<24 { m.play.back?.tick(); RunLoop.main.run(until: Date().addingTimeInterval(0.016)) } } // no display drives a window that is off screen
            if let image = capture(w) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url) } else { print("no image for \(url.lastPathComponent)") }
        }
    }
    private static func render(_ m: Model, _ size: CGSize, _ dark: Bool, _ use: (NSWindow) -> Void) {
        let v = NSHostingView(rootView: RootView().inject(m)); v.sizingOptions = []
        let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.backgroundColor = NSColor(white: 0.55, alpha: 1); w.appearance = NSAppearance(named: dark && Ink.theme != .potter ? .darkAqua : .aqua); w.contentView = v
        w.orderFrontRegardless(); RunLoop.main.run(until: Date().addingTimeInterval(0.35)); v.layoutSubtreeIfNeeded()
        use(w)
        w.orderOut(nil)
    }

    /// What the window server really shows for one of our own windows. Newer SDKs hide this call, so it is looked up by name.
    /// How far down the panel reaches right now, in points, measured on what the window server shows. 0 means it is not on screen.
    static func reach(_ w: NSWindow) -> CGFloat {
        guard w.isVisible, let image = capture(w) else { return 0 }
        let r = NSBitmapImageRep(cgImage: image), k = w.backingScaleFactor // not the frame: while the window changes size, the picture can still be the old one
        for y in stride(from: r.pixelsHigh - 1, through: 0, by: -2) where (r.colorAt(x: r.pixelsWide / 2, y: y)?.alphaComponent ?? 0) > 0.5 { return CGFloat(y + 1) / k }
        return 0
    }
    /// How many clearly different colours the stage shows; a scene that failed to draw is one flat colour.
    static func colours(_ w: NSWindow?) -> Int {
        guard let w, let image = capture(w) else { return 0 }
        let r = NSBitmapImageRep(cgImage: image), k = w.backingScaleFactor; var seen = Set<Int>()
        for y in stride(from: Int(50 * k), to: Int(150 * k), by: 5) { for x in stride(from: Int(40 * k), to: r.pixelsWide - Int(40 * k), by: 7) { if let c = r.colorAt(x: x, y: y) { seen.insert(Int(c.redComponent * 15) << 8 | Int(c.greenComponent * 15) << 4 | Int(c.blueComponent * 15)) } } }
        return seen.count
    }
    private static func capture(_ w: NSWindow) -> CGImage? {
        typealias Call = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(f, to: Call.self)(.null, 1 << 3, UInt32(w.windowNumber), 1 << 0)?.takeRetainedValue() // this window only, no shadow
    }

    private static func seed(_ m: Model) {
        m.settings.p.welcomed = true; m.settings.p.place = Place(name: "Sampleton", latitude: 0, longitude: 0); m.settings.p.recentEmoji = ["🚀", "🌿", "👋🏽"]
        ["Reply to the design review", "Book dentist", "Refactor order service", "Water the plants"].forEach(m.todos.add); m.todos.toggle(m.todos.items[1].id); m.focusFirst()
        m.timers.add(NotchTimer(name: "Drink water", kind: .reminder, length: 2700)); m.timers.add(NotchTimer(name: "Run", kind: .stopwatch))
        let n = m.notes.add(); m.notes.edit(n, "Garden plan\n\nBasil by the window, mint in its own pot so it can't take over."); let k = m.notes.add(); m.notes.edit(k, "Ideas for the weekend\nTry the new trail.")
        m.clipboard.clips = [("#F2AE3D", ClipKind.color), ("https://example.com/docs/start", .link), ("Meeting moved to 15:30, same room", .text), ("rgb(45, 116, 85)", .color), ("/tmp/report.pdf", .file), ("SELECT id FROM orders LIMIT 5", .text)].enumerated().map { i, c in Clip(kind: c.1, text: c.0, source: "Sample", date: Date().addingTimeInterval(-Double(i) * 700), pinned: i == 0) }
        m.media.track = .init(title: "Sample track", artist: "Sample artist", album: "", playing: true, app: "Music"); m.media.head = .init(position: 83, duration: 214, playing: true, at: Date())
        m.media.cover = NSImage(size: NSSize(width: 120, height: 120), flipped: false) { r in NSGradient(colors: [.systemTeal, .systemIndigo])?.draw(in: r, angle: 60); NSColor.systemYellow.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 34, dy: 34)).fill(); return true }
        m.shelf.items = ["/System/Library/CoreServices/Finder.app/Contents/Info.plist", "/etc/hosts"].map { ShelfItem(path: $0) }
        for (d, day) in Days.trailing(30, ending: Date()).enumerated() { for (i, a) in [("Xcode", "Developer Tools"), ("Safari", "Productivity"), ("Mail", "Business"), ("Music", "Music")].enumerated() { m.screenTime.log.add(Double(((d * 7 + i * 5) % 9 + 1) * 900 / (i + 1)), bundle: a.0, app: .init(name: a.0, category: a.1), at: day) } }
        let soon = Date().addingTimeInterval(1490); m.meetings.next = Meeting(id: "n", title: "Design review", start: soon, end: soon.addingTimeInterval(1800), link: URL(string: "https://meet.google.com/abc"), calendar: "Work")
        let at = { (h: Double) in Date().addingTimeInterval(h * 3600) }
        m.plans.readings = [.claude: .init(windows: [PlanWindow(name: "5-hour session", usedPercent: 38, resetsAt: at(2.6)), PlanWindow(name: "This week", usedPercent: 71, resetsAt: at(52))], checked: Date()),
                            .copilot: .init(windows: [PlanWindow(name: "AI credits", usedPercent: 13.5, used: 1350, total: 10000, resetsAt: at(400))], checked: Date())]
        m.sounds.seed([.rain: 0.7, .fire: 0.35, .brown: 0.2])
        let now = Date().timeIntervalSince1970, hour = (now / 3600).rounded(.down) * 3600, codes = [0, 2, 3, 61, 80, 1, 0, 71, 95, 3]
        m.weather.forecast = Forecast(current: .init(temperature_2m: 18, apparent_temperature: 17, wind_speed_10m: 12, relative_humidity_2m: 58, weather_code: 2, is_day: 1),
            hourly: .init(time: (0..<30).map { hour + Double($0) * 3600 }, temperature_2m: (0..<30).map { 18 + 4 * sin(Double($0) / 4) }, weather_code: (0..<30).map { codes[$0 % 10] }),
            daily: .init(time: (0..<10).map { hour + Double($0) * 86400 }, weather_code: codes, temperature_2m_max: (0..<10).map { 19 + Double($0 * 3 % 7) }, temperature_2m_min: (0..<10).map { 9 + Double($0 * 5 % 6) }, sunrise: [now - 20000], sunset: [now + 20000]), timezone: "UTC")
        m.usage.reports = [.claude: .init(events: (0..<400).map { i in var e = UsageEvent(id: "\(i)", kind: i % 4 == 0 ? .prompt : i % 4 == 1 ? .tool : .reply, time: Date().addingTimeInterval(-Double(i * i % 600) * 1000)); e.model = i % 3 == 0 ? "claude-opus-5-6" : "claude-sonnet-5-6"; e.input = 900; e.output = 700 + i; e.cacheRead = 40000 + i * 90; e.cost = 0.03; return e }, found: true),
                           .copilot: .init(events: (0..<200).map { i in var e = UsageEvent(id: "c\(i)", kind: i % 4 == 0 ? .prompt : i % 4 == 1 ? .tool : .reply, time: Date().addingTimeInterval(-Double(i * i % 500) * 1000)); if e.kind == .reply { e.output = 600; e.cacheRead = 80000; e.credits = 4.4 }; return e }, found: true)]
        for (k, r) in m.usage.reports { m.usage.shown[k] = DockUsage.digest(r.events, .week) }
    }

    /// An original mark: a round bird on a branch.
    static func icon(to url: URL) {
        let art = ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous).fill(LinearGradient(colors: [Color(red: 0.12, green: 0.20, blue: 0.18), Color(red: 0.05, green: 0.08, blue: 0.08)], startPoint: .top, endPoint: .bottom)).frame(width: 824, height: 824)
            Capsule().fill(Color(red: 0.45, green: 0.35, blue: 0.24)).frame(width: 600, height: 30).rotationEffect(.degrees(-3)).offset(y: 205)
            Path { p in p.move(to: .init(x: 0, y: 0)); p.addLine(to: .init(x: 210, y: 60)); p.addLine(to: .init(x: 150, y: 150)); p.closeSubpath() }.fill(Color(red: 0.78, green: 0.49, blue: 0.13)).frame(width: 210, height: 150).offset(x: -215, y: 95)
            Circle().fill(Color(red: 0.95, green: 0.68, blue: 0.24)).frame(width: 350, height: 350).offset(x: 10, y: 20)
            Ellipse().fill(Color(red: 0.98, green: 0.88, blue: 0.67)).frame(width: 190, height: 160).offset(x: 45, y: 95)
            Path { p in p.move(to: .init(x: 0, y: 0)); p.addLine(to: .init(x: 85, y: 32)); p.addLine(to: .init(x: 0, y: 64)); p.closeSubpath() }.fill(Color(red: 0.93, green: 0.45, blue: 0.33)).frame(width: 85, height: 64).offset(x: 215, y: -25)
            Circle().fill(.black).frame(width: 38, height: 38).offset(x: 100, y: -45); Circle().fill(.white).frame(width: 12, height: 12).offset(x: 107, y: -53)
        }.frame(width: 1024, height: 1024)
        let r = ImageRenderer(content: art)
        if let c = r.cgImage { try? NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])?.write(to: url) }
    }
}
private extension Model { func focusFirst() { if let t = todos.open.first { focus(t) } } }
