import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageFormat: String, CaseIterable, Sendable {
    case png
    case jpeg

    public var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }

    public var utType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        }
    }

    public var displayName: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        }
    }
}

public enum ImageEncoder {
    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Magic header `"SLRW"` (little-endian) for zero-zlib raw BGRA8888 IPC to `ShotLiteOCR`.
    public static let rawFrameMagic: UInt32 = 0x5752_4C53

    /// Encodes a `CGImage` directly via `CGImageDestination` inside an `autoreleasepool`
    /// to avoid intermediate `NSBitmapImageRep` buffer overhead.
    public static func encode(
        _ image: CGImage,
        format: ImageFormat,
        jpegQuality: CGFloat = 0.90
    ) -> Data? {
        autoreleasepool {
            let data = NSMutableData()
            let uti = format.utType.identifier as CFString
            guard let destination = CGImageDestinationCreateWithData(data, uti, 1, nil) else {
                return nil
            }

            if format == .jpeg {
                let options: [CFString: Any] = [
                    kCGImageDestinationLossyCompressionQuality: max(0.1, min(1.0, jpegQuality))
                ]
                CGImageDestinationAddImage(destination, image, options as CFDictionary)
            } else {
                CGImageDestinationAddImage(destination, image, nil)
            }

            guard CGImageDestinationFinalize(destination) else {
                return nil
            }
            return data as Data
        }
    }

    /// Downscales a `CGImage` into a compact sRGB thumbnail (single centralized implementation for HUD, recents, flight).
    public static func makeThumbnail(
        from image: CGImage,
        maxPixelWidth: Int,
        maxPixelHeight: Int,
        interpolation: CGInterpolationQuality = .high
    ) -> CGImage? {
        let srcW = image.width
        let srcH = image.height
        guard srcW > 0, srcH > 0, maxPixelWidth > 0, maxPixelHeight > 0 else { return nil }
        if srcW <= maxPixelWidth && srcH <= maxPixelHeight {
            return image
        }
        let scale = min(Double(maxPixelWidth) / Double(srcW), Double(maxPixelHeight) / Double(srcH))
        let dstW = max(1, Int((Double(srcW) * scale).rounded()))
        let dstH = max(1, Int((Double(srcH) * scale).rounded()))
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: dstW * 4,
            space: sRGBSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = interpolation
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        return ctx.makeImage()
    }

    /// Packs a `CGImage` into a 16-byte header + raw BGRA8888 byte buffer for instant local-pipe IPC to `ShotLiteOCR`
    /// without PNG zlib compression/decompression overhead. Automatically caps huge 5K crops to `maxDimension`.
    public static func encodeRawBGRA(_ image: CGImage, maxDimension: Int = 2200) -> Data? {
        let srcW = image.width
        let srcH = image.height
        guard srcW > 0, srcH > 0 else { return nil }

        let dstW: Int
        let dstH: Int
        let longest = max(srcW, srcH)
        if maxDimension > 0 && longest > maxDimension {
            let scale = Double(maxDimension) / Double(longest)
            dstW = max(1, Int((Double(srcW) * scale).rounded()))
            dstH = max(1, Int((Double(srcH) * scale).rounded()))
        } else {
            dstW = srcW
            dstH = srcH
        }

        let bytesPerRow = dstW * 4
        let pixelByteCount = bytesPerRow * dstH
        let headerSize = 16
        var data = Data(count: headerSize + pixelByteCount)

        let rendered: Bool = data.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return false }
            var header = (
                rawFrameMagic.littleEndian,
                UInt32(dstW).littleEndian,
                UInt32(dstH).littleEndian,
                UInt32(bytesPerRow).littleEndian
            )
            withUnsafeBytes(of: &header) { hdrBytes in
                base.copyMemory(from: hdrBytes.baseAddress!, byteCount: headerSize)
            }

            let pixelPtr = base.advanced(by: headerSize)
            let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            guard let ctx = CGContext(
                data: pixelPtr,
                width: dstW,
                height: dstH,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: sRGBSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return false
            }
            ctx.interpolationQuality = (dstW == srcW && dstH == srcH) ? .none : .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
            return true
        }

        return rendered ? data : nil
    }

    /// Decodes a `"SLRW"` raw BGRA8888 frame produced by `encodeRawBGRA(_:maxDimension:)`.
    public static func decodeRawBGRA(_ data: Data) -> CGImage? {
        let headerSize = 16
        guard data.count > headerSize else { return nil }

        let (magic, width, height, bytesPerRow) = data.withUnsafeBytes { rawBuf -> (UInt32, Int, Int, Int) in
            let m = rawBuf.loadUnaligned(fromByteOffset: 0, as: UInt32.self).littleEndian
            let w = Int(rawBuf.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian)
            let h = Int(rawBuf.loadUnaligned(fromByteOffset: 8, as: UInt32.self).littleEndian)
            let bpr = Int(rawBuf.loadUnaligned(fromByteOffset: 12, as: UInt32.self).littleEndian)
            return (m, w, h, bpr)
        }

        guard magic == rawFrameMagic,
              width > 0, height > 0, bytesPerRow >= width * 4,
              let expectedBytes = height.multipliedReportingOverflow(by: bytesPerRow).overflow ? nil : height * bytesPerRow,
              data.count >= headerSize + expectedBytes else {
            return nil
        }

        let pixelData = data.subdata(in: headerSize..<(headerSize + expectedBytes))
        guard let provider = CGDataProvider(data: pixelData as CFData) else { return nil }
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: sRGBSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    /// Generates a deterministic timestamped filename without allocating a DateFormatter (zero ICU overhead).
    public static func defaultFilename(format: ImageFormat, date: Date = Date(), prefix: String = "ShotLite") -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%@-%04d%02d%02d-%02d%02d%02d.%@",
            prefix,
            c.year ?? 2026,
            c.month ?? 1,
            c.day ?? 1,
            c.hour ?? 0,
            c.minute ?? 0,
            c.second ?? 0,
            format.fileExtension
        )
    }

    /// Resolves a collision-free file URL inside `directory` by appending `-2`, `-3`, etc. if needed.
    public static func uniqueFileURL(
        in directory: URL,
        baseFilename: String,
        fileManager: FileManager = .default
    ) -> URL {
        let initial = directory.appendingPathComponent(baseFilename)
        if !fileManager.fileExists(atPath: initial.path) {
            return initial
        }
        let ext = initial.pathExtension
        let stem = initial.deletingPathExtension().lastPathComponent
        var counter = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem)-\(counter)" : "\(stem)-\(counter).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }
}
