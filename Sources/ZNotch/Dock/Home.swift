import ZNotchCore
import SwiftUI

struct DockHome: View {
    @EnvironmentObject var panel: PanelState
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var plans: Plans
    @Environment(\.model) var model
    @State private var query = ""
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 10) {
            searchBar
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                HStack(spacing: 10) { PlayingCard(); NextCard().frame(width: 176) }.frame(height: 98)
                TaskCard()
                HStack(spacing: 10) { shortcuts; VStack(spacing: 8) { thought; moment } }.frame(height: 94)
            } else { SearchResults(query: query) { query = "" } }
        }
        .onAppear { model.calendar.reload(); model.meetings.check(); plans.refresh(); if panel.searchRequests > 0 { focus() } }
        .onChange(of: panel.searchRequests) { focus() }
    }
    private func focus() { panel.searchRequests = 0; DispatchQueue.main.async { searching = true } }
    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.soft)
            TextField("", text: $query, prompt: Text("Search").foregroundStyle(Ink.soft)).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Ink.text).focused($searching).accessibilityLabel("Search")
                .onSubmit { SearchResults.hits(query, model).first?.run(); query = "" }.onExitCommand { query = ""; searching = false }
            Text("⌘K").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft).padding(.horizontal, 6).frame(height: 18).background(Ink.line, in: RoundedRectangle(cornerRadius: 5))
        }.padding(.horizontal, 13).frame(height: 32).glass(Capsule()).overlay { if Ink.theme == .dock { Capsule().strokeBorder(Ink.line.opacity(0.75)) } }
    }
    private var shortcuts: some View {
        let picks = [Tool.calendar, .stats, .weather, .files, .notes, .clipboard].filter(settings.isOn).prefix(4)
        return LazyVGrid(columns: [GridItem(.fixed(32), spacing: 10), GridItem(.fixed(32))], spacing: 9) {
            ForEach(Array(picks)) { t in Button { model.open(t) } label: { AppTile(tool: t, size: 31) }.buttonStyle(.plain).help(t.title).accessibilityLabel(t.title) }
        }.frame(width: 98).frame(maxHeight: .infinity).card()
    }
    private var thought: some View {
        VStack(alignment: .leading, spacing: 4) { Text("THOUGHT OF THE DAY").eyebrow(); Text(Thought.today).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1).minimumScaleFactor(0.85) }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).card(12)
    }
    /// A line for the time of day, and what is left of each plan.
    private var moment: some View {
        let (symbol, line): (String, String) = switch Calendar.current.component(.hour, from: Date()) {
        case 5..<9: ("sunrise.fill", "Early start. Ease in."); case 9..<12: ("sun.max.fill", "Hard things first.")
        case 12..<14: ("fork.knife", "Had lunch yet?"); case 14..<17: ("sun.max.fill", "Stand up for a minute.")
        case 17..<20: ("sun.horizon.fill", "Time to wrap up."); case 20..<23: ("moon.fill", "The rest can wait."); default: ("moon.zzz.fill", "Late one. Get some rest.")
        }
        return HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(Ink.text); Text(line).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.text).lineLimit(1)
            Spacer(minLength: 4)
            if settings.isOn(.usage) { Button { model.open(.usage) } label: { HStack(spacing: 9) { ForEach(Plans.Service.allCases) { left($0) } }.contentShape(Rectangle()) }.buttonStyle(.plain).help("What's left of your AI plans") }
        }.padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 34).card(12)
    }
    @ViewBuilder private func left(_ s: Plans.Service) -> some View {
        if let v = plans.readings[s]?.windows.map({ $0.leftPercent(at: Date()) }).min() {
            HStack(spacing: 4) { Circle().fill(Ink.left(v)).frame(width: 6, height: 6); Text(s.rawValue).foregroundStyle(Ink.soft); Text("\(Int(v))%").fontWeight(.bold).foregroundStyle(Ink.text) }
                .font(.system(size: 10.5, weight: .medium)).fixedSize().accessibilityElement().accessibilityLabel("\(s.rawValue), \(Int(v)) percent left")
        }
    }
}

