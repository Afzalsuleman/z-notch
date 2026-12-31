import ZNotchCore
import SwiftUI

// MARK: - AI usage

/// Its own view, so pointing at a bar redraws only the chart.
struct ActivityChart: View {
    let list: [DockUsage.Slot]
    @Binding var span: DockUsage.Span
    let loading: Bool, missing: String?
    @State private var hover: Int?
    private let orange = Ink.lamp(0xE8734A)
    var body: some View {
        let top = Double(max(1, list.map { max($0.messages, $0.tools) }.max() ?? 1))
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.fill").font(.system(size: 10)).foregroundStyle(Ink.text).frame(width: 20, height: 20).background(Ink.line, in: RoundedRectangle(cornerRadius: 5))
                Text("Activity").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text); if loading { ProgressView().controlSize(.mini) }
                Spacer(); key(Ink.soft, "Messages"); key(orange, "Tool calls")
                Segments(options: DockUsage.Span.allCases, title: \.rawValue, pick: $span)
            }
            if let missing { Empty(symbol: "chart.bar", title: "No \(missing) history", detail: "There are no \(missing) logs on this Mac.") } else if list.isEmpty { Text("Reading your logs…").font(.system(size: 11)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity, maxHeight: .infinity) } else {
                HStack(alignment: .bottom, spacing: span == .month ? 2 : 6) {
                    ForEach(list.indices, id: \.self) { i in
                        VStack(spacing: 4) {
                            GeometryReader { g in
                                HStack(alignment: .bottom, spacing: 1.5) { bar(list[i].messages, top, g.size.height, Ink.soft); bar(list[i].tools, top, g.size.height, orange) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            }.background(hover == i ? Ink.line.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            Text(list[i].axis ?? " ").font(.system(size: 9)).foregroundStyle(Ink.soft).fixedSize().frame(maxWidth: .infinity)
                        }.contentShape(Rectangle()).onHover { hover = $0 ? i : (hover == i ? nil : hover) }
                            .overlay(alignment: .top) { if hover == i { tip(list[i]).offset(x: i * 2 < list.count ? 74 : -74, y: -4).allowsHitTesting(false) } }.zIndex(hover == i ? 1 : 0)
                            .accessibilityElement().accessibilityLabel(list[i].label).accessibilityValue("\(list[i].messages) messages, \(list[i].tools) tool calls")
                    }
                }
            }
        }.padding(.horizontal, 12).padding(.vertical, 9).card()
    }
    private func bar(_ n: Int, _ top: Double, _ h: CGFloat, _ c: Color) -> some View { RoundedRectangle(cornerRadius: 2.5).fill(n > 0 ? c : Ink.line).frame(maxWidth: 13).frame(height: max(2, h * Double(n) / top)) }
    private func key(_ c: Color, _ t: String) -> some View { HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 7, height: 7); Text(t).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.soft) } }
    private func tip(_ s: DockUsage.Slot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(s.label).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft)
            ForEach([("Messages", Format.compact(s.messages), Ink.soft), ("Tool calls", Format.compact(s.tools), orange), ("Tokens", Format.compact(s.tokens), Ink.plum)], id: \.0) { r in
                HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(r.2).frame(width: 6, height: 6); Text(r.0).foregroundStyle(Ink.soft); Spacer(); Text(r.1).fontWeight(.semibold).foregroundStyle(Ink.text) }.font(.system(size: 10))
            }
        }.padding(8).frame(width: 124).background(Ink.line, in: RoundedRectangle(cornerRadius: 9)).shadow(color: .black.opacity(0.3), radius: 6)
    }
}

struct DockUsage: View {
    enum Span: String, CaseIterable { case day = "1D", week = "7D", month = "1M", year = "1Y"; var days: Int { [.day: 1, .week: 7, .month: 30, .year: 365][self]! } }
    struct Slot { var label: String, axis: String?, messages = 0, tools = 0, tokens = 0 }
    /// What the screen shows, added up away from the main thread.
    struct Digest { var now = UsageSummary([]), before = UsageSummary([]), days = 0, messages = 0, slots: [Slot] = [] }
    private struct Key: Equatable { var source: Usage.Source, span: Span, version: Int }
    @EnvironmentObject var usage: Usage
    @EnvironmentObject var plans: Plans
    @State private var span = Span.week
    @State private var digest = Digest()

    private var source: Usage.Source { usage.source }

