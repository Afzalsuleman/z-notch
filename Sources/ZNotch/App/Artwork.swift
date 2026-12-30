import SwiftUI

// The small drawings of the themes: app tiles and marks. The moving pictures are in Shaders.

/// How a theme makes its app tiles.
struct Skin {
    let ground: [Color], glyph: [Color], rim: [Color]
    /// Tiles take turns, so the row reads as a set and neighbours stay apart.
    static func of(_ tool: Tool) -> Skin {
        let i = Tool.allCases.firstIndex(of: tool) ?? 0
        func s(_ g: [UInt32], _ ink: [UInt32], _ rim: [UInt32]) -> Skin { Skin(ground: g.map(Ink.lamp), glyph: ink.map(Ink.lamp), rim: rim.map(Ink.lamp)) }
        switch Ink.theme {
        case .dock: return s([0x333338, 0x17171A], [0xFFFFFF], [0x444448])
        case .potter: return [s([0x1E6E8A, 0x0C2C46], [0xFFF3D2, 0xE6BE68], [0xE3C27A, 0x8A6420]), s([0xFFFAEC, 0xE6D6B0], [0x1B4C6C, 0x0E2438], [0xD9B868, 0x9C7430]), s([0x7E3450, 0x3A1428], [0xFFF0D8, 0xE8BE7C], [0xE0B070, 0x6A3A28]), s([0x24466E, 0x0D1C34], [0xD8F0FA, 0x7FC4E2], [0xD9B868, 0x6A5424])][i % 4]
        case .doom: return [s([0x7A5644, 0x20130E], [0xB8FFC4, 0x2BE04A], [0xE8BC9C, 0x3A241A]), s([0x1DB544, 0x06280F], [0xFFFFFF, 0xC8FFD2], [0x7CFFA0, 0x0A3A18]), s([0x4C5A55, 0x121917], [0xF2F8F4, 0xA9C0B4], [0xBACAC2, 0x28322F])][i % 3]
        case .iron, .film: return [s([Ink.tone(0, 0.80, 0.80), Ink.tone(0, 0.90, 0.30)], [0xFFFFFF], [Ink.tone(0, 0.45, 1), Ink.tone(0, 0.80, 0.25)]), s([Ink.tone(0, 0.30, 0.28), Ink.tone(0, 0.40, 0.10)], [Ink.tone(0, 0.35, 1), Ink.tone(0, 0.60, 0.95)], [Ink.tone(0, 0.35, 0.55), Ink.tone(0, 0.50, 0.18)])][i % 2]
        }
    }
}
/// The fine marks on a themed tile: rivets, or a drawn circle.
struct SkinDetail: View {
    let index: Int
    var body: some View {
        Canvas { g, s in
            let w = s.width
            // Light from above, on every material.
            g.fill(Path(ellipseIn: CGRect(x: -w * 0.2, y: -w * 0.75, width: w * 1.4, height: w * 1.1)), with: .color(.white.opacity(0.13)))
            switch Ink.theme {
            case .dock, .iron, .film: break
            case .potter: // a drawn circle with its ticks, like the one behind the cards
                let c = CGPoint(x: index % 2 == 0 ? w : 0, y: w), gold = GraphicsContext.Shading.color(Ink.lamp(0xD9B050).opacity(0.55)), thin = max(0.4, w / 70)
                for r in [0.62, 0.70, 0.98] { g.stroke(Path(ellipseIn: CGRect(x: c.x - w * r, y: c.y - w * r, width: w * r * 2, height: w * r * 2)), with: gold, lineWidth: thin) }
                g.stroke(Path { p in for k in 0..<48 { let a = Double(k) / 48 * 2 * .pi; p.move(to: CGPoint(x: c.x + cos(a) * w * 0.62, y: c.y + sin(a) * w * 0.62)); p.addLine(to: CGPoint(x: c.x + cos(a) * w * 0.70, y: c.y + sin(a) * w * 0.70)) } }, with: gold, lineWidth: thin)
            case .doom: for (x, y) in [(0.15, 0.15), (0.85, 0.15), (0.15, 0.85), (0.85, 0.85)] { let r = w * 0.035; g.fill(Path(ellipseIn: CGRect(x: w * x - r, y: w * y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.5))) }
            }
        }
    }
}

/// Each theme's mark: a close-up of its hero, beside the search button and in Settings.
struct ThemeMark: View {
    var theme = Ink.theme
    @ObservedObject private var painter = Painter.shared
    var body: some View {
        if theme == .dock { BirdMark() } else {
            GeometryReader { g in
                let shape = RoundedRectangle(cornerRadius: g.size.width * 0.24, style: .continuous)
                ZStack {
                    if let m = painter.marks[theme] { Image(nsImage: m).resizable().interpolation(.high) } else { shape.fill(Ink.line); Text(theme.title.prefix(1)).font(.system(size: g.size.width * 0.5, weight: .bold)).foregroundStyle(.white) }
                }.clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
            }.accessibilityHidden(true).onAppear { painter.prepare(theme) }
        }
    }
}
