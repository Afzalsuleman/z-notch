import Foundation

public struct Meeting: Equatable, Identifiable {
    public var id: String, title: String, start: Date, end: Date, link: URL?, calendar: String
    public init(id: String, title: String, start: Date, end: Date, link: URL? = nil, calendar: String = "") {
        self.id = id; self.title = title; self.start = start; self.end = end; self.link = link; self.calendar = calendar
    }
}

/// Decides when a meeting gets a flag. Holds what has been announced, so each lead time fires once.
public struct MeetingAlerts {
    public struct Alert: Equatable {
        public var meeting: Meeting, lead: Int
        public init(meeting: Meeting, lead: Int) { self.meeting = meeting; self.lead = lead }
    }
    private var fired: [String: Date] = [:]
    public init() {}

    /// - Parameter leads: minutes before the start, 0 for the start itself.
    public mutating func due(_ meetings: [Meeting], leads: Set<Int>, now: Date) -> [Alert] {
        fired = fired.filter { $0.value > now.addingTimeInterval(-86400) }
        return meetings.sorted { $0.start < $1.start }.compactMap { m in
            let left = m.start.timeIntervalSince(now)
            // Up to a minute late still counts (the Mac was busy); after that it is old news.
            guard left > -60, let lead = leads.sorted().first(where: { left <= Double($0) * 60 }) else { return nil }
            // The start time is part of the key: a moved meeting is announced again.
            func key(_ l: Int) -> String { "\(m.id)|\(Int(m.start.timeIntervalSince1970))|\(l)" }
            guard fired[key(lead)] == nil else { return nil }
            for l in leads where l >= lead { fired[key(l)] = now }
            return Alert(meeting: m, lead: lead)
        }
    }

    /// The first video-call link in an event's fields. Only known services, only https.
    public static func link(in fields: [String?]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "webex.com", "whereby.com", "chime.aws"]
        guard let find = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in fields.compactMap({ $0 }) {
            for m in find.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let u = m.url, u.scheme?.lowercased() == "https", let h = u.host?.lowercased(), hosts.contains(where: { h == $0 || h.hasSuffix("." + $0) }) { return u }
            }
        }
        return nil
    }
}

/// Z Notch's own alert: short synthesised bird chirps, one more for each step closer.
public enum Chirp {
    public static func samples(count: Int, rate: Double = 44100) -> [Float] {
        let note = 0.13, gap = 0.09
        var out = [Float](repeating: 0, count: Int(rate * (Double(max(1, count)) * (note * 2 + gap) + 0.05)))
        for c in 0..<max(1, count) {
            for (part, range) in [(2300.0, 3500.0), (3100.0, 2500.0)].enumerated() {
                var phase = 0.0
                let start = Int(rate * (Double(c) * (note * 2 + gap) + Double(part) * note)), n = Int(rate * note)
                for i in 0..<n where start + i < out.count {
                    let x = Double(i) / Double(n)
                    phase += 2 * .pi * (range.0 + (range.1 - range.0) * x + 60 * sin(x * 40)) / rate
                    out[start + i] = Float((sin(phase) + 0.25 * sin(phase * 2)) * pow(sin(.pi * x), 1.5) * 0.35)
                }
            }
        }
        return out
    }
    /// Two soft wooden notes going up, unlike the meeting chirp: an assistant is waiting.
    public static func knock() -> Data {
        let rate = 44100.0; var out = [Float](repeating: 0, count: Int(rate * 0.75))
        for (note, start) in [(587.3, 0.0), (880.0, 0.16)] {
            for i in 0..<Int(rate * 0.5) {
                let t = Double(i) / rate, k = Int(start * rate) + i; guard k < out.count else { break }
                out[k] += Float((sin(2 * .pi * note * t) + 0.35 * sin(2 * .pi * note * 4 * t) * exp(-t * 30)) * exp(-t * 9) * min(1, t * 400) * 0.4)
            }
        }
        return wav(out)
    }
    public static func wav(count: Int) -> Data { wav(samples(count: count)) }
    /// 16-bit mono WAV.
    static func wav(_ s: [Float]) -> Data {
        let rate: UInt32 = 44100
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(Data("RIFF".utf8)); put(UInt32(36 + s.count * 2)); d.append(Data("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(rate); put(rate * 2); put(UInt16(2)); put(UInt16(16))
        d.append(Data("data".utf8)); put(UInt32(s.count * 2)); s.forEach { put(Int16(max(-1, min(1, $0)) * 32767)) }
        return d
    }
}
