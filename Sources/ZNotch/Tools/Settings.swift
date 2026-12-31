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
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 5) {
                    ForEach(Tool.allCases.filter { $0 != .home }) { t in
                        let on = settings.isOn(t)
                        Button { settings.toggle(t); if panel.tool == t { panel.tool = .home } } label: {
                            HStack(spacing: 7) {
                                Image(systemName: t.symbol).font(.system(size: 12)).foregroundStyle(on ? Ink.mark : Ink.soft).frame(width: 18)
                                VStack(alignment: .leading, spacing: 0) { Text(t.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.text); Text(t.blurb).font(.system(size: 9)).foregroundStyle(Ink.soft).lineLimit(1) }
                                Spacer(minLength: 0); Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 12)).foregroundStyle(on ? Ink.moss : Ink.soft)
                            }.padding(.horizontal, 8).frame(height: 31).glass(RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain).accessibilityLabel(t.title).accessibilityValue(on ? "on" : "off")
                    }
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 7) {
                    Text("Theme").h1()
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(Theme.offered, id: \.self) { t in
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