struct PlayingCard: View {
    @EnvironmentObject var media: NowPlaying
    var body: some View {
        HStack(spacing: 13) {
            CoverArt(size: 74)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(media.track.map { $0.playing ? "Now Playing" : "Paused in \($0.app)" } ?? "Now Playing").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.soft)
                        Text(media.track?.title ?? "Nothing playing").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1)
                        Text(media.track?.artist ?? "Start something in Music or Spotify").font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let t = media.track {
                        HStack(spacing: 9) {
                            key("backward.fill", "Previous") { media.send(.back) }
                            if media.head != nil { key("gobackward.15", "Back 15 seconds") { media.skip(-15) } }
                            key(t.playing ? "pause.fill" : "play.fill", t.playing ? "Pause" : "Play", 20) { media.send(.toggle) }
                            if media.head != nil { key("goforward.15", "Forward 15 seconds") { media.skip(15) } }
                            key("forward.fill", "Next") { media.send(.next) }
                        }
                    }
                }
                if let e = media.error { Text(e).font(.system(size: 10)).foregroundStyle(Ink.coral).lineLimit(2).padding(.top, 5) } else if media.track != nil { SeekBar().padding(.top, 7) }
            }
        }.padding(.horizontal, 12).frame(maxHeight: .infinity).card().onAppear { media.refresh() }
    }
    private func key(_ s: String, _ l: String, _ size: CGFloat = 13, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: s).font(.system(size: size, weight: .semibold)).foregroundStyle(size > 14 ? Ink.text : Ink.soft).frame(width: 22, height: 26).contentShape(Rectangle()) }.buttonStyle(.plain).help(l).accessibilityLabel(l) }
}

struct NextCard: View {
    @EnvironmentObject var meetings: Meetings
    @EnvironmentObject var calendar: CalendarStore
    @Environment(\.model) var model
    var body: some View {
        let allDay = calendar.today.first(where: \.allDay)
        Button { model.open(.calendar) } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack { Text("Next Up").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.soft); Spacer(); Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.soft) }
                if let m = meetings.next {
                    entry(Ink.sky, m.title) {
                        TimelineView(.periodic(from: .now, by: 1)) { c in let left = m.start.timeIntervalSince(c.date); Text("\(m.start.formatted(date: .omitted, time: .shortened)) · in \(left < 3600 ? Format.clock(left) : Format.duration(left))").font(.num(11, .medium)).foregroundStyle(Ink.text) }
                    }
                    if m.link != nil { Button("Join") { meetings.join(m) }.buttonStyle(Cap(fill: Ink.moss, height: 20)) }
                } else if let a = allDay { entry(a.color, a.title) { Text("All day").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.text) } }
                else {
                    Text(calendar.events ? "Nothing scheduled" : "No calendar yet").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text)
                    Text(calendar.events ? "The next 24 hours are free" : "Connect Google or Microsoft here").font(.system(size: 11)).foregroundStyle(Ink.soft).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }.padding(11).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card().contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func entry<D: View>(_ c: Color, _ title: String, @ViewBuilder _ detail: () -> D) -> some View {
        HStack(spacing: 8) { Capsule().fill(c).frame(width: 3, height: 32); VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1); detail() } }
    }
}

