import Foundation
import Testing
@testable import ZNotchCore

@Suite struct LimitTests {
    let now = ISO8601DateFormatter().date(from: "2026-12-30T08:00:00Z")!
    func object(_ s: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any] }

    @Test func claude() throws {
        let text = #"warning line\#n{"result":"You are using your subscription\n\nCurrent session: 11% used · 48m of 5h · resets Dec 30 at 5:50pm (Asia/Calcutta)\nCurrent week (all models): 3.5% used · day 6 of 7 · resets Jan 1, 2027 at 5am (Asia/Calcutta)\nCurrent week (Opus): 40% used\n\nLast 24h\n  98%  something"}"#
        let w = try PlanLimits.claude(text, now: now)
        #expect(w.map(\.name) == ["5-hour session", "This week", "Week (Opus)"])
        #expect(w[0].leftPercent(at: now) == 89 && w[1].leftPercent(at: now) == 96.5)
        #expect(w[0].resetsAt == ISO8601DateFormatter().date(from: "2026-12-30T12:20:00Z"))
        #expect(w[1].resetsAt == ISO8601DateFormatter().date(from: "2026-12-31T23:30:00Z"))
        #expect(w[0].leftPercent(at: now + 86400) == 100)
    }
    @Test func claudeResetAfterNewYearWithoutYear() {
        #expect(PlanLimits.claudeReset("Jan 2 at 12am (UTC)", now: now) == ISO8601DateFormatter().date(from: "2027-01-02T00:00:00Z"))
        #expect(PlanLimits.claudeReset("soon", now: now) == nil)
    }
    @Test func claudeProblems() {
        #expect(throws: PlanLimits.Problem.apiKey) { try PlanLimits.claude(#"{"result":"Estimated cost:   $0.0000"}"#, now: now) }
        #expect(throws: PlanLimits.Problem.unreadable) { try PlanLimits.claude("hello", now: now) }
    }
    @Test func copilot() throws {
        let w = try PlanLimits.copilot(object(#"{"quotaSnapshots":{"chat":{"isUnlimitedEntitlement":true,"entitlementRequests":0},"premium_interactions":{"isUnlimitedEntitlement":false,"entitlementRequests":10000,"usedRequests":1350,"remainingPercentage":86.5,"resetDate":"2027-01-01T00:00:00.000Z","tokenBasedBilling":true}}}"#))
        #expect(w.count == 1 && w[0].name == "AI credits" && w[0].total == 10000 && w[0].used == 1350 && w[0].leftPercent(at: now) == 86.5 && w[0].resetsAt != nil)
    }
}

@Suite struct MeetingTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func meeting(_ minutes: Double, _ id: String = "a") -> Meeting { Meeting(id: id, title: "Standup", start: t0 + minutes * 60, end: t0 + minutes * 60 + 1800) }

    @Test func eachLeadFiresOnce() {
        var a = MeetingAlerts(); let m = [meeting(10)], leads: Set = [5, 2, 0]; var log: [Int] = []
        for s in stride(from: 0.0, through: 900, by: 5) { log += a.due(m, leads: leads, now: t0 + s).map(\.lead) }
        #expect(log == [5, 2, 0])
    }
    @Test func startingLateSkipsPassedLeads() {
        var a = MeetingAlerts()
        #expect(a.due([meeting(1.5)], leads: [5, 2, 0], now: t0).map(\.lead) == [2])
        #expect(a.due([meeting(1.5)], leads: [5, 2, 0], now: t0 + 1).isEmpty)
        #expect(a.due([meeting(-3, "old")], leads: [5, 2, 0], now: t0).isEmpty)
    }
    @Test func movedMeetingIsAnnouncedAgainAndOverlapsBothShow() {
        var a = MeetingAlerts()
        #expect(a.due([meeting(4), meeting(4, "b")], leads: [5], now: t0).count == 2)
        #expect(a.due([meeting(64)], leads: [5], now: t0 + 3600).map(\.lead) == [5])
        #expect(a.due([meeting(4, "c")], leads: [], now: t0).isEmpty)
    }
    @Test func links() {
        #expect(MeetingAlerts.link(in: [nil, "Room 4", "Join: https://teams.microsoft.com/l/meetup-join/abc and more"])?.host == "teams.microsoft.com")
        #expect(MeetingAlerts.link(in: ["https://us02web.zoom.us/j/123?pwd=x"])?.path == "/j/123")
        #expect(MeetingAlerts.link(in: ["https://evilzoom.us/j/1", "http://zoom.us/j/1", "https://zoom.us.evil.com/j", "https://example.com"]) == nil)
    }
    @Test func chirp() {
        let one = Chirp.samples(count: 1), three = Chirp.samples(count: 3)
        #expect(three.count > one.count * 2 && (three.map(abs).max() ?? 0) < 0.6 && (one.map(abs).max() ?? 0) > 0.2)
        #expect(Chirp.wav(count: 1).count == 44 + one.count * 2)
    }
}

@Suite struct AgentTests {
    @Test func claudeStatus() {
        func s(_ j: String) -> AgentSession? { AgentSession.claude(Data(j.utf8)) }
        #expect(s(#"{"pid":5,"sessionId":"a","cwd":"/x/shop","status":"waiting","waitingFor":"permission prompt"}"#)?.need == .permission)
        #expect(s(#"{"pid":5,"sessionId":"a","status":"waiting","waitingFor":"input needed"}"#)?.need == .answer)
        #expect(s(#"{"pid":5,"sessionId":"a","status":"busy"}"#)?.need == nil && s("{}") == nil)
    }
    @Test func copilotLogFollowsOpenQuestions() {
        func line(_ t: String, _ d: String) -> Data { Data((#"{"type":"\#(t)","timestamp":"2026-12-30T10:00:00.000Z","data":\#(d)}"# + "\n").utf8) }
        var l = CopilotLog(); let ask = line("permission.requested", #"{"requestId":"r"}"#)
        l.feed(ask.prefix(20)); #expect(l.waiting == nil); l.feed(ask.dropFirst(20)); #expect(l.waiting?.need == .permission)
        l.feed(line("tool.execution_complete", #"{"toolCallId":"other"}"#)); #expect(l.waiting != nil)
        l.feed(line("permission.completed", #"{"requestId":"r"}"#)); #expect(l.waiting == nil)
        l.feed(line("tool.execution_start", #"{"toolName":"ask_user","toolCallId":"t"}"#)); #expect(l.waiting?.need == .answer)
        l.feed(line("abort", "{}")); #expect(l.waiting == nil)
        l.feed(line("tool.execution_start", #"{"toolName":"bash","toolCallId":"t"}"#)); #expect(l.waiting == nil)
    }
    @Test func commandsAreQuoted() throws {
        let c = TerminalCommand.start(.claude, task: "it's $(date) `y`\necho two; \u{1B}!", folder: "/a b/c'd")
        #expect(c == #"cd '/a b/c'\''d' && claude 'it'\''s $(date) `y` echo two;  !'"#)
        #expect(TerminalCommand.start(.copilot, task: "--yolo", folder: "/x") == "cd '/x' && copilot -i ' --yolo'")
    }
}
