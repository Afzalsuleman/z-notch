import AppKit
import ZNotchCore
import SwiftUI

/// Small status capsule used in headers.
private struct Status: View { let text: String; var tint = Ink.moss; var body: some View { HStack(spacing: 5) { Circle().fill(tint).frame(width: 6, height: 6); Text(text) }.font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.text).padding(.horizontal, 10).frame(height: 22).glass(Capsule()) } }
private func size(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }

// MARK: - Clipboard

struct DockClipboard: View {
    enum Filter: String, CaseIterable { case all = "All", pinned = "Pinned", text = "Text", link = "Links", color = "Colours", image = "Images", file = "Files" }
    @EnvironmentObject var board: Clipboard
    @EnvironmentObject var settings: Settings
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var hover: UUID?
    private let symbols: [Filter: String] = [.all: "tray.full", .pinned: "pin.fill", .text: "text.alignleft", .link: "link", .color: "paintpalette", .image: "photo", .file: "doc"]
    var body: some View {
        let shown = board.clips.filter { c in (filter == .all || (filter == .pinned ? c.pinned : c.kind.rawValue == "\(filter)")) && (query.isEmpty || c.text.localizedCaseInsensitiveContains(query) || c.source?.localizedCaseInsensitiveContains(query) == true) }
        Screen(tool: .clipboard) {
            Status(text: settings.p.clipboardPaused ? "Paused" : "\(board.clips.count) clips", tint: settings.p.clipboardPaused ? Ink.coral : Ink.moss)
            Menu { Button(settings.p.clipboardPaused ? "Resume recording" : "Pause recording") { settings.p.clipboardPaused.toggle() }; Button("Delete everything that isn't pinned", role: .destructive) { board.clearUnpinned() } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22).accessibilityLabel("More")
        } content: {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 7) {
                    SearchBox(prompt: "Search clips", text: $query).frame(width: 158)
                    Scroller(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) { ForEach(Filter.allCases, id: \.self) { f in let on = filter == f
                            Button { filter = f } label: { Label(f.rawValue, systemImage: symbols[f]!).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? Ink.lamp(0x141416) : Ink.text).padding(.horizontal, 9).frame(height: 24).background { if on { Capsule().fill(Ink.lamp(0xDCDCE0)) } else { Color.clear.glass(Capsule()) } } }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        } }
                    }
                }
                if shown.isEmpty { Empty(symbol: "list.clipboard", title: board.clips.isEmpty ? "Nothing copied yet" : "No matches", detail: "Copies are kept on this Mac only. Anything a password manager marks private is never recorded.") } else {
                    ScrollViewReader { r in
                        Scroller(.horizontal, showsIndicators: false) { LazyHStack(spacing: 10) { ForEach(shown) { card($0).id($0.id) } }.padding(1) }
                            // The copied tile moves to the front, so go there with it.
                            .onChange(of: board.copied) { old, new in if old != nil, new == nil, !board.failed, let first = shown.first { withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { r.scrollTo(first.id, anchor: .leading) } } }
                    }
                }
            }
        }
    }
    private func tint(_ k: ClipKind) -> Color { [.text: Ink.lamp(0x6C6C73), .link: Ink.lamp(0x3565D8), .color: Ink.lamp(0x9A4FC4), .image: Ink.lamp(0x1E7FA6), .file: Ink.lamp(0x1E7FA6)][k]! }
    private func card(_ c: Clip) -> some View {
        let t = tint(c.kind), files = c.text.split(separator: "\n").count
        let name = c.kind == .file ? (files == 1 ? "File" : "\(files) Files") : [.text: "Text", .link: "Link", .color: "Colour", .image: "Image"][c.kind]!
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous), said = board.copied == c.id, live = board.current == c.id
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 12, weight: .semibold)); Text(-c.date.timeIntervalSinceNow < 45 ? "Just now" : c.date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))).font(.system(size: 10)).opacity(0.85) }.lineLimit(1)
                Spacer(minLength: 0)
                if hover == c.id || c.pinned { IconButton(c.pinned ? "pin.fill" : "pin", c.pinned ? "Unpin" : "Pin", tint: .white, size: 10) { board.pin(c.id) } }
                if hover == c.id { IconButton("trash.fill", "Delete", tint: .white, size: 10) { board.delete(c) } }
                else if let s = c.source, let icon = Self.icon(s) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
            }.foregroundStyle(.white).padding(.horizontal, 10).frame(height: 40).background(LinearGradient(colors: [t, t.opacity(0.75)], startPoint: .top, endPoint: .bottom)).background(.black)
            content(c).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: c.kind == .text || c.kind == .link ? .topLeading : .center).padding(c.kind == .image ? 0 : 10).clipped()
            HStack(spacing: 5) { if live { Circle().fill(Ink.moss).frame(width: 6, height: 6) }; Text(live ? "On your clipboard" : footer(c)).font(.system(size: 9.5, weight: live ? .semibold : .regular)).foregroundStyle(live ? Ink.text : Ink.soft).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(height: 22)
        }.frame(width: 164).blur(radius: said ? 5 : 0).overlay { if said { CopiedVeil(failed: board.failed, detail: name).transition(.opacity) } }.clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous)).glass(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(said && board.failed ? Ink.coral : said || live ? Ink.moss : hover == c.id ? t : Ink.line, lineWidth: said ? 2 : hover == c.id || live ? 1.5 : 1)).scaleEffect(said ? 0.97 : 1)
            .contentShape(Rectangle()).onTapGesture { copy(c) }.onHover { hover = $0 ? c.id : (hover == c.id ? nil : hover) }.help("Click to copy").accessibilityAddTraits(.isButton).accessibilityAction { copy(c) }
    }
    @ViewBuilder private func content(_ c: Clip) -> some View {
        switch c.kind {
        case .image: if let u = c.imageURL, let i = NSImage(contentsOf: u) { Image(nsImage: i).resizable().scaledToFill() } else { Text("Image missing").small() }
        case .color: RoundedRectangle(cornerRadius: 10).fill(ClipClassifier.color(from: c.text).map { Color(.sRGB, red: $0.r, green: $0.g, blue: $0.b, opacity: $0.a) } ?? .clear).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line))
        case .file: VStack(spacing: 6) { let first = String(c.text.split(separator: "\n").first ?? ""); Image(nsImage: NSWorkspace.shared.icon(forFile: first)).resizable().frame(width: 46, height: 46); Text((first as NSString).lastPathComponent).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.text).lineLimit(2).multilineTextAlignment(.center) }
        case .link: Text(c.text).font(.system(size: 12)).foregroundStyle(Ink.sky)
        case .text: Text(c.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400)).font(.system(size: 12)).foregroundStyle(Ink.text)
        }
    }
    private func footer(_ c: Clip) -> String { switch c.kind { case .text: "\(c.text.count) characters"; case .color: ClipClassifier.color(from: c.text)?.hex ?? c.text; case .link: URL(string: c.text)?.host ?? "Link"; case .image: c.text; case .file: c.source ?? "Finder" } }
    private func copy(_ c: Clip) { if board.copied != c.id { board.pick(c); NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: board.failed ? "Not copied" : "Copied", .priority: NSAccessibilityPriorityLevel.high.rawValue]) } }
    private static func icon(_ name: String) -> NSImage? { NSWorkspace.shared.runningApplications.first { $0.localizedName == name }?.icon }
}

