import Foundation

/// One allowance window of a plan, such as "5-hour session" or "AI credits".
public struct PlanWindow: Codable, Equatable, Identifiable {
    public var name: String
    public var usedPercent: Double
    /// Filled in for plans counted in credits.
    public var used: Double?, total: Double?
    public var resetsAt: Date?
    public var id: String { name }
    public init(name: String, usedPercent: Double, used: Double? = nil, total: Double? = nil, resetsAt: Date? = nil) {
        self.name = name; self.usedPercent = usedPercent; self.used = used; self.total = total; self.resetsAt = resetsAt
    }
    /// A window whose reset time has passed is full again.
    public func leftPercent(at now: Date) -> Double {
        if let r = resetsAt, r <= now { return 100 }
        return min(100, max(0, 100 - usedPercent))
    }
}

public enum PlanLimits {
    public enum Problem: LocalizedError, Equatable {
        case apiKey, unreadable
        public var errorDescription: String? {
            switch self {
            case .apiKey: "Signed in with an API key, which has no plan limit."
            case .unreadable: "The answer wasn't in a form Z Notch knows. An update may have changed it."
            }
        }
    }

    /// Output of `claude -p /usage --output-format json`.
    public static func claude(_ output: String, now: Date) throws -> [PlanWindow] {
        let text = output.split(separator: "\n").lazy.filter { $0.hasPrefix("{") }
            .compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])?["result"] as? String }.first ?? output
        let line = #/^Current (?<name>[^:]+): (?<used>[0-9.]+)% used(?<rest>.*)$/#
        let found = text.split(separator: "\n").compactMap { l -> PlanWindow? in
            guard let m = l.wholeMatch(of: line), let used = Double(m.used) else { return nil }
            let raw = String(m.name)
            let name = raw == "session" ? "5-hour session" : raw == "week (all models)" ? "This week" : raw.prefix(1).uppercased() + raw.dropFirst()
            let reset = m.rest.range(of: "resets ").flatMap { claudeReset(String(m.rest[$0.upperBound...]), now: now) }
            return PlanWindow(name: name, usedPercent: used, resetsAt: reset)
        }
        if found.isEmpty { throw text.contains("Estimated cost") || text.contains("Total cost") ? Problem.apiKey : Problem.unreadable }
        return found
    }

    /// "Dec 30 at 5:50pm (Asia/Calcutta)" or "Jan 1, 2027 at 5am (Asia/Calcutta)"
    static func claudeReset(_ text: String, now: Date) -> Date? {
        guard let m = text.firstMatch(of: #/(?<month>[A-Z][a-z]{2}) (?<day>\d{1,2})(?:, (?<year>\d{4}))? at (?<hour>\d{1,2})(?::(?<minute>\d{2}))?(?<half>am|pm)(?: \((?<zone>[^)]+)\))?/#),
              let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].firstIndex(of: String(m.month)),
              let hour = Int(m.hour), (1...12).contains(hour) else { return nil }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = m.zone.flatMap { TimeZone(identifier: String($0)) } ?? .current
        let year = m.year.flatMap { Int($0) } ?? c.component(.year, from: now)
        func date(_ y: Int) -> Date? {
            c.date(from: DateComponents(year: y, month: month + 1, day: Int(m.day), hour: hour % 12 + (m.half == "pm" ? 12 : 0), minute: m.minute.flatMap { Int($0) } ?? 0))
        }
        // Without a year, a date far in the past means the reset is after New Year.
        if m.year == nil, let d = date(year), d < now.addingTimeInterval(-30 * 86400) { return date(year + 1) }
        return date(year)
    }

    /// Result of the Copilot CLI's `account.getQuota`.
    public static func copilot(_ result: [String: Any]) throws -> [PlanWindow] {
        guard let all = result["quotaSnapshots"] as? [String: [String: Any]] else { throw Problem.unreadable }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let found = all.sorted { $0.key < $1.key }.compactMap { key, q -> PlanWindow? in
            guard q["isUnlimitedEntitlement"] as? Bool != true, let total = (q["entitlementRequests"] as? NSNumber)?.doubleValue, total > 0 else { return nil }
            let used = (q["usedRequests"] as? NSNumber)?.doubleValue ?? 0
            let left = (q["remainingPercentage"] as? NSNumber)?.doubleValue ?? (1 - used / total) * 100
            let name = key == "premium_interactions" ? (q["tokenBasedBilling"] as? Bool == true ? "AI credits" : "Premium requests") : key.capitalized
            let reset = (q["resetDate"] as? String).flatMap { iso.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
            return PlanWindow(name: name, usedPercent: 100 - left, used: used, total: total, resetsAt: reset)
        }
        if found.isEmpty { throw Problem.unreadable }
        return found
    }
}
