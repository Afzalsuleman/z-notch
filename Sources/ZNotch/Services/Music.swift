import AVFoundation
import Combine

/// A theme's own music: the first 36 seconds of the user's file, over and over, only while the panel is open.
/// The file is `music.<type>` in the theme's folder in Assets.
@MainActor final class ThemeMusic {
    static let length = 36.0
    private let settings: Settings, panel: PanelState, media: NowPlaying
    /// Tests run without a sound.
    private let loudness: Float = ProcessInfo.processInfo.environment["PERCH_DATA_DIR"] == nil ? 0.6 : 0
    private var bag = Set<AnyCancellable>(), made: (theme: Theme, data: Data)?, making: Theme?, ending: DispatchWorkItem?, wanted = false, yielded = false
    private(set) var player: AVAudioPlayer?
    var isPlaying: Bool { wanted && player?.isPlaying == true }

    init(_ s: Settings, _ p: PanelState, _ m: NowPlaying) { settings = s; panel = p; media = m }
    nonisolated static func file(_ t: Theme) -> URL? { try? FileManager.default.contentsOfDirectory(at: Photo.folder(t), includingPropertiesForKeys: nil).first { $0.deletingPathExtension().lastPathComponent == "music" } }

    func start() {
        guard bag.isEmpty else { return }
        Publishers.CombineLatest3(panel.$expanded.removeDuplicates(), settings.$p.map { [$0.theme.rawValue, "\($0.themeMusic)"] }.removeDuplicates(), media.$head.map { $0?.playing == true }.removeDuplicates())
            .receive(on: RunLoop.main).sink { [weak self] open, _, busy in MainActor.assumeIsolated { self?.update(open: open, busy: busy) } }.store(in: &bag)
    }
    /// Music the user is already listening to always wins, for as long as the panel stays open.
    private func update(open: Bool, busy: Bool) {
        if !open { yielded = false } else if busy { yielded = true }
        let t = settings.p.theme, go = open && !yielded && settings.p.themeMusic
        if made?.theme != t { made = nil; if wanted || player != nil { stop() } }
        guard go else { return stop() }; guard !wanted else { return }
        if let made { return play(made.data) }
        guard making != t, let f = Self.file(t) else { return }; making = t
        DispatchQueue.global(qos: .userInitiated).async {
            let d = Self.cut(f)
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in
                guard let self else { return }; self.making = nil; guard let d, self.settings.p.theme == t else { return }
                self.made = (t, d); self.update(open: self.panel.expanded, busy: self.media.head?.playing == true)
            } }
        }
    }
    private func play(_ d: Data) {
        ending?.cancel(); ending = nil; player?.stop(); guard let p = try? AVAudioPlayer(data: d) else { return }
        p.numberOfLoops = -1; p.volume = 0; p.play(); p.setVolume(loudness, fadeDuration: 0.25); player = p; wanted = true
    }
    private func stop() {
        guard wanted || player != nil else { return }; wanted = false; guard ending == nil else { return }
        player?.setVolume(0, fadeDuration: 0.35)
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { guard let self else { return }; self.player?.stop(); self.player = nil; self.ending = nil } }
        ending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    /// The first seconds of a file as plain sound data, with soft ends so that the loop has no click.
    nonisolated static func cut(_ u: URL, seconds: Double = length) -> Data? {
        guard let f = try? AVAudioFile(forReading: u) else { return nil }
        let rate = f.processingFormat.sampleRate, count = AVAudioFrameCount(min(Double(f.length), (seconds * rate).rounded())), channels = Int(f.processingFormat.channelCount)
        guard count > 0, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: count) else { return nil }
        while b.frameLength < count { // a compressed file may hand over less than asked for
            guard let part = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: count - b.frameLength), (try? f.read(into: part, frameCount: count - b.frameLength)) != nil, part.frameLength > 0, let from = part.floatChannelData, let to = b.floatChannelData else { break }
            for c in 0..<channels { (to[c] + Int(b.frameLength)).update(from: from[c], count: Int(part.frameLength)) }; b.frameLength += part.frameLength
        }
        guard let x = b.floatChannelData, b.frameLength > 0 else { return nil }
        let n = Int(b.frameLength), rise = Int(rate * 0.01), fall = Int(rate * 0.35); var pcm = [Int16](repeating: 0, count: n * channels)
        for i in 0..<n { let g = min(1, Float(i) / Float(rise), Float(n - i) / Float(fall)); for c in 0..<channels { pcm[i * channels + c] = Int16(max(-1, min(1, x[c][i] * g)) * 32767) } }
        var d = Data(); func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let size = UInt32(pcm.count * 2); d.append(contentsOf: Array("RIFF".utf8)); put(36 + size); d.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(channels)); put(UInt32(rate)); put(UInt32(rate) * UInt32(channels) * 2); put(UInt16(channels * 2)); put(UInt16(16))
        d.append(contentsOf: Array("data".utf8)); put(size); pcm.withUnsafeBytes { d.append(contentsOf: $0) }; return d
    }
}
