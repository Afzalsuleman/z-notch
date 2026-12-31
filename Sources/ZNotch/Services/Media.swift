import AppKit
@preconcurrency import AVFoundation
import CoreAudio
import ZNotchCore
import SwiftUI

/// Now playing from Music and Spotify, which announce track changes to every app. Position, seeking and the cover come from asking the player.
/// Browsers are not covered: macOS no longer lets ordinary apps read the system-wide player.
@MainActor final class NowPlaying: ObservableObject {
    struct Track: Equatable { var title: String, artist: String, album: String, playing: Bool, app: String }
    @Published var track: Track?
    @Published var head: Playhead?
    @Published var cover: NSImage?
    @Published var error: String?
    private static let players = [("Music", "com.apple.Music", "com.apple.Music.playerInfo"), ("Spotify", "com.spotify.client", "com.spotify.client.PlaybackStateChanged")]
    /// Tests and snapshots use a temporary data folder and must not touch the real player.
    private let live = ProcessInfo.processInfo.environment["PERCH_DATA_DIR"] == nil || CommandLine.arguments.contains("--player")
    private var allowed = false, asking = false, again = false, coverOf: String?, changed = Date.distantPast

    init() {
        for (app, _, name) in Self.players {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] n in
                let i = n.userInfo ?? [:]
                let state = i["Player State"] as? String, title = i["Name"] as? String, artist = i["Artist"] as? String ?? "", album = i["Album"] as? String ?? ""
                MainActor.assumeIsolated {
                    guard let self, self.live else { return }
                    guard state != "Stopped", let title else { if self.track?.app == app { self.clear() }; return }
                    self.set(Track(title: title, artist: artist, album: album, playing: state == "Playing", app: app))
                    if self.allowed { self.refresh() } // never raises the permission question by itself
                }
            }
        }
    }
    private func clear() { track = nil; head = nil; cover = nil; coverOf = nil }
    private func set(_ t: Track) {
        let old = track; if old != t { track = t }
        if old?.title != t.title || old?.artist != t.artist || old?.album != t.album || old?.app != t.app { cover = nil; coverOf = nil; head = nil }
        else if let h = head, h.playing != t.playing { head = Playhead(position: h.now(Date()), duration: h.duration, playing: t.playing, at: Date()) }
    }
    private func running(_ app: String) -> Bool { Self.players.first { $0.0 == app }.map { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.1).isEmpty } ?? false }

    /// Reads the song, its position and its cover. The first time, macOS asks whether Z Notch may control the player.
    func refresh() {
        guard live, !Demo.on else { return }
        guard let app = track.map(\.app).flatMap({ running($0) ? $0 : nil }) ?? Self.players.map(\.0).first(where: running) else { clear(); return }
        if asking { again = true; return }
        asking = true; let asked = Date()
        Task {
            let r = await PlayerScript.run(PlayerScript.read(app))
            asking = false; note(r, app)
            // An answer from before your last click is out of date.
            if case .success(let text) = r, asked >= changed {
                if let p = PlayerReply(text, milliseconds: app == "Spotify", at: Date()) {
                    set(Track(title: p.title, artist: p.artist, album: p.album, playing: p.head.playing, app: app)); head = p.head
                    await readCover(app)
                } else if track == nil || track?.app == app { clear() }
            }
            if again { again = false; refresh() }
        }
    }
    private func readCover(_ app: String) async {
        guard app == "Music", let t = track else { return }
        let key = [t.title, t.artist, t.album].joined(separator: "\u{1F}"); guard coverOf != key else { return }
        coverOf = key
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("perch-cover-\(UUID().uuidString)")
        _ = await PlayerScript.run(PlayerScript.cover, [file.path])
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            defer { try? FileManager.default.removeItem(at: file) }
            guard let s = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
        }.value
        if coverOf == key { cover = image.map { NSImage(cgImage: $0, size: .zero) } }
    }
    private func note(_ r: Result<String, PlayerScript.Failure>, _ app: String) {
        switch r {
        case .success: allowed = true; error = nil
        case .failure(.refused): error = "Allow Z Notch to control \(app) in System Settings › Privacy & Security › Automation."
        case .failure(.other): break // for example a player that is just starting; the next read tries again
        }
    }

    enum Command: String { case toggle = "playpause", next = "next track", back = "previous track" }
    func send(_ c: Command) {
        guard let t = track, running(t.app) else { clear(); return }
        if c == .toggle { var n = t; n.playing.toggle(); set(n) } // shown at once, confirmed by the player
        tell(t.app, c.rawValue)
    }
    /// Jumps to a point in the song.
    func seek(_ to: Double) {
        guard let t = track, let h = head, running(t.app) else { return }
        let p = h.clamp(to); head = Playhead(position: p, duration: h.duration, playing: h.playing, at: Date())
        tell(t.app, "set player position to \(Int(p))")
    }
    func skip(_ by: Double) { if let h = head { seek(h.now(Date()) + by) } }
    private func tell(_ app: String, _ what: String) {
        guard live else { return }
        changed = Date()
        Task { note(await PlayerScript.run("tell application \"\(app)\" to \(what)"), app); refresh() }
    }
}