    var body: some View {
        Screen(tool: .usage, title: source.rawValue) {
            Segments(options: Usage.Source.allCases, title: \.rawValue, pick: $usage.source)
            Dot("arrow.clockwise", "Check again") { plans.refresh(force: true); Task { await usage.refresh() } }
        } content: {
            VStack(spacing: 9) {
                figures.frame(height: 74)
                ActivityChart(list: digest.slots, span: $span, loading: usage.loading, missing: usage.reports[source]?.found == false ? source.rawValue : nil).frame(maxHeight: .infinity)
                limits.frame(height: 98)
            }
        }
        .onAppear { if let d = usage.shown[source] { digest = d } }
        .task { plans.refresh(); await usage.refresh() }
        .task(id: Key(source: source, span: span, version: usage.version)) {
            let events = usage.reports[source]?.events ?? [], span = span, source = source
            let d = await Task.detached(priority: .userInitiated) { Self.digest(events, span) }.value
            if !Task.isCancelled { digest = d; if span == .week { usage.shown[source] = d } }
        }
    }
    nonisolated static func digest(_ events: [UsageEvent], _ span: Span) -> Digest {
        let dates = Days.trailing(span.days * 2, ending: Date()), cut = dates[span.days], start = dates[0]
        let now = events.filter { $0.time >= cut }, before = events.filter { $0.time >= start && $0.time < cut }
        let c = Calendar.current
        return Digest(now: UsageSummary(now), before: UsageSummary(before), days: Set(now.map { c.startOfDay(for: $0.time) }).count, messages: now.count { $0.kind != .tool }, slots: slots(now, span))
    }

    private var figures: some View {
        let s = digest.now, b = digest.before
        return HStack(spacing: 0) {
            figure("TOKENS", Format.compact(s.tokens), Double(s.tokens), Double(b.tokens), "\(Format.compact(s.output)) output"); rule
            figure("PROMPTS", "\(s.prompts)", Double(s.prompts), Double(b.prompts), "\(digest.days) active days"); rule
            figure("TOOL CALLS", Format.compact(s.tools), Double(s.tools), Double(b.tools), "\(Format.compact(digest.messages)) messages"); rule
            if source == .claude { figure("SPEND", String(format: s.cost < 100 ? "$%.2f" : "$%.0f", s.cost), s.cost, b.cost, "at API prices").help("What these tokens would cost through the API. Not your bill.") }
            else { figure("CREDITS", Int(s.credits.rounded()).formatted(), s.credits, b.credits, "used on this Mac").help("AI credits used by the Copilot command-line tool on this Mac.") }
        }.frame(maxHeight: .infinity).card()
    }
    private var rule: some View { Rectangle().fill(Ink.line).frame(width: 1, height: 44) }
    private func figure(_ name: String, _ value: String, _ now: Double, _ before: Double, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).eyebrow()
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.text).lineLimit(1).minimumScaleFactor(0.7)
                if before > 0 { let c = Int(((now - before) / before * 100).rounded()); Text("\(c >= 0 ? "↗" : "↘")\(abs(c) > 999 ? ">999" : "\(abs(c))")%").font(.system(size: 9, weight: .semibold)).foregroundStyle(c >= 0 ? Ink.moss : Ink.coral).help("Compared with the period before") }
            }
            Text(detail).font(.system(size: 9.5)).foregroundStyle(Ink.soft).lineLimit(1)
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
    }

    nonisolated private static func slots(_ events: [UsageEvent], _ span: Span) -> [Slot] {
        let c = Calendar.current, today = c.startOfDay(for: Date())
        func key(_ d: Date) -> String { span == .day ? "\(c.component(.hour, from: d))" : span == .year ? String(Days.key(d).prefix(7)) : Days.key(d) }
        let dates: [Date] = switch span {
        case .day: (0..<24).compactMap { c.date(byAdding: .hour, value: $0, to: today) }
        case .year: (0..<12).reversed().compactMap { c.date(byAdding: .month, value: -$0, to: today) }
        default: Days.trailing(span.days, ending: Date())
        }
        var out = dates.enumerated().map { i, d -> Slot in
            switch span {
            case .day: Slot(label: d.formatted(date: .omitted, time: .shortened), axis: i % 4 == 0 ? String(format: "%02d:00", i) : nil)
            case .week: Slot(label: d.formatted(.dateTime.day().month(.abbreviated)), axis: d.formatted(.dateTime.weekday(.abbreviated)))
            case .month: Slot(label: d.formatted(.dateTime.day().month(.abbreviated)), axis: i % 5 == 0 ? d.formatted(.dateTime.day().month(.abbreviated)) : nil)
            case .year: Slot(label: d.formatted(.dateTime.month(.wide).year()), axis: d.formatted(.dateTime.month(.abbreviated)))
            }
        }
        let index = Dictionary(dates.enumerated().map { (key($1), $0) }, uniquingKeysWith: { a, _ in a })
        for e in events { if let i = index[key(e.time)] { if e.kind == .tool { out[i].tools += 1 } else { out[i].messages += 1 }; out[i].tokens += e.tokens } }
        return out
    }
    /// Every window of every plan side by side: what is left, not what is gone.
    private var limits: some View {
        TimelineView(.periodic(from: .now, by: 30)) { c in
            HStack(spacing: 9) {
                ForEach(Plans.Service.allCases) { s in
                    let r = plans.readings[s]
                    if let w = r?.windows, !w.isEmpty { ForEach(w.prefix(2)) { window(s, $0, c.date, old: r?.problem) } }
                    else if r?.installed != false { note(s, r?.problem ?? "Checking what's left…") }
                }
            }
        }
    }
    private func window(_ s: Plans.Service, _ w: PlanWindow, _ now: Date, old: String?) -> some View {
        let left = w.leftPercent(at: now)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(s.rawValue.uppercased()) · \(w.name == "5-hour session" ? "5H" : w.name.uppercased())").eyebrow().lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 3) { Text("\(Int(left))%").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.text); Text("left").font(.system(size: 11)).foregroundStyle(Ink.soft); if let old { Image(systemName: "exclamationmark.circle").font(.system(size: 9)).foregroundStyle(Ink.coral).help("Last known. \(old)") } }
            Bar(value: left / 100, tint: Ink.left(left), height: 5)
            ForEach(detail(w, now), id: \.self) { Text($0).font(.system(size: 10)).foregroundStyle(Ink.soft).lineLimit(1).minimumScaleFactor(0.8) }
        }.padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).card(12).accessibilityElement(children: .combine)
    }
    private func note(_ s: Plans.Service, _ t: String) -> some View { VStack(alignment: .leading, spacing: 4) { Text(s.rawValue.uppercased()).eyebrow(); Text(t).font(.system(size: 10)).foregroundStyle(Ink.soft).lineLimit(4) }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card(12).help(t) }
    private func detail(_ w: PlanWindow, _ now: Date) -> [String] {
        var out: [String] = []
        if let t = w.total, let u = w.used {
            out.append("\(Int(max(0, t - u)).formatted()) of \(Int(t).formatted()) credits left")
            if let n = usage.copilotTokens(w) { out.append("≈ \(Format.compact(n)) tokens · resets \(w.resetsAt?.formatted(.dateTime.day().month(.abbreviated)) ?? "monthly")"); return out }
        }
        guard let d = w.resetsAt else { return out }
        let left = d.timeIntervalSince(now)
        out.append(left <= 0 ? "Just reset" : "Resets in \(Format.duration(left))")
        if left > 0, w.total == nil { out.append(left < 86400 ? "at \(d.formatted(date: .omitted, time: .shortened))" : d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())) }
        return out
    }
}