/// Covers a tile for a moment after a click: a tick that draws itself, and what to do next.
private struct CopiedVeil: View {
    let failed: Bool, detail: String
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var still
    private struct Tick: Shape { func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05)); p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)) } } }
    var body: some View {
        let tint = failed ? Ink.coral : Ink.moss
        ZStack {
            Ink.raised.opacity(0.62); LinearGradient(colors: [tint.opacity(0.38), tint.opacity(0.12)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 7) {
                ZStack {
                    Circle().fill(tint).shadow(color: tint.opacity(0.5), radius: 9)
                    if failed { Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).foregroundStyle(Ink.card) }
                    else { Tick().trim(from: 0, to: drawn || still ? 1 : 0).stroke(Ink.card, style: .init(lineWidth: 4, lineCap: .round, lineJoin: .round)).frame(width: 18, height: 14) }
                }.frame(width: 42, height: 42).scaleEffect(drawn || still ? 1 : 0.5)
                Text(failed ? "Not copied" : "Copied").font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.text)
                Text(failed ? "The picture is gone" : "\(detail) ready, press ⌘V").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.text.opacity(0.8)).lineLimit(1)
            }
        }.onAppear { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { drawn = true } }.accessibilityHidden(true)
    }
}

// MARK: - Files

struct DockFiles: View {
    @EnvironmentObject var shelf: Shelf
    @EnvironmentObject var panel: PanelState
    @State private var format = FileForge.Output.jpg
    @State private var quality = 0.8
    @State private var limit = 0
    @State private var strip = true
    @State private var hover: UUID?
    private let blue = Ink.brand
    var body: some View {
        let gained = shelf.items.compactMap { shelf.saved[$0.path] }.map { $0.before - $0.after }.reduce(0, +)
        Screen(tool: .files) {
            if gained > 0 { Status(text: "Saved \(size(gained))") }
            Menu { Button("AirDrop") { drop() }; Button("Clear the shelf") { shelf.items = []; shelf.picked = [] } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22).accessibilityLabel("More")
        } content: {
            HStack(spacing: 11) {
                machine.frame(width: 262)
                VStack(spacing: 8) {
                    options
                    if shelf.items.isEmpty { Empty(symbol: "square.and.arrow.down", title: "Drop files on the notch", detail: "They wait here until you drag them out, share or convert them. Originals stay where they are.") } else { Scroller { LazyVStack(spacing: 5) { ForEach(shelf.items) { row($0) } } } }
                    if let m = shelf.message { Text(m).font(.system(size: 10.5)).foregroundStyle(Ink.soft).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading) }
                    footer
                }
            }
        }
    }
    /// Z Notch's own little machine: a tray with a slot, and one key for each format.
    private var machine: some View {
        VStack(spacing: 14) {
            Canvas { g, s in
                let o = CGPoint(x: s.width / 2, y: s.height * 0.66), u = min(s.width / 7.4, s.height / 5.2)
                func p(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CGPoint { CGPoint(x: o.x + (x - y) * u * 0.866, y: o.y + (x + y) * u * 0.5 - z * u) }
                func face(_ q: [CGPoint], _ c: Color) { var a = Path(); a.addLines(q); a.closeSubpath(); g.fill(a, with: .color(c)); g.stroke(a, with: .color(Ink.soft.opacity(0.7)), lineWidth: 1) }
                func box(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat, _ d: CGFloat, _ h: CGFloat) {
                    face([p(x, y + d, z), p(x + w, y + d, z), p(x + w, y + d, z + h), p(x, y + d, z + h)], Ink.line.opacity(0.9)); face([p(x + w, y, z), p(x + w, y + d, z), p(x + w, y + d, z + h), p(x + w, y, z + h)], Ink.line.opacity(0.55)); face([p(x, y, z + h), p(x + w, y, z + h), p(x + w, y + d, z + h), p(x, y + d, z + h)], Ink.raised)
                }
                box(-2, -2, 0, 4, 4, 0.7); box(-1.7, -1.7, 0.7, 2, 2.9, 1.5)
                face([p(-1.35, -0.9, 2.2), p(-0.05, -0.9, 2.2), p(-0.05, -0.65, 2.2), p(-1.35, -0.65, 2.2)], .black)
                face([p(-1.2, -0.78, 2.2), p(-0.2, -0.78, 2.2), p(-0.2, -0.78, 3.4), p(-1.2, -0.78, 3.4)], blue.opacity(shelf.busy ? 1 : 0.75))
                box(0.7, -1.3, 0.7, 0.9, 2.2, 0.18)
            }.accessibilityHidden(true)
            HStack(spacing: 7) { ForEach(FileForge.Output.allCases, id: \.self) { f in let on = format == f
                Button { format = f } label: { Text(f.rawValue).font(.system(size: 11, weight: .bold)).foregroundStyle(on ? Ink.lamp(0x141416) : Ink.text).frame(maxWidth: .infinity).frame(height: 34).background(on ? Ink.lamp(0xF2F2F4) : Ink.line, in: RoundedRectangle(cornerRadius: 8)).background(RoundedRectangle(cornerRadius: 8).fill(on ? Ink.lamp(0x9C9CA3) : Ink.soft.opacity(0.4)).offset(y: on ? 1 : 3)).offset(y: on ? 2 : 0) }.buttonStyle(.plain).accessibilityLabel("Convert to \(f.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
            } }
        }.padding(14).frame(maxHeight: .infinity).card()
    }
    private var options: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) { Text("Quality").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft); Slider(value: $quality, in: 0.1...1).controlSize(.mini).tint(blue).disabled(format == .png).accessibilityLabel("Quality"); Text(format == .png ? "Lossless" : "\(Int(quality * 100))%").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.text).frame(width: 52, alignment: .trailing) }
            HStack(spacing: 8) {
                Text("Size").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft); Segments(options: [0, 3840, 1920, 1024], title: { [0: "Original", 3840: "4K", 1920: "2K", 1024: "1K"][$0]! }, pick: $limit, tint: blue); Spacer(minLength: 0)
                Button { strip.toggle() } label: { Image(systemName: strip ? "eye.slash.fill" : "eye.fill") }.buttonStyle(Cap(fill: strip ? Ink.lamp(0xB63BD6) : nil, height: 24)).help(strip ? "Location and camera data are removed" : "Location and camera data are kept").accessibilityLabel("Remove metadata").accessibilityValue(strip ? "on" : "off")
            }
        }.padding(10).card(12)
    }
    private var footer: some View {
        HStack(spacing: 7) {
            Button { choose(folder: true) } label: { Label(shelf.folder?.lastPathComponent ?? "Downloads", systemImage: "folder.badge.gearshape") }.buttonStyle(Cap(text: Ink.sky)).help("Choose where converted files go")
            Spacer(); Dot("plus", "Add files", size: 26) { choose(folder: false) }; ShareButton(urls: shelf.chosen.map(\.url)).fixedSize().disabled(shelf.items.isEmpty)
            Button { shelf.convert(.init(format: format, quality: quality, maxPixels: limit == 0 ? nil : limit, stripMetadata: strip)) } label: { Label(shelf.busy ? "Working…" : "Convert \(shelf.chosen.count)", systemImage: "arrow.clockwise") }.buttonStyle(Cap(fill: blue)).disabled(shelf.busy || shelf.items.isEmpty)
        }
    }
    private func row(_ i: ShelfItem) -> some View {
        let on = shelf.picked.contains(i.id), kind = i.url.pathExtension.uppercased(), was = shelf.saved[i.path], bytes = (try? i.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let c: Color = ["HEIC": Ink.lamp(0xC03BDB), "JPG": Ink.lamp(0xF08A24), "JPEG": Ink.lamp(0xF08A24), "PNG": blue, "PDF": Ink.lamp(0xE5383B)][kind] ?? Ink.soft
        return HStack(spacing: 10) {
            Image(systemName: "doc.fill").font(.system(size: 25)).foregroundStyle(c.opacity(0.3)).overlay(Text(kind.prefix(4)).font(.system(size: 6.5, weight: .heavy)).foregroundStyle(.white).padding(.horizontal, 3).frame(height: 10).background(c, in: RoundedRectangle(cornerRadius: 2.5)).offset(y: 4))
            VStack(alignment: .leading, spacing: 1) { Text(i.url.lastPathComponent).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1).truncationMode(.middle); Text(was.map { "\(size($0.before)) → \(size($0.after))" } ?? size(bytes)).font(.system(size: 10.5)).foregroundStyle(Ink.soft) }
            Spacer(minLength: 4)
            if hover == i.id { IconButton("magnifyingglass", "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([i.url]) }; IconButton("xmark", "Take off the shelf (keeps the file)") { shelf.remove(i.id) } }
            else if let w = was, w.before > 0 { let d = Int((Double(w.after - w.before) / Double(w.before) * 100).rounded()); Text("\(d > 0 ? "+" : "−")\(abs(d))%").font(.system(size: 10, weight: .bold)).foregroundStyle(d > 0 ? .white : .black).padding(.horizontal, 8).frame(height: 19).background(d > 0 ? Ink.lamp(0xD0402F) : Ink.green(0x35D05C), in: Capsule()) }
        }.padding(.horizontal, 10).frame(height: 42).background(on ? blue.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 11)).card(11).contentShape(Rectangle())
            .onHover { hover = $0 ? i.id : (hover == i.id ? nil : hover) }.onTapGesture { if on { shelf.picked.remove(i.id) } else { shelf.picked.insert(i.id) } }.onDrag { NSItemProvider(contentsOf: i.url) ?? NSItemProvider() }
    }
    private func drop() { guard let s = NSSharingService(named: .sendViaAirDrop), s.canPerform(withItems: shelf.chosen.map(\.url)) else { shelf.message = "AirDrop isn't available right now."; return }; s.perform(withItems: shelf.chosen.map(\.url)) }
    private func choose(folder: Bool) {
        let p = NSOpenPanel(); p.canChooseDirectories = folder; p.canChooseFiles = !folder; p.allowsMultipleSelection = !folder; p.canCreateDirectories = folder; p.prompt = folder ? "Save here" : "Add"
        panel.hold += 1; NSApp.activate(ignoringOtherApps: true); p.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        p.begin { r in MainActor.assumeIsolated { panel.hold = max(0, panel.hold - 1); guard r == .OK else { return }; if folder { shelf.folder = p.url } else { shelf.add(p.urls) } } }
    }
}

