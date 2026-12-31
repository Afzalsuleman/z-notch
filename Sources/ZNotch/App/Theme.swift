import SwiftUI

/// One theme's colours, each for the light and the dark look.
struct Palette {
    typealias Pair = (UInt32, UInt32)
    let card: Pair, raised: Pair, line: Pair, text: Pair, soft: Pair, accent: Pair, moss: Pair, coral: Pair, sky: Pair, plum: Pair, amber: Pair, hues: [Pair]
    static let dock = Palette(card: (0xFCFCFC, 0x000000), raised: (0xF1F1F2, 0x0F0F10), line: (0xE0E0E3, 0x222225), text: (0x1B1B1D, 0xF4F4F5), soft: (0x68686E, 0x909096), accent: (0x0068D6, 0x0A74EA),
        moss: (0x1B7F3B, 0x30D158), coral: (0xD02B20, 0xFF5147), sky: (0x0068D6, 0x4AA8FF), plum: (0x7A45CF, 0xBF7BF5), amber: (0xB86E00, 0xF5A623),
        hues: [(0x5A57D6, 0x8583F7), (0xC8431C, 0xFF7043), (0x137A4B, 0x3ECF8E), (0x0068D6, 0x4AA8FF), (0x8F5E00, 0xF0B64A), (0xBE3468, 0xF0669B)])
    /// The other themes have one look, so each colour is given once.
    private static func scene(_ card: UInt32, _ raised: UInt32, _ line: UInt32, _ text: UInt32, _ soft: UInt32, _ accent: UInt32, _ moss: UInt32, _ coral: UInt32, _ sky: UInt32, _ plum: UInt32, _ amber: UInt32, _ hues: [UInt32]) -> Palette {
        func p(_ v: UInt32) -> Pair { (v, v) }
        return Palette(card: p(card), raised: p(raised), line: p(line), text: p(text), soft: p(soft), accent: p(accent), moss: p(moss), coral: p(coral), sky: p(sky), plum: p(plum), amber: p(amber), hues: hues.map(p))
    }
    /// Old paper, dark blue ink and gold, taken from the picture. The one light scene.
    static let potter = scene(0xF4EEDF, 0xFBF6E9, 0xC9AE74, 0x12263A, 0x4F5A62, 0x155E78, 0x23724A, 0xB0382C, 0x1B6890, 0x6C3A64, 0x8C5E0E, [0x155E78, 0x7A2F48, 0x8C5E0E, 0x24507E, 0x2F6B4E])
    /// Bronze, storm cloud and a green that burns, taken from the picture.
    static let doom = scene(0x050A08, 0x0A1210, 0x5E4636, 0xF1F7F2, 0xB3C4BA, 0x127A34, 0x3CE468, 0xFF7A62, 0x73D8C6, 0xBBA8F2, 0xE8A66E, [0x3CE468, 0xE0A67E, 0xAFC6BA, 0x73D8C6])
    /// Made from the strongest colour of the user's clip.
    static var film: Palette {
        scene(Ink.tone(0, 0.45, 0.05), Ink.tone(0, 0.40, 0.10), Ink.tone(0, 0.45, 0.42), Ink.tone(0, 0.04, 0.98), Ink.tone(0, 0.16, 0.80), Ink.tone(0, 0.85, 0.62), 0x5AD79A, 0xFF7A66, 0x79BEFF, 0xC6A6FA, 0xFFC05A, [Ink.tone(0, 0.55, 1), Ink.tone(0.08, 0.50, 1), Ink.tone(-0.08, 0.50, 1), Ink.tone(0.5, 0.35, 0.95)])
    }
}

