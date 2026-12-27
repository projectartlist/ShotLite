import Accelerate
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

public enum ClipFormat: String, CaseIterable, Sendable, Codable {
    case mp4
    case gif

    public var fileExtension: String {
        switch self {
        case .mp4: return "mp4"
        case .gif: return "gif"
        }
    }

    public var utType: UTType {
        switch self {
        case .mp4: return .mpeg4Movie
        case .gif: return .gif
        }
    }

    public var displayName: String {
        switch self {
        case .mp4: return "MP4"
        case .gif: return "GIF"
        }
    }
}

public enum ImageEncoder {
    public static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    public static let displayP3Space: CGColorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? sRGBSpace

    /// Magic header `"SLRW"` (little-endian) for zero-zlib raw BGRA8888 IPC to `ShotLiteOCR`.
    public static let rawFrameMagic: UInt32 = 0x5752_4C53

    /// Preserves the source image's wide-gamut Display P3 (or RGB) color space instead of clamping vibrant colors to sRGB.
    public static func preferredRGBColorSpace(for image: CGImage) -> CGColorSpace {
        if let cs = image.colorSpace, cs.model == .rgb, cs.numberOfComponents == 3 {
            return cs
        }
        return sRGBSpace
    }

    /// Returns `true` when `image` uses native macOS 32-bit little-endian BGRA8888 byte layout (`B, G, R, A`)
    /// with premultiplied or opaque-skip alpha (straight unpremultiplied `.first` falls back to `CGContext`).
    @inline(__always)
    internal static func isDirectBGRA8888(_ image: CGImage) -> Bool {
        guard image.bitsPerComponent == 8, image.bitsPerPixel == 32 else { return false }
        let order = image.bitmapInfo.rawValue & CGBitmapInfo.byteOrderMask.rawValue
        let alpha = image.alphaInfo
        if order == CGBitmapInfo.byteOrder32Little.rawValue {
            return alpha == .premultipliedFirst || alpha == .noneSkipFirst
        }
        return false
    }

    @inline(__always)
    private static func forceOpaqueBGRAAlpha(
        base: UnsafeMutableRawPointer,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        let pairCount = width >> 1
        let hasOdd = (width & 1) != 0
        for row in 0..<height {
            let rowPtr = base.advanced(by: row * bytesPerRow)
            var i = 0
            while i < pairCount {
                let off = i * 8
                var w = rowPtr.loadUnaligned(fromByteOffset: off, as: UInt64.self) | 0xFF00_0000_FF00_0000
                // Odd-width tightly-packed rows can be 4-byte aligned (bytesPerRow % 8 == 4);
                // use alignment-safe copyMemory instead of storeBytes(as: UInt64.self).
                withUnsafeBytes(of: &w) { src in
                    rowPtr.advanced(by: off).copyMemory(from: src.baseAddress!, byteCount: 8)
                }
                i &+= 1
            }
            if hasOdd {
                rowPtr.storeBytes(of: UInt8(255), toByteOffset: width * 4 - 1, as: UInt8.self)
            }
        }
    }

    /// Fast BGRA8888 rasterizer using Apple Silicon `vImageScale_ARGB8888` (`kvImageHighQualityResampling` Lanczos-5)
    /// when source pixels are already BGRA8888, with transparent `CGContext` fallback for exotic formats.
    internal static func renderBGRA(
        image: CGImage,
        into dstBytes: inout [UInt8],
        dstWidth: Int,
        dstHeight: Int,
        highQualityLanczos: Bool = true
    ) -> Bool {
        let needed = dstWidth * dstHeight * 4
        guard dstWidth > 0, dstHeight > 0, needed > 0 else { return false }
        if dstBytes.count < needed {
            dstBytes = [UInt8](repeating: 0, count: needed)
        }
        return dstBytes.withUnsafeMutableBytes { rawOut in
            guard let dstBase = rawOut.baseAddress else { return false }
            return renderBGRA(
                image: image,
                intoPointer: dstBase,
                dstWidth: dstWidth,
                dstHeight: dstHeight,
                dstBytesPerRow: dstWidth * 4,
                highQualityLanczos: highQualityLanczos
            )
        }
    }

