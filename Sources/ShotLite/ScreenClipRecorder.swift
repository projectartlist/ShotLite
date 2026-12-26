import AppKit
@preconcurrency import AVFoundation
import Carbon.HIToolbox
import CoreGraphics
import CoreMedia
import CoreText
import CoreVideo
import QuartzCore
@preconcurrency import ScreenCaptureKit
import ShotLiteCore

struct RecordedClipOutput: @unchecked Sendable {
    let tempFileURL: URL
    let format: ClipFormat
    let thumbnail: CGImage
    let pixelSize: CGSize
    let durationSeconds: TimeInterval
}

// MARK: - Lock-Free-Fast Overlay Telemetry Shared Between Event Monitors & Video Encoder

private final class ClipOverlayTelemetry: @unchecked Sendable {
    struct ClickPulse: Sendable {
        let normX: CGFloat // 0..1 from left
        let normY: CGFloat // 0..1 from bottom (CGContext origin)
        let timestamp: CFTimeInterval
    }

    struct KeycastPill: Sendable {
        let text: String
        let timestamp: CFTimeInterval
    }

    private let lock = NSLock()
    private var showClicks: Bool
    private var showKeys: Bool
    private var clicks: [ClickPulse] = []
    private var latestKey: KeycastPill?

    static let clickDuration: CFTimeInterval = 0.40
    static let keyDuration: CFTimeInterval = 1.15

    init(showClicks: Bool, showKeys: Bool) {
        self.showClicks = showClicks
        self.showKeys = showKeys
    }

    func setOptions(showClicks: Bool, showKeys: Bool) {
        lock.lock()
        self.showClicks = showClicks
        self.showKeys = showKeys
        if !showClicks { clicks.removeAll(keepingCapacity: true) }
        if !showKeys { latestKey = nil }
        lock.unlock()
    }

    func recordClick(normX: CGFloat, normY: CGFloat, now: CFTimeInterval = CACurrentMediaTime()) {
        lock.lock()
        defer { lock.unlock() }
        guard showClicks else { return }
        clicks.removeAll { now - $0.timestamp > Self.clickDuration }
        if clicks.count >= 8 { clicks.removeFirst() }
        clicks.append(ClickPulse(normX: normX, normY: normY, timestamp: now))
    }

    func recordKey(_ text: String, now: CFTimeInterval = CACurrentMediaTime()) {
        lock.lock()
        defer { lock.unlock() }
        guard showKeys else { return }
        latestKey = KeycastPill(text: text, timestamp: now)
    }

    func snapshot(now: CFTimeInterval) -> (clicks: [ClickPulse], key: KeycastPill?) {
        lock.lock()
        defer { lock.unlock() }
        var activeClicks: [ClickPulse] = []
        if showClicks && !clicks.isEmpty {
            clicks.removeAll { now - $0.timestamp > Self.clickDuration }
            activeClicks = clicks
        }
        var activeKey: KeycastPill?
        if showKeys, let k = latestKey {
            if now - k.timestamp <= Self.keyDuration {
                activeKey = k
            } else {
                latestKey = nil
            }
        }
        return (activeClicks, activeKey)
    }
}

// MARK: - Background SCStream Output & Hardware H.264 / GIF Frame Encoder

