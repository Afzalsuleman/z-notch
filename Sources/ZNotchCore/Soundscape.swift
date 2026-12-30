import Foundation

/// Every ambience is synthesised, so there are no audio files to license or ship.
public enum Ambience: String, CaseIterable, Codable, Identifiable {
    case rain, waves, fire, wind, crickets, white, pink, brown
    public var id: String { rawValue }
    public var title: String {
        ["rain": "Rain", "waves": "Waves", "fire": "Fireside", "wind": "Wind", "brown": "Brown noise", "pink": "Pink noise", "white": "White noise", "crickets": "Night field"][rawValue]!
    }
    public var symbol: String {
        ["rain": "cloud.rain", "waves": "water.waves", "fire": "flame", "wind": "wind", "brown": "waveform.path", "pink": "waveform", "white": "circle.grid.3x3", "crickets": "moon.stars"][rawValue]!
    }
}

/// Mono sample generator. One instance per playing sound; `next()` is called from the audio thread, so it never allocates.
public final class AmbienceGenerator {
    private let kind: Ambience
    private let rate: Float
    private var seed: UInt64
    private var t: Double = 0
    private var brown: Float = 0, lowA: Float = 0, lowB: Float = 0
    private var p0: Float = 0, p1: Float = 0, p2: Float = 0
    private var grain: Float = 0, grainPhase: Float = 0, grainStep: Float = 0, grainDecay: Float = 0.99

    public init(_ kind: Ambience, sampleRate: Double, seed: UInt64 = .random(in: 1...UInt64.max)) {
        self.kind = kind; rate = Float(sampleRate); self.seed = max(1, seed)
    }

    @inline(__always) private func unit() -> Float { // xorshift, 0..<1
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return Float(seed >> 40) / Float(1 << 24)
    }
    @inline(__always) private func white() -> Float { unit() * 2 - 1 }
    @inline(__always) private func stepBrown() -> Float { brown = (brown + 0.02 * white()) / 1.02; return brown * 3.2 }
    @inline(__always) private func stepPink() -> Float {
        let w = white()
        p0 = 0.99765 * p0 + w * 0.0990460; p1 = 0.96300 * p1 + w * 0.2965164; p2 = 0.57000 * p2 + w * 1.0526913
        return (p0 + p1 + p2 + w * 0.1848) * 0.16
    }
    @inline(__always) private func low(_ x: Float, _ hz: Float) -> Float { lowA += min(1, 6.2832 * hz / rate) * (x - lowA); return lowA }
    /// Short decaying tone started at random: a droplet or a crackle.
    @inline(__always) private func grains(perSecond: Float, hz: ClosedRange<Float>, decay: Float) -> Float {
        if unit() < perSecond / rate {
            grain = 0.3 + 0.7 * unit(); grainPhase = 0; grainDecay = exp(-1 / (decay * rate))
            grainStep = 6.2832 * (hz.lowerBound + unit() * (hz.upperBound - hz.lowerBound)) / rate
        }
        grain *= grainDecay; grainPhase += grainStep
        if grainPhase > 6.2832 { grainPhase -= 6.2832 }
        return grain * sin(grainPhase)
    }

    public func next() -> Float {
        t += 1 / Double(rate)
        let out: Float
        switch kind {
        case .pink: out = stepPink()
        case .brown: out = stepBrown()
        case .white: out = white() * 0.3
        case .rain:
            let hiss = stepPink() * 0.75
            out = hiss - low(hiss, 350) * 0.6 + grains(perSecond: 28, hz: 1400...4200, decay: 0.004) * 0.22
        case .waves:
            let swell = Float(0.5 - 0.5 * cos(t * 2 * .pi / 9.5)), slow = Float(0.5 - 0.5 * cos(t * 2 * .pi / 23))
            let level = 0.12 + 0.88 * swell * swell * (0.6 + 0.4 * slow)
            out = low(stepPink() * 1.6, 500 + 2600 * swell) * level + stepBrown() * 0.18
        case .fire:
            out = low(stepBrown(), 260) * 0.8 + grains(perSecond: 9, hz: 700...2600, decay: 0.006) * 0.5 * (0.4 + unit())
        case .wind:
            let gust = Float(0.5 + 0.3 * sin(t * 0.43) + 0.2 * sin(t * 1.07 + 1))
            let x = low(stepPink() * 2, 250 + 700 * gust)
            lowB += 6.2832 * 120 / rate * (x - lowB)
            out = (x - lowB) * (0.25 + 0.75 * gust)
        case .crickets:
            let chirp = max(0, Float(sin(t * 2 * .pi * 16))) * (t.truncatingRemainder(dividingBy: 1.3) < 0.45 ? 1 : 0)
            let far = max(0, Float(sin(t * 2 * .pi * 13 + 1))) * ((t + 0.6).truncatingRemainder(dividingBy: 1.9) < 0.6 ? 1 : 0)
            out = Float(sin(t * 2 * .pi * 4300)) * chirp * 0.12 + Float(sin(t * 2 * .pi * 3700)) * far * 0.06 + stepPink() * 0.07
        }
        return max(-1, min(1, out))
    }
}
