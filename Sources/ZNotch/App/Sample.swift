import AVFoundation
import AppKit

/// A short made-up clip for tests and snapshots: a bright ball going round in blue light.
enum Sample {
    static func clip(at u: URL) async -> Bool {
        let w = 640, h = 360, count = 45
        guard let writer = try? AVAssetWriter(outputURL: u, fileType: .mov) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input); guard writer.startWriting() else { return false }; writer.startSession(atSourceTime: .zero)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, blue = NSColor(colorSpace: .sRGB, hue: 0.6, saturation: 0.8, brightness: 0.75, alpha: 1).cgColor, dark = NSColor(colorSpace: .sRGB, hue: 0.6, saturation: 0.9, brightness: 0.15, alpha: 1).cgColor
        for i in 0..<count {
            var tries = 0; while !input.isReadyForMoreMediaData, tries < 400 { tries += 1; try? await Task.sleep(nanoseconds: 5_000_000) }
            var made: CVPixelBuffer?; guard let pool = feed.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let b = made else { return false }
            CVPixelBufferLockBaseAddress(b, [])
            if let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                let a = Double(i) / Double(count) * 2 * .pi, p = CGPoint(x: 320 + 170 * cos(a), y: 200 + 80 * sin(a))
                if let g = CGGradient(colorsSpace: space, colors: [blue, dark] as CFArray, locations: [0, 1]) { c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: 420, options: .drawsAfterEndLocation) }
                c.setFillColor(.white); c.fillEllipse(in: CGRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48))
            }
            CVPixelBufferUnlockBaseAddress(b, []); if !feed.append(b, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)) { return false }
        }
        input.markAsFinished(); await writer.finishWriting(); return writer.status == .completed
    }
}
