import AppKit
import ZNotchCore

/// Notices when Claude Code or Copilot is waiting for you in a terminal. It reads the status files both tools already keep, so nothing about them is changed.
@MainActor final class Agents: ObservableObject {
    private let settings: Settings, panel: PanelState, watcher: Watcher
    private var tick: Timer?, reading = false, hide: DispatchWorkItem?, sound: NSSound?
    /// Questions already announced or waved away, by session and time.
    private var told: Set<String> = [], dismissed: Set<String> = []
    /// Whether you are looking at that terminal right now. Replaced in tests.
    var watching: (AgentSession) async -> Bool = { await TerminalApp.isInFront(pid: $0.pid) }

    init(_ s: Settings, _ p: PanelState, home: URL = FileManager.default.homeDirectoryForCurrentUser, anyProcess: Bool = false) { settings = s; panel = p; watcher = Watcher(home, anyProcess) }
    func start() {
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        tick?.tolerance = 0.3; check()
    }
    func check() {
        guard settings.p.agentAlerts else { if !panel.calls.isEmpty { panel.calls = [] }; return }
        guard !reading else { return }
        reading = true
        Task { let list = await watcher.waiting(); await update(list, now: Date()); reading = false }
    }
    private func key(_ s: AgentSession) -> String { "\(s.id)|\(Int(s.since.timeIntervalSince1970 * 1000))" }

    func update(_ list: [AgentSession], now: Date) async {
        let keys = Set(list.map(key)); told.formIntersection(keys); dismissed.formIntersection(keys)
        var fresh = false
        // Requests that are approved automatically are open for a moment only.
        for s in list where !told.contains(key(s)) && now.timeIntervalSince(s.since) > 0.6 {
            // If that terminal is in front of you, you get five seconds to answer in peace.
            if now.timeIntervalSince(s.since) < 5, await watching(s) { continue }
            told.insert(key(s)); fresh = true
        }
        let calls = list.filter { told.contains(key($0)) && !dismissed.contains(key($0)) }.sorted { $0.since > $1.since }
        if panel.calls != calls { panel.calls = calls }
        if calls.isEmpty, panel.callOpen { panel.callOpen = false }
        if fresh, !calls.isEmpty { announce() }
    }
    private func announce() {
        panel.callOpen = true; ring()
        hide?.cancel()
        // After a while it folds into a small mark beside the notch, which stays until you answer.
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.panel.callOpen = false } }
        hide = w; DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: w)
    }
    private func ring() { guard settings.p.agentSound else { return }; sound = sound ?? NSSound(data: Chirp.knock()); sound?.stop(); sound?.play() }
    func dismiss(_ s: AgentSession) { dismissed.insert(key(s)); panel.calls.removeAll { $0 == s }; if panel.calls.isEmpty { panel.callOpen = false } }
    /// Brings the exact terminal tab to the front.
    func jump(_ s: AgentSession) { dismiss(s); if s.id != "sample" { Task { await TerminalApp.show(pid: s.pid) } } }
    func preview() {
        let s = AgentSession(tool: .claude, id: "sample", pid: 0, folder: "/sample-project", need: .permission, since: Date())
        panel.calls = [s]; announce()
    }

    /// Reads both tools' files away from the main thread, and only what changed.
    private actor Watcher {
        private let claude: URL, copilot: URL, anyProcess: Bool
        private var states: [String: (Date, AgentSession?)] = [:], logs: [String: (offset: UInt64, log: CopilotLog)] = [:], open: [(URL, Int32)] = [], scanned = Date.distantPast
        init(_ home: URL, _ any: Bool) { claude = home.appendingPathComponent(".claude/sessions"); copilot = home.appendingPathComponent(".copilot/session-state"); anyProcess = any }

        func waiting() -> [AgentSession] { (readClaude() + readCopilot()).filter { $0.need != nil && (anyProcess || TerminalApp.tty($0.pid) != nil) } }
        private func files(_ u: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] }
        private func alive(_ pid: Int32) -> Bool { pid > 0 && kill(pid, 0) == 0 }

        private func readClaude() -> [AgentSession] {
            var kept: [String: (Date, AgentSession?)] = [:]
            for f in files(claude) where f.pathExtension == "json" {
                guard let at = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date else { continue }
                if let old = states[f.path], old.0 == at { kept[f.path] = old } else { kept[f.path] = (at, (try? Data(contentsOf: f)).flatMap(AgentSession.claude)) }
            }
            states = kept
            return kept.values.compactMap(\.1).filter { alive($0.pid) }
        }
        private func readCopilot() -> [AgentSession] {
            // A folder is in use while it holds a lock named after the process. New sessions are looked for every few seconds.
            if Date().timeIntervalSince(scanned) > 3 {
                scanned = Date()
                open = files(copilot).compactMap { d in files(d).lazy.compactMap { f -> Int32? in let p = f.lastPathComponent.split(separator: "."); return p.count == 3 && p[0] == "inuse" && p[2] == "lock" ? Int32(p[1]) : nil }.first(where: alive).map { (d, $0) } }
                let live = Set(open.map(\.0.path)); logs = logs.filter { live.contains($0.key) }
            }
            return open.filter { alive($0.1) }.compactMap { d, pid in
                guard let h = try? FileHandle(forReadingFrom: d.appendingPathComponent("events.jsonl")) else { return nil }
                defer { try? h.close() }
                let size = (try? h.seekToEnd()) ?? 0
                // The end of a long log is enough to know what is open now.
                var state = logs[d.path] ?? (size > 400_000 ? size - 400_000 : 0, CopilotLog())
                if size < state.offset { state = (0, CopilotLog()) }
                if size > state.offset { try? h.seek(toOffset: state.offset); let new = (try? h.readToEnd()) ?? Data(); state.log.feed(new); state.offset += UInt64(new.count) }
                logs[d.path] = state
                guard let w = state.log.waiting else { return nil }
                let folder = (try? String(contentsOf: d.appendingPathComponent("workspace.yaml"), encoding: .utf8))?.split(separator: "\n").first { $0.hasPrefix("cwd: ") }.map { String($0.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")) }
                return AgentSession(tool: .copilot, id: d.lastPathComponent, pid: pid, folder: folder ?? "", need: w.need, since: w.since)
            }
        }
    }
}

