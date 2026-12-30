import AppKit
import ZNotchCore

struct Clip: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: ClipKind, text: String, image: String? = nil, source: String? = nil, date = Date(), pinned = false
    var imageURL: URL? { image.map { Clipboard.images.appendingPathComponent($0) } }
}

@MainActor final class Clipboard: ObservableObject {
    nonisolated static let images: URL = {
        let u = Disk.folder.appendingPathComponent("clip-images")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); return u
    }()
    private static let limit = 200, maxText = 200_000, maxImage = 25_000_000

    @Published var clips: [Clip] { didSet { Disk.save("clips", clips) } }
    private let board: NSPasteboard
    private var seen: Int
    private var tick: Timer?
    private let settings: Settings

    init(_ settings: Settings, board: NSPasteboard = .general) {
        self.settings = settings; self.board = board; seen = board.changeCount
        clips = Disk.load("clips", [])
        tick = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        tick?.tolerance = 0.3
    }

    func poll() {
        guard board.changeCount != seen else { return }
        // Advance even while paused, so a paused copy is not picked up on resume.
        seen = board.changeCount
        guard settings.isOn(.clipboard), !settings.p.clipboardPaused else { return }
        let types = Set((board.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: ClipClassifier.privateTypes) else { return }
        let source = NSWorkspace.shared.frontmostApplication?.localizedName

        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            insert(Clip(kind: .file, text: files.map(\.path).joined(separator: "\n"), source: source))
        } else if let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard text.utf8.count <= Self.maxText else { return }
            insert(Clip(kind: ClipClassifier.kind(of: text), text: text, source: source))
        } else if let data = board.data(forType: .png) ?? board.data(forType: .tiff), data.count <= Self.maxImage,
                  let rep = NSBitmapImageRep(data: data), let png = rep.representation(using: .png, properties: [:]) {
            let name = UUID().uuidString + ".png", url = Self.images.appendingPathComponent(name)
            guard (try? png.write(to: url)) != nil else { return }
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            insert(Clip(kind: .image, text: "\(rep.pixelsWide) × \(rep.pixelsHigh)", image: name, source: source))
        }
    }

    private func insert(_ clip: Clip) {
        var clip = clip, list = clips
        if clip.kind != .image, let i = list.firstIndex(where: { $0.kind == clip.kind && $0.text == clip.text }) {
            clip.pinned = list[i].pinned; clip.id = list[i].id; list.remove(at: i)
        }
        list.insert(clip, at: 0)
        var loose = 0
        let dropped = list.filter { if $0.pinned { return false }; loose += 1; return loose > Self.limit }
        dropped.forEach(deleteImage)
        clips = list.filter { c in !dropped.contains { $0.id == c.id } }
    }
    private func deleteImage(_ c: Clip) { if let u = c.imageURL { try? FileManager.default.removeItem(at: u) } }

    func copy(_ c: Clip) {
        let b = board
        b.clearContents()
        switch c.kind {
        case .image: if let u = c.imageURL, let i = NSImage(contentsOf: u) { b.writeObjects([i]) }
        case .file: b.writeObjects(c.text.split(separator: "\n").map { NSURL(fileURLWithPath: String($0)) })
        default: b.setString(c.text, forType: .string)
        }
        seen = b.changeCount
    }
    /// Copies something from another Z Notch tool without adding it to history.
    func put(_ text: String) {
        board.clearContents(); board.setString(text, forType: .string); seen = board.changeCount
    }
    func pin(_ id: UUID) { if let i = clips.firstIndex(where: { $0.id == id }) { clips[i].pinned.toggle() } }
    func delete(_ c: Clip) { deleteImage(c); clips.removeAll { $0.id == c.id } }
    func clearUnpinned() { clips.filter { !$0.pinned }.forEach(deleteImage); clips.removeAll { !$0.pinned } }
}