// MARK: - Notes

struct DockNotes: View {
    @EnvironmentObject var notes: Notes
    @EnvironmentObject var panel: PanelState
    @Environment(\.model) var model
    @State private var query = ""
    private let paper = Ink.theme == .dock ? Ink.lamp(0xFFD21F) : Ink.accent, pencil: Color = Ink.theme == .dock ? .black : .white
    var body: some View {
        let list = notes.items.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }.sorted { $0.edited > $1.edited }, current = notes.items.first { $0.id == panel.openNote } ?? list.first
        Screen(tool: .notes) { Button { query = ""; panel.openNote = notes.add() } label: { Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(pencil).frame(width: 24, height: 24).background(paper, in: Circle()) }.buttonStyle(.plain).help("New note").accessibilityLabel("New note") } content: {
            HStack(spacing: 11) {
                VStack(spacing: 8) { SearchBox(prompt: "Search notes", text: $query); Scroller { LazyVStack(spacing: 5) { ForEach(list) { row($0, $0.id == current?.id) } } } }.frame(width: 206)
                if let n = current { VStack(spacing: 9) { editor(n); figures(n).frame(height: 54) } } else { Empty(symbol: "note.text", title: query.isEmpty ? "No notes yet" : "No matches", detail: "Notes save as you type and stay on this Mac.", button: query.isEmpty ? ("New note", { panel.openNote = notes.add() }) : nil) }
            }
        }
    }
    private func row(_ n: Note, _ on: Bool) -> some View {
        let rest = n.text.split(separator: "\n").dropFirst().joined(separator: " ")
        return Button { panel.openNote = n.id } label: {
            VStack(alignment: .leading, spacing: 2) { Text(n.title).font(.system(size: 12, weight: .semibold)).lineLimit(1); HStack(spacing: 6) { Text(Calendar.current.isDateInToday(n.edited) ? n.edited.formatted(date: .omitted, time: .shortened) : n.edited.formatted(.dateTime.day().month(.abbreviated))).fixedSize(); Text(rest).opacity(0.75).lineLimit(1) }.font(.system(size: 10)) }
                .foregroundStyle(on ? pencil : Ink.text).padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: 42).background { if on { RoundedRectangle(cornerRadius: 10).fill(paper) } else { Color.clear.glass(RoundedRectangle(cornerRadius: 10)) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func editor(_ n: Note) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) { Text("Edited \(n.edited.formatted(.relative(presentation: .named)))").font(.system(size: 10.5)).foregroundStyle(Ink.soft); Spacer(); IconButton("doc.on.doc", "Copy note", size: 11) { model.clipboard.put(n.text) }; IconButton("trash", "Delete note", size: 11) { notes.items.removeAll { $0.id == n.id }; panel.openNote = nil } }
            TextEditor(text: Binding(get: { n.text }, set: { notes.edit(n.id, $0) })).font(.system(size: 14)).lineSpacing(3).foregroundStyle(Ink.text).scrollContentBackground(.hidden).id(n.id).padding(.leading, -5).accessibilityLabel("Note text")
        }.padding(12).card()
    }
    private func figures(_ n: Note) -> some View {
        let streak = Days.streak(notes.days, today: Date()), days = Days.trailing(14, ending: Date())
        return HStack(spacing: 8) {
            figure("WORDS", "text.alignleft", "\(n.words)", ""); figure("READ", "book.fill", "\(max(1, (n.words + 199) / 200))", "min"); figure("STREAK", "flame.fill", "\(streak)", streak == 1 ? "day" : "days")
            VStack(alignment: .leading, spacing: 5) { Text("LAST 14 DAYS").eyebrow(); HStack(alignment: .bottom, spacing: 3) { ForEach(days, id: \.self) { d in let on = notes.days.contains(Days.key(d)); RoundedRectangle(cornerRadius: 1.5).fill(on ? Ink.lamp(0xF08A24) : Ink.line).frame(width: 5, height: on ? 18 : 3) } }.frame(height: 18, alignment: .bottom) }.padding(.horizontal, 10).frame(maxHeight: .infinity).card(11).help("Days you wrote something")
        }
    }
    private func figure(_ t: String, _ s: String, _ v: String, _ u: String) -> some View { VStack(alignment: .leading, spacing: 3) { HStack(spacing: 4) { Image(systemName: s).font(.system(size: 8)).foregroundStyle(Ink.lamp(0xF0A030)); Text(t).eyebrow() }; HStack(alignment: .firstTextBaseline, spacing: 3) { Text(v).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.text); Text(u).font(.system(size: 10)).foregroundStyle(Ink.soft) } }.padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).card(11) }
}

