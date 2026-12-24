import CoreGraphics
import Foundation
import ImageIO
import Vision

/// One-shot out-of-process Apple Vision OCR worker.
/// Accepts either ShotLite's zero-zlib raw BGRA8888 frame (`"SLRW"` 16-byte header + pixels)
/// or standard PNG/JPEG bytes on stdin, prints recognized UTF-8 text to stdout, and exits immediately
/// so the OS reclaims 100% of Vision / CoreML / Neural Engine memory from the main ShotLite app.
let inputData = FileHandle.standardInput.readDataToEndOfFile()
guard !inputData.isEmpty else {
    fputs("No image data received on stdin\n", stderr)
    exit(2)
}

func decodeRawBGRAFrame(_ data: Data) -> CGImage? {
    let headerSize = 16
    guard data.count > headerSize else { return nil }
    let magic = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 0, as: UInt32.self).littleEndian }
    guard magic == 0x5752_4C53 else { return nil } // "SLRW"

    let width = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self).littleEndian) }
    let height = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 8, as: UInt32.self).littleEndian) }
    let bytesPerRow = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 12, as: UInt32.self).littleEndian) }
    guard width > 0, height > 0, bytesPerRow >= width * 4 else { return nil }
    let (byteCount, overflow) = height.multipliedReportingOverflow(by: bytesPerRow)
    guard !overflow, data.count >= headerSize + byteCount else { return nil }

    let pixelSlice = data.subdata(in: headerSize..<(headerSize + byteCount))
    guard let provider = CGDataProvider(data: pixelSlice as CFData) else { return nil }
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

let cgImage: CGImage
if let raw = decodeRawBGRAFrame(inputData) {
    cgImage = raw
} else if let source = CGImageSourceCreateWithData(inputData as CFData, nil),
          let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) {
    cgImage = decoded
} else {
    fputs("Failed to decode image\n", stderr)
    exit(3)
}

let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = true
request.automaticallyDetectsLanguage = true
request.recognitionLanguages = ["tr-TR", "en-US"]

let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
do {
    try handler.perform([request])
} catch {
    fputs("OCR failed: \(error.localizedDescription)\n", stderr)
    exit(4)
}

let observations = request.results ?? []
// Sort top-to-bottom (Vision boundingBox uses normalized bottom-left origin; higher midY = higher on page)
let sorted = observations.sorted { lhs, rhs in
    let yDiff = abs(lhs.boundingBox.midY - rhs.boundingBox.midY)
    if yDiff > max(lhs.boundingBox.height, rhs.boundingBox.height) * 0.45 {
        return lhs.boundingBox.midY > rhs.boundingBox.midY
    }
    return lhs.boundingBox.minX < rhs.boundingBox.minX
}

let lines = sorted.compactMap { $0.topCandidates(1).first?.string }
let output = lines.joined(separator: "\n")
if let outData = output.data(using: .utf8) {
    FileHandle.standardOutput.write(outData)
}
exit(0)
