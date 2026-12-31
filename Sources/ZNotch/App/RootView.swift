import ZNotchCore
import SwiftUI

struct RootView: View {
    @ObservedObject private var iron = Film.iron
    @ObservedObject private var film = Film.mine
    @EnvironmentObject var panel: PanelState
    @EnvironmentObject var timers: Timers
    @EnvironmentObject var hud: HUD
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var todos: Todos
    @Environment(\.model) var model

    static let wing: CGFloat = 86, tickerHeight: CGFloat = 30, flagHeight: CGFloat = 62
    /// Size of the closed shape: just the notch, wider with a live activity, taller with a ticker.
    @MainActor static func closedSize(_ m: Model) -> CGSize { size(m.panel, live: m.hud.level != nil || !m.timers.running.isEmpty || m.panel.soon != nil || !m.panel.calls.isEmpty) }
    @MainActor static func size(_ p: PanelState, live: Bool) -> CGSize {
        if p.announcing { return CGSize(width: max(450, p.notch.width + 12 + wing * 2), height: p.notch.height + flagHeight) }
        return CGSize(width: p.notch.width + 12 + (live ? wing * 2 : p.ticker != nil ? 120 : 0), height: p.notch.height + (p.ticker != nil ? tickerHeight : 0))
    }

    var body: some View {
        let live = hud.level != nil || !timers.running.isEmpty || panel.soon != nil || !panel.calls.isEmpty
        let size = panel.expanded ? NotchController.open(model) : Self.size(panel, live: live)
        let shape = NotchShape(ear: panel.expanded ? 12 : 6, radius: panel.expanded ? 26 : panel.announcing ? 20 : 10)
        ZStack(alignment: .top) {
            shape.fill(panel.expanded ? Ink.card : .black)
            if panel.expanded { DockPanel(size: size).transition(.opacity.animation(.easeOut(duration: 0.16))) }
            else { ClosedView(live: live).transition(.opacity.animation(.easeIn(duration: 0.12))) }
        }
        .frame(width: size.width, height: size.height).clipShape(shape)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: size.height)
        .id("\(settings.p.theme.rawValue)\(settings.p.theme == .film ? film.version : settings.p.theme == .iron ? iron.version : 0)").fontDesign(Ink.letters)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Without this some symbols keep their own colour and ignore the tint.
        .symbolRenderingMode(.monochrome)
    }
}

