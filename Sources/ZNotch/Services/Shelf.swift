import AppKit
import ZNotchCore

struct ShelfItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var path: String
    var url: URL { URL(fileURLWithPath: path) }
}

@MainActor final class Shelf: ObservableObject {
    @Published var items: [ShelfItem] { didSet { Disk.save("shelf", items) } }
    @Published var picked: Set<UUID> = []
    @Published var busy = false
    @Published var message: String?
    /// Where converted files go; Downloads unless another folder was chosen.
    @Published var folder: URL?
    /// Size before and after, for files made by a conversion.
    @Published var saved: [String: (before: Int, after: Int)] = [:]
    init() { items = Disk.load("shelf", [ShelfItem]()).filter { FileManager.default.fileExists(atPath: $0.path) } }

    var chosen: [ShelfItem] { picked.isEmpty ? items : items.filter { picked.contains($0.id) } }
    func add(_ urls: [URL]) {
        let new = urls.filter(\.isFileURL).map(\.path).filter { p in !items.contains { $0.path == p } }
        items.insert(contentsOf: new.map { ShelfItem(path: $0) }, at: 0)
    }
    func remove(_ id: UUID) { items.removeAll { $0.id == id }; picked.remove(id) }

    func convert(_ options: FileForge.Options) {
        let urls = chosen.map(\.url).filter(FileForge.canConvert)
        guard !urls.isEmpty, !busy else { if !busy { message = "Drop an image or PDF first." }; return }
        guard let folder = folder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        busy = true; message = nil
        Task.detached(priority: .userInitiated) {
            var made: [URL] = [], failed: [String] = [], before = 0, after = 0, sizes: [String: (before: Int, after: Int)] = [:]
            func size(_ u: URL) -> Int { (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
            for u in urls {
                do { let out = try FileForge.convert(u, options, into: folder); made += out; before += size(u); after += out.map(size).reduce(0, +); if out.count == 1 { sizes[out[0].path] = (size(u), size(out[0])) } }
                catch { failed.append(error.localizedDescription) }
            }
            let f = { (n: Int) in ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
            let text = ([made.isEmpty ? nil : "\(made.count) saved to \(folder.lastPathComponent), \(f(before)) → \(f(after))"] + failed.map(Optional.some)).compactMap { $0 }.joined(separator: " ")
            let files = made, results = sizes
            await MainActor.run { [weak self] in self?.saved.merge(results) { $1 }; self?.add(files); self?.message = text; self?.busy = false }
        }
    }
    /// Renames the real file and keeps its extension. Refuses to replace another file.
    func rename(_ item: ShelfItem, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains("/"), let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        var to = item.url.deletingLastPathComponent().appendingPathComponent(name)
        if !item.url.pathExtension.isEmpty { to.appendPathExtension(item.url.pathExtension) }
        guard to != item.url else { return }
        do { try FileManager.default.moveItem(at: item.url, to: to); items[i].path = to.path } catch { message = error.localizedDescription }
    }
}
