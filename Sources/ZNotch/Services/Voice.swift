import AVFoundation
import CoreAudio

/// Speaks with the Mac's own voice. Nothing leaves the Mac.
@MainActor enum Voice {
    private static let speaker = AVSpeechSynthesizer()
    static func say(_ text: String, after: TimeInterval = 0) {
        let u = AVSpeechUtterance(string: text); u.preUtteranceDelay = after
        speaker.stopSpeaking(at: .immediate); speaker.speak(u)
    }
    /// True while any app is recording, which usually means you are in a call.
    static var microphoneInUse: Bool {
        func read<T>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ value: T) -> T? {
            var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), v = value, n = UInt32(MemoryLayout<T>.size)
            return AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr ? v : nil
        }
        guard let mic = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioDeviceID(0)), mic != 0 else { return false }
        return read(mic, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) == 1
    }
}