// MARK: - Emoji

struct DockEmoji: View {
    @EnvironmentObject var settings: Settings
    @Environment(\.model) var model
    @State private var query = ""
    @State private var group: EmojiCatalog.Group? = .faces
    @State private var picked: Emoji?
    @State private var hover = Hovered()
    @State private var copied = false
    private let symbols: [EmojiCatalog.Group: String] = [.faces: "face.smiling", .people: "hand.wave.fill", .nature: "leaf.fill", .food: "fork.knife", .places: "car.fill", .play: "soccerball", .things: "lightbulb.fill", .signs: "heart.fill", .flags: "flag.fill"]
    var body: some View {
        let recent = settings.p.recentEmoji.map { Emoji(text: $0, name: "recently used", group: .signs, tones: false) }
        let list = !query.isEmpty ? EmojiCatalog.search(query) : group.map(Self.members) ?? recent
        Screen(tool: .emoji) { Text(query.isEmpty ? group?.rawValue ?? "Recent" : "\(list.count) found").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.text).padding(.horizontal, 10).frame(height: 22).glass(Capsule()) } content: {
            HStack(spacing: 11) {
                Preview(hover: hover, fallback: picked ?? list.first, copied: copied, take: take).frame(width: 178)
                VStack(spacing: 8) {
                    SearchBox(prompt: "Search emoji, like “fire”, “party” or “happy”", text: $query, height: 28)
                    HStack(spacing: 0) { tab(nil, "clock.arrow.circlepath", "Recent"); ForEach(EmojiCatalog.Group.allCases, id: \.self) { tab($0, symbols[$0]!, $0.rawValue) } }.padding(2).glass(Capsule())
                    if list.isEmpty { Empty(symbol: "face.dashed", title: query.isEmpty ? "Nothing here yet" : "No emoji for “\(query)”", detail: query.isEmpty ? "Emoji you copy show up here." : "Try a simpler word.") } else {
                        Scroller { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 11), spacing: 3) { ForEach(list) { e in
                            Cell(emoji: e, tone: settings.p.skinTone, hover: hover) { picked = e; take(e) }
                        } } }
                    }
                }
            }
        }
    }
    /// Smileys before the masks and monsters that come first by code point.
    private static func members(_ g: EmojiCatalog.Group) -> [Emoji] {
        byGroup[g] ?? []
    }
    private static let byGroup: [EmojiCatalog.Group: [Emoji]] = {
        var out = Dictionary(grouping: EmojiCatalog.all, by: \.group), faces = out[.faces] ?? []
        func smiley(_ e: Emoji) -> Bool { (0x1F600...0x1F64F).contains(e.text.unicodeScalars.first?.value ?? 0) }
        faces = faces.filter(smiley) + faces.filter { !smiley($0) }; out[.faces] = faces
        return out
    }()

    /// The emoji under the pointer. Only the preview listens, so moving over the grid redraws nothing else.
    final class Hovered: ObservableObject { @Published var emoji: Emoji? }
    struct Cell: View {
        let emoji: Emoji, tone: Int, hover: Hovered, pick: () -> Void
        @State private var on = false
        var body: some View {
            Button(action: pick) { Text(emoji.toned(tone)).font(.system(size: 23)).frame(width: 36, height: 35).background(on ? Ink.line : .clear, in: RoundedRectangle(cornerRadius: 8)) }
                .buttonStyle(.plain).onHover { on = $0; if $0 { hover.emoji = emoji } else if hover.emoji == emoji { hover.emoji = nil } }.accessibilityLabel(emoji.name)
        }
    }
    struct Preview: View {
        @ObservedObject var hover: Hovered
        let fallback: Emoji?, copied: Bool, take: (Emoji) -> Void
        @EnvironmentObject var settings: Settings
        var body: some View {
            let shown = hover.emoji ?? fallback
            VStack(alignment: .leading, spacing: 6) {
                    Text(shown?.toned(settings.p.skinTone) ?? "").font(.system(size: 56)).frame(maxWidth: .infinity).frame(height: 104).card()
                    VStack(alignment: .leading, spacing: 6) {
                    Text(shown?.name.capitalized ?? "").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(2)
                    Text(shown?.text.unicodeScalars.first.map { String(format: "U+%04X", $0.value) } ?? "").font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Ink.soft)
                    }.padding(.top, Ink.theme == .dock ? 0 : 4).plate()
                    Spacer(minLength: 0)
                    Text("SKIN TONE").eyebrow().plate()
                    HStack(spacing: 2) { ForEach(0..<6) { t in Button { settings.p.skinTone = t } label: { Text(Emoji(text: "✋", name: "", group: .people, tones: true).toned(t)).font(.system(size: 15)).frame(width: 27, height: 25).background(settings.p.skinTone == t ? Ink.line : .clear, in: RoundedRectangle(cornerRadius: 6)) }.buttonStyle(.plain).accessibilityLabel("Skin tone \(t)") } }
                    Button { if let e = shown { take(e) } } label: { HStack { Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc"); Spacer(); Image(systemName: "return").opacity(0.6) }.font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.lamp(0x141416)).padding(.horizontal, 11).frame(height: 30).background(Ink.lamp(0xDCDCE0), in: RoundedRectangle(cornerRadius: 10)) }.buttonStyle(.plain)
            }
        }
    }
    private func tab(_ g: EmojiCatalog.Group?, _ s: String, _ l: String) -> some View { let on = query.isEmpty && group == g; return Button { query = ""; group = g; picked = nil } label: { Image(systemName: s).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? Ink.lamp(0x141416) : Ink.soft).frame(maxWidth: .infinity).frame(height: 22).background(on ? Ink.lamp(0xDCDCE0) : .clear, in: Capsule()).contentShape(Rectangle()) }.buttonStyle(.plain).help(l).accessibilityLabel(l) }
    private func take(_ e: Emoji) { let t = e.toned(settings.p.skinTone); model.clipboard.put(t); settings.p.recentEmoji = Array(([t] + settings.p.recentEmoji.filter { $0 != t }).prefix(44)); copied = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false } }
}