/// Today's tasks. Home shows it between the cards; the to-do screen uses the same rows.
struct TaskCard: View {
    @EnvironmentObject var todos: Todos
    @State private var done = false
    @State private var undo: UUID?
    @State private var draft = ""
    var body: some View {
        let finished = todos.items.filter(\.done).sorted { ($0.finished ?? .distantPast) > ($1.finished ?? .distantPast) }
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text("Today's tasks").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text)
                Text(Date(), format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.system(size: 12)).foregroundStyle(Ink.soft)
                Spacer()
                if let u = undo { Button { todos.toggle(u); undo = nil } label: { Label("Undo", systemImage: "arrow.uturn.backward").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft) }.buttonStyle(.plain).padding(.trailing, 4) }
                if done, !finished.isEmpty { Button("Clear") { todos.items.removeAll(where: \.done) }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft) }
                tab("To do", todos.open.count, false); tab("Done", finished.count, true)
            }.frame(height: 28)
            let rows = done ? finished : todos.open
            if rows.isEmpty { Text(done ? "Nothing finished yet" : "Nothing left for today").font(.system(size: 12)).foregroundStyle(Ink.soft).padding(.leading, 6).frame(height: 28) } else {
                Scroller { LazyVStack(spacing: 0) { ForEach(rows) { t in TaskRow(todo: t) { undo = t.id } } } }.scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 9) {
                Image(systemName: "plus").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.soft).frame(width: 16)
                TextField("", text: $draft, prompt: Text("Add a task…").foregroundStyle(Ink.soft)).textFieldStyle(.plain).font(.system(size: 12.5)).foregroundStyle(Ink.text).onSubmit { todos.add(draft); draft = ""; done = false }.accessibilityLabel("Add a task")
            }.padding(.leading, 5).frame(height: 28)
        }.padding(.horizontal, 11).padding(.vertical, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card()
    }
    private func tab(_ t: String, _ n: Int, _ v: Bool) -> some View {
        Button { done = v } label: { Text("\(t)  \(n)").font(.system(size: 11, weight: .semibold)).foregroundStyle(done == v ? Ink.text : Ink.soft).padding(.horizontal, 10).frame(height: 22).background(done == v ? Ink.line : .clear, in: Capsule()).contentShape(Capsule()) }.buttonStyle(.plain).accessibilityAddTraits(done == v ? .isSelected : [])
    }
}
struct TaskRow: View {
    let todo: Todo
    let finished: () -> Void
    @EnvironmentObject var todos: Todos
    @EnvironmentObject var timers: Timers
    @EnvironmentObject var settings: Settings
    @Environment(\.model) var model
    @State private var editing = false
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        let session = timers.items.first { $0.todoID == todo.id && $0.isRunning }
        HStack(spacing: 9) {
            Button { let was = todo.done; todos.toggle(todo.id); if !was { finished() } } label: { Image(systemName: todo.done ? "checkmark.circle.fill" : "circle").font(.system(size: 14)).foregroundStyle(todo.done ? Ink.moss : Ink.soft).frame(width: 16) }.buttonStyle(.plain).accessibilityLabel(todo.done ? "Reopen \(todo.title)" : "Finish \(todo.title)")
            if editing { TextField("Task", text: $text).textFieldStyle(.plain).font(.system(size: 12.5)).focused($focused).onSubmit { todos.rename(todo.id, text); editing = false }.onExitCommand { editing = false } }
            else { Text(todo.title).font(.system(size: 12.5, weight: .medium)).strikethrough(todo.done).foregroundStyle(todo.done ? Ink.soft : Ink.text).lineLimit(1) }
            Spacer(minLength: 4)
            if todo.focused > 0 { Text(Format.duration(todo.focused)).font(.num(10.5, .medium)).foregroundStyle(Ink.soft).help("Time focused") }
            if let s = session { TimelineView(.periodic(from: .now, by: 1)) { c in Text(Format.clock(s.remaining(at: c.date))).font(.num(12)).foregroundStyle(Ink.sky) } }
            if !todo.done {
                IconButton(session == nil ? "play.fill" : "stop.fill", session == nil ? "Focus for \(settings.p.focusMinutes) minutes" : "Stop focusing", tint: Ink.text, size: 10) { if let s = session { todos.credit(todo.id, s.elapsed(at: Date())); timers.remove(s.id) } else { model.focus(todo) } }
                IconButton("square.and.pencil", "Edit", tint: Ink.text, size: 11) { text = todo.title; editing = true; focused = true }
            }
            Menu {
                Menu("Focus length") { ForEach([15, 25, 45, 60], id: \.self) { n in Button("\(n) minutes\(settings.p.focusMinutes == n ? " ✓" : "")") { settings.p.focusMinutes = n } } }
                Button("Copy") { model.clipboard.put(todo.title) }; Button("Delete", role: .destructive) { todos.items.removeAll { $0.id == todo.id } }
            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 20).accessibilityLabel("More")
            if !todo.done { AgentButtons(task: todo.title) }
        }.padding(.leading, 5).frame(height: 28)
    }
}
struct DockTasks: View { var body: some View { Screen(tool: .tasks) { EmptyView() } content: { TaskCard() } } }

