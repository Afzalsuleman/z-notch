import Foundation

public struct NotchTimer: Codable, Identifiable, Equatable {
    public enum Kind: String, Codable, CaseIterable { case countdown, stopwatch, reminder }

    public var id = UUID()
    public var name: String
    public var kind: Kind
    /// Countdown length or reminder interval. Unused by stopwatches.
    public var length: TimeInterval
    /// Time counted before the current run started.
    public private(set) var banked: TimeInterval = 0
    public private(set) var startedAt: Date?
    public var hue: Int
    /// Set when this timer is a focus session on a to-do.
    public var todoID: UUID?

    public init(name: String, kind: Kind, length: TimeInterval = 0, hue: Int = 0, todoID: UUID? = nil) {
        self.name = name; self.kind = kind; self.length = length; self.hue = hue; self.todoID = todoID
    }

    public var isRunning: Bool { startedAt != nil }

    public func elapsed(at now: Date) -> TimeInterval {
        banked + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
    public func remaining(at now: Date) -> TimeInterval { max(0, length - elapsed(at: now)) }
    /// What the face of the timer shows.
    public func display(at now: Date) -> TimeInterval {
        kind == .stopwatch ? elapsed(at: now).rounded(.down) : remaining(at: now)
    }
    public func progress(at now: Date) -> Double {
        kind == .stopwatch || length <= 0 ? 0 : min(1, elapsed(at: now) / length)
    }
    public func isDue(at now: Date) -> Bool { kind != .stopwatch && isRunning && elapsed(at: now) >= length }

    public mutating func start(at now: Date) { if startedAt == nil { startedAt = now } }
    public mutating func pause(at now: Date) { banked = elapsed(at: now); startedAt = nil }
    public mutating func reset() { banked = 0; startedAt = nil }

    /// Called when due: reminders begin their next interval, countdowns stop at zero.
    /// Several missed intervals (the Mac slept) collapse into one.
    public mutating func ring(at now: Date) {
        guard isDue(at: now) else { return }
        if kind == .reminder, length > 0 {
            banked = elapsed(at: now).truncatingRemainder(dividingBy: length)
            startedAt = now
        } else {
            banked = length
            startedAt = nil
        }
    }
}