/// The colours of the chosen theme.
enum Ink {
    /// Set by Settings. The root view is rebuilt when it changes, so every colour is read again.
    static var theme = Theme.dock
    /// The strongest colour of the clip in each video theme.
    static var clipHues: [Theme: Double] = [:]
    static var clipHue: Double { clipHues[theme] ?? 0.08 }
    /// A colour of the video theme, turned away from the clip's own hue by `turn`.
    static func tone(_ turn: Double, _ s: Double, _ b: Double) -> UInt32 {
        let h = (clipHue + turn + 1).truncatingRemainder(dividingBy: 1), c = NSColor(colorSpace: .sRGB, hue: CGFloat(h), saturation: CGFloat(s), brightness: CGFloat(b), alpha: 1)
        return UInt32(c.redComponent * 255) << 16 | UInt32(c.greenComponent * 255) << 8 | UInt32(c.blueComponent * 255)
    }
    private static var palette: Palette { switch theme { case .dock: .dock; case .potter: .potter; case .doom: .doom; case .iron, .film: .film } }
    /// The lettering of a theme: serifs for the old worlds.
    static var letters: Font.Design? { switch theme { case .potter, .doom: .serif; default: nil } }
    private static func pair(_ p: Palette.Pair) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            let v = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? p.1 : p.0
            return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }
    static var card: Color { pair(palette.card) }
    static var raised: Color { pair(palette.raised) }
    static var line: Color { pair(palette.line) }
    static var text: Color { pair(palette.text) }
    static var soft: Color { pair(palette.soft) }
    static var accent: Color { pair(palette.accent) }
    static var moss: Color { pair(palette.moss) }
    static var coral: Color { pair(palette.coral) }
    static var sky: Color { pair(palette.sky) }
    static var plum: Color { pair(palette.plum) }
    static var amber: Color { pair(palette.amber) }
    static func hue(_ i: Int) -> Color { let h = palette.hues; return pair(h[((i % h.count) + h.count) % h.count]) }
    /// How much of a plan is left: fine, getting low, nearly gone.
    static func left(_ percent: Double) -> Color { percent > 40 ? moss : percent > 15 ? amber : coral }
    /// The accent for small icons and words, bright enough to read on a card.
    static var mark: Color { theme == .dock ? accent : hue(0) }
    /// A fixed green.
    static func green(_ v: UInt32, solid: Bool = false) -> Color { lamp(v) }
    /// The main button on a screen.
    static var brand: Color { theme == .dock ? lamp(0x0A78F0) : accent }
    // The closed notch stays black in both looks so it merges with the camera.
    static let frameText = Color(red: 0.95, green: 0.92, blue: 0.87)
    static let frameSoft = Color(red: 0.58, green: 0.63, blue: 0.60)
    static var glow: Color { switch theme { case .dock: Color(red: 0.95, green: 0.68, blue: 0.24); case .potter: lamp(0xF5C358); case .doom: lamp(0x3CE468); case .iron, .film: lamp(tone(0, 0.6, 1)) } }
    /// The hanging flag that announces a meeting.
    static var banner: [Color] { switch theme { case .dock: [lamp(0xFF9D6E), lamp(0xE8566B)]; case .potter: [lamp(0x1B6F8C), lamp(0x173654)]; case .doom: [lamp(0x22B84A), lamp(0x5A3A28)]; case .iron, .film: [lamp(tone(0, 0.8, 0.75)), lamp(tone(0.08, 0.75, 0.5))] } }
    /// A fixed colour, the same in both looks.
    static func lamp(_ v: UInt32) -> Color { Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
}

extension Font {
    static func num(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .rounded).monospacedDigit() }
}

/// Square at the top with small flared ears, rounded at the bottom, so it reads as growing out of the screen edge.
struct NotchShape: Shape {
    var ear: CGFloat, radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(ear, radius) } set { ear = newValue.first; radius = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l = r.minX + ear, t = r.maxX - ear
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: l, y: r.minY + ear), control: CGPoint(x: l, y: r.minY))
        p.addLine(to: CGPoint(x: l, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: l + radius, y: r.maxY), control: CGPoint(x: l, y: r.maxY))
        p.addLine(to: CGPoint(x: t - radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: t, y: r.maxY - radius), control: CGPoint(x: t, y: r.maxY))
        p.addLine(to: CGPoint(x: t, y: r.minY + ear))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct Tile<Content: View>: View {
    var padding: CGFloat = 10, wash: Color? = nil
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(padding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { Color.clear.glass(RoundedRectangle(cornerRadius: 12, style: .continuous)).overlay {
                if let wash { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(LinearGradient(colors: [wash.opacity(0.30), wash.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing)) }
            } }
    }
}

struct Pill: ButtonStyle {
    var on = false, tint = Ink.accent
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 11, weight: .semibold)).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 24)
            .foregroundStyle(on ? .white : Ink.text)
            .background(on ? tint : Ink.line.opacity(0.7), in: Capsule())
            .opacity(c.isPressed ? 0.6 : 1).contentShape(Capsule())
    }
}

struct IconButton: View {
    let symbol: String, label: String
    var tint = Ink.soft, size: CGFloat = 12
    let action: () -> Void
    @State private var hover = false
    init(_ symbol: String, _ label: String, tint: Color = Ink.soft, size: CGFloat = 12, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.tint = tint; self.size = size; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).foregroundStyle(tint)
                .frame(width: size + 12, height: size + 12)
                .background(Circle().fill(tint.opacity(hover ? 0.18 : 0))).contentShape(Circle())
        }.buttonStyle(.plain).onHover { hover = $0 }.help(label).accessibilityLabel(label)
    }
}

struct Choice<T: Hashable>: View {
    let options: [T], title: (T) -> String
    @Binding var pick: T
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                Button { pick = o } label: {
                    Text(title(o)).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 9).frame(height: 22)
                        .foregroundStyle(pick == o ? Ink.text : Ink.soft)
                        .background(pick == o ? Ink.raised : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(pick == o ? .isSelected : [])
            }
        }.padding(2).background(Ink.line.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
    }
}

struct Bar: View {
    var value: Double, tint = Ink.accent, height: CGFloat = 5
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Ink.line)
            Capsule().fill(tint).frame(width: max(value > 0 ? height : 0, g.size.width * min(1, max(0, value))))
        }.frame(height: height).accessibilityHidden(true)
    }
}

struct Empty: View {
    let symbol: String, title: String, detail: String
    var button: (title: String, action: () -> Void)? = nil
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Ink.mark)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text)
            Text(detail).font(.system(size: 11)).foregroundStyle(Ink.soft).multilineTextAlignment(.center).frame(maxWidth: 320)
            if let button { Button(button.title, action: button.action).buttonStyle(Pill(on: true)).padding(.top, 6) }
        }.padding(Ink.theme == .dock ? 0 : 16).background { if Ink.theme != .dock { Color.clear.glass(RoundedRectangle(cornerRadius: 14, style: .continuous)) } }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    func h1() -> some View { font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text) }
    func small() -> some View { font(.system(size: 11)).foregroundStyle(Ink.soft) }
}