// MARK: - Sounds

struct DockSounds: View {
    @EnvironmentObject var sounds: Sounds
    private static let mixes: [(String, String, [Ambience: Double])] = [("Focus", "scope", [.brown: 0.5, .rain: 0.3]), ("Cozy", "cup.and.saucer.fill", [.rain: 0.4, .fire: 0.9]), ("Sleep", "moon.fill", [.waves: 0.5, .pink: 0.25])]
    private func tint(_ a: Ambience) -> Color { switch a { case .rain, .waves: Ink.lamp(0x2FA8D8); case .fire: Ink.lamp(0xF0922B); case .wind: Ink.lamp(0x6FC3B4); case .crickets: Ink.lamp(0x8C80F0); case .white: Ink.lamp(0xB9B9C2); case .pink: Ink.lamp(0xEE6FA8); case .brown: Ink.lamp(0xB98253) } }
    var body: some View {
        Screen(tool: .sounds) { Status(text: sounds.playing ? "Playing" : "Off", tint: sounds.playing ? Ink.moss : Ink.soft) } content: {
            VStack(spacing: 11) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) { ForEach(Ambience.allCases) { card($0) } }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ForEach(Self.mixes, id: \.0) { m in let on = sounds.levels.filter { $0.value > 0 } == m.2; Button { sounds.mix(m.2) } label: { Label(m.0, systemImage: m.1) }.buttonStyle(Cap(fill: on ? Ink.lamp(0x55555C) : nil)) }
                    Dot(sounds.playing ? "stop.fill" : "play.fill", sounds.playing ? "Stop" : "Play") { sounds.toggle() }
                    if let e = sounds.error { Text(e).font(.system(size: 10.5)).foregroundStyle(Ink.coral) }
                    Spacer(); Image(systemName: sounds.master == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(Ink.soft); volume
                    Text("\(Int(sounds.master * 100))%").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.text).frame(width: 36, alignment: .trailing)
                }
            }
        }
    }
    private var volume: some View {
        HStack(spacing: 4) { ForEach(0..<16) { i in Circle().fill(Double(i) < sounds.master * 16 - 0.01 ? Ink.text : Ink.line).frame(width: 5, height: 5) } }.padding(.vertical, 8).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { sounds.master = min(1, max(0, $0.location.x / 140)) }).accessibilityElement().accessibilityLabel("Volume").accessibilityValue("\(Int(sounds.master * 100)) percent").accessibilityAdjustableAction { sounds.master = min(1, max(0, sounds.master + ($0 == .increment ? 0.1 : -0.1))) }
    }
    /// Drag anywhere on a card to fill its dots; click to switch it on or off.
    private func card(_ a: Ambience) -> some View {
        let v = sounds.levels[a] ?? 0, c = tint(a), on = v > 0
        return VStack(alignment: .leading, spacing: 0) {
            Canvas { g, s in
                let cols = 12, rows = 4, step = s.width / CGFloat(cols), lit = Int((v * 48).rounded())
                for i in 0..<(cols * rows) { let r = CGRect(x: CGFloat(i % cols) * step + 1, y: CGFloat(i / cols) * (s.height / CGFloat(rows)) + 1, width: step - 3.5, height: step - 3.5); g.fill(Path(ellipseIn: r), with: .color(i < lit ? Ink.text.opacity(0.85) : Ink.text.opacity(0.09))) }
            }.frame(height: 44)
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 5) {
                Text(on ? "\(Int(v * 100))%" : "Off").font(.system(size: 19, weight: .bold)).foregroundStyle(on ? Ink.text : Ink.soft); Spacer(minLength: 2)
                Text(a.title.replacingOccurrences(of: " noise", with: "").replacingOccurrences(of: "Night field", with: "Night")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(on ? Ink.text : Ink.soft).lineLimit(1)
                Image(systemName: a.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? c : Ink.soft).frame(width: 25, height: 25).background(on ? c.opacity(0.2) : Ink.line, in: RoundedRectangle(cornerRadius: 7))
            }
        }.padding(10).frame(height: 104).background(LinearGradient(colors: on ? [c.opacity(0.22), c.opacity(0.06)] : [.clear, .clear], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 14)).card()
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? c.opacity(0.6) : .clear)).contentShape(Rectangle())
            .overlay { GeometryReader { g in Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 4).onChanged { sounds.set(a, $0.location.x / g.size.width) }).onTapGesture { sounds.set(a, on ? 0 : 0.5) } } }
            .accessibilityElement().accessibilityLabel(a.title).accessibilityValue(on ? "\(Int(v * 100)) percent" : "off").accessibilityAdjustableAction { sounds.set(a, v + ($0 == .increment ? 0.1 : -0.1)) }
    }
}

// MARK: - Message

