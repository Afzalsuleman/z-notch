import ZNotchCore
import SwiftUI

// MARK: - Building blocks of every screen

extension View {
    /// The raised card every screen is made of. In the picture themes the picture shines through a little.
    func card(_ radius: CGFloat = 14) -> some View {
        background(Ink.raised.opacity(Ink.theme == .dock ? 1 : Ink.theme == .potter ? 0.82 : 0.76), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Ink.line.opacity(0.75), lineWidth: 1))
    }
    /// A solid ground for tinted rows, so the picture of a theme never sits behind their words.
    @ViewBuilder func ground(_ radius: CGFloat) -> some View {
        if Ink.theme == .dock { self } else { background(Ink.raised, in: RoundedRectangle(cornerRadius: radius, style: .continuous)) }
    }
    /// Keeps words readable that stand on the picture itself, without moving anything.
    @ViewBuilder func plate() -> some View {
        if Ink.theme == .dock { self } else { background { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Ink.raised.opacity(0.84)).padding(.horizontal, -7).padding(.vertical, -4) } }
    }
    /// Small spaced capitals above a figure.
    func eyebrow() -> some View { font(.system(size: 9, weight: .semibold)).tracking(0.7).foregroundStyle(Ink.soft) }
}

/// A tool as a small app tile, drawn here from shapes and system symbols.
struct AppTile: View {
    let tool: Tool
    var size: CGFloat = 24
    private func dark(_ symbol: String, _ colors: [Color], _ scale: CGFloat = 0.54) -> some View {
        Image(systemName: symbol).font(.system(size: size * scale, weight: .semibold)).foregroundStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
    }
    private var ground: [Color] {
        switch tool {
        case .files: [Ink.lamp(0x4DB4FF), Ink.lamp(0x0A5FDC)]; case .clipboard: [Ink.lamp(0xF3C35A), Ink.lamp(0xD9962B)]
        case .emoji: [Ink.lamp(0xFFFFFF), Ink.lamp(0xE6E6EA)]; default: [Ink.lamp(0x333338), Ink.lamp(0x17171A)]
        }
    }
    var body: some View { if Ink.theme == .dock { plain } else { themed } }
    private var themed: some View {
        let k = Skin.of(tool), shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous), i = Tool.allCases.firstIndex(of: tool) ?? 0
        return shape.fill(LinearGradient(colors: k.ground, startPoint: .top, endPoint: .bottom)).overlay { SkinDetail(index: i) }
            .overlay { Image(systemName: tool.symbol(in: Ink.theme)).font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(LinearGradient(colors: k.glyph, startPoint: .top, endPoint: .bottom)).shadow(color: .black.opacity(0.35), radius: 0.5, y: 0.5) }
            .overlay(shape.strokeBorder(LinearGradient(colors: k.rim, startPoint: .top, endPoint: .bottom), lineWidth: max(0.9, size / 26))).clipShape(shape)
            .frame(width: size, height: size).accessibilityHidden(true)
    }
    private var plain: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(LinearGradient(colors: ground, startPoint: .top, endPoint: .bottom))
            .overlay { glyph }
            .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .frame(width: size, height: size).accessibilityHidden(true)
    }
    @ViewBuilder private var glyph: some View {
        switch tool {
        case .home: dark("house.fill", [Ink.lamp(0xFFC24D), Ink.lamp(0xFF7A2F)])
        case .tasks: dark("checkmark.circle.fill", [Ink.lamp(0x6BE3C4), Ink.lamp(0x22A98B)], 0.6)
        case .timers: dark("clock.fill", [.white, Ink.lamp(0xC9C9CF)], 0.62)
        case .weather: Image(systemName: "cloud.sun.fill").symbolRenderingMode(.palette).font(.system(size: size * 0.52)).foregroundStyle(.white, Ink.lamp(0xFFC93C))
        case .stats: dark("waveform.path.ecg", [Ink.lamp(0x4BE07C), Ink.lamp(0x23B65A)], 0.6)
        case .screen: dark("hourglass", [Ink.lamp(0x9C8CFF), Ink.lamp(0x5E5CE6)])
        case .clipboard: dark("list.clipboard.fill", [.white, Ink.lamp(0xFFF6E2)])
        case .files: dark("tray.full.fill", [.white, Ink.lamp(0xDDEEFF)])
        case .emoji: Text("😀").font(.system(size: size * 0.62))
        case .sounds: dark("music.note", [Ink.lamp(0xFF6A88), Ink.lamp(0xF5284F)], 0.62)
        case .message: dark("message.fill", [Ink.lamp(0x6CF08A), Ink.lamp(0x1FBF4C)], 0.56)
        case .usage: dark("sparkles", [Ink.lamp(0xFFA06B), Ink.lamp(0xE8623A)], 0.58)
        case .calendar:
            Canvas { g, s in
                g.fill(Path(CGRect(x: 0, y: 0, width: s.width, height: s.height * 0.3)), with: .color(Ink.lamp(0xFF453A)))
                for r in 0..<3 { for c in 0..<4 {
                    let d = s.width * 0.09, p = CGRect(x: s.width * (0.2 + 0.18 * CGFloat(c)), y: s.height * (0.42 + 0.17 * CGFloat(r)), width: d, height: d)
                    g.fill(Path(ellipseIn: p), with: .color(r == 1 && c == 2 ? Ink.lamp(0xFF453A) : .white.opacity(0.85)))
                } }
            }
        case .notes:
            Canvas { g, s in
                g.fill(Path(CGRect(x: 0, y: 0, width: s.width, height: s.height * 0.3)), with: .color(Ink.lamp(0xFFD21F)))
                for r in 0..<3 { g.fill(Path(CGRect(x: s.width * 0.18, y: s.height * (0.45 + 0.16 * CGFloat(r)), width: s.width * 0.64, height: 1)), with: .color(.white.opacity(0.6))) }
            }
        }
    }
}

