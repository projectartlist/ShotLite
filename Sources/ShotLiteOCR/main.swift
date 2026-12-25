import CoreGraphics
import Foundation
import ImageIO
import Vision

/// One-shot out-of-process Apple Vision OCR worker.
/// Accepts either ShotLite's zero-zlib raw BGRA8888 frame (`"SLRW"` 16-byte header + pixels)
/// or standard PNG/JPEG bytes on stdin, prints recognized UTF-8 text (or `--boxes` JSON) to stdout,
/// and exits immediately so the OS reclaims 100% of Vision / CoreML / ANE memory from ShotLite.
let args = CommandLine.arguments
let outputBoxes = args.contains("--boxes")
let fileArgPath: String? = {
    guard let idx = args.firstIndex(of: "--file"), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}()

func decodeRawBGRAFrame(_ data: Data) -> CGImage? {
    let headerSize = 16
    guard data.count > headerSize else { return nil }
    let (magic, width, height, bytesPerRow) = data.withUnsafeBytes { rawBuf -> (UInt32, Int, Int, Int) in
        let m = rawBuf.loadUnaligned(fromByteOffset: 0, as: UInt32.self).littleEndian
        let w = Int(rawBuf.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian)
        let h = Int(rawBuf.loadUnaligned(fromByteOffset: 8, as: UInt32.self).littleEndian)
        let bpr = Int(rawBuf.loadUnaligned(fromByteOffset: 12, as: UInt32.self).littleEndian)
        return (m, w, h, bpr)
    }
    guard magic == 0x5752_4C53, width > 0, height > 0, bytesPerRow >= width * 4 else { return nil } // "SLRW"
    let (byteCount, overflow) = height.multipliedReportingOverflow(by: bytesPerRow)
    guard !overflow, data.count - headerSize >= byteCount else { return nil }

    // Zero-copy slice directly into retained NSData (eliminates 15-20 MB redundant heap copy)
    let nsData = data as NSData
    let retained = Unmanaged.passRetained(nsData)
    let pixelPtr = nsData.bytes.advanced(by: headerSize)
    guard let provider = CGDataProvider(
        dataInfo: retained.toOpaque(),
        data: pixelPtr,
        size: byteCount,
        releaseData: { info, _, _ in
            if let info {
                Unmanaged<NSData>.fromOpaque(info).release()
            }
        }
    ) else {
        retained.release()
        return nil
    }
    let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    return CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: bytesPerRow,
        space: cs,
        bitmapInfo: bitmapInfo,
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
    )
}

func loadImageFromFile(_ path: String, maxPixelSize: Int = 2200) -> CGImage? {
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
        return nil
    }
    if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
       let pw = props[kCGImagePropertyPixelWidth] as? Int,
       let ph = props[kCGImagePropertyPixelHeight] as? Int,
       max(pw, ph) > maxPixelSize {
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) {
            return thumb
        }
    }
    return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
}

let cgImage: CGImage
if let filePath = fileArgPath {
    guard let loaded = loadImageFromFile(filePath) else {
        fputs("Failed to decode image file\n", stderr)
        exit(3)
    }
    cgImage = loaded
} else {
    let inputData = FileHandle.standardInput.readDataToEndOfFile()
    guard !inputData.isEmpty else {
        fputs("No image data received on stdin\n", stderr)
        exit(2)
    }
    if let raw = decodeRawBGRAFrame(inputData) {
        cgImage = raw
    } else if let source = CGImageSourceCreateWithData(inputData as CFData, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) {
        cgImage = decoded
    } else {
        fputs("Failed to decode image\n", stderr)
        exit(3)
    }
}

let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = !outputBoxes // Keep exact tokens/keys intact for PII box detection
request.automaticallyDetectsLanguage = true
request.recognitionLanguages = ["tr-TR", "en-US"]

var barcodePayloads: [String] = []
let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
if outputBoxes {
    do {
        try handler.perform([request])
    } catch {
        fputs("OCR failed: \(error.localizedDescription)\n", stderr)
        exit(4)
    }
} else {
    let barcodeRequest = VNDetectBarcodesRequest()
    do {
        try handler.perform([request, barcodeRequest])
        var seenBarcodes = Set<String>()
        for obs in barcodeRequest.results ?? [] {
            if let rawPayload = obs.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawPayload.isEmpty,
               seenBarcodes.insert(rawPayload).inserted {
                barcodePayloads.append(rawPayload)
            }
        }
    } catch {
        // Fallback to text-only if barcode detector fails on specific image/platform configurations
        do {
            try handler.perform([request])
        } catch {
            fputs("OCR failed: \(error.localizedDescription)\n", stderr)
            exit(4)
        }
    }
}

