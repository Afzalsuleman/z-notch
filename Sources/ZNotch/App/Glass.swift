import AVFoundation
import SwiftUI

/// A pane of glass over the picture of a theme: what is behind it is blurred and shines through, with light on the rim. In Dock it is the plain raised colour.
/// It is drawn here because Apple's own glass turns solid when the Mac has Reduce transparency on. Settings > Glass cards makes these solid instead.
struct Glass<S: InsettableShape>: ViewModifier {
    let shape: S
    /// How much of the theme's own colour is in the glass. Enough of it keeps the words readable on any picture.
    let tint: Double
    @EnvironmentObject private var settings: Settings
    func body(content: Content) -> some View {
        if Ink.theme == .dock { content.background(Ink.raised, in: shape) } else {
            let light = Ink.theme == .potter, clear = settings.p.glass, radius = (shape as? RoundedRectangle)?.cornerSize.width
            content
                .background {
                    shape.fill(Ink.raised.opacity(clear ? tint + (light ? 0.12 : 0) : 1))
                    if clear { shape.fill(LinearGradient(colors: [.white.opacity(light ? 0.25 : 0.09), .white.opacity(0)], startPoint: .top, endPoint: .center)) }
                }
                .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(light ? 0.95 : 0.42), .white.opacity(light ? 0.25 : 0.08), .white.opacity(light ? 0.6 : 0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1).allowsHitTesting(false) }
                .transformAnchorPreference(key: Panes.self, value: .bounds) { list, b in if clear { list.append(.init(bounds: b, radius: radius)) } }
        }
    }
}
extension View {
    func glass<S: InsettableShape>(_ shape: S, _ tint: Double = 0.46) -> some View { modifier(Glass(shape: shape, tint: tint)) }
}

/// Where the glass is, so the blurred picture shows there and nowhere else.
struct Panes: PreferenceKey {
    struct Pane { var bounds: Anchor<CGRect>, radius: CGFloat?, clips: [Anchor<CGRect>] = [] }
    static let defaultValue: [Pane] = []
    static func reduce(value: inout [Pane], nextValue: () -> [Pane]) { value += nextValue() }
    static func path(_ list: [Pane], _ g: GeometryProxy) -> Path {
        Path { p in
            for i in list {
                let all = g[i.bounds], r = i.clips.reduce(all) { $0.intersection(g[$1]) }; guard !r.isNull, r.width > 1, r.height > 1 else { continue }
                let k = r == all ? min(i.radius ?? .infinity, min(r.width, r.height) / 2) : 0
                p.addRoundedRect(in: r, cornerSize: CGSize(width: k, height: k), style: .continuous)
            }
        }
    }
}
/// A scroll view that tells the glass inside it where it ends.
struct Scroller<Content: View>: View {
    var axes: Axis.Set = .vertical, showsIndicators = true
    @ViewBuilder var content: Content
    init(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> Content) { self.axes = axes; self.showsIndicators = showsIndicators; self.content = content() }
    var body: some View {
        ScrollView(axes, showsIndicators: showsIndicators) { content }
            .transformAnchorPreference(key: Panes.self, value: .bounds) { list, b in for i in list.indices { list[i].clips.append(b) } }
    }
}

/// The blurred copy of a theme's picture, cut to the panes.
struct Frost: View {
    let panes: [Panes.Pane], play: Playground, size: CGSize
    var body: some View {
        GeometryReader { g in
            Group { if Ink.theme.isFilm { FrostFilm() } else { ScenePicture(play: play, kind: .frost) } }
                .frame(width: size.width, height: size.height).blur(radius: 9, opaque: true).saturation(1.2)
                .mask(alignment: .topLeading) { Panes.path(panes, g).fill(.black) }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
/// The clip once more, from the same player, so both pictures always show the same moment.
private struct FrostFilm: NSViewRepresentable {
    final class Twin: NSView {
        let screen = AVPlayerLayer(), still = CALayer(), shade = CAGradientLayer(); weak var film: FilmView?
        override var isFlipped: Bool { true }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        func follow(_ f: FilmView?) { guard let f, f !== film else { return }; film = f; wantsLayer = true; layer?.masksToBounds = true; layer?.backgroundColor = NSColor(Ink.card).cgColor; f.lend(still, screen, shade); for l in [still, screen, shade] as [CALayer] where l.superlayer == nil { layer?.addSublayer(l) }; needsLayout = true }
        override func layout() { super.layout(); follow(FilmView.current); guard let film else { return }; CATransaction.begin(); CATransaction.setDisableActions(true); for l in [still, screen, shade] as [CALayer] { l.frame = film.area(bounds) }; CATransaction.commit() }
    }
    func makeNSView(context: Context) -> Twin { Twin() }
    func updateNSView(_ v: Twin, context: Context) { v.follow(FilmView.current) }
}