struct DockMessage: View {
    @EnvironmentObject var panel: PanelState
    @Environment(\.model) var model
    @AppStorage("ticker.text") private var text = "Back in five"
    @AppStorage("ticker.style") private var style = Ticker.Style.scroll
    @AppStorage("ticker.speed") private var speed = 1.0
    @State private var seconds = 60.0
    private let blue = Ink.brand
    private let symbols: [Ticker.Style: String] = [.scroll: "arrow.left", .wave: "water.waves", .bounce: "arrow.left.and.right", .pulse: "waveform.path.ecg", .sparkle: "sparkle", .rainbow: "rainbow"]
    private let ready = ["On a call 📞", "Back in 5 ☕️", "Focus mode 🎧", "Out for lunch", "Do not disturb", "Ship it 🚀"]
    var body: some View {
        let blank = text.trimmingCharacters(in: .whitespaces).isEmpty
        Screen(tool: .message) { Status(text: panel.ticker == nil ? "Not on notch" : "Live", tint: panel.ticker == nil ? Ink.soft : Ink.moss) } content: {
            VStack(spacing: 11) {
                LEDStrip(text: blank ? " " : text, style: style, rows: 18, speed: speed).padding(.horizontal, 12).padding(.top, 20).padding(.bottom, 12).frame(height: 112).background(.black, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.lamp(0x2A2A2E))).overlay(alignment: .topLeading) { Text("PREVIEW").font(.system(size: 8, weight: .semibold)).tracking(0.8).foregroundStyle(Ink.lamp(0x9A9AA0)).padding(8) }.accessibilityLabel("Preview: \(text)")
                HStack(spacing: 8) { Image(systemName: "text.bubble").font(.system(size: 12)).foregroundStyle(blue); TextField("", text: $text, prompt: Text("Your message").foregroundStyle(Ink.soft)).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Ink.text).onSubmit(run).accessibilityLabel("Your message") }.padding(.horizontal, 12).frame(height: 32).glass(RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(blue.opacity(0.7)))
                HStack(spacing: 7) { ForEach(Ticker.Style.allCases, id: \.self) { s in Button { style = s } label: { Label(s.rawValue, systemImage: symbols[s]!).font(.system(size: 11, weight: .semibold)).foregroundStyle(style == s ? .white : Ink.text).lineLimit(1).frame(maxWidth: .infinity).frame(height: 28).background { if style == s { Capsule().fill(blue) } else { Color.clear.glass(Capsule()) } }.contentShape(Capsule()) }.buttonStyle(.plain).accessibilityAddTraits(style == s ? .isSelected : []) } }
                HStack(spacing: 8) {
                    Segments(options: [0.5, 1, 1.8], title: { $0 < 1 ? "Slow" : $0 == 1 ? "Normal" : "Fast" }, pick: $speed, symbol: { $0 < 1 ? "tortoise.fill" : $0 == 1 ? "figure.walk" : "hare.fill" }, tint: Ink.lamp(0x6A66E8))
                    Menu(name(seconds)) { ForEach([10, 30, 60, 300, 1800, 0], id: \.self) { s in Button(name(s)) { seconds = s } } }.fixedSize().accessibilityLabel("How long")
                    Spacer()
                    if panel.ticker != nil { Button { panel.ticker = nil } label: { Label("Stop", systemImage: "stop.fill") }.buttonStyle(Cap(fill: Ink.lamp(0xD93A36), height: 28)) }
                    Button(action: run) { Label("Show on notch", systemImage: "paperplane.fill") }.buttonStyle(Cap(fill: blue, height: 28)).disabled(blank)
                }
                Scroller(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(ready, id: \.self) { r in Button(r) { text = r }.buttonStyle(Cap(fill: .clear, text: Ink.text, height: 24)).glass(Capsule()) } } }
                Text("It runs just below the camera once the panel closes.").font(.system(size: 10.5)).foregroundStyle(Ink.soft).padding(.leading, Ink.theme == .dock ? 0 : 7).plate().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private func name(_ s: Double) -> String { s == 0 ? "Until stopped" : s < 60 ? "\(Int(s)) sec" : "\(Int(s / 60)) min" }
    private func run() { guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }; model.show(text, style, seconds: seconds == 0 ? nil : seconds, speed: speed) }
}

// MARK: - This Mac

