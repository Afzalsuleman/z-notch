import EventKit
import ZNotchCore
import SwiftUI

struct Agenda: Identifiable { var id: String, title: String, start: Date?, end: Date?, allDay: Bool, color: Color, reminder: EKReminder? }

/// Reads whatever the Calendar app shows, including Google accounts added in System Settings > Internet Accounts.
@MainActor final class CalendarStore: ObservableObject {
    @Published var day = Calendar.current.startOfDay(for: Date()) { didSet { reload() } }
    @Published var items: [Agenda] = []
    @Published var today: [Agenda] = []
    @Published var events = false
    @Published var reminders = false
    @Published var denied = false
    @Published var error: String?
    struct Account: Identifiable { var name: String, calendars: [Item]; var id: String { name } }
    struct Item: Identifiable { var id: String, name: String, color: Color; var writable = true }
    @Published var accounts: [Account] = []
    /// Colours of the events on each day around the chosen one, by day key.
    @Published var marks: [String: [Color]] = [:]
    private let store = EKEventStore(), settings: Settings

    init(_ settings: Settings) {
        self.settings = settings
        readAccess()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        reload()
    }
    private func readAccess() {
        let e = EKEventStore.authorizationStatus(for: .event)
        events = e == .fullAccess; reminders = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        denied = e == .denied || e == .restricted || e == .writeOnly
    }
    func connect() async {
        do { _ = try await store.requestFullAccessToEvents(); _ = try await store.requestFullAccessToReminders() } catch { self.error = error.localizedDescription }
        readAccess(); reload()
    }
    /// Asks for a fresh copy. With several accounts the calendar needs a moment, so it is read in the background.
    func reload() {
        guard !Demo.on else { return }
        let c = Calendar.current, now = Date(), start = c.startOfDay(for: now)
        if !c.isDate(day, inSameDayAs: start), day < start.addingTimeInterval(-400 * 86400) { day = start; return }
        guard events || reminders else { items = []; today = []; marks = [:]; accounts = []; return }
        if reading { again = true; return }
        reading = true
        let asked = day, reader = reader, events = events
        Self.queue.async {
            let accounts = events ? reader.accounts() : [], items = events ? reader.day(asked) : [], today = events ? reader.day(start).filter { $0.allDay || ($0.end ?? .distantPast) > now } : [], marks = events ? reader.marks(around: asked) : [:]
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.reading = false; self.accounts = accounts; self.today = today
                if self.day == asked { self.items = items; self.marks = marks; self.addReminders(to: items, on: asked) }
                if self.again { self.again = false; self.reload() }
            } }
        }
    }
    private func addReminders(to dayEvents: [Agenda], on asked: Date) {
        guard reminders else { return }
        let c = Calendar.current, end = c.date(byAdding: .day, value: 1, to: asked)!
        store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: asked, ending: end, calendars: nil)) { found in
            let list = (found ?? []).map { r in
                Agenda(id: r.calendarItemIdentifier, title: r.title ?? "Reminder", start: r.dueDateComponents.flatMap { $0.hour == nil ? nil : c.date(from: $0) },
                       end: nil, allDay: r.dueDateComponents?.hour == nil, color: Color(cgColor: r.calendar?.cgColor ?? CGColor(gray: 0.5, alpha: 1)), reminder: r)
            }
            DispatchQueue.main.async { if self.day == asked { self.items = (dayEvents + list).sorted { ($0.start ?? .distantPast) < ($1.start ?? .distantPast) } } }
        }
    }
    private var reading = false, again = false
    private static let queue = DispatchQueue(label: "perch.calendar", qos: .userInitiated)
    private var reader: Reader { Reader(store: store, hidden: settings.p.hiddenCalendars) }

    /// Turns calendar records into plain values, away from the main thread.
    private struct Reader: @unchecked Sendable {
        let store: EKEventStore, hidden: Set<String>
        /// Every account in the Calendar app: Google, Microsoft, iCloud and subscriptions side by side.
        func accounts() -> [Account] {
            Dictionary(grouping: store.calendars(for: .event)) { $0.source?.title ?? "Other" }.map { name, list in
                Account(name: name, calendars: list.sorted { $0.title < $1.title }.map { Item(id: $0.calendarIdentifier, name: $0.title, color: Color(cgColor: $0.cgColor ?? CGColor(gray: 0.5, alpha: 1)), writable: $0.allowsContentModifications) })
            }.sorted { $0.name < $1.name }
        }
        func found(from: Date, to: Date) -> [EKEvent] {
            let shown = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
            guard !shown.isEmpty else { return [] } // an empty list would mean "all calendars"
            return store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: shown)).filter { e in
                e.status != .canceled && e.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true
            }.sorted { $0.startDate < $1.startDate }
        }
        func day(_ day: Date) -> [Agenda] {
            found(from: day, to: Calendar.current.date(byAdding: .day, value: 1, to: day)!).map {
                Agenda(id: ($0.eventIdentifier ?? UUID().uuidString) + "\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Untitled", start: $0.startDate, end: $0.endDate,
                       allDay: $0.isAllDay, color: Color(cgColor: $0.calendar?.cgColor ?? CGColor(gray: 0.5, alpha: 1)), reminder: nil)
            }
        }
        func marks(around day: Date) -> [String: [Color]] {
            guard let month = Calendar.current.dateInterval(of: .month, for: day) else { return [:] }
            var out: [String: [Color]] = [:]
            for e in found(from: month.start.addingTimeInterval(-8 * 86400), to: month.end.addingTimeInterval(14 * 86400)) { out[Days.key(e.startDate), default: []].append(Color(cgColor: e.calendar?.cgColor ?? CGColor(gray: 0.5, alpha: 1))) }
            return out
        }
        func upcoming(_ now: Date) -> [Meeting] {
            found(from: now.addingTimeInterval(-60), to: now.addingTimeInterval(86400)).filter { !$0.isAllDay && $0.startDate > now.addingTimeInterval(-60) }.map {
                Meeting(id: $0.eventIdentifier ?? $0.title ?? "", title: $0.title ?? "Untitled", start: $0.startDate, end: $0.endDate,
                        link: MeetingAlerts.link(in: [$0.url?.absoluteString, $0.location, $0.notes]), calendar: $0.calendar?.title ?? "")
            }
        }
    }
    func toggle(_ id: String) {
        if settings.p.hiddenCalendars.contains(id) { settings.p.hiddenCalendars.remove(id) } else { settings.p.hiddenCalendars.insert(id) }
        reload()
    }
    static func openAccounts() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!) }

    /// Timed events that start in the next day, without ones you declined or that were cancelled. Answers on the main thread.
    func upcoming(from now: Date, _ answer: @escaping @MainActor ([Meeting]) -> Void) {
        guard events else { answer([]); return }
        let reader = reader
        Self.queue.async { let list = reader.upcoming(now); DispatchQueue.main.async { MainActor.assumeIsolated { answer(list) } } }
    }
    func add(_ title: String, at start: Date, minutes: Int) -> Bool {
        let e = EKEvent(eventStore: store)
        e.title = title; e.startDate = start; e.endDate = start.addingTimeInterval(Double(minutes) * 60); e.calendar = store.defaultCalendarForNewEvents
        do { try store.save(e, span: .thisEvent); error = nil; reload(); return true } catch { self.error = error.localizedDescription; return false }
    }
    struct Draft { var title = "", allDay = false, start = Date(), end = Date(), calendar: String?, place = "", notes = "" }
    func add(_ d: Draft) -> Bool {
        let e = EKEvent(eventStore: store)
        e.title = d.title.trimmingCharacters(in: .whitespaces); e.isAllDay = d.allDay; e.startDate = d.start; e.endDate = max(d.start, d.end)
        e.calendar = d.calendar.flatMap { store.calendar(withIdentifier: $0) } ?? store.defaultCalendarForNewEvents
        if !d.place.isEmpty { e.location = d.place }; if !d.notes.isEmpty { e.notes = d.notes }
        do { try store.save(e, span: .thisEvent); error = nil; reload(); return true } catch { self.error = error.localizedDescription; return false }
    }
    var defaultCalendar: String? { events ? store.defaultCalendarForNewEvents?.calendarIdentifier : nil }
    func complete(_ r: EKReminder) {
        r.isCompleted = true
        do { try store.save(r, commit: true); reload() } catch { self.error = error.localizedDescription }
    }
}