// MARK: - Calendar

struct DockCalendar: View {
    @EnvironmentObject var store: CalendarStore
    @EnvironmentObject var panel: PanelState
    @State private var draft: CalendarStore.Draft?
    private let red = Ink.lamp(0xF0342B), c = Calendar.current

    var body: some View {
        if let d = draft { EventForm(draft: d) { draft = nil } } else {
            Screen(tool: .calendar) {
                if store.events, !panel.calendarSetup {
                    Dot("gearshape.fill", "Accounts and meeting alerts") { panel.calendarSetup = true }
                    Dot("plus", "New event", fill: red) {
                        let hour = c.component(.hour, from: Date()) + 1, start = c.date(bySettingHour: min(23, hour), minute: 0, second: 0, of: store.day) ?? store.day
                        draft = .init(start: start, end: start.addingTimeInterval(3600), calendar: store.defaultCalendar)
                    }
                }
            } content: {
                if !store.events || panel.calendarSetup { CalendarAccess() } else {
                    VStack(alignment: .leading, spacing: 9) {
                        controls
                        if panel.calendarMonth { month } else { week; agenda }
                    }
                }
            }
        }
    }
    private var controls: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
            Text(store.day, format: .dateTime.month(.wide)).font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.text)
            Menu(String(c.component(.year, from: store.day))) { let y = c.component(.year, from: Date()); ForEach((y - 2)...(y + 3), id: \.self) { n in Button(String(n)) { move(.year, n - c.component(.year, from: store.day)) } } }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(Ink.soft)
            }.plate()
            Dot("chevron.left", "Earlier", size: 22) { move(panel.calendarMonth ? .month : .weekOfYear, -1) }
            Dot("chevron.right", "Later", size: 22) { move(panel.calendarMonth ? .month : .weekOfYear, 1) }
            Spacer()
            Button("Today") { store.day = c.startOfDay(for: Date()) }.buttonStyle(Cap(fill: red.opacity(0.16), text: Ink.coral, height: 24)).ground(12)
            Segments(options: [false, true], title: { $0 ? "Month" : "Week" }, pick: $panel.calendarMonth)
        }.frame(height: 26)
    }
    private func move(_ unit: Calendar.Component, _ n: Int) { if let d = c.date(byAdding: unit, value: n, to: store.day) { store.day = c.startOfDay(for: d) } }
    private func dots(_ d: Date) -> some View { HStack(spacing: 2) { ForEach(Array((store.marks[Days.key(d)] ?? []).prefix(3).enumerated()), id: \.offset) { Circle().fill($1).frame(width: 4, height: 4) } }.frame(height: 4) }
    private func number(_ d: Date, _ size: CGFloat, faded: Bool = false) -> some View {
        let on = c.isDate(d, inSameDayAs: store.day), today = c.isDateInToday(d)
        return Text(d, format: .dateTime.day()).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(on ? Ink.lamp(0x141416) : today ? Ink.coral : faded ? Ink.soft.opacity(0.5) : Ink.text)
            .frame(width: size, height: size).background(on ? Ink.lamp(0xDCDCE0) : today ? red.opacity(0.2) : .clear, in: Circle())
    }
    private var week: some View {
        let start = c.dateInterval(of: .weekOfYear, for: store.day)?.start ?? store.day
        return HStack(spacing: 7) {
            ForEach((0..<7).compactMap { c.date(byAdding: .day, value: $0, to: start) }, id: \.self) { d in
                Button { store.day = d } label: {
                    VStack(spacing: 2) { Text(d, format: .dateTime.weekday(.abbreviated)).font(.system(size: 10, weight: .medium)).foregroundStyle(c.isDateInToday(d) ? Ink.coral : Ink.soft); number(d, 25); dots(d) }.frame(maxWidth: .infinity).frame(height: 58).card(11).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(d.formatted(date: .complete, time: .omitted))
            }
        }
    }
    private var month: some View {
        let first = c.dateInterval(of: .month, for: store.day)?.start ?? store.day, start = c.dateInterval(of: .weekOfYear, for: first)?.start ?? first
        let days = (0..<42).compactMap { c.date(byAdding: .day, value: $0, to: start) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 3) {
            ForEach(Array(days.prefix(7).enumerated()), id: \.offset) { _, d in Text(d, format: .dateTime.weekday(.narrow)).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft) }
            ForEach(days, id: \.self) { d in
                Button { store.day = d; panel.calendarMonth = false } label: { VStack(spacing: 0) { number(d, 24, faded: !c.isDate(d, equalTo: first, toGranularity: .month)); dots(d) }.frame(maxWidth: .infinity).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(d.formatted(date: .complete, time: .omitted))
            }
        }.padding(10).frame(maxHeight: .infinity, alignment: .top).card()
    }
    @ViewBuilder private var agenda: some View {
        let name = c.isDateInToday(store.day) ? "TODAY" : c.isDateInTomorrow(store.day) ? "TOMORROW" : store.day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)).uppercased()
        Text(name).eyebrow().plate()
        if let e = store.error { Text(e).font(.system(size: 11)).foregroundStyle(Ink.coral) }
        if store.items.isEmpty { Empty(symbol: "calendar", title: "Nothing scheduled", detail: "Press + to add an event.") } else {
            Scroller { LazyVStack(spacing: 6) { ForEach(store.items) { row($0) } } }
        }
    }
    private func row(_ a: Agenda) -> some View {
        HStack(spacing: 8) {
            Capsule().fill(a.color).frame(width: 3, height: 34)
            HStack(spacing: 11) {
                if let r = a.reminder { Button { store.complete(r) } label: { Image(systemName: "circle").foregroundStyle(a.color) }.buttonStyle(.plain).accessibilityLabel("Complete \(a.title)") }
                else { Image(systemName: a.allDay ? "sun.max.fill" : "calendar").font(.system(size: 12)).foregroundStyle(a.color).frame(width: 16) }
                VStack(alignment: .leading, spacing: 1) { Text(a.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1); Text(when(a)).font(.system(size: 10.5)).foregroundStyle(Ink.soft) }
                Spacer(); Text(a.allDay ? "All day" : (a.end ?? a.start)?.formatted(date: .omitted, time: .shortened) ?? "").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.text)
            }.padding(.horizontal, 11).frame(height: 40).card(10)
        }
    }
    private func when(_ a: Agenda) -> String {
        guard !a.allDay, let s = a.start else { return a.reminder == nil ? "All day" : "Reminder" }
        let left = s.timeIntervalSinceNow, over = (a.end ?? s).timeIntervalSinceNow < 0
        return s.formatted(date: .omitted, time: .shortened) + (left > 0 ? " · in \(Format.duration(left))" : over ? " · ended" : " · now")
    }
}

