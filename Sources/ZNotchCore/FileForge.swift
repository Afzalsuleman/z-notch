import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Converts, compresses and resizes images and PDFs. Never overwrites: output names are made unique.
public enum FileForge {
    public enum Output: String, CaseIterable, Codable {
        case jpg = "JPG", png = "PNG", heic = "HEIC", pdf = "PDF"
        var type: UTType { [.jpg: .jpeg, .png: .png, .heic: .heic, .pdf: .pdf][self]! }
        public var ext: String { rawValue.lowercased() }
    }
    public struct Options {
        public var format: Output, quality: Double, maxPixels: Int?, stripMetadata: Bool
        public init(format: Output, quality: Double = 0.8, maxPixels: Int? = nil, stripMetadata: Bool = false) {
            self.format = format; self.quality = quality; self.maxPixels = maxPixels; self.stripMetadata = stripMetadata
        }
    }
    public enum Failure: LocalizedError {
        case unreadable(String), write(String), locked(String)
        public var errorDescription: String? {
            switch self {
            case .unreadable(let n): return "\(n) isn't an image or PDF that can be read."
            case .write(let n): return "Couldn't write \(n)."
            case .locked(let n): return "\(n) is password protected."
            }
        }
    }

    public static func canConvert(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .pdf)
    }

    public static func convert(_ url: URL, _ options: Options, into folder: URL) throws -> [URL] {
        let stem = url.deletingPathExtension().lastPathComponent, name = url.lastPathComponent
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true {
            guard let pdf = PDFDocument(url: url), pdf.pageCount > 0 else { throw Failure.unreadable(name) }
            guard !pdf.isLocked else { throw Failure.locked(name) }
            if options.format == .pdf {
                let out = unique(stem + "-small", "pdf", in: folder)
                if options.stripMetadata { pdf.documentAttributes = [:] }
                guard pdf.write(to: out, withOptions: [.saveImagesAsJPEGOption: true, .optimizeImagesForScreenOption: true])
                else { throw Failure.write(out.lastPathComponent) }
                return [out]
            }
            return try (0..<pdf.pageCount).compactMap { pdf.page(at: $0) }.enumerated().map { i, page in
                try autoreleasepool {
                    guard let image = render(page, maxPixels: options.maxPixels) else { throw Failure.unreadable(name) }
                    let out = unique(pdf.pageCount == 1 ? stem : "\(stem)-\(i + 1)", options.format.ext, in: folder)
                    try write(image, to: out, options)
                    return out
                }
            }
        }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0
        else { throw Failure.unreadable(name) }
        let out = unique(stem, options.format.ext, in: folder)
        if options.format == .pdf {
            guard let image = upright(source, options.maxPixels) else { throw Failure.unreadable(name) }
            // Go through JPEG so the quality setting affects the PDF's size.
            let data = NSMutableData()
            guard let d = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw Failure.write(name) }
            CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: options.quality] as CFDictionary)
            guard CGImageDestinationFinalize(d), let ns = NSImage(data: data as Data), let page = PDFPage(image: ns) else { throw Failure.write(name) }
            let pdf = PDFDocument(); pdf.insert(page, at: 0)
            guard pdf.write(to: out) else { throw Failure.write(out.lastPathComponent) }
        } else if options.stripMetadata {
            // Drawing the pixels upright into a new file leaves EXIF, GPS and the rest behind.
            guard let image = upright(source, options.maxPixels) else { throw Failure.unreadable(name) }
            try write(image, to: out, options)
        } else {
            guard let d = CGImageDestinationCreateWithURL(out as CFURL, options.format.type.identifier as CFString, 1, nil)
            else { throw Failure.write(out.lastPathComponent) }
            var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: options.quality]
            if let m = options.maxPixels { props[kCGImageDestinationImageMaxPixelSize] = m }
            CGImageDestinationAddImageFromSource(d, source, 0, props as CFDictionary)
            guard CGImageDestinationFinalize(d) else { throw Failure.write(out.lastPathComponent) }
        }
        return [out]
    }

    public static func unique(_ stem: String, _ ext: String, in folder: URL) -> URL {
        var url = folder.appendingPathComponent(stem).appendingPathExtension(ext), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(stem) \(n)").appendingPathExtension(ext); n += 1
        }
        return url
    }

    private static func upright(_ source: CGImageSource, _ maxPixels: Int?) -> CGImage? {
        let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let longest = max((p?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0, (p?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0)
        guard longest > 0 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixels ?? longest, longest),
        ] as CFDictionary)
    }

    private static func write(_ image: CGImage, to url: URL, _ options: Options) throws {
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, options.format.type.identifier as CFString, 1, nil)
        else { throw Failure.write(url.lastPathComponent) }
        CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: options.quality] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw Failure.write(url.lastPathComponent) }
    }

    /// 144 dpi unless a pixel limit asks for something else.
    private static func render(_ page: PDFPage, maxPixels: Int?) -> CGImage? {
        let box = page.bounds(for: .cropBox)
        let turned = page.rotation % 180 != 0
        let size = turned ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(2, maxPixels.map { CGFloat($0) / max(size.width, size.height) } ?? 2, 12_000 / max(size.width, size.height))
        guard let c = CGContext(data: nil, width: max(1, Int(size.width * scale)), height: max(1, Int(size.height * scale)), bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        c.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: c)
        return c.makeImage()
    }
}
