import Foundation

public enum Days {
    public static func key(_ date: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// The last `count` days ending on `end`, oldest first.
    public static func trailing(_ count: Int, ending end: Date, _ calendar: Calendar = .current) -> [Date] {
        (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: end)) }
    }

    /// Consecutive days ending today; yesterday still counts so a streak is not lost before you write.
    public static func streak(_ days: Set<String>, today: Date, _ calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: today)
        func back(_ d: Date) -> Date { calendar.date(byAdding: .day, value: -1, to: d)! }
        if !days.contains(key(day, calendar)) { day = back(day) }
        var n = 0
        while days.contains(key(day, calendar)) { n += 1; day = back(day) }
        return n
    }
}

/// Foreground seconds per app per day.
public struct ScreenLog: Codable, Equatable {
    public struct App: Codable, Equatable {
        public var name: String, category: String
        public init(name: String, category: String) { self.name = name; self.category = category }
    }
    public private(set) var days: [String: [String: Double]] = [:]
    public private(set) var apps: [String: App] = [:]
    public init() {}

    public mutating func add(_ seconds: Double, bundle: String, app: App, at date: Date) {
        apps[bundle] = app
        days[Days.key(date), default: [:]][bundle, default: 0] += seconds
    }
    public mutating func prune(keeping count: Int, now: Date) {
        let keep = Set(Days.trailing(count, ending: now).map { Days.key($0) })
        days = days.filter { keep.contains($0.key) }
    }
    public func total(on date: Date) -> Double { days[Days.key(date)]?.values.reduce(0, +) ?? 0 }

    public func byApp(_ dates: [Date]) -> [(bundle: String, app: App, seconds: Double)] {
        var sums: [String: Double] = [:]
        for d in dates { for (b, s) in days[Days.key(d)] ?? [:] { sums[b, default: 0] += s } }
        return sums.map { ($0.key, apps[$0.key] ?? App(name: $0.key, category: "Other"), $0.value) }
            .sorted { ($0.seconds, $1.bundle) > ($1.seconds, $0.bundle) }
    }
    public func byCategory(_ dates: [Date]) -> [(category: String, seconds: Double)] {
        Dictionary(byApp(dates).map { ($0.app.category, $0.seconds) }, uniquingKeysWith: +)
            .map { ($0.key, $0.value) }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }
    }

    /// "public.app-category.developer-tools" -> "Developer Tools"
    public static func category(fromUTI uti: String?) -> String {
        guard let last = uti?.split(separator: ".").last else { return "Other" }
        if last.hasSuffix("games") { return "Games" }
        return last.split(separator: "-").map(\.capitalized).joined(separator: " ")
    }
}