struct EventForm: View {
    @State var draft: CalendarStore.Draft
    let done: () -> Void
    @EnvironmentObject var store: CalendarStore
    @FocusState private var focused: Bool
    var body: some View {
        let list = store.accounts.flatMap(\.calendars).filter(\.writable), chosen = list.first { $0.id == draft.calendar }, blank = draft.title.trimmingCharacters(in: .whitespaces).isEmpty
        VStack(spacing: 9) {
            HStack { Button("Cancel", action: done).buttonStyle(.plain).foregroundStyle(Ink.soft); Spacer(); Text("New Event").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text); Spacer(); Button("Save") { if store.add(draft) { store.day = Calendar.current.startOfDay(for: draft.start); done() } }.buttonStyle(.plain).foregroundStyle(blank ? Ink.soft : Ink.coral).fontWeight(.semibold).disabled(blank) }.font(.system(size: 12)).frame(height: 28)
            HStack(spacing: 8) { Capsule().fill(chosen?.color ?? Ink.sky).frame(width: 3, height: 20); TextField("", text: $draft.title, prompt: Text("Title").foregroundStyle(Ink.soft)).textFieldStyle(.plain).font(.system(size: 14, weight: .medium)).focused($focused).accessibilityLabel("Title") }.padding(.horizontal, 12).frame(height: 38).card(11)
            VStack(spacing: 7) {
                line("All-day") { Toggle("All-day", isOn: $draft.allDay).labelsHidden().toggleStyle(.switch).controlSize(.mini) }
                line("Starts") { DatePicker("Starts", selection: $draft.start, displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute]).labelsHidden() }
                line("Ends") { DatePicker("Ends", selection: $draft.end, in: draft.start..., displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute]).labelsHidden() }
            }.padding(11).card(11)
            line("Calendar") { Menu(chosen?.name ?? "Default") { ForEach(list) { i in Button(i.name) { draft.calendar = i.id } } }.fixedSize() }.padding(.horizontal, 11).frame(height: 36).card(11)
            VStack(spacing: 0) { field("Add location", $draft.place); Divider().opacity(0.5); field("Add notes", $draft.notes) }.padding(.horizontal, 12).card(11)
            if let e = store.error { Text(e).font(.system(size: 11)).foregroundStyle(Ink.coral) }
            Spacer(minLength: 0)
        }.foregroundStyle(Ink.text).onAppear { focused = true }
            .onChange(of: draft.start) { old, new in draft.end = new.addingTimeInterval(max(0, draft.end.timeIntervalSince(old))) }
    }
    private func line<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View { HStack { Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.text); Spacer(); v() } }
    private func field(_ p: String, _ t: Binding<String>) -> some View { TextField("", text: t, prompt: Text(p).foregroundStyle(Ink.soft)).textFieldStyle(.plain).font(.system(size: 12)).frame(height: 32).accessibilityLabel(p) }
}

