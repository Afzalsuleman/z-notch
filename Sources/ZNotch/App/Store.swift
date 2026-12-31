import AppKit
import ZNotchCore
import ServiceManagement
import SwiftUI

/// JSON files in ~/Library/Application Support/Perch, readable only by this user.
enum Disk {
    static let folder: URL = {
        let env = ProcessInfo.processInfo.environment["PERCH_DATA_DIR"].map { URL(fileURLWithPath: $0) }
        // The app was called Perch at first; its folder and bundle identifier stay, so nobody loses their notes or permissions.
        let url = env ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Perch")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }()
    static func load<T: Decodable>(_ name: String, _ fallback: T) -> T {
        let url = folder.appendingPathComponent(name + ".json")
        guard let data = try? Data(contentsOf: url) else { return fallback }
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            // Keep the unreadable file instead of overwriting the user's data on the next save.
            let aside = folder.appendingPathComponent("\(name)-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            NSLog("Z Notch: could not read \(name).json, kept as \(aside.lastPathComponent): \(error)")
            return fallback
        }
    }
    static func save<T: Encodable>(_ name: String, _ value: T) {
        do {
            let url = folder.appendingPathComponent(name + ".json")
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { NSLog("Z Notch: could not save \(name): \(error)") }
    }
}

/// `auto` marks the place macOS found, which follows you; a city you picked stays.
struct Place: Codable, Equatable { var name: String, latitude: Double, longitude: Double, auto: Bool? = nil }
enum Look: String, Codable, CaseIterable { case system = "Auto", light = "Light", dark = "Dark" }

/// Dock is a black (or white) panel with a row of app tiles. The others have a moving scene and are always dark. The raw values are what is saved.
enum Theme: String, Codable, CaseIterable {
    case dock = "Dock", iron = "Iron", doom = "Doom", potter = "Potter", film = "Film"
    /// The ones to choose from. A photo theme needs its files.
    static var offered: [Theme] {
        allCases.filter { $0 == .dock || $0 == .film || Photo.exists($0) }
    }
    /// Plays a clip behind the panel.
    var isFilm: Bool { self == .iron || self == .film }
    var title: String { switch self { case .dock: "Dock"; case .iron: "Iron Man"; case .potter: "Harry Potter"; case .doom: "Doomsday"; case .film: "My video" } }
}

struct Preferences: Codable, Equatable {
    var off: Set<Tool> = []
    /// The tools after Home as the user arranged them; empty is the usual order.
    var order: [Tool] = []
    var look = Look.system
    var theme = Theme.dock
    /// Extra panel height.
    var tall = false
    var hud = true
    var openOnHover = true
    var focusMinutes = 25
    var fahrenheit = false
    var place: Place?
    var clipboardPaused = false
    var skinTone = 0
    var recentEmoji: [String] = []
    var welcomed = false
    /// Minutes before a meeting to raise a flag; 0 is the start.
    var meetingLeads: Set<Int> = [5, 2, 0]
    var meetingSound = true
    /// Say it out loud two minutes before.
    var meetingVoice = true
    var hiddenCalendars: Set<String> = []
    var agentAlerts = true
    var agentSound = true
    /// Play a theme's own music while the panel is open.
    var themeMusic = true
    /// Cards the picture of a theme shines through; off makes them solid.
    var glass = true
    /// Where Claude and Copilot start when you hand them a task.
    var agentFolder: String?
}

extension Preferences {
    /// Reads each preference on its own, so a missing or unknown one falls back alone instead of resetting everything.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = Preferences()
        func get<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? fallback }
        // Unknown tool names (from a newer or older version) are skipped.
        order = get(.order, [String]()).compactMap(Tool.init); off = Set(get(.off, [String]()).compactMap(Tool.init)); look = get(.look, d.look); theme = get(.theme, d.theme); tall = get(.tall, d.tall); hud = get(.hud, d.hud); openOnHover = get(.openOnHover, d.openOnHover)
        focusMinutes = get(.focusMinutes, d.focusMinutes); fahrenheit = get(.fahrenheit, d.fahrenheit); place = try? c.decodeIfPresent(Place.self, forKey: .place)
        clipboardPaused = get(.clipboardPaused, d.clipboardPaused); skinTone = get(.skinTone, d.skinTone); recentEmoji = get(.recentEmoji, d.recentEmoji); welcomed = get(.welcomed, d.welcomed)
        meetingLeads = get(.meetingLeads, d.meetingLeads); meetingSound = get(.meetingSound, d.meetingSound); hiddenCalendars = get(.hiddenCalendars, d.hiddenCalendars); meetingVoice = get(.meetingVoice, d.meetingVoice)
        themeMusic = get(.themeMusic, d.themeMusic); glass = get(.glass, d.glass); agentAlerts = get(.agentAlerts, d.agentAlerts); agentSound = get(.agentSound, d.agentSound); agentFolder = try? c.decodeIfPresent(String.self, forKey: .agentFolder)
    }
}

