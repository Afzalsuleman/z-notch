import AppKit
import ZNotchCore

/// Watches the calendar and raises a flag at the notch before each meeting.
@MainActor final class Meetings: ObservableObject {
    @Published var next: Meeting?
    private var upcoming: [Meeting] = [], alerts = MeetingAlerts(), queue: [MeetingAlerts.Alert] = [], tick: Timer?, read = Date.distantPast, hide: DispatchWorkItem?
    private var sounds: [Int: NSSound] = [:]
    /// A made-up meeting that goes through the real alerts, never into the calendar.
    @Published private(set) var trial: Meeting?
    private let calendar: CalendarStore, settings: Settings, panel: PanelState

    init(_ c: CalendarStore, _ s: Settings, _ p: PanelState) { calendar = c; settings = s; panel = p }
    func start() {
        tick = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        tick?.tolerance = 0.5; check()
    }
    func check() {
        guard !Demo.on else { return }
        let now = Date()
        // Re-reading every 20 seconds picks up moved and new meetings in time for a flag.
        if now.timeIntervalSince(read) > 20 { 
            read = now
            if settings.isOn(.calendar) { calendar.upcoming(from: now) { [weak self] in self?.update($0, now: Date()) } } else { update([], now: now) }
        } else { update(upcoming, now: now) }
    }
    func update(_ real: [Meeting], now: Date) {
        upcoming = real
        if let t = trial, now.timeIntervalSince(t.start) > 60 { trial = nil }
        let list = real + (trial.map { [$0] } ?? [])
        let coming = list.filter { $0.start > now }.min { $0.start < $1.start }
        if next != coming { next = coming }
        let lead = Double(settings.p.meetingLeads.max() ?? 0) * 60
        let soon = coming.flatMap { $0.start.timeIntervalSince(now) <= lead ? $0 : nil }
        if panel.soon != soon { panel.soon = soon }
        // The spoken reminder comes at two minutes, whichever flags are chosen.
        let due = alerts.due(list, leads: settings.p.meetingLeads.union(settings.p.meetingVoice ? [2] : []), now: now)
        due.filter { $0.lead == 2 && settings.p.meetingVoice }.prefix(1).forEach { speak($0.meeting, now: now) }
        queue += due.filter { settings.p.meetingLeads.contains($0.lead) }
        if panel.flag == nil { raise() }
    }
    private func raise() {
        guard !queue.isEmpty else { return }
        show(queue.removeFirst())
    }
    func show(_ a: MeetingAlerts.Alert) {
        panel.flag = a
        if settings.p.meetingSound { play(a.lead == 0 ? 3 : a.lead <= 2 ? 2 : 1) }
        hide?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.dismiss() } }
        hide = w; DispatchQueue.main.asyncAfter(deadline: .now() + (a.lead == 0 ? 25 : 14), execute: w)
    }
    /// Quiet while the microphone is in use, so the people in your current call don't hear it. The flag still shows.
    private func speak(_ m: Meeting, now: Date) { if !Voice.microphoneInUse { say(Self.words(m, now: now)) } }
    /// Replaced in tests, which stay silent.
    var say: (String) -> Void = { Voice.say($0, after: 1.2) } // lets the chirp finish first
    static func words(_ m: Meeting, now: Date) -> String {
        let n = max(1, Int((m.start.timeIntervalSince(now) / 60).rounded(.up)))
        return "Hey boss, there is an upcoming meeting in \(n) minute\(n == 1 ? "" : "s").\(m.title.isEmpty || m.title == "Untitled" ? "" : " \(m.title).")"
    }
    func dismiss() { hide?.cancel(); panel.flag = nil; raise() }
    func join(_ m: Meeting) { if let u = m.link { NSWorkspace.shared.open(u) }; dismiss() }
    func play(_ count: Int) {
        let s = sounds[count] ?? NSSound(data: Chirp.wav(count: count))
        sounds[count] = s; s?.stop(); s?.play()
    }
    /// A sample flag, so you can see and hear one without waiting for a meeting.
    func preview() {
        let start = Date().addingTimeInterval(120)
        show(.init(meeting: Meeting(id: "preview", title: "Sample meeting", start: start, end: start.addingTimeInterval(1800), calendar: "Preview"), lead: 2))
        if settings.p.meetingVoice { say("Hey boss, there is an upcoming meeting in 2 minutes.") }
    }
    /// Two and a half minutes to a made-up meeting: the voice comes after 30 seconds, by the same clock as for a real one.
    func rehearse(now: Date = Date()) {
        let start = now.addingTimeInterval(150)
        trial = Meeting(id: "trial", title: "Test meeting", start: start, end: start.addingTimeInterval(900), calendar: "Test"); update(upcoming, now: now)
    }
}