/// Segmented control: a capsule with one light pill.
struct Segments<T: Hashable>: View {
    let options: [T], title: (T) -> String
    @Binding var pick: T
    var symbol: (T) -> String? = { _ in nil }
    var tint: Color? = nil
    var body: some View {
        HStack(spacing: 1) {
            ForEach(options, id: \.self) { o in
                let on = pick == o
                Button { withAnimation(.easeOut(duration: 0.15)) { pick = o } } label: {
                    HStack(spacing: 4) { if let s = symbol(o) { Image(systemName: s).font(.system(size: 9, weight: .semibold)) }; Text(title(o)).lineLimit(1).fixedSize() }
                        .font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10).frame(height: 22)
                        .foregroundStyle(on ? (tint == nil && Ink.theme == .dock ? Ink.lamp(0x141416) : .white) : Ink.soft)
                        .background(on ? (tint ?? (Ink.theme == .dock ? Ink.lamp(0xD6D6DA) : Ink.accent)) : .clear, in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(2).background(Ink.raised, in: Capsule()).overlay(Capsule().strokeBorder(Ink.line.opacity(0.75)))
    }
}

/// A round button on the raised colour.
struct Dot: View {
    let symbol: String, label: String
    var fill: Color? = nil, size: CGFloat = 24
    let action: () -> Void
    @State private var hover = false
    init(_ symbol: String, _ label: String, fill: Color? = nil, size: CGFloat = 24, action: @escaping () -> Void) { self.symbol = symbol; self.label = label; self.fill = fill; self.size = size; self.action = action }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.44, weight: .bold)).foregroundStyle(fill == nil ? Ink.text : .white)
                .frame(width: size, height: size).background(fill ?? Ink.raised, in: Circle()).brightness(hover ? 0.08 : 0).contentShape(Circle())
        }.buttonStyle(.plain).onHover { hover = $0 }.help(label).accessibilityLabel(label)
    }
}

/// A coloured capsule button, or a quiet one without a fill.
struct Cap: ButtonStyle {
    var fill: Color? = nil, text: Color? = nil, height: CGFloat = 26
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 12).frame(height: height)
            .foregroundStyle(text ?? (fill == nil ? Ink.text : .white)).background(fill ?? Ink.line, in: Capsule()).opacity(c.isPressed ? 0.6 : 1).contentShape(Capsule())
    }
}

struct SearchBox: View {
    let prompt: String
    @Binding var text: String
    var height: CGFloat = 26
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.soft)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Ink.soft)).textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(Ink.text).accessibilityLabel(prompt)
        }.padding(.horizontal, 10).frame(height: height).background(Ink.raised, in: Capsule()).overlay(Capsule().strokeBorder(Ink.line.opacity(0.75)))
    }
}

struct Ring: View {
    let value: Double, tint: Color
    var body: some View {
        ZStack { Circle().stroke(tint.opacity(0.25), lineWidth: 3.5); Circle().trim(from: 0, to: min(1, max(0, value))).stroke(tint, style: .init(lineWidth: 3.5, lineCap: .round)).rotationEffect(.degrees(-90)) }.accessibilityHidden(true)
    }
}