/// What sits beside the closed notch: a level change, or the running timers taking turns.
struct ClosedView: View {
    let live: Bool
    @EnvironmentObject var panel: PanelState
    @EnvironmentObject var timers: Timers
    @EnvironmentObject var hud: HUD
    var body: some View {
        VStack(spacing: 0) {
            // A ZStack keeps its height even when empty. That row is behind the camera, so text must never move up into it.
            ZStack {
                if let l = hud.level {
                    wings { Image(systemName: l.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.glow) }
                        right: { Capsule().fill(.white.opacity(0.2)).frame(width: 60, height: 5).overlay(alignment: .leading) { Capsule().fill(Ink.glow).frame(width: 60 * l.value) } }
                        .accessibilityElement().accessibilityLabel("\(l.label) \(Int(l.value * 100)) percent")
                } else if let c = panel.calls.first, !panel.announcing {
                    wings { HStack(spacing: 6) { AgentMark(tool: c.tool, size: 16); Text(c.tool.rawValue).font(.system(size: 10, weight: .semibold)).lineLimit(1) } }
                        right: { Text(panel.calls.count > 1 ? "\(panel.calls.count) waiting" : "needs you").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.lamp(0xFFB454)) }
                        .accessibilityElement().accessibilityLabel("\(c.tool.rawValue) needs your input")
                } else if live {
                    TimelineView(.periodic(from: .now, by: 1)) { c in
                        // A meeting that is about to start takes its turn with the running timers.
                        let r = timers.running, turns = r.count + (panel.soon == nil ? 0 : 1), turn = turns == 0 ? 0 : Int(c.date.timeIntervalSince1970 / 4) % turns
                        if let m = panel.soon, turn == r.count {
                            wings {
                                HStack(spacing: 5) { Image(systemName: "calendar").font(.system(size: 10, weight: .semibold)).foregroundStyle(Tool.calendar.tint); Text(m.title).font(.system(size: 10, weight: .medium)).lineLimit(1) }
                            } right: { Text("in " + Format.clock(m.start.timeIntervalSince(c.date))).font(.num(11)).foregroundStyle(Tool.calendar.tint) }
                        } else if turn < r.count {
                            let t = r[turn]
                            wings {
                                HStack(spacing: 5) { TimerMark(timer: t, count: r.count); Text(t.name).font(.system(size: 10, weight: .medium)).lineLimit(1) }
                            } right: {
                                VStack(spacing: 2) {
                                    Text(Format.clock(t.display(at: c.date))).font(.num(11))
                                    if t.kind != .stopwatch { Capsule().fill(.white.opacity(0.2)).frame(width: 46, height: 2).overlay(alignment: .leading) { Capsule().fill(Ink.hue(t.hue)).frame(width: 46 * t.progress(at: c.date)) } }
                                }
                            }.environment(\.colorScheme, .dark)
                        }
                    }
                }
            }.frame(height: panel.notch.height)
            if panel.announcing { Announcement().padding(.horizontal, 14).padding(.bottom, 8).frame(height: RootView.flagHeight) }
            else if let t = panel.ticker { LEDStrip(text: t.text, style: t.style, rows: 14, speed: t.speed).padding(.horizontal, 14).frame(height: RootView.tickerHeight - 6).accessibilityLabel(t.text) }
            Spacer(minLength: 0)
        }.foregroundStyle(Ink.frameText)
    }
    private func wings<L: View, R: View>(@ViewBuilder left: () -> L, @ViewBuilder right: () -> R) -> some View {
        HStack(spacing: 0) {
            left().padding(.leading, 14).frame(width: RootView.wing + 6, alignment: .leading)
            Spacer(minLength: 0)
            right().padding(.trailing, 14).frame(width: RootView.wing + 6, alignment: .trailing)
        }
    }
}

/// Announces a meeting: what, when, and a way in.
struct FlagView: View {
    let alert: MeetingAlerts.Alert
    @EnvironmentObject var meetings: Meetings
    var body: some View {
        let m = alert.meeting
        HStack(spacing: 11) {
            Pennant().fill(LinearGradient(colors: Ink.banner, startPoint: .top, endPoint: .bottom)).frame(width: 30, height: 40)
                .overlay { Group { if Ink.theme == .dock { Image(nsImage: ZeeMark.plain) } else { Image(systemName: Tool.home.symbol(in: Ink.theme)).font(.system(size: 13)) } }.foregroundStyle(.white).offset(y: -4) }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.frameText).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { c in
                    let left = m.start.timeIntervalSince(c.date)
                    Text(left > 0 ? "Starts in \(Format.clock(left))" : "Starting now").font(.num(12)).foregroundStyle(Ink.lamp(0xFF9D6E))
                    + Text("  \(m.start.formatted(date: .omitted, time: .shortened))\(m.calendar.isEmpty ? "" : " · " + m.calendar)").font(.system(size: 11)).foregroundStyle(Ink.frameSoft)
                }.lineLimit(1)
            }
            Spacer(minLength: 0)
            if m.link != nil {
                Button { meetings.join(m) } label: { Text("Join").font(.system(size: 12, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 14).frame(height: 28).background(Ink.lamp(0x7FD6A0), in: Capsule()) }.buttonStyle(.plain)
            }
            IconButton("xmark", "Dismiss", tint: Ink.frameSoft) { meetings.dismiss() }
        }
    }
}
/// A hanging flag with a notched tail.
struct Pennant: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: r.origin); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY - r.height * 0.22)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        }
    }
}
