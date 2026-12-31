import CoreText
import ZNotchCore
import SwiftUI

/// Text drawn as a grid of lit dots.
struct DotText {
    let width: Int, rows: Int, lit: [[Bool]] // [column][row]
    init(_ text: String, rows: Int) {
        self.rows = rows
        let font = NSFont.monospacedSystemFont(ofSize: CGFloat(rows) * 0.9, weight: .bold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(text.prefix(200)), attributes: [.font: font, .foregroundColor: NSColor.white]))
        var up: CGFloat = 0, down: CGFloat = 0
        let w = max(1, Int(CTLineGetTypographicBounds(line, &up, &down, nil).rounded(.up)))
        var cells = [[Bool]](repeating: [Bool](repeating: false, count: rows), count: w)
        if let c = CGContext(data: nil, width: w, height: rows, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            c.setFillColor(gray: 1, alpha: 1); c.textPosition = CGPoint(x: 0, y: (CGFloat(rows) - font.capHeight) / 2); CTLineDraw(line, c)
            if let d = c.data?.assumingMemoryBound(to: UInt8.self) { for x in 0..<w { for y in 0..<rows { cells[x][y] = d[y * w + x] > 110 } } }
        }
        width = w; lit = cells
    }
}

struct LEDStrip: View {
    let text: String, style: Ticker.Style, rows: Int
    var speed = 1.0
    var body: some View {
        let dots = DotText(text, rows: rows)
        TimelineView(.animation(minimumInterval: 1 / 24, paused: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) { c in
            Canvas { g, size in
                let pitch = size.height / CGFloat(rows), columns = Int(size.width / pitch), t = c.date.timeIntervalSinceReferenceDate * speed, room = columns - dots.width
                let start: Int
                if style == .bounce || (style == .pulse || style == .sparkle) && room < 0, room != 0 { let p = 0.5 - 0.5 * cos(t * 0.9); start = Int((Double(room) * p).rounded()) }
                else if style == .pulse || style == .sparkle { start = room / 2 }
                else { let lap = Double(columns + dots.width); start = columns - Int((t * 26).truncatingRemainder(dividingBy: lap)) }
                var dark = Path(), gold = Path(), bright = Path() // a few fills per frame instead of one per dot
                let frame = Int(t * 8)
                for x in 0..<columns {
                    var column = Path()
                    let source = x - start, shift = style == .wave ? Int((sin(Double(x) * 0.16 + t * 4) * 1.8).rounded()) : 0
                    for y in 0..<rows {
                        let row = y - shift, on = (0..<dots.width).contains(source) && (0..<rows).contains(row) && dots.lit[source][row]
                        let dot = CGRect(x: CGFloat(x) * pitch, y: CGFloat(y) * pitch, width: pitch * 0.78, height: pitch * 0.78)
                        if !on { dark.addEllipse(in: dot) } else if style == .rainbow { column.addEllipse(in: dot) }
                        else if style == .sparkle, (x &* 7919 &+ y &* 104729 &+ frame &* 31337) % 5 == 0 { bright.addEllipse(in: dot) } else { gold.addEllipse(in: dot) }
                    }
                    if !column.isEmpty { g.fill(column, with: .color(Color(hue: (Double(x) / 70 + t * 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.65, brightness: 1))) }
                }
                g.fill(dark, with: .color(.white.opacity(0.07))); 
                let lit = Ink.theme == .dock ? Color.white : Ink.glow
                g.fill(gold, with: .color(lit.opacity(style == .pulse ? 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 3.2)) : style == .sparkle ? 0.6 : 1))); g.fill(bright, with: .color(Ink.theme == .dock ? Ink.lamp(0x7CC4FF) : .white))
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var film = Film.mine
    @Environment(\.model) var model
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var panel: PanelState
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !settings.p.welcomed {
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text("Welcome to Z Notch").font(.system(size: 17, weight: .bold, design: .serif)).foregroundStyle(Ink.text); Text("Point at the notch to open it, move away to close it. Choose your tools; you can change this later.").small() }
                    Spacer(); Button("Start using Z Notch") { settings.p.welcomed = true; panel.pinned = false; panel.showSettings = false }.buttonStyle(Pill(on: true))
                }
            }
            HStack(alignment: .top, spacing: 10) {
                Arranger().frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 7) {
                    Text("Theme").h1()
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(Demo.on ? [.dock, .film] : Theme.offered, id: \.self) { t in
                            let on = settings.p.theme == t
                            Button { if t == .film, film.clip == nil { model.chooseFilm() } else { settings.p.theme = t } } label: {
                                VStack(spacing: 4) { ThemeMark(theme: t).frame(width: 40, height: 40); Text(t.title).font(.system(size: 9.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(on ? Ink.text : Ink.soft) }
                                    .frame(maxWidth: .infinity).padding(.vertical, 6).background(on ? Ink.accent.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Ink.accent : Ink.line)).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel("\(t.title) theme").accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    if settings.p.theme != .dock { HStack(spacing: 12) { Toggle("Glass cards", isOn: $settings.p.glass); if ThemeMusic.file(settings.p.theme) != nil { Toggle("Theme music", isOn: $settings.p.themeMusic) } } }
                    if settings.p.theme == .film { HStack { Text("No sound").small(); Spacer(); Button("Change video") { model.chooseFilm() }.buttonStyle(Pill()) } }
                    if let p = film.problem { Text(p).font(.system(size: 10)).foregroundStyle(Ink.coral) }
                    if settings.p.theme == .dock { Text("Appearance").h1(); Choice(options: Look.allCases, title: \.rawValue, pick: $settings.p.look) }
                    Toggle("Open when I point at the notch", isOn: $settings.p.openOnHover)
                    Toggle("Show volume and brightness", isOn: $settings.p.hud)
                    Toggle("Claude or Copilot needs me", isOn: $settings.p.agentAlerts)
                    if settings.p.agentAlerts { HStack { Toggle("With a sound", isOn: $settings.p.agentSound); Spacer(); Button("Show me one") { model.agents.preview() }.buttonStyle(Pill()) } }
                    HStack { Text("AI folder: \(settings.p.agentFolder.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "not set")").small().lineLimit(1).help("Where Claude and Copilot start when you hand them a task"); Spacer(); Button("Change") { model.chooseAgentFolder() }.buttonStyle(Pill()) }
                    Toggle("Open Z Notch at login", isOn: Binding(get: { settings.launchAtLogin }, set: { error = settings.setLaunchAtLogin($0) }))
                    if let error { Text(error).font(.system(size: 10)).foregroundStyle(Ink.coral) }
                    Text("⌃⌥P opens Z Notch from anywhere.").small()
                    HStack { Button("Show data") { NSWorkspace.shared.open(Disk.folder) }.buttonStyle(Pill()); Button("Quit") { NSApp.terminate(nil) }.buttonStyle(Pill()) }
                }.toggleStyle(.checkbox).font(.system(size: 11)).foregroundStyle(Ink.text).padding(10).frame(width: 226, alignment: .leading).glass(RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

/// The tools as tiles, in the order of the row at the bottom. A click switches one on or off. A dragged one lands where you let go and swaps places with the one there; nothing else moves. Home stays first.
struct Arranger: View {
    struct Held { var tool: Tool, corner: CGPoint, grab: CGSize; var target: Int? = nil }
    /// A tile in the air, for snapshots.
    static var sample: Held?
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var panel: PanelState
    @State private var held = Arranger.sample
    @State private var hover: Tool?
    private let tall: CGFloat = 31, step: CGFloat = 36, gap: CGFloat = 6
    private let glide = Animation.spring(response: 0.3, dampingFraction: 0.8)
    var body: some View {
        let all = settings.arranged, lines = CGFloat((all.count + 1) / 2)
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { g in
                let wide = (g.size.width - gap) / 2
                ZStack(alignment: .topLeading) {
                    if let held, let from = all.firstIndex(of: held.tool) {
                        let hole = corner(from, wide), shape = RoundedRectangle(cornerRadius: 8)
                        shape.strokeBorder(Ink.soft.opacity(0.7), style: .init(lineWidth: 1, dash: [4, 3])).frame(width: wide, height: tall).offset(x: hole.x, y: hole.y)
                        if let i = held.target { let spot = corner(i, wide); shape.fill(Ink.accent.opacity(0.25)).overlay(shape.strokeBorder(Ink.accent, lineWidth: 2)).frame(width: wide, height: tall).offset(x: spot.x, y: spot.y).zIndex(1).allowsHitTesting(false) }
                    }
                    ForEach(Tool.allCases) { t in
                        let i = all.firstIndex(of: t) ?? 0, up = held?.tool == t, at = up ? held!.corner : corner(i, wide)
                        tile(t, up: up).frame(width: wide, height: tall).contentShape(Rectangle())
                            .onHover { hover = $0 ? t : (hover == t ? nil : hover) }
                            .onTapGesture { toggle(t) }
                            .gesture(drag(t, wide, lines), including: t == .home ? .subviews : .all)
                            .offset(x: at.x, y: at.y).zIndex(up ? 2 : 0)
                            .accessibilityElement(children: .ignore).accessibilityLabel(t.title).accessibilityValue(t == .home ? "always first" : settings.isOn(t) ? "on" : "off").accessibilityAddTraits(t == .home ? [] : .isButton).accessibilitySortPriority(Double(-i))
                            .accessibilityAction { toggle(t) }.accessibilityAction(named: "Move earlier") { settings.place(t, at: i - 1) }.accessibilityAction(named: "Move later") { settings.place(t, at: i + 1) }
                    }
                }.coordinateSpace(name: "tools")
            }.frame(height: lines * step - (step - tall))
            HStack(spacing: 8) {
                Label("Drag onto another to swap, click for on or off", systemImage: "arrow.up.and.down.and.arrow.left.and.right").font(.system(size: 10.5)).foregroundStyle(Ink.soft).lineLimit(1).padding(.leading, Ink.theme == .dock ? 0 : 7).plate()
                Spacer(minLength: 0)
                if !settings.p.order.isEmpty { Button("Reset order") { withAnimation(glide) { settings.p.order = [] } }.buttonStyle(Pill()).background { if Ink.theme != .dock { Color.clear.glass(Capsule()) } } }
            }.frame(height: 24)
        }
    }
    private func corner(_ i: Int, _ wide: CGFloat) -> CGPoint { CGPoint(x: i % 2 == 0 ? 0 : wide + gap, y: CGFloat(i / 2) * step) }
    /// The place under the pointer; none on Home or well outside the tiles, where letting go changes nothing.
    private func slot(_ p: CGPoint, _ wide: CGFloat, _ lines: CGFloat) -> Int? {
        guard p.x > -20, p.x < wide * 2 + gap + 20, p.y > -20, p.y < lines * step + 20 else { return nil }
        let i = Int(min(max(0, p.y / step), lines - 1)) * 2 + (p.x > wide + gap / 2 ? 1 : 0); return i > 0 && i < settings.arranged.count ? i : nil
    }
    private func toggle(_ t: Tool) { guard t != .home else { return }; settings.toggle(t); if panel.tool == t { panel.tool = .home } }
    private func drag(_ t: Tool, _ wide: CGFloat, _ lines: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("tools")).onChanged { d in
            let from = settings.arranged.firstIndex(of: t) ?? 1
            if held?.tool != t { let c = corner(from, wide); held = Held(tool: t, corner: c, grab: CGSize(width: d.startLocation.x - c.x, height: d.startLocation.y - c.y)) }
            guard let grab = held?.grab else { return }
            held?.corner = CGPoint(x: min(max(0, d.location.x - grab.width), wide + gap), y: min(max(0, d.location.y - grab.height), (lines - 1) * step))
            let i = slot(d.location, wide, lines); held?.target = i == from ? nil : i
        }.onEnded { _ in withAnimation(glide) { if let i = held?.target { settings.place(t, at: i) }; held = nil } }
    }
    private func tile(_ t: Tool, up: Bool) -> some View {
        let on = settings.isOn(t), shape = RoundedRectangle(cornerRadius: 8)
        return HStack(spacing: 7) {
            Image(systemName: t.symbol).font(.system(size: 12)).foregroundStyle(on ? Ink.mark : Ink.soft).frame(width: 18)
            VStack(alignment: .leading, spacing: 0) { Text(t.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.text); Text(t == .home ? "Always first" : t.blurb).font(.system(size: 9)).foregroundStyle(Ink.soft).lineLimit(1) }
            Spacer(minLength: 0)
            if t != .home, up || hover == t { Image(systemName: "line.3.horizontal").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft) }
            Image(systemName: t == .home ? "lock.fill" : on ? "checkmark.circle.fill" : "circle").font(.system(size: t == .home ? 10 : 12)).foregroundStyle(on && t != .home ? Ink.moss : Ink.soft).frame(width: 14)
        }.padding(.horizontal, 8).frame(height: tall)
            .background { if up { shape.fill(Ink.card).overlay(shape.fill(Ink.accent.opacity(0.22))).overlay(shape.strokeBorder(Ink.accent, lineWidth: 1.5)).shadow(color: .black.opacity(0.4), radius: 8, y: 4) } else { Color.clear.glass(shape) } }
            .scaleEffect(up ? 1.04 : 1)
    }
}
