import Foundation
import ZNotchCore

/// Reads the logs Claude Code and Copilot already keep on this Mac. Nothing is uploaded, and message text is never stored.
@MainActor final class Usage: ObservableObject {
    enum Source: String, CaseIterable { case claude = "Claude Code", copilot = "Copilot" }
    struct Report { var events: [UsageEvent] = [], found = false }
    @Published var reports: [Source: Report] = [:] { didSet { version += 1 } }
    @Published var loading = false
    private(set) var version = 0
    /// The tab you used last, and the week's totals for each, so opening AI usage again shows numbers at once.
    @Published var source = Source.claude
    var shown: [Source: DockUsage.Digest] = [:]
    private let reader = Reader()
    private var last = Date.distantPast

    func refresh() async {
        guard !Demo.on else { return }
        guard !loading, Date().timeIntervalSince(last) > 20 else { return }
        loading = true
        reports = await reader.read(); last = Date(); loading = false
    }
    /// An estimate for the credits that are left, from the last 30 days.
    func copilotTokens(_ w: PlanWindow?) -> Int? {
        guard let w, let total = w.total, let used = w.used else { return nil }
        let from = Date().addingTimeInterval(-30 * 86400)
        return UsageParser.tokensLeft(credits: max(0, total - used), history: (reports[.copilot]?.events ?? []).filter { $0.time > from })
    }

    private actor Reader {
        struct Parsed { var stamp: Date, size: Int, events: [UsageEvent] }
        private var cache: [String: Parsed] = [:]

        func read() -> [Source: Report] {
            let home = FileManager.default.homeDirectoryForCurrentUser
            return [.claude: scan(home.appendingPathComponent(".claude/projects"), UsageParser.claude),
                    .copilot: scan(home.appendingPathComponent(".copilot/session-state"), UsageParser.copilot)]
        }
        private func scan(_ root: URL, _ parse: (Data) -> [UsageEvent]) -> Report {
            var r = Report()
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
            guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys)) else { return r }
            let oldest = Date().addingTimeInterval(-366 * 86400)
            var replies: [String: UsageEvent] = [:]
            for case let url as URL in walk where url.pathExtension == "jsonl" {
                guard let v = try? url.resourceValues(forKeys: keys), let stamp = v.contentModificationDate, let size = v.fileSize, stamp > oldest else { continue }
                r.found = true
                let hit: Parsed
                // Unchanged files are not read again.
                if let c = cache[url.path], c.stamp == stamp, c.size == size { hit = c } else {
                    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
                    hit = Parsed(stamp: stamp, size: size, events: autoreleasepool { parse(data) })
                    cache[url.path] = hit
                }
                for e in hit.events { replies[e.id] = e }
            }
            r.events = replies.values.sorted { $0.time < $1.time }
            return r
        }
    }
}