/// Back, tile, title, and whatever the screen puts on the right.
struct Screen<Right: View, Content: View>: View {
    let tool: Tool
    var title: String? = nil
    @ViewBuilder var right: Right
    @ViewBuilder var content: Content
    @EnvironmentObject var panel: PanelState
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                Dot("chevron.left", "Back to Home") { panel.showSettings = false; panel.tool = .home }
                AppTile(tool: tool, size: 25); Text(title ?? tool.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text)
                Spacer(); right
            }.frame(height: 28)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

// MARK: - Frame

struct DockPanel: View {
    /// The size the panel is heading for. The screen is laid out once at that size and uncovered by the growing shape, instead of being laid out again for every frame.
    let size: CGSize
    @Environment(\.model) var model
    @EnvironmentObject var panel: PanelState
    @EnvironmentObject var settings: Settings
    var body: some View {
        let top = max(34, panel.notch.height)
        VStack(spacing: 0) {
            TopBar().frame(height: top).padding(.horizontal, 28)
            ZStack(alignment: .top) {
                if panel.showSettings { Screen(tool: .home, title: "Settings") { EmptyView() } content: { SettingsView() }.frame(height: size.height - top - 73) }
                else { DockTool(tool: panel.tool).frame(height: size.height - top - 73).id(panel.tool).transition(.opacity) }
            }.animation(.easeOut(duration: 0.14), value: panel.tool).animation(nil, value: size)
                .padding(.horizontal, 26).padding(.top, 9)
                .overlay(alignment: .top) { AnnouncementCard().padding(.horizontal, 26).padding(.top, 6) }
        }
        .frame(width: size.width).frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) { DockBar().padding(.bottom, 14) }
        // On a light panel the camera housing still shows, so draw its outline to match.
        .background(alignment: .top) { if panel.hasNotch { UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).fill(.black).frame(width: panel.notch.width, height: panel.notch.height) } }
        .modifier(Living(play: model.play, size: size))
    }
}