/// Runs short AppleScripts in a helper process, one at a time, so a slow player never freezes the panel.
enum PlayerScript {
    enum Failure: Error { case refused, other }
    private static let queue = DispatchQueue(label: "perch.player", qos: .userInitiated)

    static func read(_ app: String) -> String { """
        set s to character id 31
        tell application "\(app)"
            if player state is stopped then return ""
            set t to current track
            return (player state as text) & s & (name of t) & s & (artist of t) & s & (album of t) & s & (player position as text) & s & (duration of t as text)
        end tell
        """ }
    static let cover = """
        on run argv
            tell application "Music" to set d to raw data of artwork 1 of current track
            set f to open for access (POSIX file (item 1 of argv)) with write permission
            write d to f
            close access f
        end run
        """
    static func run(_ source: String, _ arguments: [String] = [], on queue: DispatchQueue = queue) async -> Result<String, Failure> {
        await withCheckedContinuation { c in queue.async { c.resume(returning: now(source, arguments)) } }
    }
    private static func now(_ source: String, _ arguments: [String]) -> Result<String, Failure> {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", source] + arguments
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = err
        guard (try? p.run()) != nil else { return .failure(.other) }
        // Long enough to answer the permission question the first time.
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { if p.isRunning { p.terminate() } }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), problem = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return p.terminationStatus == 0 ? .success(text) : .failure(problem.contains("-1743") ? .refused : .other)
    }
}

@MainActor final class Sounds: ObservableObject {
    private final class Voice { // read by the audio thread; plain Float loads and stores
        let generator: AmbienceGenerator; var target: Float = 0, level: Float = 0
        init(_ k: Ambience, _ rate: Double) { generator = AmbienceGenerator(k, sampleRate: rate) }
    }
    @Published private(set) var levels: [Ambience: Double] = Disk.load("sounds", [:])
    @Published private(set) var playing = false
    @Published var master: Double = Disk.load("sounds-master", 1.0) { didSet { engine?.mainMixerNode.outputVolume = Float(master); Disk.save("sounds-master", master) } }
    @Published var error: String?
    private var engine: AVAudioEngine?, voices: [Ambience: Voice] = [:]

    init() {
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.playing == true { self?.stop(); self?.play() } } // headphones plugged in or removed
        }
    }
    func set(_ a: Ambience, _ v: Double) {
        let v = v < 0.03 ? 0 : min(1, v)
        levels[a] = v; voices[a]?.target = Float(v * v); Disk.save("sounds", levels)
        if v > 0, !playing { play() } else if playing, !levels.values.contains(where: { $0 > 0 }) { stop() }
    }
    func toggle() { playing ? stop() : play() }
    /// Replaces the whole mix.
    func mix(_ l: [Ambience: Double]) {
        levels = l; for (a, v) in voices { v.target = Float(pow(l[a] ?? 0, 2)) }
        Disk.save("sounds", levels); if !playing { play() }
    }
    /// Shows levels without playing, for snapshots.
    func seed(_ l: [Ambience: Double]) { levels = l }
    private func play() {
        if !levels.values.contains(where: { $0 > 0 }) { levels[.rain] = 0.5 }
        let e = AVAudioEngine(), rate = e.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { error = "No sound output is available."; return }
        for a in Ambience.allCases {
            let v = Voice(a, rate); v.target = Float(pow(levels[a] ?? 0, 2)); voices[a] = v
            let node = AVAudioSourceNode(format: format) { silent, _, frames, list in
                let out = UnsafeMutableAudioBufferListPointer(list)[0].mData!.assumingMemoryBound(to: Float.self)
                if v.target == 0, v.level < 0.0001 { for i in 0..<Int(frames) { out[i] = 0 }; silent.pointee = true; return noErr }
                for i in 0..<Int(frames) { v.level += (v.target - v.level) * 0.0005; out[i] = v.generator.next() * v.level }
                return noErr
            }
            e.attach(node); e.connect(node, to: e.mainMixerNode, format: format)
        }
        e.mainMixerNode.outputVolume = Float(master)
        do { try e.start(); engine = e; playing = true; error = nil } catch { self.error = "Sound didn't start: \(error.localizedDescription)" }
    }
    private func stop() { engine?.stop(); engine = nil; voices = [:]; playing = false }
}