struct DockStats: View {
    @EnvironmentObject var s: Stats
    @State private var memory = true
    var body: some View {
        Screen(tool: .stats) { EmptyView() } content: {
            VStack(spacing: 9) {
                HStack(alignment: .top, spacing: 9) {
                    VStack(spacing: 9) {
                        HStack(spacing: 9) {
                            choice("CPU", "cpu", "\(Int(s.cpu * 100))%", "\(ProcessInfo.processInfo.activeProcessorCount) cores", s.cpu, Ink.lamp(0x0A78F0), !memory) { memory = false }
                            choice("Memory", "memorychip", gb(s.memoryUsed), "of \(gb(s.memoryTotal))", s.memoryUsed / s.memoryTotal, Ink.green(0x22A74A, solid: true), memory) { memory = true }
                            VStack(alignment: .leading, spacing: 3) { Label("Network", systemImage: "arrow.up.arrow.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft); Text("↓ \(Format.rate(s.down))").font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.text).lineLimit(1).minimumScaleFactor(0.7); Text("↑ \(Format.rate(s.up))").font(.system(size: 10)).foregroundStyle(Ink.soft) }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).card()
                        }.frame(height: 66)
                        history.frame(height: 132)
                    }
                    VStack(spacing: 9) { side("Disk", "internaldrive", s.diskFree > 0 ? bytes(s.diskFree) : "…", "free", s.diskFree > 0 ? 1 - s.diskFree / s.diskTotal : 0, Ink.coral); battery; system }.frame(width: 194, height: 207)
                }
                HStack(spacing: 9) { heat; busiest }.frame(maxHeight: .infinity)
            }
        }.onAppear { s.watching = true }.onDisappear { s.watching = false }
    }
    private func gb(_ v: Double) -> String { String(format: "%.1f GB", v / 1_073_741_824) }
    private func bytes(_ v: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(v), countStyle: .file) }
    private func choice(_ t: String, _ i: String, _ v: String, _ d: String, _ f: Double, _ c: Color, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack { VStack(alignment: .leading, spacing: 3) { Label(t, systemImage: i).font(.system(size: 10, weight: .semibold)).opacity(on ? 0.95 : 0.7); Text(v).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7); Text(d).font(.system(size: 10)).opacity(on ? 0.95 : 0.7) }; Spacer(minLength: 2); Ring(value: f, tint: on ? .white : c).frame(width: 28, height: 28) }
                .foregroundStyle(on ? .white : Ink.text).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity).background(on ? c : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).card().overlay { if on { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(c).overlay { inner(t, i, v, d, f) } } }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement().accessibilityLabel("\(t) \(v) \(d)").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
    private func inner(_ t: String, _ i: String, _ v: String, _ d: String, _ f: Double) -> some View { HStack { VStack(alignment: .leading, spacing: 3) { Label(t, systemImage: i).font(.system(size: 10, weight: .semibold)); Text(v).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7); Text(d).font(.system(size: 10)) }; Spacer(minLength: 2); Ring(value: f, tint: .white).frame(width: 28, height: 28) }.foregroundStyle(.white).padding(10) }
    private var history: some View {
        let line = memory ? s.memoryHistory : s.history, c = memory ? Ink.moss : Ink.sky, names = ["App", "Wired", "Compressed"], tints = [Ink.green(0x30C552), Ink.lamp(0xF2C230), Ink.lamp(0xC24BE0)]
        return VStack(alignment: .leading, spacing: 7) {
            HStack { Text(memory ? "MEMORY HISTORY" : "CPU HISTORY").eyebrow(); Spacer(); Text("\(Int((line.last ?? 0) * 100))% now").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.text) }
            GeometryReader { g in
                let step = g.size.width / 39, x0 = g.size.width - CGFloat(max(0, line.count - 1)) * step
                let path = Path { p in for (i, v) in line.enumerated() { let q = CGPoint(x: x0 + CGFloat(i) * step, y: g.size.height * (1 - v)); i == 0 ? p.move(to: q) : p.addLine(to: q) } }
                Path { p in guard !line.isEmpty else { return }; p.addPath(path); p.addLine(to: .init(x: g.size.width, y: g.size.height)); p.addLine(to: .init(x: x0, y: g.size.height)); p.closeSubpath() }.fill(LinearGradient(colors: [c.opacity(0.35), c.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                path.stroke(c, style: .init(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }.accessibilityHidden(true)
            if memory {
                HStack(spacing: 10) { GeometryReader { g in HStack(spacing: 1) { ForEach(0..<3) { i in Rectangle().fill(tints[i]).frame(width: g.size.width * s.memoryParts[i] / s.memoryTotal) }; Rectangle().fill(Ink.line) }.clipShape(Capsule()) }.frame(height: 5); ForEach(0..<3) { i in HStack(spacing: 3) { Circle().fill(tints[i]).frame(width: 5, height: 5); Text("\(names[i]) \(gb(s.memoryParts[i]))").font(.system(size: 9.5)).foregroundStyle(Ink.soft).fixedSize() } } }
            }
        }.padding(11).card()
    }
    private func side(_ t: String, _ i: String, _ v: String, _ d: String, _ f: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) { Label(t, systemImage: i).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft); HStack(alignment: .firstTextBaseline, spacing: 4) { Text(v).font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.text); Text(d).font(.system(size: 10)).foregroundStyle(Ink.soft).lineLimit(1); Spacer(minLength: 0); Text("\(Int(f * 100))%").font(.system(size: 10)).foregroundStyle(Ink.soft) }; Bar(value: f, tint: c, height: 3) }.padding(.horizontal, 11).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).card()
    }
    @ViewBuilder private var battery: some View {
        if let b = s.battery { side(b.charging ? "Battery, plugged in" : "Battery", "battery.75percent", b.minutes.map { "\(Format.duration(Double($0) * 60))" } ?? "\(b.percent)%", [b.minutes == nil ? nil : "left", b.health.map { "Health \(Int(($0 * 100).rounded()))%" }, b.cycles.map { "\($0) cycles" }].compactMap { $0 }.joined(separator: " · "), Double(b.percent) / 100, b.percent <= 20 ? Ink.coral : Ink.moss) }
    }
    private var system: some View {
        let up = Stats.uptime, hot = ProcessInfo.processInfo.thermalState, word = hot == .nominal ? "Cool" : hot == .fair ? "Warm" : "Hot", c = hot == .nominal ? Ink.lamp(0x2BB8B0) : hot == .fair ? Ink.lamp(0xE09A2B) : Ink.lamp(0xE5483B)
        return HStack { VStack(alignment: .leading, spacing: 4) { Label("System", systemImage: "thermometer.medium").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft); HStack(alignment: .firstTextBaseline, spacing: 4) { Text(up >= 86400 ? "\(Int(up / 86400))d \(Int(up / 3600) % 24)h" : Format.duration(up)).font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.text); Text("up").font(.system(size: 10)).foregroundStyle(Ink.soft) } }; Spacer(); Text(word).font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.text).padding(.horizontal, 8).frame(height: 19).background(c.opacity(0.35), in: Capsule()) }.padding(.horizontal, 11).frame(maxWidth: .infinity, maxHeight: .infinity).card()
    }
    private var heat: some View {
        let grid = s.heat(), days = Days.trailing(7, ending: Date()), rows = (0..<6).map { r in grid.map { $0[r] }.reduce(0, +) }, top = rows.max() ?? 0, peak = max(0.0001, grid.flatMap { $0 }.max() ?? 0)
        let best = rows.firstIndex(of: top) ?? 0, base = Calendar.current.startOfDay(for: Date())
        func hour(_ h: Int) -> String { base.addingTimeInterval(Double(h) * 3600).formatted(.dateTime.hour()) }
        return VStack(alignment: .leading, spacing: 5) {
            Label("Peak hours", systemImage: "calendar").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.text)
            HStack(alignment: .firstTextBaseline, spacing: 5) { Text(top > 0 ? "\(hour(best * 4))–\(hour(best * 4 + 4))" : "Collecting").font(.system(size: 16, weight: .bold)).foregroundStyle(Ink.text); Text(top > 0 ? "busiest this week" : "fills in as you use the Mac").font(.system(size: 10)).foregroundStyle(Ink.soft) }
            HStack(spacing: 4) { ForEach(grid.indices, id: \.self) { d in VStack(spacing: 2) { ForEach(0..<6) { r in RoundedRectangle(cornerRadius: 2).fill(grid[d][r] > 0 ? Ink.lamp(0xF08A24).opacity(0.25 + 0.75 * grid[d][r] / peak) : Ink.line) }; Text(days[d], format: .dateTime.weekday(.abbreviated)).font(.system(size: 8.5)).foregroundStyle(d == 6 ? Ink.lamp(0xF08A24) : Ink.soft) } } }
        }.padding(11).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card()
    }
    private var busiest: some View {
        let top = max(1, s.busy.first?.cpu ?? 1), tints = [Ink.lamp(0xF08A24), Ink.lamp(0x0A84FF), Ink.lamp(0xF2C230), Ink.green(0x30C552), Ink.lamp(0xC24BE0)]
        return VStack(alignment: .leading, spacing: 5) {
            Label("Busiest apps", systemImage: "bolt.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.text)
            ForEach(Array(s.busy.prefix(4).enumerated()), id: \.element.id) { i, a in VStack(spacing: 3) { HStack { Text(a.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.text).lineLimit(1); Spacer(); Text(String(format: "%.0f%%", a.cpu)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.text) }; Bar(value: a.cpu / top, tint: tints[i], height: 2.5) } }
            Spacer(minLength: 0)
        }.padding(11).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card().help("100% is one processor core")
    }
}

