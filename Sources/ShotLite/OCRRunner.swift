import CoreGraphics
import Foundation
import ShotLiteCore

enum OCRError: Error, LocalizedError {
    case helperNotFound
    case encodingFailed
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .helperNotFound:
            return L10n.text(en: "ShotLiteOCR helper binary not found.", tr: "ShotLiteOCR bileşeni bulunamadı.")
        case .encodingFailed:
            return L10n.text(en: "Could not prepare image for OCR.", tr: "Görsel OCR için hazırlanamadı.")
        case .executionFailed(let message):
            return message.isEmpty ? L10n.text(en: "Text recognition failed.", tr: "Metin tanıma başarısız oldu.") : message
        }
    }
}

/// Runs Apple Vision OCR inside the short-lived `ShotLiteOCR` child process so Vision/CoreML/ANE
/// buffers never enter or linger in the main `ShotLite` menu bar process.
enum OCRRunner {
    static func recognizeText(from image: CGImage) async throws -> String {
        let outData = try await runWorker(image: image, arguments: [])
        return (String(data: outData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func recognizeBoxes(from image: CGImage) async throws -> [OCRLineBox] {
        let outData = try await runWorker(image: image, arguments: ["--boxes"])
        guard !outData.isEmpty else { return [] }
        return try JSONDecoder().decode([OCRLineBox].self, from: outData)
    }

    /// Zero-RAM main-process OCR path: passes an on-disk PNG/JPEG URL directly to `ShotLiteOCR --boxes --file`
    /// so `ShotLite` allocates `0 KB` of decoded `CGImage` or BGRA pipe buffers during Secret Shield background scans.
    static func recognizeBoxes(fromFileURL fileURL: URL) async throws -> [OCRLineBox] {
        guard let helperURL = resolveHelperURL() else {
            throw OCRError.helperNotFound
        }
        let path = fileURL.path
        let outData = try await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = helperURL
            process.arguments = ["--boxes", "--file", path]

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            try process.run()

            let out = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            let err = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            if process.terminationStatus != 0 {
                let errText = String(data: err, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw OCRError.executionFailed(errText)
            }
            return out
        }.value

        guard !outData.isEmpty else { return [] }
        return try JSONDecoder().decode([OCRLineBox].self, from: outData)
    }

    private static func runWorker(image: CGImage, arguments: [String]) async throws -> Data {
        guard let helperURL = resolveHelperURL() else {
            throw OCRError.helperNotFound
        }

        return try await Task.detached(priority: .userInitiated) {
            // Prepare zero-zlib raw BGRA frame off MainActor (saves ~150-300 ms PNG encode + decode)
            guard let frameData = ImageEncoder.encodeRawBGRA(image, maxDimension: 2200)
                    ?? ImageEncoder.encode(image, format: .png) else {
                throw OCRError.encodingFailed
            }

            let process = Process()
            process.executableURL = helperURL
            process.arguments = arguments

            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            try process.run()

            // Write asynchronously so large images never deadlock the pipe buffer
            let writerQueue = DispatchQueue(label: "com.mert.ShotLite.ocr-stdin", qos: .userInitiated)
            writerQueue.async {
                try? stdinPipe.fileHandleForWriting.write(contentsOf: frameData)
                try? stdinPipe.fileHandleForWriting.close()
            }

            let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            if process.terminationStatus != 0 {
                let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw OCRError.executionFailed(errText)
            }

            return outData
        }.value
    }

    private static func resolveHelperURL() -> URL? {
        let fm = FileManager.default
        if let mainExec = Bundle.main.executableURL {
            let sibling = mainExec.deletingLastPathComponent().appendingPathComponent("ShotLiteOCR")
            if fm.isExecutableFile(atPath: sibling.path) {
                return sibling
            }
        }
        if let aux = Bundle.main.url(forAuxiliaryExecutable: "ShotLiteOCR"),
           fm.isExecutableFile(atPath: aux.path) {
            return aux
        }
        return nil
    }
}