// MARK: - Timers

struct DockTimers: View {
    enum Unit: String, CaseIterable { case secs, mins, hours; var seconds: Double { [.secs: 1, .mins: 60, .hours: 3600][self]! } }
    @EnvironmentObject var timers: Timers
    @State private var name = ""
    @State private var value = 25
    @State private var unit = Unit.mins
    @State private var dragged = 0
    private let green = Ink.green(0x2FBF55)
    var body: some View {
        Screen(tool: .timers) {
            if !timers.running.isEmpty { HStack(spacing: 5) { Circle().fill(Ink.moss).frame(width: 6, height: 6); Text("\(timers.running.count) running") }.font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.text).padding(.horizontal, 10).frame(height: 22).glass(Capsule()) }
        } content: { HStack(spacing: 10) { setup.frame(width: 226); list } }
    }
    private var length: Double { Double(value) * unit.seconds }
    private var setup: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) { Image(systemName: "tag.fill").font(.system(size: 10)).foregroundStyle(Ink.soft); TextField("", text: $name, prompt: Text("Name this timer").foregroundStyle(Ink.soft)).textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(Ink.text).onSubmit(start).accessibilityLabel("Timer name") }.padding(.horizontal, 10).frame(height: 28).background(Ink.line.opacity(0.7), in: Capsule())
            HStack(spacing: 14) {
                VStack(spacing: 2) { step(-2, 15, 0.12); step(-1, 27, 0.4); Text("\(value)").font(.system(size: 40, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.text).contentTransition(.numericText()); step(1, 27, 0.4); step(2, 15, 0.12) }.frame(width: 84)
                Menu { ForEach(Unit.allCases, id: \.self) { u in Button(u.rawValue) { unit = u } } } label: { Text(unit.rawValue).font(.system(size: 22, weight: .medium)) }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(Ink.soft)
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 3).onChanged { g in let n = Int(-g.translation.height / 14); if n != dragged { set(value + n - dragged); dragged = n } }.onEnded { _ in dragged = 0 })
                .accessibilityElement(children: .contain).accessibilityLabel("Length")
            HStack(spacing: 5) { ForEach([1, 5, 10, 25, 45], id: \.self) { m in let on = unit == .mins && value == m; Button("\(m)m") { unit = .mins; value = m }.buttonStyle(.plain).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(on ? Ink.lamp(0x141416) : Ink.text).frame(maxWidth: .infinity).frame(height: 24).background(on ? Ink.lamp(0xDCDCE0) : Ink.line, in: Capsule()) } }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                TimelineView(.periodic(from: .now, by: 1)) { c in VStack(alignment: .leading, spacing: 1) { Text("ENDS").eyebrow(); Text(c.date.addingTimeInterval(length).formatted(date: .omitted, time: .shortened)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text) } }
                Spacer(); Button("Start", action: start).buttonStyle(.plain).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.moss).frame(width: 88, height: 36).background(green.opacity(0.24), in: Capsule())
            }
        }.padding(11).frame(maxHeight: .infinity).card()
    }
    private func set(_ v: Int) { withAnimation(.snappy(duration: 0.15)) { value = min(unit == .hours ? 24 : 600, max(1, v)) } }
    private func step(_ n: Int, _ size: CGFloat, _ o: Double) -> some View { Button { set(value + n) } label: { Text(value + n > 0 ? "\(value + n)" : " ").font(.system(size: size, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.text.opacity(o)) }.buttonStyle(.plain).accessibilityLabel(n > 0 ? "\(n) more" : "\(-n) fewer") }
    private func start() { let n = name.trimmingCharacters(in: .whitespaces); timers.add(NotchTimer(name: n.isEmpty ? "Timer" : n, kind: .countdown, length: length)); name = "" }

    private var list: some View {
        let ready = [NotchTimer(name: "Pomodoro", kind: .countdown, length: 1500, hue: 1), NotchTimer(name: "Stopwatch", kind: .stopwatch, hue: 2), NotchTimer(name: "Hydration", kind: .reminder, length: 3600, hue: 3)].filter { p in !timers.items.contains { $0.name == p.name } }
        return Scroller {
            VStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 0.5)) { c in VStack(spacing: 8) { ForEach(timers.items) { active($0, c.date) } } }
                ForEach(ready) { idle($0) }
            }.padding(1.5)
        }
    }
    private func badge(_ t: NotchTimer, _ c: Color) -> some View { RoundedRectangle(cornerRadius: 8).fill(c.opacity(0.24)).frame(width: 32, height: 32).overlay(Image(systemName: t.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(c)) }
    private func active(_ t: NotchTimer, _ now: Date) -> some View {
        let c = Ink.hue(t.hue), shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 7) {
            HStack(spacing: 10) {
                badge(t, c)
                VStack(alignment: .leading, spacing: 1) { Text(t.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(c).lineLimit(1); Text(detail(t, now)).font(.system(size: 10.5)).foregroundStyle(Ink.soft) }
                Spacer(); Button { timers.remove(t.id) } label: { Circle().fill(c).frame(width: 30, height: 30).overlay(Image(systemName: "stop.fill").font(.system(size: 11)).foregroundStyle(.black.opacity(0.75))) }.buttonStyle(.plain).help("Stop and remove").accessibilityLabel("Stop \(t.name)")
            }
            ZStack {
                HStack { Button(t.isRunning ? "Pause" : "Resume") { timers.toggle(t.id) }.buttonStyle(Cap(fill: c.opacity(0.22), text: c)); Spacer(); if t.kind == .countdown { Button("+1 min") { timers.extend(t.id, 60) }.buttonStyle(Cap()) } else { Button("Reset") { timers.reset(t.id); if !t.isRunning { return }; timers.toggle(t.id) }.buttonStyle(Cap()) } }
                Text(Format.clock(t.display(at: now))).font(.system(size: 25, weight: .bold)).monospacedDigit().foregroundStyle(t.isRunning ? Ink.text : Ink.soft)
            }
        }.padding(11).background(c.opacity(0.11), in: shape).ground(14).overlay(shape.strokeBorder(c.opacity(0.25), lineWidth: 1))
            .overlay { if t.kind != .stopwatch { shape.trim(from: 0, to: 1 - t.progress(at: now)).stroke(c, style: .init(lineWidth: 2.5, lineCap: .round)) } }
    }
    private func idle(_ t: NotchTimer) -> some View {
        let c = Ink.hue(t.hue)
        return HStack(spacing: 10) {
            badge(t, c); VStack(alignment: .leading, spacing: 1) { Text(t.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(c); Text(["Pomodoro": "25 minutes of focus", "Stopwatch": "Ready when you are", "Hydration": "A nudge every hour"][t.name] ?? "").font(.system(size: 10.5)).foregroundStyle(Ink.soft) }
            Spacer(); Button { timers.add(t) } label: { Circle().fill(c).frame(width: 30, height: 30).overlay(Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(.black.opacity(0.75))) }.buttonStyle(.plain).accessibilityLabel("Start \(t.name)")
        }.padding(.horizontal, 11).frame(height: 50).background(c.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).ground(14)
    }
    private func detail(_ t: NotchTimer, _ now: Date) -> String {
        switch t.kind {
        case .stopwatch: t.isRunning ? "Counting up" : "Paused"; case .reminder: "Every \(Format.duration(t.length))"
        case .countdown: t.isRunning ? "Ends \(now.addingTimeInterval(t.remaining(at: now)).formatted(date: .omitted, time: .shortened))" : t.remaining(at: now) <= 0 ? "Finished" : "Paused"
        }
    }
}

// MARK: - Weather

struct DockWeather: View {
    @EnvironmentObject var weather: Weather
    @EnvironmentObject var settings: Settings
    @State private var changing = false
    @State private var query = ""
    var body: some View {
        Screen(tool: .weather) {
            if weather.loading { ProgressView().controlSize(.mini) }
            Dot("arrow.clockwise", "Update") { Task { await weather.refresh(force: true) } }
            Segments(options: [false, true], title: { $0 ? "°F" : "°C" }, pick: $settings.p.fahrenheit)
        } content: {
            if settings.p.place != nil, !changing, let f = weather.forecast, let p = settings.p.place { report(f, p) }
            else if settings.p.place == nil || changing { search }
            else { Empty(symbol: "cloud.sun", title: weather.error == nil ? "Loading the forecast" : "No forecast", detail: weather.error ?? "One moment.", button: weather.error == nil ? nil : ("Try again", { Task { await weather.refresh(force: true) } })) }
        }.task { weather.locateFirst(); await weather.refresh() }
    }
    private var search: some View {
        VStack(spacing: 7) {
            HStack {
                SearchBox(prompt: "Start typing a city", text: $query, height: 32).onChange(of: query) { weather.suggest(query) }.onSubmit { if let c = weather.cities.first { choose(c) } else { Task { await weather.search(query) } } }
                Button { weather.locate() } label: { HStack(spacing: 5) { if weather.locating { ProgressView().controlSize(.mini) } else { Image(systemName: "location.fill").font(.system(size: 9)) }; Text("Use my location") } }.buttonStyle(Cap(fill: Ink.brand, height: 30)).disabled(weather.locating)
                if changing { Button("Cancel") { leave() }.buttonStyle(Cap(height: 30)) }
            }
            if let e = weather.error {
                HStack(spacing: 8) { Text(e).font(.system(size: 11)).foregroundStyle(Ink.coral); if weather.locationOff { Button("Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!) }.buttonStyle(Cap(height: 22)) } }.plate()
            }
            if weather.cities.isEmpty { Empty(symbol: "mappin.and.ellipse", title: weather.locating ? "Finding you" : "Where are you?", detail: weather.locating ? "If macOS asks, choose Allow. You can also type a city." : "Type the first letters of your city, or use your location. Open-Meteo only gets rounded coordinates.") } else {
                ForEach(weather.cities) { c in Button { choose(c) } label: { HStack { Text(c.name).h1(); Text(c.detail).small(); Spacer() }.lineLimit(1).padding(.horizontal, 12).frame(height: 38).card(11).contentShape(Rectangle()) }.buttonStyle(.plain) }; Spacer(minLength: 0)
            }
        }.onChange(of: settings.p.place) { leave() }
    }
    private func choose(_ c: Weather.City) { Task { if await weather.pick(c) { leave() } } }
    private func leave() { changing = false; query = ""; weather.suggest("") }
    private func sky(_ f: Forecast) -> [Color] {
        if f.current.is_day == 0 { return [Ink.lamp(0x141B3C), Ink.lamp(0x3A4670)] }
        return f.current.weather_code >= 3 ? [Ink.lamp(0x59636F), Ink.lamp(0x7C8794)] : [Ink.lamp(0x2169B8), Ink.lamp(0x5B9FD4)]
    }
    private func label(_ f: Forecast, _ t: Double, _ format: String) -> String { let d = DateFormatter(); d.timeZone = TimeZone(identifier: f.timezone) ?? .current; d.setLocalizedDateFormatFromTemplate(format); return d.string(from: Date(timeIntervalSince1970: t)) }
    private var plain: Bool { Ink.theme == .dock }
    private func glass<V: View>(@ViewBuilder _ v: () -> V) -> some View { v().background(plain ? .black.opacity(0.22) : Ink.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }
    /// White clouds would vanish on a light theme, so there the parts of a symbol get the theme's own colours.
    @ViewBuilder private func symbol(_ code: Int?, day: Bool = true, _ size: CGFloat) -> some View {
        let name = Weather.describe(code ?? -1, day: day).1, i = Image(systemName: name)
        if Ink.theme != .potter { i.symbolRenderingMode(.multicolor).font(.system(size: size)) } else {
            let sun = Ink.lamp(0xD98A12), cloud = Ink.lamp(0x6F7F8C), rest = Ink.sky
            i.symbolRenderingMode(.palette).font(.system(size: size)).foregroundStyle(name.hasPrefix("sun") ? sun : name.hasPrefix("moon") ? rest : cloud, name.contains("sun") || name.contains("bolt") ? sun : rest, rest)
        }
    }

    /// The sky itself in Dock. In a picture theme one pane of glass, so the picture stays the picture.
    @ViewBuilder private func report(_ f: Forecast, _ place: Place) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let all = HStack(spacing: 12) { now(f, place).frame(width: 184); VStack(spacing: 10) { hourly(f); daily(f) } }.padding(12).frame(maxHeight: .infinity)
        if plain { all.foregroundStyle(.white).background(LinearGradient(colors: sky(f), startPoint: .top, endPoint: .bottom), in: shape) } else { all.foregroundStyle(Ink.text).glass(shape) }
    }
    private func now(_ f: Forecast, _ place: Place) -> some View {
        let about = Weather.describe(f.current.weather_code, day: f.current.is_day == 1), rain = f.daily.precipitation_probability_max?.first ?? nil, uv = f.daily.uv_index_max?.first ?? nil
        return VStack(alignment: .leading, spacing: 3) {
            Button { changing = true } label: { HStack(spacing: 5) { Image(systemName: place.auto == true ? "location.fill" : "mappin").font(.system(size: 10)); Text(place.name).font(.system(size: 15, weight: .semibold)).lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.7) }.contentShape(Rectangle()) }.buttonStyle(.plain).help("Change city")
            Text(label(f, Date().timeIntervalSince1970, "EEEE d MMM")).font(.system(size: 11, weight: .medium)).opacity(0.85)
            Text(weather.degrees(f.current.temperature_2m)).font(.system(size: 62, weight: .thin)).frame(height: 66)
            HStack(spacing: 6) { symbol(f.current.weather_code, day: f.current.is_day == 1, 14); Text(about.0).font(.system(size: 14, weight: .semibold)) }
            Text("H:\(weather.degrees(f.daily.temperature_2m_max.first ?? nil))  L:\(weather.degrees(f.daily.temperature_2m_min.first ?? nil))").font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible())], spacing: 7) {
                if let rain { small("drop.fill", "RAIN", "\(Int(rain))%") } else { small("wind", "WIND", "\(Int(f.current.wind_speed_10m)) km/h") }
                if let uv { small("sun.max.fill", "UV", "\(Int(uv.rounded())) \(uv < 3 ? "Low" : uv < 6 ? "Moderate" : uv < 8 ? "High" : "Very high")") } else { small("humidity.fill", "HUMIDITY", "\(Int(f.current.relative_humidity_2m))%") }
                if let s = f.daily.sunrise.first { small("sunrise.fill", "SUNRISE", label(f, s, "jmm")) }; if let s = f.daily.sunset.first { small("sunset.fill", "SUNSET", label(f, s, "jmm")) }
            }
        }
    }
    private func small(_ s: String, _ t: String, _ v: String) -> some View { glass { VStack(alignment: .leading, spacing: 2) { Label(t, systemImage: s).font(.system(size: 8.5, weight: .semibold)).opacity(0.8); Text(v).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7) }.padding(8).frame(maxWidth: .infinity, alignment: .leading) } }
    private func hourly(_ f: Forecast) -> some View {
        let first = f.hourly.time.firstIndex { $0 > Date().timeIntervalSince1970 - 3600 } ?? 0, hours = Array(f.hourly.time.indices.dropFirst(first).prefix(24))
        let change = hours.dropFirst().first { Weather.describe(f.hourly.weather_code[$0] ?? -1).0 != Weather.describe(f.current.weather_code).0 }
        return glass {
            VStack(alignment: .leading, spacing: 7) {
                Label(change.map { "\(Weather.describe(f.hourly.weather_code[$0] ?? -1).0) expected around \(label(f, f.hourly.time[$0], "j"))." } ?? "No change expected in the next day.", systemImage: "clock").font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Divider().overlay(plain ? .white.opacity(0.2) : Ink.text.opacity(0.18))
                Scroller(.horizontal, showsIndicators: false) { HStack(spacing: 17) { ForEach(hours, id: \.self) { i in VStack(spacing: 6) { Text(label(f, f.hourly.time[i], "j")).font(.system(size: 10, weight: .semibold)); symbol(f.hourly.weather_code[i], 14).frame(height: 16); Text(weather.degrees(f.hourly.temperature_2m[i])).font(.system(size: 12, weight: .semibold)) } } } }
            }.padding(10)
        }
    }
    private func daily(_ f: Forecast) -> some View {
        let days = Array(f.daily.time.indices.prefix(7)), lo = days.compactMap { f.daily.temperature_2m_min[$0] }.min() ?? 0, hi = days.compactMap { f.daily.temperature_2m_max[$0] }.max() ?? 1, span = max(1, hi - lo)
        return glass {
            VStack(alignment: .leading, spacing: 0) {
                Label("7-DAY FORECAST", systemImage: "calendar").font(.system(size: 9, weight: .semibold)).opacity(0.8).padding(.bottom, 3)
                ForEach(days, id: \.self) { i in
                    let a = f.daily.temperature_2m_min[i], b = f.daily.temperature_2m_max[i], wet = f.daily.precipitation_probability_max.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? 0
                    HStack(spacing: 8) {
                        Text(i == 0 ? "Today" : label(f, f.daily.time[i], "EEE")).font(.system(size: 12, weight: .semibold)).frame(width: 44, alignment: .leading)
                        symbol(f.daily.weather_code[i], 13).frame(width: 20); Text(wet >= 20 ? "\(Int(wet))%" : "").font(.system(size: 9, weight: .bold)).foregroundStyle(plain ? Ink.lamp(0x9FE0FF) : Ink.sky).frame(width: 26, alignment: .leading)
                        Text(weather.degrees(a)).font(.system(size: 12, weight: .semibold)).opacity(0.7).frame(width: 28, alignment: .trailing)
                        GeometryReader { g in Capsule().fill(plain ? .black.opacity(0.25) : Ink.text.opacity(0.16)); if let a, let b { Capsule().fill(LinearGradient(colors: [Ink.lamp(0x6CCB8B), Ink.lamp(0xE7CF4F), Ink.lamp(0xF0A33C)], startPoint: .leading, endPoint: .trailing)).frame(width: max(5, g.size.width * (b - a) / span)).offset(x: g.size.width * (a - lo) / span) } }.frame(height: 4)
                        Text(weather.degrees(b)).font(.system(size: 12, weight: .semibold)).frame(width: 28, alignment: .trailing)
                    }.frame(maxHeight: .infinity)
                }
            }.padding(10)
        }
    }
}