@MainActor final class Settings: ObservableObject {
    @Published var p: Preferences { didSet { Ink.theme = p.theme; if p != oldValue { Disk.save("settings", p) } } }
    init() {
        var saved = Disk.load("settings", Preferences()); if saved.theme == .film, Film.own == nil { saved.theme = Photo.exists(.iron) ? .iron : .dock } // the first clip has its own theme now
        p = saved; Ink.theme = saved.theme }

    /// Every tool in the user's order. Home is always first, and tools that are new since then come last.
    var arranged: [Tool] { (p.order + Tool.allCases).reduce(into: [.home]) { if !$0.contains($1) { $0.append($1) } } }
    var tools: [Tool] { arranged.filter(isOn) }
    /// Puts a tool in a place; the one that was there takes the old place, and all the others stay where they are.
    func place(_ t: Tool, at i: Int) {
        var all = arranged; guard t != .home, i > 0, i < all.count, let from = all.firstIndex(of: t), from != i else { return }
        all.swapAt(from, i); p.order = all == Tool.allCases ? [] : Array(all.dropFirst())
    }
    func isOn(_ t: Tool) -> Bool { t == .home || !p.off.contains(t) }
    func toggle(_ t: Tool) { if p.off.contains(t) { p.off.remove(t) } else { p.off.insert(t) } }

    var appearance: NSAppearance? {
        if p.theme != .dock { return NSAppearance(named: p.theme == .potter ? .aqua : .darkAqua) }
        return switch p.look { case .system: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) }
    }
    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }
    func setLaunchAtLogin(_ on: Bool) -> String? {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; objectWillChange.send(); return nil }
        catch { return error.localizedDescription }
    }
}

struct Todo: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String, done = false, created = Date(), finished: Date? = nil, focused: TimeInterval = 0
}
struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var text = "", edited = Date()
    var title: String { text.split(separator: "\n").first.map(String.init) ?? "New note" }
    var words: Int { text.split(whereSeparator: \.isWhitespace).count }
}

@MainActor final class Todos: ObservableObject {
    @Published var items: [Todo] { didSet { Disk.save("todos", items) } }
    init() { items = Disk.load("todos", []) }
    var open: [Todo] { items.filter { !$0.done } }
    func add(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { items.insert(Todo(title: t), at: 0) }
    }
    func toggle(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].done.toggle(); items[i].finished = items[i].done ? Date() : nil
    }
    func rename(_ id: UUID, _ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, let i = items.firstIndex(where: { $0.id == id }) { items[i].title = t }
    }
    func credit(_ id: UUID, _ seconds: TimeInterval) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].focused += seconds } }
}

@MainActor final class Notes: ObservableObject {
    @Published var items: [Note] { didSet { Disk.save("notes", items) } }
    @Published var days: Set<String> { didSet { Disk.save("note-days", days) } }
    init() { items = Disk.load("notes", []); days = Disk.load("note-days", []) }
    func edit(_ id: UUID, _ text: String) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].text != text else { return }
        items[i].text = text; items[i].edited = Date(); days.insert(Days.key(Date()))
    }
    func add() -> UUID { let n = Note(); items.insert(n, at: 0); return n.id }
}
