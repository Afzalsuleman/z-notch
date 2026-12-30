import AppKit
import Foundation
import ImageIO
import PDFKit
import Testing
@testable import ZNotchCore

@Suite struct UsageTests {
    func line(_ id: String, model: String = "claude-opus-5-6", usage: String, block: String = #"{"type":"text","text":"x"}"#) -> String {
        #"{"type":"assistant","timestamp":"2026-12-30T10:00:00.000Z","uuid":"\#(UUID())","message":{"id":"\#(id)","model":"\#(model)","content":[\#(block)],"usage":\#(usage)}}"#
    }
    @Test func claudeCountsEachReplyOnce() {
        let u = #"{"input_tokens":1000000,"output_tokens":1000000,"cache_read_input_tokens":1000000,"cache_creation_input_tokens":2000000,"cache_creation":{"ephemeral_1h_input_tokens":1000000,"ephemeral_5m_input_tokens":1000000}}"#
        let text = [
            line("m1", usage: u), line("m1", usage: u, block: #"{"type":"tool_use","id":"t1"}"#),
            line("m2", model: "claude-new-9", usage: #"{"input_tokens":5,"output_tokens":5}"#),
            line("m3", model: "<synthetic>", usage: #"{"input_tokens":5}"#),
            #"{"type":"user","uuid":"u1","timestamp":"2026-12-30T10:00:00.000Z","message":{"content":"hello"}}"#,
            #"{"type":"user","uuid":"u2","timestamp":"2026-12-30T10:00:00.000Z","message":{"content":[{"type":"tool_result"}]}}"#,
            #"{"type":"user","uuid":"u3","isMeta":true,"timestamp":"2026-12-30T10:00:00.000Z","message":{"content":"meta"}}"#,
            "not json",
        ].joined(separator: "\n")
        let s = UsageSummary(UsageParser.claude(Data(text.utf8)))
        #expect(s.tokens == 5_000_010 && s.prompts == 1 && s.tools == 1 && s.unpricedReplies == 1)
        #expect(abs(s.cost - (4 + 20 + 0.2 + 5 + 8)) < 1e-9)
    }
    @Test func prices() {
        #expect(ModelPrice.find("claude-haiku-4-5-20251001")?.input == 1)
        #expect(ModelPrice.find("claude-opus-4-20250514")?.output == 75)
        #expect(ModelPrice.find("claude-opus-5-7") == nil && ModelPrice.find("gpt") == nil)
    }
    static let copilotLog = [
        #"{"type":"user.message","id":"p1","timestamp":"2026-12-30T10:00:00.000Z","data":{"content":"hi"}}"#,
        #"{"type":"tool.execution_start","id":"x","timestamp":"2026-12-30T10:00:01.000Z","data":{"toolCallId":"t1"}}"#,
        #"{"type":"session.usage_record","id":"r1","timestamp":"2026-12-30T10:00:02.000Z","data":{"usage":{"accounting":{"usageId":"u1"},"model":"m","inputTokens":1000,"cacheReadTokens":700,"cacheWriteTokens":200,"outputTokens":50,"copilotUsage":{"totalNanoAiu":25000000000}}}}"#,
        #"{"type":"session.usage_checkpoint","id":"c","timestamp":"2026-12-30T10:00:03.000Z","data":{"totalNanoAiu":25000000000}}"#, "not json",
    ].joined(separator: "\n")
    @Test func copilotCountsCachedTokensOnce() {
        let e = UsageParser.copilot(Data(Self.copilotLog.utf8)), s = UsageSummary(e)
        #expect(s.tokens == 1050 && s.input == 100 && s.output == 50 && s.prompts == 1 && s.tools == 1 && s.credits == 25)
        #expect(e.contains { $0.id == "u1" })
    }
    @Test func tokensLeftNeedsHistory() {
        let e = UsageParser.copilot(Data(Self.copilotLog.utf8))
        #expect(UsageParser.tokensLeft(credits: 100, history: e) == 4200)
        #expect(UsageParser.tokensLeft(credits: 100, history: []) == nil)
    }
}

@Suite struct FileForgeTests {
    let dir: URL
    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-tests-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    /// 400x200 JPEG tagged with GPS data and "rotated 90°".
    func sample() throws -> URL {
        let c = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(.init(red: 1, green: 0.5, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        let url = dir.appendingPathComponent("photo.jpg")
        let d = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, c.makeImage()!, [kCGImagePropertyOrientation: 6, kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        #expect(CGImageDestinationFinalize(d))
        return url
    }
    func props(_ url: URL) -> [CFString: Any] { CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as! [CFString: Any] }

    @Test func stripRemovesLocationAndKeepsPhotoUpright() throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = try sample()
        #expect(props(src)[kCGImagePropertyGPSDictionary] != nil)
        let p = props(try FileForge.convert(src, .init(format: .png, stripMetadata: true), into: dir)[0])
        #expect(p[kCGImagePropertyGPSDictionary] == nil)
        #expect(p[kCGImagePropertyPixelWidth] as? Int == 200 && p[kCGImagePropertyPixelHeight] as? Int == 400)
    }
    @Test func resizesConvertsAndNeverOverwrites() throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = try sample()
        let a = try FileForge.convert(src, .init(format: .jpg, maxPixels: 100), into: dir)[0]
        #expect(a.lastPathComponent == "photo 2.jpg")
        #expect(max(props(a)[kCGImagePropertyPixelWidth] as! Int, props(a)[kCGImagePropertyPixelHeight] as! Int) == 100)
        let h = try FileForge.convert(src, .init(format: .heic), into: dir)[0]
        #expect(CGImageSourceGetType(CGImageSourceCreateWithURL(h as CFURL, nil)!) as String? == "public.heic")
    }
    @Test func pdfRoundTrip() throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let pdf = try FileForge.convert(try sample(), .init(format: .pdf), into: dir)[0]
        #expect(PDFDocument(url: pdf)?.pageCount == 1)
        #expect(try FileForge.convert(pdf, .init(format: .png), into: dir).count == 1)
        #expect(try FileForge.convert(pdf, .init(format: .pdf), into: dir)[0].lastPathComponent == "photo-small.pdf")
        let bad = dir.appendingPathComponent("bad.png"); try Data("x".utf8).write(to: bad)
        #expect(throws: FileForge.Failure.self) { try FileForge.convert(bad, .init(format: .jpg), into: dir) }
    }
}

@Suite struct EmojiAndSoundTests {
    @Test func catalog() {
        #expect(EmojiCatalog.all.count > 1200)
        #expect(Set(EmojiCatalog.all.map(\.text)).count == EmojiCatalog.all.count)
        for g in EmojiCatalog.Group.allCases { #expect(EmojiCatalog.all.filter { $0.group == g }.count > 15, "\(g)") }
        #expect(EmojiCatalog.search("rocket").first?.text == "🚀"); #expect(!EmojiCatalog.search("happy").isEmpty)
        #expect(EmojiCatalog.search("germany").first?.text == "🇩🇪")
        #expect(EmojiCatalog.search("waving hand").first?.toned(3) == "👋🏽")
    }
    @Test(arguments: Ambience.allCases) func soundsAreAudibleAndBounded(_ a: Ambience) {
        let g = AmbienceGenerator(a, sampleRate: 44100, seed: 42)
        var sum: Float = 0, peak: Float = 0
        let n = 44100 * 12
        for _ in 0..<n { let x = g.next(); sum += x * x; peak = max(peak, abs(x)) }
        let rms = (sum / Float(n)).squareRoot()
        #expect(peak <= 1 && rms > 0.01 && rms < 0.4, "\(a) rms \(rms) peak \(peak)")
    }
}

@Suite struct PlayerTests {
    let t0 = Date(timeIntervalSince1970: 1_000)
    @Test func playheadMovesOnlyWhilePlaying() {
        var h = Playhead(position: 10, duration: 60, playing: true, at: t0)
        #expect(h.now(t0.addingTimeInterval(5)) == 15 && h.now(t0.addingTimeInterval(500)) == 60 && h.clamp(-3) == 0)
        h.playing = false; #expect(h.now(t0.addingTimeInterval(5)) == 10)
    }
    @Test func readsReplies() {
        let r = PlayerReply(["playing", "A, B", "C", "D", "3,5", "288.03"].joined(separator: "\u{1F}") + "\n", at: t0)
        #expect(r?.title == "A, B" && r?.head == Playhead(position: 3.5, duration: 288.03, playing: true, at: t0))
        #expect(PlayerReply(["paused", "A", "", "", "3", "200000"].joined(separator: "\u{1F}"), milliseconds: true, at: t0)?.head.duration == 200)
        #expect(PlayerReply(["playing", "Radio", "", "", "3", "missing value"].joined(separator: "\u{1F}"), at: t0)?.head.duration == 0)
        #expect(PlayerReply("", at: t0) == nil)
    }
}