private final class ClipStreamSink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    let queue = DispatchQueue(label: "com.shotlite.clip.encoder", qos: .userInitiated)

    private let format: ClipFormat
    private let outputURL: URL
    private let width: Int
    private let height: Int
    private let telemetry: ClipOverlayTelemetry
    private let onMaxDurationReached: @Sendable () -> Void
    private let onStreamError: @Sendable (Error) -> Void

    // MP4 hardware writer state (accessed strictly on `queue`)
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?

    // Streaming constant-memory GIF89a encoder (zero retained `[CGImage]` backlog, < 3 ms finalize!)
    private var gifEncoder: FastGIFEncoder?

    private var firstPTS: CMTime?
    private var lastPTS: CMTime?
    private var firstThumbnail: CGImage?
    private var frameCounter: Int = 0
    private var isAcceptingFrames = true
    private var didTriggerMaxCap = false
    private var didReportStreamError = false

    private var maxDurationSeconds: Double {
        60.0
    }

    init(
        format: ClipFormat,
        outputURL: URL,
        width: Int,
        height: Int,
        telemetry: ClipOverlayTelemetry,
        onMaxDurationReached: @escaping @Sendable () -> Void,
        onStreamError: @escaping @Sendable (Error) -> Void
    ) throws {
        self.format = format
        self.outputURL = outputURL
        self.width = width
        self.height = height
        self.telemetry = telemetry
        self.onMaxDurationReached = onMaxDurationReached
        self.onStreamError = onStreamError
        super.init()

        if format == .mp4 {
            let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
            let pixelCount = width * height
            let targetBitrate = max(3_500_000, min(20_000_000, pixelCount * 8))
            let compression: [String: Any] = [
                AVVideoAverageBitRateKey: targetBitrate,
                AVVideoExpectedSourceFrameRateKey: 60,
                AVVideoMaxKeyFrameIntervalKey: 120,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoH264EntropyModeKey: AVVideoH264EntropyModeCABAC,
            ]
            let colorProps: [String: Any] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ]
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: compression,
                AVVideoColorPropertiesKey: colorProps,
            ]
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            input.expectsMediaDataInRealTime = true

            let sourceAttrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            ]
            let pbAdaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: sourceAttrs
            )
            guard writer.canAdd(input) else {
                try? FileManager.default.removeItem(at: outputURL)
                throw CaptureError.captureFailed("Unable to configure H.264 video encoder.")
            }
            writer.add(input)
            guard writer.startWriting() else {
                try? FileManager.default.removeItem(at: outputURL)
                throw CaptureError.captureFailed(writer.error?.localizedDescription ?? "Unable to start MP4 writer.")
            }

            self.assetWriter = writer
            self.videoInput = input
            self.adaptor = pbAdaptor
        } else {
            self.gifEncoder = try FastGIFEncoder(outputURL: outputURL, maxDimension: max(width, height))
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .screen, isAcceptingFrames, sampleBuffer.isValid else { return }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard pts.isValid && !pts.isIndefinite else { return }

        // Inspect WindowServer `SCStreamFrameInfo` hardware attachment BEFORE touching CVPixelBuffer!
        var windowServerReportsNoDirtyPixels = false
        if let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let info = attachmentsArray.first {
            if let rawStatus = info[.status] as? Int,
               let status = SCFrameStatus(rawValue: rawStatus),
               status != .complete {
                // `.idle` / `.blank` / `.suspended`: WindowServer confirms 0 new pixels were composited!
                if status == .idle, format == .gif, frameCounter > 0, let first = firstPTS {
                    let idleElapsed = CMTimeGetSeconds(CMTimeSubtract(pts, first))
                    if idleElapsed > 0 && idleElapsed < maxDurationSeconds {
                        gifEncoder?.noteIdleTimestamp(idleElapsed)
                        lastPTS = pts
                    }
                }
                return
            }
            if let dirtyDicts = info[.dirtyRects] as? [[String: Any]] {
                let hasNonEmptyDirtyRect = dirtyDicts.contains { dict in
                    guard let rect = CGRect(dictionaryRepresentation: dict as CFDictionary) else { return true }
                    return !rect.isNull && !rect.isEmpty && rect.width > 0 && rect.height > 0
                }
                if !hasNonEmptyDirtyRect {
                    windowServerReportsNoDirtyPixels = true
                }
            }
        }

        guard let srcBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        if firstPTS == nil {
            firstPTS = pts
            if format == .mp4 {
                assetWriter?.startSession(atSourceTime: pts)
            }
        }

        if let last = lastPTS, CMTimeCompare(pts, last) <= 0 {
            return
        }

        let elapsed = firstPTS.map { CMTimeGetSeconds(CMTimeSubtract(pts, $0)) } ?? 0
        if elapsed >= maxDurationSeconds {
            isAcceptingFrames = false
            if !didTriggerMaxCap {
                didTriggerMaxCap = true
                onMaxDurationReached()
            }
            return
        }

        let now = CACurrentMediaTime()
        let overlays = telemetry.snapshot(now: now)
        let hasOverlays = !overlays.clicks.isEmpty || overlays.key != nil

        if firstThumbnail == nil {
            firstThumbnail = Self.makeImageFromPixelBuffer(
                srcBuffer,
                targetWidth: width,
                targetHeight: height,
                overlays: overlays,
                now: now,
                thumbnailCap: 540
            )
        }

        switch format {
        case .mp4:
            guard let input = videoInput, let adaptor, input.isReadyForMoreMediaData else { return }
            let srcW = CVPixelBufferGetWidth(srcBuffer)
            let srcH = CVPixelBufferGetHeight(srcBuffer)

            // Zero-copy fast path: hand WindowServer's CVPixelBuffer straight to VideoToolbox when no click/key overlay is active!
            if !hasOverlays && srcW == width && srcH == height {
                if adaptor.append(srcBuffer, withPresentationTime: pts) {
                    lastPTS = pts
                    frameCounter += 1
                }
                return
            }

            if let composited = makeCompositedPixelBuffer(from: srcBuffer, pool: adaptor.pixelBufferPool, overlays: overlays, now: now) {
                if adaptor.append(composited, withPresentationTime: pts) {
                    lastPTS = pts
                    frameCounter += 1
                }
            }

        case .gif:
            guard frameCounter < 1_800, let encoder = gifEncoder else {
                isAcceptingFrames = false
                if !didTriggerMaxCap {
                    didTriggerMaxCap = true
                    onMaxDurationReached()
                }
                return
            }

            // Hardware zero-work bypass when WindowServer confirms 0 dirty pixels and no click/keycast overlay is active!
            if !hasOverlays && windowServerReportsNoDirtyPixels && frameCounter > 0 {
                encoder.noteIdleTimestamp(elapsed)
                lastPTS = pts
                return
            }

            // Zero-CGImage fast path: stream raw BGRA8888 CVPixelBuffer straight into FastGIFEncoder's Unified-Memory ring!
            if !hasOverlays && CVPixelBufferGetPixelFormatType(srcBuffer) == kCVPixelFormatType_32BGRA {
                CVPixelBufferLockBaseAddress(srcBuffer, .readOnly)
                let baseOpt = CVPixelBufferGetBaseAddress(srcBuffer)
                let srcW = CVPixelBufferGetWidth(srcBuffer)
                let srcH = CVPixelBufferGetHeight(srcBuffer)
                let srcBPR = CVPixelBufferGetBytesPerRow(srcBuffer)
                if let base = baseOpt {
                    encoder.addBGRAFrame(
                        baseAddress: base.assumingMemoryBound(to: UInt8.self),
                        width: srcW,
                        height: srcH,
                        bytesPerRow: srcBPR,
                        presentationTimeSeconds: elapsed,
                        coalesceIfBusy: true
                    )
                    CVPixelBufferUnlockBaseAddress(srcBuffer, .readOnly)
                    lastPTS = pts
                    frameCounter += 1
                    return
                }
                CVPixelBufferUnlockBaseAddress(srcBuffer, .readOnly)
            }

            if let img = Self.makeImageFromPixelBuffer(
                srcBuffer,
                targetWidth: width,
                targetHeight: height,
                overlays: overlays,
                now: now,
                thumbnailCap: nil
            ) {
                encoder.addFrame(img, presentationTimeSeconds: elapsed, coalesceIfBusy: true)
                lastPTS = pts
                frameCounter += 1
            }
        }
    }

    func finalizeRecording() async throws -> RecordedClipOutput {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.isAcceptingFrames = false
                let duration: TimeInterval
                if let s = self.firstPTS, let e = self.lastPTS {
                    duration = max(0.2, CMTimeGetSeconds(CMTimeSubtract(e, s)))
                } else {
                    duration = max(0.2, Double(self.frameCounter) / (self.format == .mp4 ? 60.0 : 15.0))
                }

                let fallbackThumb = self.firstThumbnail ?? Self.makeBlankFallbackImage(width: self.width, height: self.height)
                self.firstThumbnail = nil

                switch self.format {
                case .mp4:
                    guard let writer = self.assetWriter, let input = self.videoInput else {
                        self.assetWriter = nil
                        self.videoInput = nil
                        self.adaptor = nil
                        continuation.resume(throwing: CaptureError.captureFailed("Video encoder unavailable."))
                        return
                    }
                    if self.frameCounter == 0 {
                        if writer.status == .writing {
                            writer.cancelWriting()
                        }
                        self.assetWriter = nil
                        self.videoInput = nil
                        self.adaptor = nil
                        MemoryStats.reclaimUnusedMemory()
                        continuation.resume(throwing: CaptureError.captureFailed(
                            L10n.text(en: "Clip was too short to capture frames.", tr: "Klip kare yakalamak için çok kısa sürdü.")
                        ))
                        return
                    }
                    guard writer.status == .writing else {
                        let errMsg = writer.error?.localizedDescription ?? "MP4 video writer failed during capture."
                        self.assetWriter = nil
                        self.videoInput = nil
                        self.adaptor = nil
                        MemoryStats.reclaimUnusedMemory()
                        continuation.resume(throwing: CaptureError.captureFailed(errMsg))
                        return
                    }
                    input.markAsFinished()
                    let outURL = self.outputURL
                    let pxSize = CGSize(width: self.width, height: self.height)
                    nonisolated(unsafe) let writerRef = writer
                    // Release sink's strong references (including CVPixelBufferPool adaptor) deterministically
                    self.assetWriter = nil
                    self.videoInput = nil
                    self.adaptor = nil
                    writerRef.finishWriting {
                        MemoryStats.reclaimUnusedMemory()
                        if writerRef.status == .completed {
                            continuation.resume(returning: RecordedClipOutput(
                                tempFileURL: outURL,
                                format: .mp4,
                                thumbnail: fallbackThumb,
                                pixelSize: pxSize,
                                durationSeconds: duration
                            ))
                        } else {
                            continuation.resume(throwing: CaptureError.captureFailed(
                                writerRef.error?.localizedDescription ?? "Failed to finalize MP4 file."
                            ))
                        }
                    }

                case .gif:
                    let count = self.frameCounter
                    let encoder = self.gifEncoder
                    self.gifEncoder = nil
                    guard count > 0, let encoder else {
                        MemoryStats.reclaimUnusedMemory()
                        continuation.resume(throwing: CaptureError.captureFailed(
                            L10n.text(en: "Clip was too short to capture frames.", tr: "Klip kare yakalamak için çok kısa sürdü.")
                        ))
                        return
                    }
                    guard encoder.finalizeToFile() else {
                        MemoryStats.reclaimUnusedMemory()
                        continuation.resume(throwing: CaptureError.captureFailed("Failed to finalize streaming GIF."))
                        return
                    }
                    MemoryStats.reclaimUnusedMemory()
                    continuation.resume(returning: RecordedClipOutput(
                        tempFileURL: self.outputURL,
                        format: .gif,
                        thumbnail: fallbackThumb,
                        pixelSize: CGSize(width: self.width, height: self.height),
                        durationSeconds: duration
                    ))
                }
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        queue.async {
            self.isAcceptingFrames = false
            guard !self.didReportStreamError else { return }
            self.didReportStreamError = true
            self.onStreamError(error)
        }
    }

    func abortAndDiscard() {
        let outURL = outputURL
        queue.async {
            self.isAcceptingFrames = false
            self.gifEncoder?.cancel()
            self.gifEncoder = nil
            self.firstThumbnail = nil
            if let writer = self.assetWriter, writer.status == .writing {
                writer.cancelWriting()
            }
            self.assetWriter = nil
            self.videoInput = nil
            self.adaptor = nil
            try? FileManager.default.removeItem(at: outURL)
            MemoryStats.reclaimUnusedMemory()
        }
    }

    func abortAndDiscardSynchronously() {
        let outURL = outputURL
        queue.sync {
            self.isAcceptingFrames = false
            self.gifEncoder?.cancel()
            self.gifEncoder = nil
            self.firstThumbnail = nil
            if let writer = self.assetWriter, writer.status == .writing {
                writer.cancelWriting()
            }
            self.assetWriter = nil
            self.videoInput = nil
            self.adaptor = nil
            try? FileManager.default.removeItem(at: outURL)
            MemoryStats.reclaimUnusedMemory()
        }
    }

    // MARK: - Live Click Pulse & Shortcut Keycaster Frame Compositing

    private func makeCompositedPixelBuffer(
        from srcBuffer: CVPixelBuffer,
        pool: CVPixelBufferPool?,
        overlays: (clicks: [ClipOverlayTelemetry.ClickPulse], key: ClipOverlayTelemetry.KeycastPill?),
        now: CFTimeInterval
    ) -> CVPixelBuffer? {
        var dstOpt: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &dstOpt)
        } else {
            let attrs: [CFString: Any] = [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            ]
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &dstOpt)
        }
        guard let dst = dstOpt else { return nil }

        CVPixelBufferLockBaseAddress(srcBuffer, .readOnly)
        CVPixelBufferLockBaseAddress(dst, [])
        defer {
            CVPixelBufferUnlockBaseAddress(dst, [])
            CVPixelBufferUnlockBaseAddress(srcBuffer, .readOnly)
        }

        guard let dstBase = CVPixelBufferGetBaseAddress(dst) else { return nil }
        let dstBPR = CVPixelBufferGetBytesPerRow(dst)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        guard let ctx = CGContext(
            data: dstBase,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: dstBPR,
            space: Self.sRGBSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        let srcW = CVPixelBufferGetWidth(srcBuffer)
        let srcH = CVPixelBufferGetHeight(srcBuffer)
        let srcBPR = CVPixelBufferGetBytesPerRow(srcBuffer)

        if srcW == width, srcH == height, let srcBase = CVPixelBufferGetBaseAddress(srcBuffer) {
            let copyBytes = width * 4
            if srcBPR == dstBPR {
                memcpy(dstBase, srcBase, srcBPR * height)
            } else {
                for row in 0..<height {
                    memcpy(dstBase.advanced(by: row * dstBPR), srcBase.advanced(by: row * srcBPR), copyBytes)
                }
            }
        } else if let srcImg = Self.wrapReadOnlyCGImage(srcBuffer) {
            ctx.interpolationQuality = .medium
            ctx.draw(srcImg, in: CGRect(x: 0, y: 0, width: width, height: height))
        } else {
            return nil
        }

        Self.drawOverlays(in: ctx, width: CGFloat(width), height: CGFloat(height), overlays: overlays, now: now)
        return dst
    }

    private static func makeImageFromPixelBuffer(
        _ srcBuffer: CVPixelBuffer,
        targetWidth: Int,
        targetHeight: Int,
        overlays: (clicks: [ClipOverlayTelemetry.ClickPulse], key: ClipOverlayTelemetry.KeycastPill?),
        now: CFTimeInterval,
        thumbnailCap: Int?
    ) -> CGImage? {
        CVPixelBufferLockBaseAddress(srcBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(srcBuffer, .readOnly) }

        guard let srcImg = wrapReadOnlyCGImage(srcBuffer) else { return nil }

        var outW = targetWidth
        var outH = targetHeight
        if let cap = thumbnailCap, max(outW, outH) > cap {
            let s = Double(cap) / Double(max(outW, outH))
            outW = max(1, Int((Double(outW) * s).rounded()))
            outH = max(1, Int((Double(outH) * s).rounded()))
        }

        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let canvas = DirectPageCanvas(
            width: outW,
            height: outH,
            colorSpace: sRGBSpace,
            bitmapInfo: bitmapInfo
        ), let ctx = canvas.context else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(srcImg, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        drawOverlays(in: ctx, width: CGFloat(outW), height: CGFloat(outH), overlays: overlays, now: now)
        return canvas.makeCGImage()
    }

    private static func wrapReadOnlyCGImage(_ pixelBuffer: CVPixelBuffer) -> CGImage? {
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        let bpr = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let srcCtx = CGContext(
            data: base,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bpr,
            space: sRGBSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        return srcCtx.makeImage()
    }

    private static func drawOverlays(
        in ctx: CGContext,
        width: CGFloat,
        height: CGFloat,
        overlays: (clicks: [ClipOverlayTelemetry.ClickPulse], key: ClipOverlayTelemetry.KeycastPill?),
        now: CFTimeInterval
    ) {
        let scale = max(1.0, min(2.2, min(width, height) / 420.0))

        // 1. Tactile Click Pulse Rings
        for pulse in overlays.clicks {
            let t = max(0.0, min(1.0, (now - pulse.timestamp) / ClipOverlayTelemetry.clickDuration))
            let ease = 1.0 - pow(1.0 - t, 2.4)
            let alpha = CGFloat(pow(1.0 - t, 1.5))
            let cx = pulse.normX * width
            let cy = pulse.normY * height
            let radius = (8.0 + 26.0 * CGFloat(ease)) * scale
            let ringRect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)

            ctx.saveGState()
            ctx.setStrokeColor(CGColor(colorSpace: sRGBSpace, components: [0, 0, 0, 0.42 * alpha])!)
            ctx.setLineWidth(4.0 * scale)
            ctx.strokeEllipse(in: ringRect)

            ctx.setStrokeColor(CGColor(colorSpace: sRGBSpace, components: [1.0, 0.27, 0.23, 0.94 * alpha])!)
            ctx.setLineWidth(2.2 * scale)
            ctx.strokeEllipse(in: ringRect)

            if t < 0.35 {
                let dotR = 3.2 * scale * CGFloat(1.0 - t / 0.35)
                ctx.setFillColor(CGColor(colorSpace: sRGBSpace, components: [1.0, 1.0, 1.0, 0.90 * alpha])!)
                ctx.fillEllipse(in: CGRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2))
            }
            ctx.restoreGState()
        }

        // 2. Privacy-Safe Shortcut Keycaster Badge (bottom-center Neutral Carbon keycap)
        if let key = overlays.key {
            let age = now - key.timestamp
            let fadeStart = ClipOverlayTelemetry.keyDuration - 0.24
            let alpha: CGFloat
            if age < 0.06 {
                alpha = CGFloat(max(0.2, age / 0.06))
            } else if age > fadeStart {
                alpha = CGFloat(max(0.0, 1.0 - (age - fadeStart) / 0.24))
            } else {
                alpha = 1.0
            }
            guard alpha > 0.02 else { return }

            let fontSize = round(15.0 * scale)
            let font = CTFontCreateWithName("SFProDisplay-Semibold" as CFString, fontSize, nil)
            let textColor = CGColor(colorSpace: sRGBSpace, components: [0.96, 0.96, 0.98, alpha])!
            let attrs: [CFString: Any] = [
                kCTFontAttributeName: font,
                kCTForegroundColorAttributeName: textColor,
                kCTKernAttributeName: fontSize * 0.04,
            ]
            let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, key.text as CFString, attrs as CFDictionary)!
            let line = CTLineCreateWithAttributedString(attrStr)
            let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)

            let padX = round(13.0 * scale)
            let pillH = round(max(26.0 * scale, fontSize * 1.85))
            let pillW = min(width - 24, ceil(bounds.width + padX * 2))
            let pillX = round((width - pillW) * 0.5)
            let pillY = round(max(12.0, 18.0 * scale))
            let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
            let corner = round(8.5 * scale)
            let path = CGPath(roundedRect: pillRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -4 * scale),
                blur: 12 * scale,
                color: CGColor(colorSpace: sRGBSpace, components: [0, 0, 0, 0.45 * alpha])!
            )
            ctx.addPath(path)
            ctx.setFillColor(CGColor(colorSpace: sRGBSpace, components: [0.086, 0.086, 0.096, 0.93 * alpha])!)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(path)
            ctx.setStrokeColor(CGColor(colorSpace: sRGBSpace, components: [1, 1, 1, 0.18 * alpha])!)
            ctx.setLineWidth(max(1.0, 0.9 * scale))
            ctx.strokePath()

            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(
                x: pillRect.minX + padX - bounds.minX,
                y: pillRect.midY - bounds.midY
            )
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
    }

    private static func makeBlankFallbackImage(width: Int, height: Int) -> CGImage {
        let w = max(2, min(320, width))
        let h = max(2, min(200, height))
        let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: sRGBSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(colorSpace: sRGBSpace, components: [0.08, 0.08, 0.09, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }
}

// MARK: - Studio Clip Recorder Controller (MP4 60 FPS & Animated GIF)

@MainActor
final class ScreenClipRecorder {
    static let shared = ScreenClipRecorder()

    private var stream: SCStream?
    private var sink: ClipStreamSink?
    private var telemetry: ClipOverlayTelemetry?

    private var framePanel: NSPanel?
    private var hudPanel: NSPanel?
    private var timerLabel: NSTextField?
    private var recDotView: NSView?
    private var clickToggleBtn: GlassIconButton?
    private var keyToggleBtn: GlassIconButton?
    private var stopButton: GlassPrimaryButton?
    private var cancelButton: GlassIconButton?

    private var uiTimer: Timer?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    private var targetRect: CGRect = .zero
    private weak var targetScreen: NSScreen?
    private var recordingStartTime: CFTimeInterval = 0
    private var activeFormat: ClipFormat = .mp4
    private var isStartingOrRunning = false
    private var isStopping = false
    private var sessionToken = UUID()

    private var onComplete: ((RecordedClipOutput) -> Void)?
    private var onCancel: (() -> Void)?

    var isActive: Bool { isStartingOrRunning }

    private init() {}

    func start(
        region screenRect: CGRect,
        on screen: NSScreen,
        onComplete: @escaping (RecordedClipOutput) -> Void,
        onCancel: @escaping () -> Void
    ) {
        if isStopping {
            // Do not cancel an in-flight finalization and silently delete the user's finished recording.
            onCancel()
            return
        }
        if isStartingOrRunning {
            cancelRecording()
        }

        let clamped = screenRect.intersection(screen.frame)
        guard clamped.width >= 24, clamped.height >= 24 else {
            onCancel()
            return
        }

        let format = Preferences.shared.clipFormat
        let showClicks = Preferences.shared.clipShowClicks
        let showKeys = Preferences.shared.clipShowKeys

        self.targetRect = clamped
        self.targetScreen = screen
        self.activeFormat = format
        let token = UUID()
        self.sessionToken = token
        self.isStartingOrRunning = true
        self.isStopping = false
        self.onComplete = onComplete
        self.onCancel = onCancel

        let telem = ClipOverlayTelemetry(showClicks: showClicks, showKeys: showKeys)
        self.telemetry = telem

        buildRecordingFrame(for: clamped)
        buildRecordingHUD(for: clamped, on: screen, format: format, showClicks: showClicks, showKeys: showKeys)
        installEventMonitors()
        installLifecycleObservers()

        Task { @MainActor [weak self] in
            guard let self, self.isStartingOrRunning, self.sessionToken == token else { return }
            var pendingOutURL: URL?
            var createdSink: ClipStreamSink?
            do {
                let session = try await ScreenCapturer.startSession(for: screen)
                guard self.isStartingOrRunning, !self.isStopping, self.sessionToken == token else { return }

                let localTopLeft = ScreenCapturer.displayLocalTopLeftRect(for: clamped, in: session.screenFrame)
                let (outW, outH) = Self.computeOutputDimensions(
                    pointSize: localTopLeft.size,
                    scaleFactor: session.scaleFactor,
                    format: format
                )

                let outURL = RecentCapturesStore.makeTempFileURL(fileExtension: format.fileExtension)
                pendingOutURL = outURL
                let streamSink = try ClipStreamSink(
                    format: format,
                    outputURL: outURL,
                    width: outW,
                    height: outH,
                    telemetry: telem,
                    onMaxDurationReached: { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self, self.sessionToken == token else { return }
                            self.stopRecording()
                        }
                    },
                    onStreamError: { [weak self] _ in
                        Task { @MainActor [weak self] in
                            guard let self, self.sessionToken == token, self.isStartingOrRunning else { return }
                            ScreenCapturer.invalidateDisplayCache()
                            self.stopRecording(fromSystemInterruption: true)
                        }
                    }
                )
                createdSink = streamSink

                let config = SCStreamConfiguration()
                config.sourceRect = localTopLeft
                config.width = outW
                config.height = outH
                config.scalesToFit = true
                config.showsCursor = true
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.minimumFrameInterval = CMTime(value: 1, timescale: format == .mp4 ? 60 : 15)
                config.queueDepth = 5

                let scStream = SCStream(filter: session.filter, configuration: config, delegate: streamSink)
                try scStream.addStreamOutput(streamSink, type: .screen, sampleHandlerQueue: streamSink.queue)
                try await scStream.startCapture()

                guard self.isStartingOrRunning, !self.isStopping, self.sessionToken == token else {
                    try? scStream.removeStreamOutput(streamSink, type: .screen)
                    try? await scStream.stopCapture()
                    streamSink.abortAndDiscard()
                    return
                }

                self.sink = streamSink
                self.stream = scStream
                self.recordingStartTime = CACurrentMediaTime()
                self.startUITimer()
                SoundFX.playTick()
            } catch {
                createdSink?.abortAndDiscard()
                if createdSink == nil, let pendingOutURL {
                    try? FileManager.default.removeItem(at: pendingOutURL)
                }
                guard self.sessionToken == token else { return }
                let errScreen = Self.resolveLiveScreen(preferred: self.targetScreen ?? screen)
                let cancelCb = self.onCancel
                self.tearDown(discardSink: true)
                if let errScreen {
                    ToastHUD.shared.show(
                        message: error.localizedDescription,
                        symbolName: "xmark.circle.fill",
                        accent: .error,
                        on: errScreen
                    )
                }
                cancelCb?()
            }
        }
    }

    func stopRecording(fromSystemInterruption: Bool = false) {
        guard isStartingOrRunning, !isStopping else { return }
        isStopping = true
        let token = sessionToken
        stopUITimer()
        removeEventMonitors()
        removeLifecycleObservers()
        framePanel?.orderOut(nil)
        hudPanel?.orderOut(nil)

        let activeStream = stream
        let activeSink = sink
        let done = onComplete
        let cancelCb = onCancel
        let preferredScreen = targetScreen
        stream = nil
        sink = nil

        Task { @MainActor [weak self] in
            if let activeStream {
                if let activeSink {
                    try? activeStream.removeStreamOutput(activeSink, type: .screen)
                }
                try? await activeStream.stopCapture()
            }
            guard let self, self.sessionToken == token else {
                activeSink?.abortAndDiscard()
                return
            }
            guard let activeSink else {
                self.tearDown(discardSink: false)
                cancelCb?()
                return
            }
            do {
                let output = try await activeSink.finalizeRecording()
                guard self.sessionToken == token else {
                    try? FileManager.default.removeItem(at: output.tempFileURL)
                    return
                }
                self.tearDown(discardSink: false)
                SoundFX.playShutter()
                done?(output)
            } catch {
                activeSink.abortAndDiscard()
                guard self.sessionToken == token else { return }
                self.tearDown(discardSink: false)
                if !fromSystemInterruption, let errScreen = Self.resolveLiveScreen(preferred: preferredScreen) {
                    ToastHUD.shared.show(
                        message: error.localizedDescription,
                        symbolName: "xmark.circle.fill",
                        accent: .error,
                        on: errScreen
                    )
                }
                cancelCb?()
            }
        }
    }

    func cancelRecording() {
        guard isStartingOrRunning else { return }
        let cancelCb = onCancel
        let activeStream = stream
        let activeSink = sink
        stream = nil
        sink = nil
        tearDown(discardSink: false)

        Task {
            if let activeStream {
                if let activeSink {
                    try? activeStream.removeStreamOutput(activeSink, type: .screen)
                }
                try? await activeStream.stopCapture()
            }
            activeSink?.abortAndDiscard()
        }
        cancelCb?()
    }

    /// Synchronous teardown used strictly in `applicationWillTerminate` before temp directory deletion.
    func cancelForTermination() {
        guard isStartingOrRunning else { return }
        let activeStream = stream
        let activeSink = sink
        sink = nil
        stream = nil
        if let activeStream, let activeSink {
            try? activeStream.removeStreamOutput(activeSink, type: .screen)
        }
        tearDown(discardSink: false)
        activeSink?.abortAndDiscardSynchronously()
    }

    private func installLifecycleObservers() {
        removeLifecycleObservers()

        let handleInterruption: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isStartingOrRunning, !self.isStopping else { return }
                ScreenCapturer.invalidateDisplayCache()
                self.stopRecording(fromSystemInterruption: true)
            }
        }

        let appObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main,
            using: handleInterruption
        )
        lifecycleObservers.append(appObserver)

        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.didWakeNotification,
        ] {
            let obs = wsCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main,
                using: handleInterruption
            )
            workspaceObservers.append(obs)
        }
    }

    private func removeLifecycleObservers() {
        for obs in lifecycleObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        lifecycleObservers.removeAll(keepingCapacity: false)

        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            wsCenter.removeObserver(obs)
        }
        workspaceObservers.removeAll(keepingCapacity: false)
    }

    private static func resolveLiveScreen(preferred: NSScreen?) -> NSScreen? {
        if let preferred, NSScreen.screens.contains(preferred) {
            return preferred
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private static func computeOutputDimensions(
        pointSize: CGSize,
        scaleFactor: CGFloat,
        format: ClipFormat
    ) -> (Int, Int) {
        let rawW = max(32.0, pointSize.width * scaleFactor)
        let rawH = max(32.0, pointSize.height * scaleFactor)
        let cap: CGFloat = (format == .mp4) ? 1920.0 : 840.0
        let longest = max(rawW, rawH)
        let scale = longest > cap ? (cap / longest) : 1.0
        // Even dimensions required by H.264 hardware encoder
        let evenW = max(32, (Int((rawW * scale).rounded()) / 2) * 2)
        let evenH = max(32, (Int((rawH * scale).rounded()) / 2) * 2)
        return (evenW, evenH)
    }

    // MARK: - Live Click Pulse & Privacy-Safe Shortcut Monitors

    private func installEventMonitors() {
        removeEventMonitors()

        let mouseMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseMask) { [weak self] _ in
            let pt = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.handleObservedClick(at: pt)
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseMask) { [weak self] event in
            self?.handleObservedClick(at: NSEvent.mouseLocation)
            return event
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let badge = Self.formatPrivacySafeKeycast(for: event) else { return }
            Task { @MainActor [weak self] in
                self?.telemetry?.recordKey(badge)
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if let badge = Self.formatPrivacySafeKeycast(for: event) {
                self?.telemetry?.recordKey(badge)
            }
            return event
        }
    }

    private func removeEventMonitors() {
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m); localMouseMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
    }

    private func handleObservedClick(at screenPoint: NSPoint) {
        if let hud = hudPanel, hud.frame.contains(screenPoint) {
            return
        }
        guard targetRect.width > 1, targetRect.height > 1, targetRect.contains(screenPoint) else {
            return
        }
        let normX = (screenPoint.x - targetRect.minX) / targetRect.width
        let normY = (screenPoint.y - targetRect.minY) / targetRect.height
        telemetry?.recordClick(normX: normX, normY: normY)
    }

    /// Formats ONLY `⌘`/`⌃` shortcuts (`⌘ K`, `⇧ ⌘ P`) and safe structural keys (`↵`, `⇥`, `⎋`, arrows).
    /// Plain typed letters, numbers, `Option+key` symbols (such as `@`/`€`/`{` on Turkish/EU keyboards),
    /// spaces, and any keystrokes while macOS Secure Event Input is active are NEVER captured or displayed.
    static func formatPrivacySafeKeycast(for event: NSEvent, checkSecureInput: Bool = true) -> String? {
        if event.isARepeat { return nil }
        if checkSecureInput && IsSecureEventInputEnabled() { return nil }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasCommandOrControl = !flags.intersection([.command, .control]).isEmpty
        let hasNavMod = !flags.intersection([.command, .control, .option]).isEmpty

        let specialKey: String? = {
            switch event.keyCode {
            case 36, 76: return "↵"
            case 48:     return "⇥"
            case 53:     return "⎋"
            case 51:     return hasNavMod ? "⌫" : nil
            case 117:    return hasNavMod ? "⌦" : nil
            case 49:     return hasCommandOrControl ? "Space" : nil
            case 123:    return "←"
            case 124:    return "→"
            case 125:    return "↓"
            case 126:    return "↑"
            default:     return nil
            }
        }()

        let keyToken: String
        if let specialKey {
            keyToken = specialKey
        } else {
            // Require Command (⌘) or Control (⌃) so Option+key characters (@, €, \, {, }) never leak!
            guard hasCommandOrControl,
                  let raw = event.charactersIgnoringModifiers?.uppercased(),
                  let scalar = raw.unicodeScalars.first,
                  raw.count == 1,
                  CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols).contains(scalar) else {
                return nil
            }
            keyToken = raw
        }

        var parts: [String] = []
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option)  { parts.append("⌥") }
        if flags.contains(.shift)   { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }
        parts.append(keyToken)
        return parts.joined(separator: " ")
    }

    // MARK: - UI Timer & Controls

    private func startUITimer() {
        stopUITimer()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshTimerLabel()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        uiTimer = timer
    }

    private func stopUITimer() {
        uiTimer?.invalidate()
        uiTimer = nil
    }

    private func refreshTimerLabel() {
        guard recordingStartTime > 0 else { return }
        let secs = max(0, Int(CACurrentMediaTime() - recordingStartTime))
        timerLabel?.stringValue = String(format: "%02d:%02d", secs / 60, secs % 60)
    }

    private func toggleClickPulse() {
        let next = !Preferences.shared.clipShowClicks
        Preferences.shared.clipShowClicks = next
        clickToggleBtn?.isSelected = next
        telemetry?.setOptions(showClicks: next, showKeys: Preferences.shared.clipShowKeys)
        SoundFX.playTick()
    }

    private func toggleKeycaster() {
        let next = !Preferences.shared.clipShowKeys
        Preferences.shared.clipShowKeys = next
        keyToggleBtn?.isSelected = next
        telemetry?.setOptions(showClicks: Preferences.shared.clipShowClicks, showKeys: next)
        SoundFX.playTick()
    }

    // MARK: - Recording Guide Border & Floating Neutral Carbon HUD

    private func buildRecordingFrame(for rect: CGRect) {
        let outset: CGFloat = 4
        let panelRect = rect.insetBy(dx: -outset, dy: -outset)

        let panel = NSPanel(
            contentRect: panelRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.colorSpace = .sRGB
        panel.depthLimit = .twentyfourBitRGB
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false

        let host = NSView(frame: NSRect(origin: .zero, size: panelRect.size))
        host.wantsLayer = true
        let innerRect = CGRect(x: outset, y: outset, width: rect.width, height: rect.height)

        let halo = CAShapeLayer()
        halo.fillColor = nil
        halo.strokeColor = NSColor.black.withAlphaComponent(0.68).cgColor
        halo.lineWidth = 3.0
        halo.path = CGPath(roundedRect: innerRect, cornerWidth: 2, cornerHeight: 2, transform: nil)
        host.layer?.addSublayer(halo)

        let border = CAShapeLayer()
        border.fillColor = nil
        border.strokeColor = StudioTheme.vermilion.withAlphaComponent(0.92).cgColor
        border.lineWidth = 1.5
        border.lineDashPattern = [6, 4]
        border.path = CGPath(roundedRect: innerRect, cornerWidth: 2, cornerHeight: 2, transform: nil)
        host.layer?.addSublayer(border)

        panel.contentView = host
        panel.orderFrontRegardless()
        framePanel = panel
    }

    private func buildRecordingHUD(
        for rect: CGRect,
        on screen: NSScreen,
        format: ClipFormat,
        showClicks: Bool,
        showKeys: Bool
    ) {
        let hudW: CGFloat = 334
        let hudH: CGFloat = 46
        let vis = screen.visibleFrame

        let x = floor(max(vis.minX + 12, min(vis.maxX - hudW - 12, rect.midX - hudW * 0.5)))
        let belowY = rect.minY - hudH - 12
        let aboveY = rect.maxY + 12
        let y: CGFloat
        if belowY >= vis.minY + 12 {
            y = floor(belowY)
        } else if aboveY + hudH <= vis.maxY - 12 {
            y = floor(aboveY)
        } else {
            y = floor(vis.minY + 16)
        }

        let panel = NSPanel(
            contentRect: NSRect(x: x, y: y, width: hudW, height: hudH),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.colorSpace = .sRGB
        panel.depthLimit = .twentyfourBitRGB
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false

        let container = NSView(frame: NSRect(x: 0, y: 0, width: hudW, height: hudH))
        container.wantsLayer = true
        container.layer?.cornerRadius = 11
        container.layer?.cornerCurve = .continuous
        container.layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        container.layer?.borderWidth = 0.75
        container.layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        let dot = NSView()
        dot.wantsLayer = true
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.layer?.cornerRadius = 4.5
        dot.layer?.backgroundColor = StudioTheme.vermilion.cgColor
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.32
        pulse.duration = 0.75
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        dot.layer?.add(pulse, forKey: "recPulse")
        recDotView = dot

        let timerLbl = NSTextField(labelWithString: "00:00")
        timerLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        timerLbl.textColor = StudioTheme.textPrimary
        timerLbl.translatesAutoresizingMaskIntoConstraints = false
        timerLabel = timerLbl

        let fmtBox = NSView()
        fmtBox.wantsLayer = true
        fmtBox.translatesAutoresizingMaskIntoConstraints = false
        fmtBox.layer?.cornerRadius = 4.5
        fmtBox.layer?.backgroundColor = StudioTheme.elevated.cgColor
        fmtBox.layer?.borderWidth = 0.5
        fmtBox.layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        let fmtLbl = NSTextField(labelWithString: format == .mp4 ? "MP4 · 60" : "GIF · 15")
        fmtLbl.font = NSFont.monospacedSystemFont(ofSize: 9.5, weight: .semibold)
        fmtLbl.textColor = StudioTheme.textSecondary
        fmtLbl.translatesAutoresizingMaskIntoConstraints = false
        fmtBox.addSubview(fmtLbl)

        let clicksBtn = GlassIconButton(
            symbol: "cursorarrow.click.2",
            tooltip: L10n.text(en: "Click Pulse Effect", tr: "Tıklama Halkası Efekti"),
            size: 28,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 7
        ) { [weak self] in
            self?.toggleClickPulse()
        }
        clicksBtn.isSelected = showClicks
        clickToggleBtn = clicksBtn

        let keysBtn = GlassIconButton(
            symbol: "command",
            tooltip: L10n.text(en: "Shortcut Keycaster (⌘/⌃/⌥ only)", tr: "Kısayol Göstergesi (yalnız ⌘/⌃/⌥)"),
            size: 28,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 7
        ) { [weak self] in
            self?.toggleKeycaster()
        }
        keysBtn.isSelected = showKeys
        keyToggleBtn = keysBtn

        let stopBtn = GlassPrimaryButton(
            title: L10n.text(en: "Stop", tr: "Durdur"),
            symbol: "stop.fill",
            keycap: "",
            tooltip: L10n.text(en: "Finish & Save Clip", tr: "Kaydı Bitir ve Kaydet")
        ) { [weak self] in
            self?.stopRecording()
        }
        stopButton = stopBtn

        let cancelBtn = GlassIconButton(
            symbol: "xmark",
            tooltip: L10n.text(en: "Cancel Recording", tr: "Kaydı İptal Et"),
            size: 26,
            iconPointSize: 11,
            iconBox: 13,
            cornerRadius: 6.5,
            isDestructive: true
        ) { [weak self] in
            self?.cancelRecording()
        }
        cancelButton = cancelBtn

        container.addSubview(dot)
        container.addSubview(timerLbl)
        container.addSubview(fmtBox)
        container.addSubview(clicksBtn)
        container.addSubview(keysBtn)
        container.addSubview(stopBtn)
        container.addSubview(cancelBtn)

        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            dot.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 9),
            dot.heightAnchor.constraint(equalToConstant: 9),

            timerLbl.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 7),
            timerLbl.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            fmtBox.leadingAnchor.constraint(equalTo: timerLbl.trailingAnchor, constant: 8),
            fmtBox.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            fmtLbl.leadingAnchor.constraint(equalTo: fmtBox.leadingAnchor, constant: 5.5),
            fmtLbl.trailingAnchor.constraint(equalTo: fmtBox.trailingAnchor, constant: -5.5),
            fmtLbl.topAnchor.constraint(equalTo: fmtBox.topAnchor, constant: 2.5),
            fmtLbl.bottomAnchor.constraint(equalTo: fmtBox.bottomAnchor, constant: -2.5),

            clicksBtn.trailingAnchor.constraint(equalTo: keysBtn.leadingAnchor, constant: -4),
            clicksBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            keysBtn.trailingAnchor.constraint(equalTo: stopBtn.leadingAnchor, constant: -6),
            keysBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            stopBtn.trailingAnchor.constraint(equalTo: cancelBtn.leadingAnchor, constant: -5),
            stopBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            cancelBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            cancelBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])

        panel.contentView = container
        panel.orderFrontRegardless()
        hudPanel = panel

        Motion.animateSpringPopIn(
            container.layer,
            bounds: container.bounds,
            fromYOffset: -6,
            fromScale: 0.96,
            stiffness: 440,
            damping: 32
        )
    }

    // MARK: - Deterministic Teardown (0 KB idle RAM / 0 KB IOSurface)

    private func tearDown(discardSink: Bool) {
        stopUITimer()
        removeEventMonitors()
        removeLifecycleObservers()

        if discardSink {
            sink?.abortAndDiscard()
        }
        sink = nil
        stream = nil
        telemetry = nil

        sessionToken = UUID()
        isStartingOrRunning = false
        isStopping = false
        recordingStartTime = 0
        targetScreen = nil
        onComplete = nil
        onCancel = nil

        recDotView?.layer?.removeAllAnimations()
        recDotView = nil
        timerLabel = nil
        clickToggleBtn?.teardown()
        clickToggleBtn = nil
        keyToggleBtn?.teardown()
        keyToggleBtn = nil
        stopButton?.teardown()
        stopButton = nil
        cancelButton?.teardown()
        cancelButton = nil

        autoreleasepool {
            framePanel?.releaseBackingStoreAndClose()
            framePanel = nil
            hudPanel?.releaseBackingStoreAndClose()
            hudPanel = nil
            CATransaction.flush()
        }
        MemoryStats.reclaimUnusedMemory()
    }
}