/// Shows volume and brightness changes beside the notch. macOS still shows its own overlay as well.
@MainActor final class HUD: ObservableObject {
    struct Level: Equatable { var symbol: String, label: String, value: Double }
    @Published var level: Level?
    private let settings: Settings
    private var hide: DispatchWorkItem?, device = AudioDeviceID(0), poll: Timer?, builtIn: CGDirectDisplayID?, lastBrightness: Float?, lastVolume: (Float, Bool)?
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private let brightness: Getter? = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        .flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Getter.self) }
    private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.volumeChanged() } }

    init(_ s: Settings) { settings = s }
    func start() {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in MainActor.assumeIsolated { self?.attach() } }
        attach(); findDisplay()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.findDisplay() } }
        poll = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkBrightness() } }
        poll?.tolerance = 0.1
    }
    private func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain) }
    private static let volumeSelector = AudioObjectPropertySelector(0x766D7663) // 'vmvc', the virtual main volume

    private func attach() {
        for s in [Self.volumeSelector, kAudioDevicePropertyMute] where device != 0 { var a = address(s, kAudioDevicePropertyScopeOutput); AudioObjectRemovePropertyListenerBlock(device, &a, .main, changed) }
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        device = 0
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &device) == noErr, device != 0 else { return }
        for s in [Self.volumeSelector, kAudioDevicePropertyMute] { var a = address(s, kAudioDevicePropertyScopeOutput); if AudioObjectHasProperty(device, &a) { AudioObjectAddPropertyListenerBlock(device, &a, .main, changed) } }
        lastVolume = readVolume()
    }
    private func readVolume() -> (Float, Bool)? {
        var v: Float32 = 0, m: UInt32 = 0, size = UInt32(4), a = address(Self.volumeSelector, kAudioDevicePropertyScopeOutput)
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v) == noErr else { return nil }
        a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput); size = 4
        _ = AudioObjectGetPropertyData(device, &a, 0, nil, &size, &m)
        return (v, m != 0)
    }
    private func volumeChanged() {
        guard let now = readVolume(), lastVolume == nil || lastVolume! != now else { return }
        lastVolume = now
        let v = now.1 ? 0 : Double(now.0)
        show(Level(symbol: v == 0 ? "speaker.slash.fill" : v < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.3.fill", label: "Volume", value: v))
    }
    private func findDisplay() { builtIn = NSScreen.screens.compactMap(\.displayID).first { CGDisplayIsBuiltin($0) != 0 }; lastBrightness = nil }
    private func checkBrightness() {
        guard settings.p.hud, let brightness, let id = builtIn else { return }
        var v: Float = 0
        guard brightness(id, &v) == 0 else { return }
        defer { lastBrightness = v }
        // Ambient-light adjustments drift slowly; a key press jumps by about 6%.
        if let l = lastBrightness, abs(v - l) > 0.03 { show(Level(symbol: "sun.max.fill", label: "Brightness", value: Double(v))) }
    }
    private func show(_ l: Level) {
        guard settings.p.hud else { return }
        level = l; hide?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.level = nil } }
        hide = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
    }
}

extension NSScreen { var displayID: CGDirectDisplayID? { deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID } }

