import CoreText
import Foundation

public struct Emoji: Identifiable, Hashable {
    public let text: String, name: String, group: EmojiCatalog.Group, tones: Bool
    public var id: String { text }
    public init(text: String, name: String, group: EmojiCatalog.Group, tones: Bool) {
        self.text = text; self.name = name; self.group = group; self.tones = tones
    }
    /// tone 0 is the default yellow, 1...5 light to dark.
    public func toned(_ tone: Int) -> String {
        guard tones, (1...5).contains(tone), let base = text.unicodeScalars.first, let mod = Unicode.Scalar(UInt32(0x1F3FA + tone)) else { return text }
        return String(String.UnicodeScalarView([base, mod]))
    }
}

/// Built from the Unicode data in the OS, so there is no bundled list to maintain.
/// Covers single-character emoji and country flags; joined sequences (families, professions) are not included.
public enum EmojiCatalog {
    public enum Group: String, CaseIterable { case faces = "Faces", people = "People", nature = "Nature", food = "Food", places = "Places", play = "Play", things = "Things", signs = "Signs", flags = "Flags" }

    public static let all: [Emoji] = {
        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 16, nil)
        func drawable(_ s: Unicode.Scalar) -> Bool {
            let u = Array(String(s).utf16); var g = [CGGlyph](repeating: 0, count: u.count)
            return CTFontGetGlyphsForCharacters(font, u, &g, u.count)
        }
        var list: [Emoji] = []
        for v in Array(0x203C...0x3299) + Array(0x1F004...0x1FAFF) {
            guard let s = Unicode.Scalar(UInt32(v)), s.properties.isEmoji, !(0x1F1E6...0x1F1FF).contains(v), !(0x1F3FB...0x1F3FF).contains(v),
                  let name = s.properties.name, drawable(s) else { continue }
            list.append(Emoji(text: s.properties.isEmojiPresentation ? String(s) : "\(s)\u{FE0F}", name: name.lowercased(),
                              group: group(v, name), tones: s.properties.isEmojiModifierBase))
        }
        let english = Locale(identifier: "en_US")
        list += Locale.Region.isoRegions.filter { $0.identifier.count == 2 && $0.subRegions.isEmpty }.compactMap { region in
            guard let name = english.localizedString(forRegionCode: region.identifier), name != region.identifier else { return nil }
            let scalars = region.identifier.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }
            return Emoji(text: String(String.UnicodeScalarView(scalars)), name: "flag " + name.lowercased(), group: .flags, tones: false)
        }.sorted { $0.name < $1.name }
        return list
    }()

    private static let moods: [String: [String]] = [
        "happy": ["grinning", "smiling", "joy", "party"], "sad": ["crying", "pensive", "disappointed", "frowning", "broken"],
        "angry": ["pouting", "angry", "symbols over mouth", "steam"], "love": ["heart", "kiss", "smiling face with hearts"],
        "tired": ["sleep", "yawning", "weary", "tired"], "sick": ["medical", "thermometer", "nauseated", "sneezing"],
        "excited": ["party", "star", "rocket", "fire"], "celebrate": ["party", "confetti", "balloon", "bottle", "trophy", "birthday"],
        "funny": ["joy", "rolling on the floor", "zany", "tongue"], "nervous": ["cold sweat", "grimacing", "anxious", "fearful"],
        "yes": ["thumbs up", "check mark", "ok hand"], "no": ["thumbs down", "cross mark", "no entry"], "thanks": ["folded hands", "bouquet", "heart"],
        "work": ["briefcase", "laptop", "personal computer", "memo", "chart"], "cool": ["sunglasses", "sparkles"], "think": ["thinking", "monocle", "thought"],
    ]

    public static func search(_ query: String) -> [Emoji] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        let words = q.split(separator: " ").map(String.init)
        let direct = all.filter { e in words.allSatisfy { e.name.contains($0) } }
        let start = direct.filter { $0.name.hasPrefix(q) }
        let mood = (moods[q] ?? []).flatMap { key in all.filter { $0.name.contains(key) && $0.group != .flags } }
        var seen = Set<String>()
        return (start + mood + direct).filter { seen.insert($0.text).inserted }
    }

    private static func group(_ v: Int, _ name: String) -> Group {
        let u = name.uppercased()
        func has(_ w: String...) -> Bool { w.contains { u.contains($0) } }
        switch v {
        case 0x1F600...0x1F644, 0x1F910...0x1F917, 0x1F920...0x1F925, 0x1F927...0x1F92F, 0x1F970...0x1F976, 0x1F978...0x1F97A, 0x1F9D0, 0x1FAE0...0x1FAEF, 0x1F47A...0x1F47F, 0x1F480, 0x1F648...0x1F64A: return .faces
        case 0x1F645...0x1F647, 0x1F64B...0x1F64F, 0x1F442...0x1F479, 0x1F481...0x1F487, 0x1F918...0x1F91F, 0x1F926, 0x1F930...0x1F93E, 0x1F9B0...0x1F9BB, 0x1F9D1...0x1F9DF, 0x1FAC0...0x1FAC5, 0x1FAF0...0x1FAFF, 0x270A...0x270D, 0x1F590, 0x1F595...0x1F596: return .people
        case 0x1F400...0x1F43F, 0x1F330...0x1F344, 0x1F980...0x1F9AE, 0x1FAB0...0x1FABF, 0x1FACE...0x1FACF, 0x1F30A...0x1F320, 0x1F324...0x1F32C, 0x2600...0x2604, 0x1F490, 0x2744, 0x26C4...0x26C8: return .nature
        case 0x1F32D...0x1F32F, 0x1F345...0x1F37F, 0x1F382, 0x1F950...0x1F96F, 0x1F9C0...0x1F9CB, 0x1FAD0...0x1FADF, 0x2615: return .food
        case 0x1F680...0x1F6FF, 0x1F300...0x1F309, 0x1F3D4...0x1F3DF, 0x1F3E0...0x1F3F0, 0x1F5FA...0x1F5FF, 0x2708, 0x26E9...0x26F5, 0x26FA, 0x26FD: return .places
        case 0x1F380...0x1F3D3, 0x1F3F8...0x1F3FA, 0x1F93F...0x1F94F, 0x1F9E9, 0x1FA70...0x1FA7F, 0x26BD...0x26BE, 0x26F7...0x26F9: return .play
        case 0x1F446...0x1F4FF, 0x1F50A...0x1F52F, 0x1F56F...0x1F5F4, 0x1F9E0...0x1F9FF, 0x1FA80...0x1FAAF, 0x231A...0x231B, 0x2328, 0x23F0...0x23F3, 0x260E, 0x2692...0x2697, 0x2702, 0x2709, 0x270F...0x2712: return has("HEART", "SQUARE", "NO ONE") ? .signs : .things
        default: return .signs
        }
    }
}