/// Two groups, left and right of the camera.
struct TopBar: View {
    @EnvironmentObject var panel: PanelState
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var stats: Stats
    @Environment(\.model) var model
    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { model.open(.home) } label: { ThemeMark().frame(width: 25, height: 25) }.buttonStyle(.plain).help("Home").accessibilityLabel("Home")
                bare("magnifyingglass", "Search") { model.search() }
                if settings.isOn(.files) { bare("tray.fill", "Files") { model.open(.files) } }
                bare(panel.pinned ? "pin.fill" : "pin", panel.pinned ? "Unpin panel" : "Keep panel open") { panel.pinned.toggle() }
            }
            Spacer(minLength: panel.notch.width)
            HStack(spacing: 6) {
                round("gearshape.fill", "Settings") { panel.showSettings.toggle() }
                if let b = stats.battery {
                    Text("\(b.percent)%").font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(Ink.soft).padding(.leading, 2)
                    BatteryGlyph(battery: b)
                }
            }
        }
        .onAppear { stats.readBattery() }.onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in stats.readBattery() }
        .background { Button("") { model.search() }.keyboardShortcut("k").opacity(0).accessibilityHidden(true) }
    }
    private func bare(_ s: String, _ l: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: s).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.soft).frame(width: 20, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).help(l).accessibilityLabel(l) }
    private func round(_ s: String, _ l: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: s).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.card).frame(width: 27, height: 27).background(Ink.text.opacity(0.88), in: Circle()) }.buttonStyle(.plain).help(l).accessibilityLabel(l) }
}
struct BatteryGlyph: View {
    let battery: Battery
    var body: some View {
        HStack(spacing: 1.5) {
            RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.soft, lineWidth: 1.2).frame(width: 25, height: 12.5)
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(battery.charging ? Ink.moss : battery.percent <= 20 ? Ink.coral : Ink.text).frame(width: max(2, 20 * CGFloat(battery.percent) / 100), height: 7.5).padding(.leading, 2.5) }
                .overlay { if battery.charging { Image(systemName: "bolt.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Ink.text) } }
            Capsule().fill(Ink.soft).frame(width: 1.5, height: 4)
        }.accessibilityElement().accessibilityLabel("Battery \(battery.percent) percent\(battery.charging ? ", charging" : "")")
    }
}
/// Z Notch's own mark, the bird from the app icon.
struct BirdMark: View {
    var body: some View {
        Canvas { g, s in
            let u = s.width / 100
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: Color) { g.fill(Path(ellipseIn: CGRect(x: (x - w / 2) * u, y: (y - h / 2) * u, width: w * u, height: h * u)), with: .color(c)) }
            func tri(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ c: (CGFloat, CGFloat), _ k: Color) { var p = Path(); p.move(to: .init(x: a.0 * u, y: a.1 * u)); p.addLine(to: .init(x: b.0 * u, y: b.1 * u)); p.addLine(to: .init(x: c.0 * u, y: c.1 * u)); p.closeSubpath(); g.fill(p, with: .color(k)) }
            g.fill(Path(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 26 * u, style: .continuous), with: .linearGradient(Gradient(colors: [Ink.lamp(0x2C6B58), Ink.lamp(0x123A30)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height)))
            tri((14, 52), (42, 60), (34, 72), Ink.lamp(0xC77D21)); oval(52, 52, 50, 50, Ink.lamp(0xF6B545)); oval(57, 63, 27, 22, Ink.lamp(0xFBE2AC)); tri((75, 42), (89, 47), (75, 52), Ink.lamp(0xEE735A)); oval(64, 43, 7, 7, .black)
            g.fill(Path(roundedRect: CGRect(x: 12 * u, y: 77 * u, width: 76 * u, height: 6 * u), cornerRadius: 3 * u), with: .color(Ink.lamp(0x7A5B3E)))
        }.accessibilityHidden(true)
    }
}

struct DockBar: View {
    @EnvironmentObject var panel: PanelState
    @EnvironmentObject var settings: Settings
    @Environment(\.colorScheme) var scheme
    @State private var hover: Tool?
    var body: some View {
        HStack(spacing: 7) {
            ForEach(settings.tools) { t in
                let on = panel.tool == t && !panel.showSettings
                Button { panel.showSettings = false; panel.tool = t } label: {
                    AppTile(tool: t, size: 24).scaleEffect(hover == t ? 1.22 : 1, anchor: .bottom)
                        .overlay(alignment: .bottom) { Circle().fill(Ink.text).frame(width: 3, height: 3).offset(y: 6.5).opacity(on ? 1 : 0) }
                }.buttonStyle(.plain).onHover { h in withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) { hover = h ? t : (hover == t ? nil : hover) } }
                    .overlay(alignment: .top) { if hover == t { Text(t.title).font(.system(size: 10, weight: .semibold)).fixedSize().foregroundStyle(Ink.card).padding(.horizontal, 7).frame(height: 18).background(Ink.text, in: Capsule()).offset(y: -27).allowsHitTesting(false) } }
                    .accessibilityLabel(t.title).accessibilityAddTraits(on ? .isSelected : []).zIndex(hover == t ? 1 : 0)
            }
            Rectangle().fill(Ink.line).frame(width: 1, height: 20).padding(.horizontal, 3)
            tail("arrow.up.and.down", settings.p.tall ? "Shorter panel" : "Taller panel") { settings.p.tall.toggle() }
            if Ink.theme == .dock { tail(scheme == .dark ? "moon.fill" : "sun.max.fill", scheme == .dark ? "Use the light look" : "Use the dark look") { settings.p.look = scheme == .dark ? .light : .dark } }
        }.padding(.horizontal, 13).frame(height: 40).background(Ink.raised, in: Capsule()).overlay(Capsule().strokeBorder(Ink.line.opacity(0.75)))
    }
    private func tail(_ s: String, _ l: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: s).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.soft).frame(width: 20, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).help(l).accessibilityLabel(l) }
}

/// The mark beside a running timer: a tile with a count.
struct TimerMark: View {
    let timer: NotchTimer, count: Int
    var body: some View {
        RoundedRectangle(cornerRadius: 5).fill(Ink.hue(timer.hue).opacity(0.3)).frame(width: 19, height: 19)
            .overlay(Image(systemName: timer.symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.hue(timer.hue)))
            .overlay(alignment: .topTrailing) { if count > 1 { Text("\(count)").font(.system(size: 7, weight: .bold)).foregroundStyle(.black).frame(width: 10, height: 10).background(.white, in: Circle()).offset(x: 4, y: -3) } }
    }
}
extension NotchTimer { var symbol: String { kind == .stopwatch ? "stopwatch.fill" : kind == .reminder ? "drop.fill" : todoID != nil ? "checklist" : "timer" } }

struct DockTool: View {
    let tool: Tool
    var body: some View {
        switch tool {
        case .home: DockHome(); case .tasks: DockTasks(); case .timers: DockTimers(); case .calendar: DockCalendar(); case .weather: DockWeather()
        case .stats: DockStats(); case .screen: DockScreenTime(); case .clipboard: DockClipboard(); case .files: DockFiles(); case .notes: DockNotes()
        case .emoji: DockEmoji(); case .message: DockMessage(); case .sounds: DockSounds(); case .usage: DockUsage()
        }
    }
}
