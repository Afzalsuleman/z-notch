import Foundation

/// A Claude Code or Copilot session running in a terminal.
public struct AgentSession: Equatable, Identifiable {
    public enum Tool: String, Codable, CaseIterable { case claude = "Claude", copilot = "Copilot" }
    /// What it is waiting for you to do.
    public enum Need: Equatable {
        case permission, answer
        public var text: String { self == .permission ? "Asks for permission" : "Has a question for you" }
    }
    public var tool: Tool, id: String, pid: Int32, folder: String, need: Need?, since: Date
    public init(tool: Tool, id: String, pid: Int32, folder: String, need: Need?, since: Date) { self.tool = tool; self.id = id; self.pid = pid; self.folder = folder; self.need = need; self.since = since }
    public var folderName: String { folder.isEmpty ? "" : URL(fileURLWithPath: folder).lastPathComponent }

    /// The status file Claude Code keeps for each open session (~/.claude/sessions/<pid>.json).
    public static func claude(_ data: Data) -> AgentSession? {
        guard let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let pid = (d["pid"] as? NSNumber)?.int32Value, let id = d["sessionId"] as? String else { return nil }
        let waiting = d["status"] as? String == "waiting", why = d["waitingFor"] as? String ?? ""
        let since = ((d["statusUpdatedAt"] as? NSNumber)?.doubleValue).map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date()
        return AgentSession(tool: .claude, id: id, pid: pid, folder: d["cwd"] as? String ?? "", need: !waiting ? nil : why.contains("permission") ? .permission : .answer, since: since)
    }
}

/// Follows a Copilot session's event log and remembers which questions are still open.
public struct CopilotLog {
    private var open: [String: (need: AgentSession.Need, since: Date)] = [:], rest = Data()
    public init() {}
    /// The oldest open question.
    public var waiting: (need: AgentSession.Need, since: Date)? { open.values.min { $0.since < $1.since } }

    /// Takes the next piece of the file; a half-written last line is kept for the next call.
    public mutating func feed(_ data: Data) {
        rest.append(data)
        guard let end = rest.lastIndex(of: 10) else { return }
        let lines = rest[rest.startIndex...end].split(separator: 10); rest = Data(rest[(end + 1)...])
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for line in lines {
            guard let e = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], let type = e["type"] as? String else { continue }
            let d = e["data"] as? [String: Any] ?? [:], at = (e["timestamp"] as? String).flatMap(iso.date(from:)) ?? Date()
            switch type {
            case "permission.requested": if let id = d["requestId"] as? String { open["p" + id] = (.permission, at) }
            case "permission.completed": if let id = d["requestId"] as? String { open["p" + id] = nil }
            case "tool.execution_start" where ["ask_user", "exit_plan_mode"].contains(d["toolName"] as? String ?? ""): if let id = d["toolCallId"] as? String { open["t" + id] = (.answer, at) }
            case "tool.execution_complete": if let id = d["toolCallId"] as? String { open["t" + id] = nil }
            case "abort", "user.message", "session.start", "session.resume", "session.shutdown": open = [:]
            default: break
            }
        }
    }
}

/// The line typed into a new terminal tab to start an assistant on a task.
public enum TerminalCommand {
    public static func start(_ tool: AgentSession.Tool, task: String, folder: String) -> String {
        // No control characters: a line break would run the rest as a command of its own.
        var text = String(String.UnicodeScalarView(task.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : $0 })).trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("-") { text = " " + text } // otherwise it would be read as an option
        return "cd \(quote(folder)) && \(tool == .claude ? "claude" : "copilot -i") \(quote(text))"
    }
    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
