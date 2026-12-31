import Foundation
import ZNotchCore

/// How much is left of each AI plan. Z Notch asks the command-line tools you are already signed in to
/// and never reads their passwords or tokens. The questions cost no tokens.
@MainActor final class Plans: ObservableObject {
    enum Service: String, CaseIterable, Codable, Identifiable { case claude = "Claude", copilot = "Copilot"; var id: String { rawValue } }
    struct Reading: Codable, Equatable { var windows: [PlanWindow] = []; var checked: Date?; var problem: String?; var installed = true }

    @Published var readings: [Service: Reading] = Disk.load("plan-limits", [:])
    @Published var busy: Set<Service> = []

    /// Shows the last known numbers at once and refreshes them when they are older than three minutes.
    func refresh(force: Bool = false) {
        guard !Demo.on else { return }
        for s in Service.allCases where !busy.contains(s) {
            if !force, let c = readings[s]?.checked, Date().timeIntervalSince(c) < 180 { continue }
            busy.insert(s)
            Task {
                let result = await Task.detached(priority: .utility) { Result { try Self.ask(s) } }.value
                var r = readings[s] ?? Reading()
                r.checked = Date(); r.installed = true; r.problem = nil
                switch result {
                case .success(let w): r.windows = w
                case .failure(CommandLineTool.Failure.missing): r = Reading(checked: Date(), installed: false)
                case .failure(let e): r.problem = e.localizedDescription // the last good numbers stay, marked as old
                }
                readings[s] = r; busy.remove(s); Disk.save("plan-limits", readings)
            }
        }
    }

    nonisolated private static func ask(_ s: Service) throws -> [PlanWindow] {
        switch s {
        case .claude:
            // Project-only settings in an empty folder: none of your hooks, plugins or MCP servers start.
            let out = try CommandLineTool.run("claude", ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "project"])
            return try PlanLimits.claude(out, now: Date())
        case .copilot:
            return try PlanLimits.copilot(CommandLineTool.call("copilot", ["--headless", "--stdio", "--no-auto-update"], [("account.getQuota", [:])]))
        }
    }
}

enum CommandLineTool {
    enum Failure: LocalizedError {
        case missing(String), noAnswer(String), refused(String)
        var errorDescription: String? {
            switch self {
            case .missing(let n): "\(n) isn't installed."
            case .noAnswer(let n): "\(n) didn't answer. Open it once in Terminal and check you're signed in."
            case .refused(let m): m
            }
        }
    }

    /// Apps opened from Finder don't get the shell's PATH, so look where these tools are usually installed.
    static func find(_ name: String) -> URL? {
        let home = NSHomeDirectory(), fm = FileManager.default
        var folders = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.volta/bin", "\(home)/.bun/bin", "\(home)/.npm-global/bin"]
        for root in ["\(home)/.asdf/installs/nodejs", "\(home)/.nvm/versions/node", "\(home)/.local/share/mise/installs/node", "\(home)/.local/share/fnm/node-versions"] {
            let versions = ((try? fm.contentsOfDirectory(atPath: root)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            folders += versions.flatMap { ["\(root)/\($0)/bin", "\(root)/\($0)/installation/bin"] }
        }
        return folders.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }.first { fm.isExecutableFile(atPath: $0.path) }
    }

    private static func process(_ name: String, _ arguments: [String]) throws -> Process {
        guard let tool = find(name) else { throw Failure.missing(name) }
        let p = Process(), env = ProcessInfo.processInfo.environment
        p.executableURL = tool; p.arguments = arguments
        // A small, known environment. In particular no API keys, which would replace the plan login.
        p.environment = env.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG"].contains($0.key) }
            .merging(["PATH": "\(tool.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", "TERM": "dumb"]) { $1 }
        let empty = Disk.folder.appendingPathComponent("cli"); try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        p.currentDirectoryURL = empty; p.standardError = FileHandle.nullDevice
        return p
    }
    private static func limit(_ p: Process, _ seconds: Double) { DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { if p.isRunning { p.terminate() } } }

    static func run(_ name: String, _ arguments: [String]) throws -> String {
        let p = try process(name, arguments), out = Pipe()
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out
        try p.run(); limit(p, 30)
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        guard !data.isEmpty else { throw Failure.noAnswer(name) }
        return String(decoding: data, as: UTF8.self)
    }

    /// Sends JSON-RPC requests one after another and returns the last result.
    static func call(_ name: String, _ arguments: [String], _ requests: [(method: String, params: [String: Any]?)]) throws -> [String: Any] {
        let p = try process(name, arguments), input = Pipe(), output = Pipe()
        p.standardInput = input; p.standardOutput = output
        // Writing to a tool that has already quit must be an error, not a signal that ends Z Notch.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try p.run(); limit(p, 25)
        defer { if p.isRunning { p.terminate() } }
        func send(_ o: [String: Any]) throws {
            let body = try JSONSerialization.data(withJSONObject: o)
            let packet = Data("Content-Length: \(body.count)\r\n\r\n".utf8) + body
            do { try input.fileHandleForWriting.write(contentsOf: packet) } catch { throw Failure.noAnswer(name) }
        }
        var buffer = Data()
        func more() throws { let d = output.fileHandleForReading.availableData; if d.isEmpty { throw Failure.noAnswer(name) }; buffer.append(d) }
        func message() throws -> Data {
            let mark = Data("\r\n\r\n".utf8)
            while true {
                if let r = buffer.range(of: mark) {
                    let head = buffer[buffer.startIndex..<r.lowerBound]
                    let length = String(decoding: head, as: UTF8.self).lowercased().split(separator: "\r\n").first { $0.hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                    buffer.removeSubrange(buffer.startIndex..<r.upperBound)
                    while buffer.count < length { try more() }
                    let m = Data(buffer.prefix(length)); buffer.removeFirst(length); return m
                }
                try more()
            }
        }
        var answer: [String: Any] = [:]
        for (i, r) in requests.enumerated() {
            var o: [String: Any] = ["jsonrpc": "2.0", "id": i + 1, "method": r.method]; if let q = r.params { o["params"] = q }
            try send(o)
            while true {
                guard let m = try JSONSerialization.jsonObject(with: message()) as? [String: Any], m["method"] == nil, (m["id"] as? NSNumber)?.intValue == i + 1 else { continue }
                if let e = m["error"] as? [String: Any] { throw Failure.refused("\(name.capitalized): \(e["message"] as? String ?? "no details")") }
                answer = m["result"] as? [String: Any] ?? [:]; break
            }
        }
        return answer
    }
}