/// Finds and controls the terminal a process runs in. iTerm and Terminal can show the exact tab; other apps are only brought to the front.
enum TerminalApp {
    static let iTerm = "com.googlecode.iterm2", terminal = "com.apple.Terminal"
    private static let queue = DispatchQueue(label: "perch.terminal", qos: .userInitiated)

    private static func info(_ pid: Int32) -> kinfo_proc? {
        var k = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        return sysctl(&mib, 4, &k, &size, nil, 0) == 0 && size > 0 ? k : nil
    }
    /// Such as "/dev/ttys003"; nil for processes outside a terminal.
    static func tty(_ pid: Int32) -> String? {
        guard let k = info(pid), k.kp_eproc.e_tdev != -1, let n = devname(k.kp_eproc.e_tdev, S_IFCHR) else { return nil }
        let s = String(cString: n); return s.hasPrefix("tty") ? "/dev/" + s : nil
    }
    /// The app at the top of the process's family tree.
    private static func app(_ pid: Int32) -> NSRunningApplication? {
        var p = pid
        for _ in 0..<20 where p > 1 {
            if let a = NSRunningApplication(processIdentifier: p), a.activationPolicy == .regular { return a }
            guard let k = info(p) else { break }; p = k.kp_eproc.e_ppid
        }
        // iTerm's helper can outlive the app that started it.
        return [iTerm, terminal].lazy.compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }.first
    }
    static func isInFront(pid: Int32) async -> Bool {
        guard let a = app(pid), a.isActive, let tty = tty(pid) else { return false }
        let ask = a.bundleIdentifier == iTerm ? "tty of current session of current window" : a.bundleIdentifier == terminal ? "tty of selected tab of front window" : nil
        guard let ask, case .success(let t) = await PlayerScript.run("tell application id \"\(a.bundleIdentifier!)\" to return \(ask)", on: queue) else { return false }
        return t.trimmingCharacters(in: .whitespacesAndNewlines) == tty
    }
    static func show(pid: Int32) async {
        guard let a = app(pid) else { return }
        if let tty = tty(pid), let s = a.bundleIdentifier == iTerm ? selectITerm : a.bundleIdentifier == terminal ? selectTerminal : nil { _ = await PlayerScript.run(s, [tty], on: queue) }
        // Also when the exact tab could not be chosen.
        await MainActor.run { _ = a.activate() }
    }
    /// Opens a new tab and types a command there.
    static func open(_ command: String) async -> Bool {
        func running(_ id: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }
        let has = NSWorkspace.shared.urlForApplication(withBundleIdentifier: iTerm) != nil
        let r = await PlayerScript.run(has && (running(iTerm) || !running(terminal)) ? openITerm : openTerminal, [command], on: queue)
        if case .success = r { return true }; return false
    }
    static let selectITerm = """
        on run argv
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is (item 1 of argv) then
                                select w
                                select t
                                select s
                                activate
                                return "found"
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
        end run
        """
    static let selectTerminal = """
        on run argv
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is (item 1 of argv) then
                            set selected of t to true
                            set index of w to 1
                            activate
                            return "found"
                        end if
                    end repeat
                end repeat
            end tell
        end run
        """
    static let openITerm = """
        on run argv
            tell application id "com.googlecode.iterm2"
                activate
                if (count of windows) is 0 then
                    create window with default profile
                else
                    tell current window to create tab with default profile
                end if
                tell current session of current window to write text (item 1 of argv)
            end tell
        end run
        """
    static let openTerminal = """
        on run argv
            tell application id "com.apple.Terminal"
                activate
                do script (item 1 of argv)
            end tell
        end run
        """
}