// MARK: - Screen time

struct DockScreenTime: View {
    enum Span: String, CaseIterable { case day = "Day", week = "Week", month = "Month"; var days: Int { self == .day ? 1 : self == .week ? 7 : 30 } }
    @EnvironmentObject var time: ScreenTime
    @State private var span = Span.week
    @State private var types = false
    @State private var hover: Int?
    private let palette = [Ink.lamp(0x19B9C4), Ink.lamp(0x0A78F0), Ink.lamp(0xC23BDB), Ink.lamp(0xF08A24), Ink.lamp(0x8E8E96)]
    var body: some View {
        let dates = Days.trailing(span.days, ending: Date()), bars = Days.trailing(span == .month ? 30 : 7, ending: Date()), kinds = Array(time.log.byCategory(bars).map(\.category).prefix(4)), total = dates.map(time.log.total).reduce(0, +)
        Screen(tool: .screen) { Segments(options: Span.allCases, title: \.rawValue, pick: $span) } content: {
            if total < 1, bars.allSatisfy({ time.log.total(on: $0) < 1 }) { Empty(symbol: "hourglass", title: "Nothing recorded yet", detail: "Z Notch counts the app in front while you're active, from now on. It pauses after two minutes without input.") } else {
                HStack(spacing: 11) {
                    VStack(spacing: 9) { chart(bars, kinds, total, dates); tiles(dates, total).frame(height: 62) }
                    most(dates, kinds).frame(width: 232)
                }
            }
        }
    }
    private func tint(_ category: String, _ kinds: [String]) -> Color { palette[kinds.firstIndex(of: category) ?? 4] }
    private func chart(_ bars: [Date], _ kinds: [String], _ total: Double, _ dates: [Date]) -> some View {
        let totals = bars.map(time.log.total), top = max(60, totals.max() ?? 60), used = totals.filter { $0 > 0 }, avg = used.isEmpty ? 0 : used.reduce(0, +) / Double(used.count)
        let shown = hover.map { totals[$0] } ?? total, name = hover.map { bars[$0].formatted(.dateTime.weekday(.wide).day().month(.abbreviated)).uppercased() } ?? (span == .day ? "TODAY" : "LAST \(span.days) DAYS")
        return VStack(alignment: .leading, spacing: 6) {
            Text(name).eyebrow(); Text(Format.duration(shown)).font(.system(size: 24, weight: .bold)).foregroundStyle(Ink.text)
            GeometryReader { g in
                HStack(alignment: .bottom, spacing: span == .month ? 2 : 12) {
                    ForEach(bars.indices, id: \.self) { i in
                        VStack(spacing: 4) {
                            VStack(spacing: 0) { Spacer(minLength: 0); stack(bars[i], kinds, (g.size.height - 16) / top) }.frame(maxWidth: .infinity)
                            Text(span == .month ? (i % 6 == 0 ? bars[i].formatted(.dateTime.day()) : " ") : bars[i].formatted(.dateTime.weekday(.narrow))).font(.system(size: 9.5, weight: i == bars.count - 1 ? .bold : .regular)).foregroundStyle(i == bars.count - 1 ? Ink.text : Ink.soft).fixedSize().frame(height: 12)
                        }.background(hover == i ? Ink.line.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 5)).contentShape(Rectangle()).onHover { hover = $0 ? i : (hover == i ? nil : hover) }.accessibilityElement().accessibilityLabel(bars[i].formatted(date: .long, time: .omitted)).accessibilityValue(Format.duration(totals[i]))
                    }
                }
                if avg > 0 { Path { p in let y = (g.size.height - 16) * (1 - avg / top); p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: g.size.width, y: y)) }.stroke(Ink.soft.opacity(0.6), style: .init(lineWidth: 1, dash: [3, 3])).allowsHitTesting(false) }
            }
            HStack(spacing: 9) { ForEach(kinds, id: \.self) { k in HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(tint(k, kinds)).frame(width: 7, height: 7); Text(k).font(.system(size: 9.5)).foregroundStyle(Ink.soft).lineLimit(1) } } }
        }.padding(12).card()
    }
    private func stack(_ d: Date, _ kinds: [String], _ scale: Double) -> some View {
        let parts = time.log.byCategory([d]).sorted { (kinds.firstIndex(of: $0.category) ?? 9) > (kinds.firstIndex(of: $1.category) ?? 9) }
        return VStack(spacing: 1) { ForEach(parts, id: \.category) { p in Rectangle().fill(tint(p.category, kinds)).frame(height: max(0.5, p.seconds * scale - 1)) } }.frame(maxWidth: 24).clipShape(RoundedRectangle(cornerRadius: 3))
    }
    private func tiles(_ dates: [Date], _ total: Double) -> some View {
        let apps = time.log.byApp(dates), active = dates.filter { time.log.total(on: $0) > 0 }.count
        return HStack(spacing: 8) { tile("Daily average", "chart.line.uptrend.xyaxis", Format.duration(total / Double(max(1, active)))); tile("Apps used", "square.grid.2x2.fill", "\(apps.count)"); tile("Top app", "star.fill", apps.first?.app.name ?? "None") }
    }
    private func tile(_ t: String, _ i: String, _ v: String) -> some View { VStack(alignment: .leading, spacing: 5) { Label(t, systemImage: i).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.soft).lineLimit(1); Text(v).font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.text).lineLimit(1).minimumScaleFactor(0.7) }.padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).card(12) }
    private func most(_ dates: [Date], _ kinds: [String]) -> some View {
        let rows: [(String, String, Double, Color)] = types ? time.log.byCategory(dates).map { ($0.category, $0.category, $0.seconds, tint($0.category, kinds)) } : time.log.byApp(dates).map { ($0.bundle, $0.app.name, $0.seconds, tint($0.app.category, kinds)) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack { Text("MOST USED").eyebrow(); Spacer(); Segments(options: [false, true], title: { $0 ? "Types" : "Apps" }, pick: $types) }
            Scroller { LazyVStack(spacing: 9) { ForEach(rows.prefix(20), id: \.0) { r in
                HStack(spacing: 9) {
                    if types { RoundedRectangle(cornerRadius: 5).fill(r.3).frame(width: 20, height: 20) } else if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: r.0) { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 22, height: 22) } else { Image(systemName: "app.fill").font(.system(size: 18)).foregroundStyle(Ink.soft).frame(width: 22) }
                    VStack(spacing: 4) { HStack { Text(r.1).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1); Spacer(); Text(Format.duration(r.2)).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Ink.text) }; Bar(value: r.2 / max(1, rows[0].2), tint: r.3, height: 2.5) }
                }
            } } }
        }.padding(12).frame(maxHeight: .infinity).card()
    }
}
