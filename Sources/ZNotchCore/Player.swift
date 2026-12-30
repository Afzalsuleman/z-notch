import Foundation

/// Where a song is. Players only report this now and then, so the time in between is worked out from the clock.
public struct Playhead: Equatable {
    public var position: Double, duration: Double, playing: Bool, at: Date
    public init(position: Double, duration: Double, playing: Bool, at: Date) { self.position = position; self.duration = duration; self.playing = playing; self.at = at }
    public func now(_ date: Date) -> Double { clamp(position + (playing ? max(0, date.timeIntervalSince(at)) : 0)) }
    public func clamp(_ p: Double) -> Double { min(max(0, p), max(0, duration)) }
}

/// The answer of Z Notch's player script: state, title, artist, album, position and length, split by the unit separator.
public struct PlayerReply: Equatable {
    public var title, artist, album: String, head: Playhead
    public init?(_ text: String, milliseconds: Bool = false, at: Date) {
        let f = text.trimmingCharacters(in: .newlines).components(separatedBy: "\u{1F}")
        guard f.count == 6, !f[1].isEmpty else { return nil }
        // AppleScript writes numbers with the decimal comma of the Mac's region.
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil } ?? 0 }
        title = f[1]; artist = f[2]; album = f[3]
        head = Playhead(position: number(f[4]), duration: number(f[5]) / (milliseconds ? 1000 : 1), playing: f[0] == "playing", at: at)
    }
}
