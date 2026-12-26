import CoreGraphics
import Darwin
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
        let outData = try await runSubprocess(
            helperURL: helperURL,
            arguments: ["--boxes", "--file", path],
            stdinData: nil,
            priority: .utility
        )

        guard !outData.isEmpty else { return [] }
        return try JSONDecoder().decode([OCRLineBox].self, from: outData)
    }

    private static func runWorker(image: CGImage, arguments: [String]) async throws -> Data {
        guard let helperURL = resolveHelperURL() else {
            throw OCRError.helperNotFound
        }

        // Prepare zero-zlib raw BGRA frame off MainActor (saves ~150-300 ms PNG encode + decode)
        let frameData: Data = try await Task.detached(priority: .userInitiated) {
            guard let prepared = ImageEncoder.encodeRawBGRA(image, maxDimension: 2200)
                    ?? ImageEncoder.encode(image, format: .png) else {
                throw OCRError.encodingFailed
            }
            return prepared
        }.value

        return try await runSubprocess(
            helperURL: helperURL,
            arguments: arguments,
            stdinData: frameData,
            priority: .userInitiated
        )
    }

    /// Runs `ShotLiteOCR` with concurrent stdout/stderr draining (prevents 64 KB two-pipe deadlocks),
    /// `F_SETNOSIGPIPE` on stdin (prevents SIGPIPE crashes if child exits early), and Swift Task cancellation cleanup.
    private static func runSubprocess(
        helperURL: URL,
        arguments: [String],
        stdinData: Data?,
        priority: TaskPriority
    ) async throws -> Data {
        final class ProcessBox: @unchecked Sendable {
            private let lock = NSLock()
            private var process: Process?
            private var cancelled = false

            var isCancelled: Bool {
                lock.lock()
                defer { lock.unlock() }
                return cancelled
            }

            func attach(_ p: Process) -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if cancelled { return false }
                process = p
                return true
            }

            func cancel() {
                lock.lock()
                cancelled = true
                let p = process
                lock.unlock()
                if let p, p.isRunning {
                    p.terminate()
                }
            }
        }

        final class DataBox: @unchecked Sendable {
            var data = Data()
        }

        let procBox = ProcessBox()
        let qos: DispatchQoS.QoSClass = (priority == .utility) ? .utility : .userInitiated
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: qos).async {
                    do {
                        if procBox.isCancelled {
                            throw CancellationError()
                        }

                        let process = Process()
                        process.executableURL = helperURL
                        process.arguments = arguments

                        let stdoutPipe = Pipe()
                        let stderrPipe = Pipe()
                        let stdinPipe: Pipe? = stdinData != nil ? Pipe() : nil
                        process.standardInput = stdinPipe ?? FileHandle.nullDevice
                        process.standardOutput = stdoutPipe
                        process.standardError = stderrPipe

                        if let stdinPipe {
                            _ = fcntl(stdinPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                        }

                        guard procBox.attach(process) else {
                            throw CancellationError()
                        }
                        try process.run()

                        // Close child-owned pipe ends in parent immediately so EOF is observed deterministically.
                        if let stdinPipe {
                            try? stdinPipe.fileHandleForReading.close()
                        }
                        try? stdoutPipe.fileHandleForWriting.close()
                        try? stderrPipe.fileHandleForWriting.close()

                        let ioGroup = DispatchGroup()

                        if let stdinPipe, let payload = stdinData {
                            ioGroup.enter()
                            DispatchQueue.global(qos: .userInitiated).async {
                                defer {
                                    try? stdinPipe.fileHandleForWriting.close()
                                    ioGroup.leave()
                                }
                                try? stdinPipe.fileHandleForWriting.write(contentsOf: payload)
                            }
                        }

                        // Drain stderr concurrently while reading stdout so verbose framework logs can never deadlock the pipe.
                        let errBox = DataBox()
                        ioGroup.enter()
                        DispatchQueue.global(qos: .utility).async {
                            defer { ioGroup.leave() }
                            errBox.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        }

                        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        ioGroup.wait()
                        process.waitUntilExit()

                        if procBox.isCancelled {
                            throw CancellationError()
                        }

                        if process.terminationStatus != 0 {
                            let errText = String(data: errBox.data, encoding: .utf8)?
                                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            throw OCRError.executionFailed(errText)
                        }

                        continuation.resume(returning: outData)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            procBox.cancel()
        }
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
