import Foundation

/// USD per million tokens. Source: platform.claude.com pricing page, read 2026-12-30. Edit here when prices change.
public struct ModelPrice {
    let input, write5m, write1h, read, output: Double

    static let table: [String: ModelPrice] = {
        func p(_ i: Double, _ o: Double, read: Double = 0.1) -> ModelPrice {
            ModelPrice(input: i, write5m: i * 1.25, write1h: i * 2, read: i * read, output: o)
        }
        return [
            "claude-fable-5-2": p(8, 40, read: 0.025), "claude-fable-5-1": p(10, 50, read: 0.025), "claude-fable-5": p(10, 50),
            "claude-opus-5-6": p(4, 20, read: 0.05), "claude-opus-5-5": p(4, 20, read: 0.05), "claude-opus-5": p(5, 25),
            "claude-opus-4-8": p(5, 25), "claude-opus-4-7": p(5, 25), "claude-opus-4-6": p(5, 25), "claude-opus-4-5": p(5, 25),
            "claude-opus-4-1": p(15, 75), "claude-opus-4": p(15, 75),
            "claude-sonnet-5-6": p(2, 10, read: 0.05), "claude-sonnet-5-5": p(2, 10, read: 0.05), "claude-sonnet-5": p(2, 10),
            "claude-sonnet-4-6": p(3, 15), "claude-sonnet-4-5": p(3, 15), "claude-sonnet-4": p(3, 15),
            "claude-haiku-5-5": p(0.1, 0.5), "claude-haiku-4-5": p(1, 5),
        ]
    }()

    /// Exact id, or the id plus a date such as "-20251001". Unknown models get no price instead of a guess.
    static func find(_ model: String) -> ModelPrice? {
        if let hit = table[model] { return hit }
        guard let dash = model.lastIndex(of: "-") else { return nil }
        let tail = model[model.index(after: dash)...]
        return tail.count == 8 && tail.allSatisfy(\.isNumber) ? table[String(model[..<dash])] : nil
    }
}

public struct UsageEvent: Equatable {
    public enum Kind: Equatable { case reply, prompt, tool }
    /// Stable across resumed sessions, which copy earlier messages into a new file.
    public var id: String
    public var kind: Kind
    public var time: Date
    public var model = ""
    public var input = 0, output = 0, cacheRead = 0, cacheWrite = 0
    public var cost: Double?
    /// AI credits, for Copilot.
    public var credits = 0.0
    public var tokens: Int { input + output + cacheRead + cacheWrite }

    public init(id: String, kind: Kind, time: Date, model: String = "") {
        self.id = id; self.kind = kind; self.time = time; self.model = model
    }
}

public struct UsageSummary {
    public var tokens = 0, input = 0, output = 0, cacheRead = 0, cacheWrite = 0
    public var prompts = 0, tools = 0, cost = 0.0, credits = 0.0, unpricedReplies = 0
    public var models: [(name: String, tokens: Int)] = []

    public init(_ events: some Sequence<UsageEvent>) {
        var perModel: [String: Int] = [:]
        for e in events {
            switch e.kind {
            case .prompt: prompts += 1
            case .tool: tools += 1
            case .reply:
                input += e.input; output += e.output; cacheRead += e.cacheRead; cacheWrite += e.cacheWrite
                tokens += e.tokens; credits += e.credits
                perModel[e.model, default: 0] += e.tokens
                if let c = e.cost { cost += c } else { unpricedReplies += 1 }
            }
        }
        models = perModel.map { ($0.key, $0.value) }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }
    }
}