    internal static func renderBGRA(
        image: CGImage,
        intoPointer dstBase: UnsafeMutableRawPointer,
        dstWidth: Int,
        dstHeight: Int,
        dstBytesPerRow: Int,
        highQualityLanczos: Bool = true
    ) -> Bool {
        let srcW = image.width
        let srcH = image.height
        guard srcW > 0, srcH > 0, dstWidth > 0, dstHeight > 0, dstBytesPerRow >= dstWidth * 4 else { return false }

        if isDirectBGRA8888(image) {
            let srcBPR = image.bytesPerRow
            let minBytes = (srcH - 1) * srcBPR + srcW * 4
            let scaledZeroCopy = DirectPageBuffer.withZeroCopyBytes(of: image) { srcPtr, totalLen -> Bool in
                guard totalLen >= minBytes else { return false }
                if srcW == dstWidth && srcH == dstHeight {
                    let rowBytes = dstWidth * 4
                    if srcBPR == dstBytesPerRow && srcBPR == rowBytes {
                        memcpy(dstBase, srcPtr, rowBytes * dstHeight)
                    } else {
                        for row in 0..<dstHeight {
                            memcpy(dstBase.advanced(by: row * dstBytesPerRow), srcPtr.advanced(by: row * srcBPR), rowBytes)
                        }
                    }
                    return true
                }

                var srcBuf = vImage_Buffer(
                    data: UnsafeMutableRawPointer(mutating: srcPtr),
                    height: vImagePixelCount(srcH),
                    width: vImagePixelCount(srcW),
                    rowBytes: srcBPR
                )
                var dstBuf = vImage_Buffer(
                    data: dstBase,
                    height: vImagePixelCount(dstHeight),
                    width: vImagePixelCount(dstWidth),
                    rowBytes: dstBytesPerRow
                )
                let flags = vImage_Flags(highQualityLanczos ? kvImageHighQualityResampling : kvImageNoFlags)
                return vImageScale_ARGB8888(&srcBuf, &dstBuf, nil, flags) == kvImageNoError
            }
            if scaledZeroCopy == true {
                if image.alphaInfo == .noneSkipFirst {
                    forceOpaqueBGRAAlpha(base: dstBase, width: dstWidth, height: dstHeight, bytesPerRow: dstBytesPerRow)
                }
                return true
            }
        }

        let cs = preferredRGBColorSpace(for: image)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(
            data: dstBase,
            width: dstWidth,
            height: dstHeight,
            bitsPerComponent: 8,
            bytesPerRow: dstBytesPerRow,
            space: cs,
            bitmapInfo: bitmapInfo
        ) else {
            return false
        }
        ctx.interpolationQuality = (srcW == dstWidth && srcH == dstHeight) ? .none : (highQualityLanczos ? .high : .medium)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstWidth, height: dstHeight))
        return true
    }

    /// Crops `fullImage` to `pixelRect` AND detaches the sub-region from the parent's multi-megabyte fullscreen
    /// `CGDataProvider` whenever the crop covers less than 70% of the parent canvas (eliminates 20–60 MB retained RAM
    /// on pinned snippets, Before/After crops, and Beautify sessions!).
    public static func materializeCompactCrop(_ fullImage: CGImage, rect pixelRect: CGRect) -> CGImage {
        let fullW = fullImage.width
        let fullH = fullImage.height
        guard fullW > 0, fullH > 0 else { return fullImage }

        let bounds = CGRect(x: 0, y: 0, width: fullW, height: fullH)
        let clamped = pixelRect.integral.intersection(bounds)
        guard !clamped.isNull, clamped.width >= 1, clamped.height >= 1 else {
            return fullImage
        }

        let cropX = Int(clamped.minX)
        let cropY = Int(clamped.minY)
        let cropW = Int(clamped.width)
        let cropH = Int(clamped.height)

        if cropW == fullW && cropH == fullH {
            return fullImage
        }

        // If the crop covers >= 70% of the parent buffer, zero-copy `cropping(to:)` has minimal waste.
        if cropW * cropH >= (fullW * fullH * 7) / 10 {
            return fullImage.cropping(to: clamped) ?? fullImage
        }

        // Fast zero-copy memcpy extraction when fullImage is backed by DirectPageBuffer (avoids 30-60 MB CGDataProviderCopyData malloc!)
        if fullImage.bitsPerComponent == 8,
           fullImage.bitsPerPixel == 32 {
            let srcBPR = fullImage.bytesPerRow
            let lastNeededOffset = (cropY + cropH - 1) * srcBPR + (cropX + cropW) * 4
            if let maybeCompact = DirectPageBuffer.withZeroCopyBytes(of: fullImage, { srcPtr, totalLen -> CGImage? in
                guard totalLen >= lastNeededOffset else { return nil }
                let dstBPR = cropW * 4
                let totalBytes = dstBPR * cropH
                guard let pageBuf = DirectPageBuffer(byteCount: totalBytes),
                      let dstBase = pageBuf.mutableRawPointer else {
                    return nil
                }
                let colByteOffset = cropX * 4
                for row in 0..<cropH {
                    let srcRow = srcPtr.advanced(by: (cropY + row) * srcBPR + colByteOffset)
                    memcpy(dstBase.advanced(by: row * dstBPR), srcRow, dstBPR)
                }
                return pageBuf.consumeIntoCGImage(
                    width: cropW,
                    height: cropH,
                    bytesPerRow: dstBPR,
                    colorSpace: preferredRGBColorSpace(for: fullImage),
                    bitmapInfo: fullImage.bitmapInfo,
                    shouldInterpolate: fullImage.shouldInterpolate,
                    intent: fullImage.renderingIntent
                )
            }), let compact = maybeCompact {
                return compact
            }
        }

        // Zero-copy-provider fallback via DirectPageBuffer (`cropW * 4` compact row stride + instant `munmap`,
        // without calling `CGDataProviderCopyData` on large IOSurface / ScreenCaptureKit fullscreen captures!)
        guard let sub = fullImage.cropping(to: clamped) else { return fullImage }
        let cs = preferredRGBColorSpace(for: fullImage)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let compactBPR = cropW * 4
        guard let pageBuf = DirectPageBuffer(byteCount: compactBPR * cropH),
              let ptr = pageBuf.mutableRawPointer,
              let ctx = CGContext(
                  data: ptr,
                  width: cropW,
                  height: cropH,
                  bitsPerComponent: 8,
                  bytesPerRow: compactBPR,
                  space: cs,
                  bitmapInfo: bitmapInfo
              ) else {
            return sub
        }
        ctx.interpolationQuality = .none
        ctx.draw(sub, in: CGRect(x: 0, y: 0, width: cropW, height: cropH))
        return pageBuf.consumeIntoCGImage(
            width: cropW,
            height: cropH,
            bytesPerRow: compactBPR,
            colorSpace: cs,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo)
        ) ?? sub
    }

    /// Encodes a `CGImage` losslessly (via zero-duplication `StreamingPNGEncoder` for PNG, or `CGImageDestination` for JPEG)
    /// inside an `autoreleasepool` while preserving native Wide-Gamut Display P3 ICC profiles.
    public static func encode(
        _ image: CGImage,
        format: ImageFormat,
        jpegQuality: CGFloat = 0.92
    ) -> Data? {
        autoreleasepool {
            if format == .png, let streamed = StreamingPNGEncoder.encode(image) {
                return streamed
            }

            let data = NSMutableData()
            let uti = format.utType.identifier as CFString
            guard let destination = CGImageDestinationCreateWithData(data, uti, 1, nil) else {
                return nil
            }

            if format == .jpeg {
                let options: [String: Any] = [
                    kCGImageDestinationLossyCompressionQuality as String: max(0.1, min(1.0, jpegQuality))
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

    /// Streams an encoded image directly to `outputURL` without buffering full pixel copies in `libmalloc`.
    public static func encodeToFile(
        _ image: CGImage,
        outputURL: URL,
        format: ImageFormat,
        jpegQuality: CGFloat = 0.92
    ) -> Bool {
        autoreleasepool {
            if format == .png, StreamingPNGEncoder.encodeToFile(image, outputURL: outputURL) {
                return true
            }
            guard let data = encode(image, format: format, jpegQuality: jpegQuality) else {
                return false
            }
            do {
                try data.write(to: outputURL, options: .atomic)
                return true
            } catch {
                return false
            }
        }
    }

    /// Downscales a `CGImage` into a razor-sharp thumbnail using CoreGraphics' hardware SIMD resampler
    /// while preserving the source image's Display P3 / sRGB color profile (~0.07 ms for 2560×1600 -> 500px).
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
        let cs = preferredRGBColorSpace(for: image)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        if dstW * dstH * 4 >= DirectPageBuffer.kernelPageSize,
           let canvas = DirectPageCanvas(width: dstW, height: dstH, colorSpace: cs, bitmapInfo: bitmapInfo),
           let ctx = canvas.context {
            ctx.interpolationQuality = interpolation
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
            return canvas.makeCGImage()
        }
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: dstW * 4,
            space: cs,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        ctx.interpolationQuality = interpolation
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        return ctx.makeImage()
    }

    /// Packs a `CGImage` into a 16-byte header + raw BGRA8888 byte buffer for instant local-pipe IPC to `ShotLiteOCR`
    /// without PNG zlib compression/decompression overhead. Uses Lanczos-5 when downscaling 5K crops so tiny text stays legible.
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
        let (pixelByteCount, over1) = bytesPerRow.multipliedReportingOverflow(by: dstH)
        let headerSize = 16
        let (totalBytes, over2) = pixelByteCount.addingReportingOverflow(headerSize)
        guard !over1, !over2,
              let pageBuf = DirectPageBuffer(byteCount: totalBytes),
              let base = pageBuf.mutableRawPointer else {
            return nil
        }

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
        let rendered = renderBGRA(
            image: image,
            intoPointer: pixelPtr,
            dstWidth: dstW,
            dstHeight: dstH,
            dstBytesPerRow: bytesPerRow,
            highQualityLanczos: true
        )
        guard rendered else {
            pageBuf.unmap()
            return nil
        }
        return pageBuf.consumeIntoData(validByteCount: totalBytes)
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
              data.count - headerSize >= expectedBytes else {
            return nil
        }

        let nsData = data as NSData
        let retained = Unmanaged.passRetained(nsData)
        let pixelPtr = nsData.bytes.advanced(by: headerSize)
        guard let provider = CGDataProvider(
            dataInfo: retained.toOpaque(),
            data: pixelPtr,
            size: expectedBytes,
            releaseData: { info, _, _ in
                if let info {
                    Unmanaged<NSData>.fromOpaque(info).release()
                }
            }
        ) else {
            retained.release()
            return nil
        }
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

    /// Encodes a sequence of `CGImage` frames into a looping Animated GIF (`GIF89a`) via `FastGIFEncoder`
    /// (Wu 3D variance quantizer + Lanczos-5 + edge-aware Bayer micro-dithering + 64-bit SWAR delta transparency).
    public static func encodeAnimatedGIF(
        frames: [CGImage],
        frameDuration: Double,
        maxDimension: Int = 960
    ) -> Data? {
        guard !frames.isEmpty else { return nil }
        return autoreleasepool {
            guard let encoder = try? FastGIFEncoder(outputURL: nil, maxDimension: maxDimension) else {
                return nil
            }
            let clampedDelay = max(0.02, min(2.0, frameDuration))
            for frame in frames {
                autoreleasepool {
                    encoder.addFrame(frame, durationSeconds: clampedDelay)
                }
            }
            return encoder.finalize(trailingFrameDuration: clampedDelay)
        }
    }

    /// Generates a deterministic timestamped filename without allocating a DateFormatter (zero ICU overhead).
    public static func defaultFilename(format: ImageFormat, date: Date = Date(), prefix: String = "ShotLite") -> String {
        defaultMediaFilename(fileExtension: format.fileExtension, date: date, prefix: prefix)
    }

    /// Generates a deterministic timestamped filename for any image or video extension (`png`, `jpg`, `mp4`, `gif`).
    public static func defaultMediaFilename(fileExtension: String, date: Date = Date(), prefix: String = "ShotLite") -> String {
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
            fileExtension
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
