import Foundation

public enum Format {
    /// 65 -> "1:05", 3700 -> "1:01:40"
    public static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// 5400 -> "1h 30m"
    public static func duration(_ seconds: TimeInterval) -> String {
        let m = Int(seconds / 60)
        if m < 1 { return seconds > 0 ? "<1m" : "0m" }
        return m >= 60 ? (m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m") : "\(m)m"
    }

    public static func compact(_ n: Int) -> String {
        let v = Double(n)
        switch n {
        case 1_000_000_000...: return String(format: "%.2fB", v / 1e9)
        case 1_000_000...: return String(format: "%.1fM", v / 1e6)
        case 1_000...: return String(format: "%.1fK", v / 1e3)
        default: return "\(n)"
        }
    }

    public static func number(_ v: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.usesSignificantDigits = true
        f.maximumSignificantDigits = abs(v) >= 1e6 ? 10 : 6
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        bytesPerSecond >= 1e6 ? String(format: "%.1f MB/s", bytesPerSecond / 1e6)
                              : String(format: "%.0f KB/s", bytesPerSecond / 1e3)
    }
}
