import UniformTypeIdentifiers
import AppKit
import Combine
import ZNotchCore
import SwiftUI

struct Ticker: Equatable {
    enum Style: String, CaseIterable, Codable { case scroll = "Scroll", wave = "Wave", bounce = "Bounce", pulse = "Pulse", sparkle = "Sparkle", rainbow = "Rainbow" }
    var text: String, style: Style, until: Date
    var speed = 1.0
}

@MainActor final class PanelState: ObservableObject {
    @Published var expanded = false
    @Published var tool = Tool.home
    @Published var showSettings = false
    @Published var calendarSetup = false
    @Published var calendarMonth = false
    @Published var pinned = false
    @Published var ticker: Ticker?
    /// The announcement hanging from the notch, and the meeting counted down beside it.
    @Published var flag: MeetingAlerts.Alert?
    @Published var soon: Meeting?
    /// Claude and Copilot sessions waiting for you, newest first, and whether that is announced in full or as a small mark.
    @Published var calls: [AgentSession] = []
    @Published var callOpen = false
    /// Something with its own buttons hangs from the closed notch.
    var announcing: Bool { flag != nil || (callOpen && !calls.isEmpty) }
    /// Raised to put the cursor in the search field.
    @Published var searchRequests = 0
    @Published var openNote: UUID?
    @Published var notch = CGSize(width: 190, height: 32)
    @Published var hasNotch = true
    /// Raised while a share sheet or similar is up, so the panel does not close under it.
    var hold = 0
}

@MainActor final class Model {
    let panel = PanelState(), settings = Settings(), todos = Todos(), notes = Notes(), timers = Timers(), stats = Stats()
    let play = Playground()
    let media = NowPlaying(), sounds = Sounds(), usage = Usage(), shelf = Shelf(), plans = Plans()
    lazy var calendar = CalendarStore(settings)
    lazy var meetings = Meetings(calendar, settings, panel)
    lazy var agents = Agents(settings, panel)
    lazy var music = ThemeMusic(settings, panel, media)
    lazy var clipboard = Clipboard(settings)
    lazy var screenTime = ScreenTime(settings)
    lazy var weather = Weather(settings)
    lazy var hud = HUD(settings)
    /// Lets the panel receive typing without a click in a text field first.
    var takeKeyboard: () -> Void = {}

    init() {
        timers.onRing = { [weak self] t in
            guard let self else { return }
            if let id = t.todoID { self.todos.credit(id, t.length) }
            self.show(t.kind == .reminder ? t.name : "\(t.name) is done", .bounce, seconds: 6)
        }
    }
    /// `seconds` nil keeps the message until it is stopped.
    func show(_ text: String, _ style: Ticker.Style, seconds: Double?, speed: Double = 1) {
        let t = Ticker(text: text, style: style, until: seconds.map { Date().addingTimeInterval($0) } ?? .distantFuture, speed: speed)
        panel.ticker = t
        guard let seconds else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in if self?.panel.ticker == t { self?.panel.ticker = nil } }
    }
    func search() { open(.home); takeKeyboard(); panel.searchRequests += 1 }
    func open(_ t: Tool) { panel.showSettings = false; panel.tool = t }
    func focus(_ todo: Todo) {
        for t in timers.items where t.todoID == todo.id { timers.remove(t.id) }
        timers.add(NotchTimer(name: todo.title, kind: .countdown, length: Double(settings.p.focusMinutes) * 60, todoID: todo.id))
    }
    /// Starts the assistant on a task in a new terminal tab. The first time it asks which folder to work in.
    func hand(_ text: String, to tool: AgentSession.Tool) {
        guard let folder = settings.p.agentFolder, FileManager.default.fileExists(atPath: folder) else { chooseAgentFolder { [weak self] in self?.hand(text, to: tool) }; return }
        Task {
            if await !TerminalApp.open(TerminalCommand.start(tool, task: text, folder: folder)) { show("Allow Z Notch to control your terminal in Privacy & Security, Automation", .scroll, seconds: 12) }
        }
    }
    func chooseAgentFolder(_ then: @escaping @MainActor () -> Void = {}) {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Work here"; p.message = "Choose the folder where Claude and Copilot should start."
        if let f = settings.p.agentFolder { p.directoryURL = URL(fileURLWithPath: f) }
        panel.hold += 1; NSApp.activate(ignoringOtherApps: true); p.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        p.begin { [weak self] r in MainActor.assumeIsolated { guard let self else { return }; self.panel.hold = max(0, self.panel.hold - 1); if r == .OK, let u = p.url { self.settings.p.agentFolder = u.path; then() } } }
    }
    /// Asks for the clip of the video theme and switches to it.
    func chooseFilm() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]; p.prompt = "Use this video"; p.message = "Choose a video to play behind Z Notch."
        panel.hold += 1; NSApp.activate(ignoringOtherApps: true); p.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        p.begin { [weak self] r in MainActor.assumeIsolated { guard let self else { return }; self.panel.hold = max(0, self.panel.hold - 1); if r == .OK, let u = p.url { Task { if await Film.mine.use(u) { self.settings.p.theme = .film } } } } }
    }
    static let assistants: [AgentSession.Tool] = AgentSession.Tool.allCases.filter { CommandLineTool.find($0.rawValue.lowercased()) != nil }
}

extension View {
    @MainActor func inject(_ m: Model) -> some View {
        environmentObject(m.panel).environmentObject(m.settings).environmentObject(m.todos).environmentObject(m.notes).environmentObject(m.timers)
            .environmentObject(m.stats).environmentObject(m.calendar).environmentObject(m.media).environmentObject(m.sounds)
            .environmentObject(m.usage).environmentObject(m.shelf).environmentObject(m.plans).environmentObject(m.meetings).environmentObject(m.clipboard).environmentObject(m.screenTime)
            .environmentObject(m.weather).environmentObject(m.hud).environment(\.injectedModel, m)
    }
}
private struct ModelKey: EnvironmentKey { static let defaultValue: Model? = nil }
extension EnvironmentValues {
    /// Written by `inject`. SwiftUI reads a value before replacing it, so this one has to allow nil.
    fileprivate var injectedModel: Model? { get { self[ModelKey.self] } set { self[ModelKey.self] = newValue } }
    var model: Model { self[ModelKey.self]! }
}
