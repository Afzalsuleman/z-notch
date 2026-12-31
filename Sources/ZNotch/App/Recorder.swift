import AVFoundation
import AppKit
import SwiftUI
import ZNotchCore

/// On while recording: services keep their made-up data and read nothing from this Mac.
@MainActor enum Demo { static var on = false }

/// Developer aid for the website: `ZNotch --record <folder> <wallpaper> [clip…]` plays scenes with made-up data in the real window and films only that window, on a drawn desktop.
@MainActor enum Recorder {
    private static let canvas = CGSize(width: 860, height: 560), scale: CGFloat = 1.5
    private static var writer: AVAssetWriter!, input: AVAssetWriterInput!, feed: AVAssetWriterInputPixelBufferAdaptor!, began = Date(), last = CMTime.invalid
    private static var wall: CGImage!, zoom: CGFloat = 1, cursor = CGPoint(x: 560, y: 330), pressed = false, showCursor = true, behind: ((CGContext) -> Void)?
    private static var window: NSWindow? { NSApp.windows.first { $0 is NotchPanel && $0.isVisible } }

    // MARK: Film

    private static func begin(_ u: URL) {
        try? FileManager.default.removeItem(at: u)
        writer = try! AVAssetWriter(outputURL: u, fileType: .mp4); writer.shouldOptimizeForNetworkUse = true
        let w = Int(canvas.width * scale), h = Int(canvas.height * scale)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_500_000, AVVideoMaxKeyFrameIntervalKey: 60, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel], AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]])
        input.expectsMediaDataInRealTime = true
        feed = .init(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero); began = Date(); last = .invalid
    }
    private static func end() {
        var done = false; input.markAsFinished(); writer.finishWriting { done = true }
        while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        if writer.status != .completed { print("failed:", writer.error ?? "unknown") }
    }
    private static func frame() {
        let t = CMTime(seconds: Date().timeIntervalSince(began), preferredTimescale: 600)
        guard input.isReadyForMoreMediaData, !last.isValid || t > last, let pool = feed.pixelBufferPool else { return }
        var made: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made); guard let b = made else { return }
        CVPixelBufferLockBaseAddress(b, []); defer { CVPixelBufferUnlockBaseAddress(b, []) }
        let W = Int(canvas.width * scale), H = Int(canvas.height * scale)
        guard let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        c.scaleBy(x: scale, y: scale); c.interpolationQuality = .high
        c.draw(wall, in: CGRect(origin: .zero, size: canvas))
        // Everything on the desktop hangs from the top middle, so a closer look keeps the notch in place.
        c.translateBy(x: canvas.width / 2, y: canvas.height); c.scaleBy(x: zoom, y: zoom); c.translateBy(x: -canvas.width / 2, y: -canvas.height)
        behind?(c)
        let bar: CGFloat = 32; c.setFillColor(CGColor(gray: 0, alpha: 0.18)); c.fill(CGRect(x: -400, y: canvas.height - bar, width: 1600, height: bar))
        if let w = window, let image = Snapshots.capture(w) { c.draw(image, in: CGRect(x: canvas.width / 2 - w.frame.width / 2, y: canvas.height - w.frame.height, width: w.frame.width, height: w.frame.height)) }
        if showCursor {
            let k = NSCursor.arrow, i = k.image, s: CGFloat = pressed ? 1.15 : 1.35; var r = CGRect(origin: .zero, size: i.size)
            if let g = i.cgImage(forProposedRect: &r, context: nil, hints: [.ctm: AffineTransform(scale: 4)]) { c.draw(g, in: CGRect(x: cursor.x - k.hotSpot.x * s, y: canvas.height - cursor.y - (i.size.height - k.hotSpot.y) * s, width: i.size.width * s, height: i.size.height * s)) }
        }
        if feed.append(b, withPresentationTime: t) { last = t }
    }
    /// Lets the app run and films it.
    private static func play(_ seconds: Double, _ each: (@MainActor (Double) -> Void)? = nil) {
        let start = Date(); var next = start
        while Date().timeIntervalSince(start) < seconds { each?(min(1, Date().timeIntervalSince(start) / seconds)); frame(); next = next.addingTimeInterval(1.0 / 30); if next < Date() { next = Date().addingTimeInterval(0.004) }; RunLoop.main.run(until: next) }
        each?(1)
    }

    // MARK: Hand

    /// Points are in the open panel, from its top left corner.
    private static func desk(_ p: CGPoint) -> CGPoint { CGPoint(x: canvas.width / 2 - 340 + p.x, y: p.y) }
    private static func move(_ x: CGFloat, _ y: CGFloat, _ seconds: Double = 0.7) {
        let a = cursor, b = desk(CGPoint(x: x, y: y)); play(seconds) { t in let e = t * t * (3 - 2 * t); cursor = CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e - sin(e * .pi) * 8) }
    }
    private static func send(_ k: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        guard let w = window, let e = NSEvent.mouseEvent(with: k, location: NSPoint(x: x + (w.frame.width - 680) / 2, y: w.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        w.sendEvent(e)
    }
    private static func click(_ x: CGFloat, _ y: CGFloat, _ travel: Double = 0.7) {
        move(x, y, travel); pressed = true; play(0.09); send(.leftMouseDown, x, y); send(.leftMouseUp, x, y); play(0.09); pressed = false
    }

    // MARK: Scenes

    static func run(to dir: URL, wallpaper: URL, only: [String]) {
        guard ProcessInfo.processInfo.environment["PERCH_DATA_DIR"] != nil else { print("Set PERCH_DATA_DIR to a temporary folder first."); exit(1) }
        guard let picture = NSImage(contentsOf: wallpaper) else { print("No wallpaper"); exit(1) }
        var r = CGRect(origin: .zero, size: canvas); wall = picture.cgImage(forProposedRect: &r, context: nil, hints: [.ctm: AffineTransform(scale: 2)])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); Demo.on = true
        if only == ["tiles"] { // the app icons as pictures
            Ink.theme = .dock
            for t in Tool.allCases { let r = ImageRenderer(content: AppTile(tool: t, size: 40).environment(\.colorScheme, .dark)); r.scale = 3; if let i = r.cgImage { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(t.rawValue).png")) } }
            return
        }
        let m = Model(), board = NSPasteboard(name: .init("local.perch.recorder")); defer { board.releaseGlobally() }
        m.clipboard = Clipboard(m.settings, board: board); Snapshots.seed(m); m.settings.p.look = .dark; m.settings.p.place = Place(name: "Lisbon", latitude: 38.72, longitude: -9.14)
        let midnight = (Date().timeIntervalSince1970 / 86400).rounded(.down) * 86400; m.weather.forecast?.daily.sunrise = [midnight + 28440]; m.weather.forecast?.daily.sunset = [midnight + 62640] // Lisbon in winter
        let n = NotchController(m); n.pointer = { nil }
        prepare(m)
        let theme = Theme.allCases.first { only.contains("--" + $0.rawValue.lowercased()) } ?? .dock, names = only.filter { !$0.hasPrefix("--") }
        if theme == .film { if let u = ProcessInfo.processInfo.environment["ZNOTCH_FILM"] { var done = false; Task { _ = await Film.mine.use(URL(fileURLWithPath: u)); done = true }; while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) } } else { Snapshots.sampleFilm() } }; if theme == .iron { _ = Film.iron }
        for (name, scene) in scenes(m, n) where names.isEmpty ? theme == .dock && name != "theme" : names.contains(name) {
            m.settings.p.theme = theme; Painter.shared.prepareNow(theme); zoom = 1; behind = nil; showCursor = true; cursor = CGPoint(x: 600, y: 440); m.settings.p.order = []; m.panel.showSettings = false
            m.panel.pinned = true; if !m.panel.expanded { n.expand() }; RunLoop.main.run(until: Date().addingTimeInterval(1))
            let file = dir.appendingPathComponent("\(name == "theme" ? "theme-" + theme.rawValue.lowercased() : name).mp4"); scene { begin(file) }; end()
            print(name, String(format: "%.1f s", last.seconds), (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int).flatMap { $0 }.map { "\($0 / 1024) KB" } ?? "")
        }
        n.close(); RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    }
    private static func prepare(_ m: Model) {
        m.media.track = .init(title: "Golden hour", artist: "The Layered Hills", album: "", playing: true, app: "Music")
        m.calendar.events = true; let day = Calendar.current.startOfDay(for: Date())
        m.calendar.items = [Snapshots.agenda("Invoice deadline", 0, 24, Ink.plum), Snapshots.agenda("Team standup", 9.5, 0.25, Ink.sky), Snapshots.agenda("Design review", 16, 1, Ink.sky), Snapshots.agenda("Dinner with Sam", 20, 1.5, Ink.coral)]
        m.calendar.today = m.calendar.items; for (i, c) in [-3, -2, 1, 2, 5, 8, 12].enumerated() { m.calendar.marks[Days.key(day.addingTimeInterval(Double(c) * 86400 + 43200))] = [Ink.hue(i + 1)] }
        m.calendar.accounts = [.init(name: "Google", calendars: [.init(id: "1", name: "Personal", color: Ink.coral)]), .init(name: "Exchange", calendars: [.init(id: "3", name: "Work", color: Ink.sky)])]
        let files = FileManager.default.temporaryDirectory.appendingPathComponent("z-notch-demo"); try? FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        m.shelf.items = [("holiday.heic", 2_400_000), ("poster.png", 880_000), ("scan.pdf", 410_000)].map { n, size in let u = files.appendingPathComponent(n); try? Data(count: size).write(to: u); return ShelfItem(path: u.path) }
        for (k, days) in [(Usage.Source.claude, 21.0), (.copilot, 24.0)] {
            m.usage.reports[k] = .init(events: (0..<900).map { i in
                var e = UsageEvent(id: "\(k)\(i)", kind: i % 5 == 0 ? .prompt : i % 5 < 3 ? .tool : .reply, time: Date().addingTimeInterval(-Double((i * 7919) % 9973) / 9973 * days * 86400))
                if e.kind == .reply { e.model = i % 3 == 0 ? "claude-opus-5-6" : "claude-sonnet-5-6"; e.input = 900; e.output = 700 + i; e.cacheRead = 40000 + i * 60; if k == .claude { e.cost = 0.04 } else { e.credits = 4.4 } }; return e
            }, found: true); m.usage.shown[k] = DockUsage.digest(m.usage.reports[k]!.events, .week)
        }
        m.clipboard.clips = [("Ship it on Friday, not before the review.", ClipKind.text), ("https://github.com/Afzalsuleman/z-notch", .link), ("#F2AE3D", .color), ("git commit -m \"Land the notch\"", .text), ("#2D7455", .color), ("SELECT id FROM orders LIMIT 5", .text)].enumerated().map { i, c in Clip(kind: c.1, text: c.0, source: "Sample", date: Date().addingTimeInterval(-Double(i + 1) * 700)) }
    }
    /// A terminal on the desktop where an assistant waits for an answer.
    private static func terminal(_ lines: [(String, NSColor)]) -> (CGContext) -> Void {
        { c in
            let r = CGRect(x: canvas.width / 2 - 182, y: canvas.height - 300, width: 364, height: 178), p = CGPath(roundedRect: r, cornerWidth: 9, cornerHeight: 9, transform: nil)
            c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: CGColor(gray: 0, alpha: 0.45)); c.addPath(p); c.setFillColor(CGColor(red: 0.09, green: 0.11, blue: 0.11, alpha: 1)); c.fillPath(); c.restoreGState()
            for (i, k) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() { c.setFillColor(k.cgColor); c.fillEllipse(in: CGRect(x: r.minX + 12 + CGFloat(i) * 15, y: r.maxY - 19, width: 9, height: 9)) }
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            for (i, l) in lines.enumerated() { (l.0 as NSString).draw(at: CGPoint(x: r.minX + 14, y: r.maxY - 46 - CGFloat(i) * 18), withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: l.1]) }
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    /// The middle of a tool's tile in the row at the bottom.
    private static func tile(_ m: Model, _ t: Tool) -> CGPoint {
        let i = CGFloat(m.settings.tools.firstIndex(of: t) ?? 0), wide = CGFloat(m.settings.tools.count) * 31 - 7 + 26 + 7 + 7 + 7 + 7 + 20 + (Ink.theme == .dock ? 27 : 0)
        return CGPoint(x: 340 - wide / 2 + 13 + i * 31 + 12, y: NotchController.open(m).height - 34)
    }
    private static func scenes(_ m: Model, _ n: NotchController) -> [(String, @MainActor (@MainActor () -> Void) -> Void)] {
        @MainActor func show(_ t: Tool) { m.open(t); RunLoop.main.run(until: Date().addingTimeInterval(0.7)) }
        @MainActor func shut() { m.panel.pinned = false; n.close(); RunLoop.main.run(until: Date().addingTimeInterval(1)) }
        @MainActor func go(_ t: Tool, _ stay: Double) { let p = tile(m, t); click(p.x, p.y, 0.55); play(stay) }
        @MainActor func type(_ text: String, _ put: @MainActor (String) -> Void) { var s = ""; for ch in text { s.append(ch); put(s); play(0.055) } }
        let soon = { (min: Double) in let s = Date().addingTimeInterval(min * 60 - 1); return Meeting(id: "s", title: "Design review", start: s, end: s.addingTimeInterval(1800), link: URL(string: "https://meet.google.com/abc"), calendar: "Work") }
        return [
            ("hero", { film in
                m.timers.items = []; m.open(.home); shut(); film(); play(0.5)
                m.panel.calls = [AgentSession(tool: .claude, id: "a", pid: 0, folder: "/x/order-service", need: .permission, since: Date())]; m.panel.callOpen = true; play(2.6); m.panel.callOpen = false; m.panel.calls = []; play(0.5)
                move(340, 14, 0.7); m.panel.pinned = true; n.expand(); play(1.6)
                go(.weather, 1.5); go(.calendar, 1.5); go(.clipboard, 1.3); go(.timers, 1.5); go(.usage, 1.8); go(.home, 1.2); move(560, 470, 0.6); m.panel.pinned = false; n.close(); play(1)
            }),
            ("home", { film in show(.home); film(); play(1); click(47, 271); play(1.2); click(518, 271); play(2.2); move(400, 122); play(1.4) }),
            ("tasks", { film in show(.tasks); film(); play(0.8); m.todos.add("Fix the login test"); play(0.9); m.todos.add("Review the pull request"); play(1); click(47, 189); play(1.1); click(518, 132); play(2) }),
            ("timers", { film in m.timers.items = []; m.timers.add(NotchTimer(name: "Drink water", kind: .reminder, length: 2700)); m.timers.add(NotchTimer(name: "Run", kind: .stopwatch)); show(.timers); film(); play(1.6); move(300, 190); m.timers.add(NotchTimer(name: "Deep work", kind: .countdown, length: 1500)); play(3.2) }),
            ("calendar", { film in show(.calendar); m.panel.calendarMonth = false; RunLoop.main.run(until: Date().addingTimeInterval(0.4)); film(); play(1.7); click(623, 95); play(2); click(569, 95); play(1.6); m.panel.calendarMonth = false }),
            ("weather", { film in show(.weather); film(); play(1.6); click(630, 60); play(1.8); click(600, 60); play(1.8); m.settings.p.fahrenheit = false }),
            ("stats", { film in m.stats.sample(); show(.stats); film(); play(2.2); click(76, 119); play(3); click(239, 119); play(1.4) }),
            ("screen", { film in show(.screen); film(); play(1.4); click(626, 60); play(1.7); click(524, 60); play(1.7); click(575, 60); play(1.2) }),
            ("clipboard", { film in show(.clipboard); film(); play(1.1); click(442, 250); play(2.6); move(100, 260); play(1.2); click(270, 250); play(2.2) }),
            ("files", { film in show(.files); film(); play(1.2); click(137, 341); play(1); click(205, 341); play(1); click(464, 126); play(1.4); click(270, 341); play(1.4) }),
            ("notes", { film in m.notes.items = m.notes.items.suffix(2); let id = m.notes.add(); show(.notes); film(); play(0.6); showCursor = false; type("Launch list\n\n- Record the demo\n- Write the page\n- Tell everyone it's free") { m.notes.edit(id, $0) }; play(1.6) }),
            ("emoji", { film in show(.emoji); film(); play(0.9); click(316, 207); play(0.8); click(515, 207); play(0.8); click(395, 282); play(0.8); click(554, 169); play(1.4) }),
            ("message", { film in show(.message); film(); play(1.3); click(182, 259); play(1.3); click(599, 259); play(1.5); m.timers.items = []; m.show("Back in five", .rainbow, seconds: nil); m.panel.pinned = false; n.close(); showCursor = false; play(0.9) { zoom = 1 + 0.75 * $0 * $0 * (3 - 2 * $0) }; play(4); m.panel.ticker = nil; play(0.6) }),
            ("sounds", { film in m.sounds.seed([.rain: 0.1]); show(.sounds); film(); play(0.5); showCursor = false; play(1.8) { m.sounds.seed([.rain: 0.1 + 0.6 * $0]) }; play(1.6) { m.sounds.seed([.rain: 0.7, .fire: 0.5 * $0]) }; play(1.6) { m.sounds.seed([.rain: 0.7, .fire: 0.5, .brown: 0.35 * $0]) }; play(1.2) }),
            ("usage", { film in m.usage.source = .claude; show(.usage); film(); play(1.9); click(587, 60); play(2.2); click(512, 60); play(1.9) }),
            ("agent", { film in asks(m, film, .claude, "order-service", .permission, "add a retry to the payment call", "Working on payment.service.ts ...", ["Edit payment.service.ts?", "  1. Yes", "  2. No, tell Claude what to change"], shut) }),
            ("copilot", { film in asks(m, film, .copilot, "web", .answer, "add a dark mode", "Reading theme.css ...", ["Which pages should get it?", "  1. All of them", "  2. Only the settings page"], shut) }),
            ("meeting", { film in
                m.timers.items = []; shut(); zoom = 1.45; cursor = CGPoint(x: 560, y: 260); film(); play(0.8); m.panel.flag = .init(meeting: soon(5), lead: 5); play(3); m.panel.flag = nil; play(0.8)
                m.panel.flag = .init(meeting: soon(2), lead: 2); play(1.4); move(455, 56, 0.9); play(1.6); m.panel.flag = nil; play(0.8)
            }),
            ("closed", { film in
                m.timers.items = []; shut(); zoom = 1.45; showCursor = false; m.timers.add(NotchTimer(name: "Deep work", kind: .countdown, length: 1500)); film(); play(2.4)
                for v in [0.4, 0.5, 0.6, 0.7] { m.hud.level = .init(symbol: "speaker.wave.3.fill", label: "Volume", value: v); play(0.35) }; play(1.2); m.hud.level = nil; play(2)
            }),
            ("arrange", { film in
                m.panel.showSettings = true; RunLoop.main.run(until: Date().addingTimeInterval(0.8)); film(); play(0.8)
                @MainActor func drag(_ a: CGPoint, _ b: CGPoint) { move(a.x, a.y); pressed = true; send(.leftMouseDown, a.x, a.y); play(0.15); let f = cursor, t = desk(b); play(1.1) { k in let e = k * k * (3 - 2 * k); cursor = CGPoint(x: f.x + (t.x - f.x) * e, y: f.y + (t.y - f.y) * e); send(.leftMouseDragged, a.x + (b.x - a.x) * e, a.y + (b.y - a.y) * e) }; play(0.3); send(.leftMouseUp, b.x, b.y); pressed = false; play(0.9) }
                @MainActor func slot(_ i: Int) -> CGPoint { CGPoint(x: i % 2 == 0 ? 120 : 318, y: 89 + CGFloat(i / 2) * 36) }
                drag(slot(7), slot(1)); drag(slot(4), slot(9)); play(0.8)
            }),
            ("theme", { film in show(.home); film(); cursor = CGPoint(x: 560, y: 300); let size = NotchController.open(m); play(4) { k in let a = k * 2 * .pi; cursor = CGPoint(x: canvas.width / 2 + 230 * cos(a), y: 230 + 120 * sin(a)); m.play.move(CGPoint(x: cursor.x - canvas.width / 2 + 340, y: cursor.y), in: size) }; go(.tasks, 1.2); click(330, 190); play(1.6); click(180, 215, 0.6); play(1.6) }),
        ]
    }

    /// An assistant works in a terminal, then waits for the person, and the notch says so.
    private static func asks(_ m: Model, _ film: () -> Void, _ tool: AgentSession.Tool, _ folder: String, _ need: AgentSession.Need, _ prompt: String, _ busy: String, _ question: [String], _ shut: () -> Void) {
        m.timers.items = []; shut(); zoom = 1.45; let soft = NSColor(white: 0.62, alpha: 1), white = NSColor(white: 0.93, alpha: 1), gold = NSColor(red: 0.95, green: 0.68, blue: 0.24, alpha: 1)
        let base: [(String, NSColor)] = [("~/\(folder)  \(tool == .claude ? "claude" : "copilot")", soft), ("> \(prompt)", white), ("", white)]
        behind = terminal(base + [(busy, soft)]); cursor = CGPoint(x: 560, y: 260); film(); play(1.1)
        behind = terminal(base + question.enumerated().map { ($1, $0 == 0 ? gold : white) }); play(0.4)
        m.panel.calls = [AgentSession(tool: tool, id: "a", pid: 0, folder: "/x/\(folder)", need: need, since: Date())]; m.panel.callOpen = true; play(3)
        move(455, 56, 0.9); play(1.6); m.panel.callOpen = false; m.panel.calls = []; play(0.7)
    }
}