/// Looks through tools, tasks, notes, copies and today's events.
struct SearchResults: View {
    struct Hit: Identifiable { var id: String, tool: Tool, title: String, detail: String, run: () -> Void }
    let query: String, done: () -> Void
    @Environment(\.model) var model
    @MainActor static func hits(_ query: String, _ m: Model) -> [Hit] {
        let q = query.trimmingCharacters(in: .whitespaces); guard !q.isEmpty else { return [] }
        func has(_ s: String) -> Bool { s.localizedCaseInsensitiveContains(q) }
        var out = m.settings.tools.filter { has($0.title) || has($0.blurb) }.map { t in Hit(id: "t" + t.rawValue, tool: t, title: t.title, detail: t.blurb) { m.open(t) } }
        if m.settings.isOn(.tasks) { out += m.todos.items.filter { has($0.title) }.prefix(5).map { t in Hit(id: "d\(t.id)", tool: .tasks, title: t.title, detail: t.done ? "Done" : "To do") { m.open(.tasks) } } }
        if m.settings.isOn(.calendar) { out += m.calendar.today.filter { has($0.title) }.prefix(4).map { a in Hit(id: "e\(a.id)", tool: .calendar, title: a.title, detail: a.allDay ? "All day" : a.start?.formatted(date: .omitted, time: .shortened) ?? "") { m.open(.calendar) } } }
        if m.settings.isOn(.notes) { out += m.notes.items.filter { has($0.text) }.prefix(5).map { n in Hit(id: "n\(n.id)", tool: .notes, title: n.title, detail: "Note") { m.panel.openNote = n.id; m.open(.notes) } } }
        if m.settings.isOn(.clipboard) { out += m.clipboard.clips.filter { $0.kind != .image && has($0.text) }.prefix(5).map { c in Hit(id: "c\(c.id)", tool: .clipboard, title: c.text.trimmingCharacters(in: .whitespacesAndNewlines), detail: "Click to copy") { m.clipboard.copy(c) } } }
        if m.settings.isOn(.emoji), q.count > 1 { out += EmojiCatalog.search(q).prefix(4).map { e in Hit(id: "m" + e.text, tool: .emoji, title: "\(e.text)  \(e.name)", detail: "Click to copy") { m.clipboard.put(e.text) } } }
        return out
    }
    var body: some View {
        let list = Self.hits(query, model)
        if list.isEmpty { Empty(symbol: "magnifyingglass", title: "Nothing for “\(query)”", detail: "Search covers tools, tasks, today's events, notes, copies and emoji.") } else {
            Scroller {
                LazyVStack(spacing: 3) {
                    ForEach(list) { h in
                        Button { h.run(); done() } label: {
                            HStack(spacing: 10) { AppTile(tool: h.tool, size: 22); Text(h.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.text).lineLimit(1); Spacer(); Text(h.detail).font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1); if h.id == list[0].id { Image(systemName: "return").font(.system(size: 10)).foregroundStyle(Ink.soft) } }
                                .padding(.horizontal, 10).frame(height: 34).background(h.id == list[0].id ? Ink.line : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(6)
            }.card()
        }
    }
}

enum Thought {
    static let thoughts = [
        "Start with the part you can finish before lunch.", "A short list done beats a long list admired.", "Close one tab. Any tab.",
        "If it takes two minutes, it's already half done.", "Ask the question now; it's cheaper than guessing.", "Drink some water, then decide.",
        "Name the hard bit out loud. It shrinks.", "Leave tomorrow a note about where you stopped.", "Good enough today can be better on Thursday.",
        "Look out of a window for one full minute.", "Delete something you no longer need.", "The bug is usually in the line you trust most.",
        "Pick one thing to not do today.", "Slow is fine. Stopped is fine too, for a bit.",
    ]
    static var today: String { thoughts[(Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0) % thoughts.count] }
}
