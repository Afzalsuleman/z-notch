import AppKit
import AVFoundation
import SwiftUI

/// The video themes: a clip plays in a loop behind the panel, without sound. The colours come from the clip itself.
/// Iron Man has its clip in Assets. My video plays one the user chose, kept in the data folder.
@MainActor final class Film: ObservableObject {
    static let iron = Film(.iron), mine = Film(.film)
    static func of(_ t: Theme) -> Film { t == .iron ? iron : mine }
    private let theme: Theme
    /// Goes up with every new clip, so the panel is built again in its colours.
    @Published private(set) var version = 0
    @Published private(set) var problem: String?
    private(set) var clip: URL?, still: CGImage?

    private init(_ t: Theme) { theme = t; clip = t == .iron ? Self.find(Photo.folder(.iron)) : Self.own; if let clip { Task { await look(at: clip) } } }
    nonisolated private static var folder: URL { Disk.folder.appendingPathComponent("videos") }
    /// The clip the user chose in Settings, if there is one.
    nonisolated static var own: URL? { find(folder) }
    nonisolated private static func find(_ d: URL) -> URL? { try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("clip.") } }

    func use(_ u: URL) async -> Bool {
        problem = nil; guard (try? await AVURLAsset(url: u).load(.isPlayable)) == true else { problem = "This video can't be played."; return false }
        let folder = Self.folder, target = folder.appendingPathComponent("clip." + (u.pathExtension.isEmpty ? "mp4" : u.pathExtension.lowercased())), old = clip
        let copied = await Task.detached { () -> Bool in
            let f = FileManager.default, fresh = folder.appendingPathComponent("new-" + UUID().uuidString)
            do { // the old clip goes only once the new one is safely here
                try f.createDirectory(at: folder, withIntermediateDirectories: true); try f.copyItem(at: u, to: fresh)
                if let old, old.deletingLastPathComponent().path == folder.path, f.fileExists(atPath: old.path) { try f.removeItem(at: old) }
                try f.moveItem(at: fresh, to: target); return true
            } catch { try? f.removeItem(at: fresh); return false }
        }.value
        guard copied else { problem = "The video could not be copied."; clip = Self.own; return false }
        clip = target; await look(at: target); return true
    }
    /// Takes one frame for the icons and reads the strongest colour from it.
    func look(at u: URL) async {
        let a = AVURLAsset(url: u), g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 1400, height: 1400)
        let length = (try? await a.load(.duration).seconds) ?? 0
        guard let i = try? await g.image(at: CMTime(seconds: length * 0.3, preferredTimescale: 600)).image else { problem = "This video can't be played."; return }
        still = i; Ink.clipHues[theme] = Self.hue(of: i); let n = min(i.width, i.height)
        if let c = i.cropping(to: CGRect(x: (i.width - n) / 2, y: (i.height - n) / 2, width: n, height: n)) { Painter.shared.setMark(theme, NSImage(cgImage: c, size: NSSize(width: 512, height: 512))) }
        version += 1
    }
    /// The hue most of the vivid pixels share. A grey clip gets a warm amber.
    nonisolated static func hue(of i: CGImage) -> Double {
        let n = 48; var px = [UInt8](repeating: 0, count: n * n * 4), bins = [Double](repeating: 0, count: 24)
        px.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n)) }
        for k in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[k]) / 255, g = Double(px[k + 1]) / 255, b = Double(px[k + 2]) / 255, hi = max(r, g, b), d = hi - min(r, g, b); guard d > 0.08 else { continue }
            let h = (hi == r ? (g - b) / d : hi == g ? 2 + (b - r) / d : 4 + (r - g) / d) / 6; bins[Int(((h + 1).truncatingRemainder(dividingBy: 1)) * 24) % 24] += d * d
        }
        guard let top = bins.indices.max(by: { bins[$0] < bins[$1] }), bins[top] > 0.5 else { return 0.08 }; return (Double(top) + 0.5) / 24
    }
}

/// Plays while the panel is open. The whole width of a wide clip stays visible and its lower edge fades into the panel; a tall clip fills the panel.
final class FilmView: NSView {
    private let base = CALayer(), screen = AVPlayerLayer(), shade = CAGradientLayer(), player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    var isPlaying: Bool { player.rate > 0 }
    /// The one on screen; the glass borrows its player.
    private(set) static weak var current: FilmView?
    func lend(_ still: CALayer, _ other: AVPlayerLayer, _ fade: CAGradientLayer) {
        still.contents = base.contents; still.contentsGravity = .resizeAspectFill; still.masksToBounds = true; other.player = player; other.videoGravity = .resizeAspectFill; fade.colors = shade.colors; fade.locations = shade.locations
    }
    func area(_ b: CGRect) -> CGRect { CGRect(x: 0, y: 0, width: b.width, height: aspect > 1 ? min(b.height, b.width / aspect) : b.height) }

    init(_ film: Film) {
        super.init(frame: .zero); wantsLayer = true; layer?.masksToBounds = true; layer?.backgroundColor = NSColor(Ink.card).cgColor
        base.contents = film.still; base.contentsGravity = .resizeAspectFill; base.masksToBounds = true; screen.player = player; screen.videoGravity = .resizeAspectFill
        aspect = film.still.map { CGFloat($0.width) / CGFloat(max(1, $0.height)) } ?? 16 / 9
        let c = NSColor(Ink.card); shade.colors = [c.withAlphaComponent(0.55), c.withAlphaComponent(0), c.withAlphaComponent(0), c].map(\.cgColor); shade.locations = [0, 0.12, 0.62, 1]
        for l in [base, screen, shade] as [CALayer] { layer?.addSublayer(l) }
        player.isMuted = true; player.preventsDisplaySleepDuringVideoPlayback = false; player.allowsExternalPlayback = false
        Self.current = self
        if let u = film.clip { looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: u)) }
    }
    private var aspect: CGFloat = 16 / 9
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout(); let r = area(bounds)
        CATransaction.begin(); CATransaction.setDisableActions(true); for l in [base, screen, shade] as [CALayer] { l.frame = r }; CATransaction.commit()
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { player.play() } else { player.pause() } }
}
struct FilmPicture: NSViewRepresentable {
    func makeNSView(context: Context) -> FilmView { FilmView(.of(Ink.theme)) }
    func updateNSView(_ v: FilmView, context: Context) {}
}