public enum UsageParser {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    private static func lines(_ data: Data, containing needles: [String], _ body: ([String: Any]) -> Void) {
        let needles = needles.map { Data($0.utf8) }
        for line in data.split(separator: 10) where needles.contains(where: { line.range(of: $0) != nil }) {
            autoreleasepool {
                if let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] { body(object) }
            }
        }
    }

    // MARK: Claude Code (~/.claude/projects/**/*.jsonl)

    public static func claude(_ data: Data) -> [UsageEvent] {
        var replies: [String: UsageEvent] = [:]
        var others: [String: UsageEvent] = [:]
        lines(data, containing: [#""type":"assistant""#, #""type":"user""#]) { d in
            guard let time = (d["timestamp"] as? String).flatMap(iso.date(from:)),
                  let message = d["message"] as? [String: Any] else { return }
            if d["type"] as? String == "assistant" {
                let model = message["model"] as? String ?? "unknown"
                guard model != "<synthetic>", let usage = message["usage"] as? [String: Any] else { return }
                // One reply spans several lines (one per content block) that repeat the same usage.
                let id = message["id"] as? String ?? d["uuid"] as? String ?? UUID().uuidString
                replies[id] = reply(id: id, time: replies[id]?.time ?? time, model: model, usage: usage)
                for block in message["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "tool_use" {
                    guard let toolID = block["id"] as? String else { continue }
                    others[toolID] = UsageEvent(id: toolID, kind: .tool, time: time)
                }
            } else if d["type"] as? String == "user", d["isMeta"] as? Bool != true, d["isSidechain"] as? Bool != true,
                      let id = d["uuid"] as? String {
                let blocks = message["content"] as? [[String: Any]]
                let typed = message["content"] is String
                    || (blocks?.contains { $0["type"] as? String == "text" } == true
                        && blocks?.contains { $0["type"] as? String == "tool_result" } != true)
                if typed { others[id] = UsageEvent(id: id, kind: .prompt, time: time) }
            }
        }
        return Array(replies.values) + Array(others.values)
    }

    private static func reply(id: String, time: Date, model: String, usage: [String: Any]) -> UsageEvent {
        func n(_ key: String, _ from: [String: Any]) -> Int { (from[key] as? NSNumber)?.intValue ?? 0 }
        var e = UsageEvent(id: id, kind: .reply, time: time, model: model)
        e.input = n("input_tokens", usage); e.output = n("output_tokens", usage)
        e.cacheRead = n("cache_read_input_tokens", usage); e.cacheWrite = n("cache_creation_input_tokens", usage)
        if let price = ModelPrice.find(model) {
            let long = n("ephemeral_1h_input_tokens", usage["cache_creation"] as? [String: Any] ?? [:])
            var cost = Double(e.input) * price.input + Double(e.output) * price.output + Double(e.cacheRead) * price.read
                + Double(max(0, e.cacheWrite - long)) * price.write5m + Double(long) * price.write1h
            // Haiku 5.5 costs five times as much when the prompt is over 100,000 tokens.
            if model.hasPrefix("claude-haiku-5-5"), e.input + e.cacheRead + e.cacheWrite > 100_000 { cost *= 5 }
            if usage["speed"] as? String == "fast" { cost *= 2 }
            if usage["inference_geo"] as? String == "us" { cost *= 1.1 }
            e.cost = cost / 1_000_000
        }
        return e
    }

    // MARK: Copilot CLI (~/.copilot/session-state/*/events.jsonl)

    public static func copilot(_ data: Data) -> [UsageEvent] {
        var events: [UsageEvent] = []
        lines(data, containing: [#""type":"session.usage_record""#, #""type":"user.message""#, #""type":"tool.execution_start""#]) { d in
            guard let time = (d["timestamp"] as? String).flatMap(iso.date(from:)), let id = d["id"] as? String, let body = d["data"] as? [String: Any] else { return }
            switch d["type"] as? String {
            case "user.message": events.append(UsageEvent(id: id, kind: .prompt, time: time))
            case "tool.execution_start": events.append(UsageEvent(id: body["toolCallId"] as? String ?? id, kind: .tool, time: time))
            case "session.usage_record":
                guard let u = body["usage"] as? [String: Any] else { return }
                func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
                var e = UsageEvent(id: (u["accounting"] as? [String: Any])?["usageId"] as? String ?? id, kind: .reply, time: time, model: u["model"] as? String ?? "unknown")
                e.output = n("outputTokens"); e.cacheRead = n("cacheReadTokens"); e.cacheWrite = n("cacheWriteTokens")
                e.input = max(0, n("inputTokens") - e.cacheRead - e.cacheWrite) // Copilot counts cached tokens as input too
                e.credits = ((u["copilotUsage"] as? [String: Any])?["totalNanoAiu"] as? NSNumber)?.doubleValue ?? 0
                e.credits /= 1e9
                events.append(e)
            default: break
            }
        }
        return events
    }

    /// Roughly how many tokens the remaining credits buy, at the mix of models and cached text you used lately.
    /// Copilot itself only counts credits. Nil until there is enough history to say.
    public static func tokensLeft(credits: Double, history: [UsageEvent]) -> Int? {
        let used = history.reduce(into: (credits: 0.0, tokens: 0)) { if $1.credits > 0 { $0.credits += $1.credits; $0.tokens += $1.tokens } }
        guard used.credits >= 20, credits >= 0 else { return nil }
        return Int(credits * Double(used.tokens) / used.credits)
    }
}