let observations = request.results ?? []
// Deterministic strict-weak-order line bucketing: sort top-to-bottom by midY first,
// group observations sharing the same horizontal row band, then sort left-to-right by minX.
let byVertical = observations.sorted { lhs, rhs in
    if lhs.boundingBox.midY != rhs.boundingBox.midY {
        return lhs.boundingBox.midY > rhs.boundingBox.midY
    }
    return lhs.boundingBox.minX < rhs.boundingBox.minX
}
var sorted: [VNRecognizedTextObservation] = []
sorted.reserveCapacity(byVertical.count)
var currentRow: [VNRecognizedTextObservation] = []
var rowAnchorMidY: CGFloat = 0
var rowAnchorHeight: CGFloat = 0
for obs in byVertical {
    if currentRow.isEmpty {
        currentRow = [obs]
        rowAnchorMidY = obs.boundingBox.midY
        rowAnchorHeight = obs.boundingBox.height
    } else if abs(rowAnchorMidY - obs.boundingBox.midY) <= max(rowAnchorHeight, obs.boundingBox.height) * 0.45 {
        currentRow.append(obs)
        rowAnchorHeight = max(rowAnchorHeight, obs.boundingBox.height)
    } else {
        currentRow.sort { $0.boundingBox.minX < $1.boundingBox.minX }
        sorted.append(contentsOf: currentRow)
        currentRow = [obs]
        rowAnchorMidY = obs.boundingBox.midY
        rowAnchorHeight = obs.boundingBox.height
    }
}
if !currentRow.isEmpty {
    currentRow.sort { $0.boundingBox.minX < $1.boundingBox.minX }
    sorted.append(contentsOf: currentRow)
}

if outputBoxes {
    struct TokenPayload: Encodable {
        let text: String
        let startOffset: Int
        let endOffset: Int
        let x: Double
        let y: Double
        let w: Double
        let h: Double
    }
    struct LinePayload: Encodable {
        let text: String
        let x: Double
        let y: Double
        let w: Double
        let h: Double
        let tokens: [TokenPayload]
    }

    var payloads: [LinePayload] = []
    payloads.reserveCapacity(sorted.count)

    for obs in sorted {
        guard let candidate = obs.topCandidates(1).first else { continue }
        let line = candidate.string
        let lineBox = obs.boundingBox

        var tokens: [TokenPayload] = []
        var idx = line.startIndex
        var charOffset = 0
        while idx < line.endIndex {
            // Skip whitespace
            while idx < line.endIndex, line[idx].isWhitespace {
                idx = line.index(after: idx)
                charOffset += 1
            }
            let tokStart = idx
            let startOffset = charOffset
            while idx < line.endIndex, !line[idx].isWhitespace {
                idx = line.index(after: idx)
                charOffset += 1
            }
            if tokStart < idx {
                let range = tokStart..<idx
                let box = (try? candidate.boundingBox(for: range)?.boundingBox) ?? lineBox
                tokens.append(TokenPayload(
                    text: String(line[range]),
                    startOffset: startOffset,
                    endOffset: charOffset,
                    x: Double(box.origin.x),
                    y: Double(box.origin.y),
                    w: Double(box.size.width),
                    h: Double(box.size.height)
                ))
            }
        }

        payloads.append(LinePayload(
            text: line,
            x: Double(lineBox.origin.x),
            y: Double(lineBox.origin.y),
            w: Double(lineBox.size.width),
            h: Double(lineBox.size.height),
            tokens: tokens
        ))
    }

    if let jsonData = try? JSONEncoder().encode(payloads) {
        FileHandle.standardOutput.write(jsonData)
    }
    exit(0)
}

var lines = sorted.compactMap { $0.topCandidates(1).first?.string }
let normalizedExistingLines = Set(lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
let joinedExisting = lines.joined(separator: "\n")
for payload in barcodePayloads {
    let isDuplicate: Bool
    if payload.contains("\n") {
        isDuplicate = joinedExisting.contains(payload)
    } else if normalizedExistingLines.contains(payload) {
        isDuplicate = true
    } else if payload.count >= 8 {
        isDuplicate = lines.contains(where: { $0.contains(payload) })
    } else {
        isDuplicate = false
    }
    if !isDuplicate {
        lines.append(payload)
    }
}
let output = lines.joined(separator: "\n")
if let outData = output.data(using: .utf8) {
    FileHandle.standardOutput.write(outData)
}
exit(0)
