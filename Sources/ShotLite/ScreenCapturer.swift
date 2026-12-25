import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit
import ShotLiteCore

struct CapturedDisplay {
    let screen: NSScreen
    let displayID: CGDirectDisplayID
    let image: CGImage
}

enum CaptureError: Error, LocalizedError {
    case permissionDenied
    case noDisplayFound
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return L10n.text(en: "Screen Recording permission is required to capture screenshots.", tr: "Ekran görüntüsü alabilmek için Ekran Kaydı izni gerekiyor.")
        case .noDisplayFound:
            return L10n.text(en: "No active display found to capture.", tr: "Yakalanacak aktif ekran bulunamadı.")
        case .captureFailed(let detail):
            return L10n.text(en: "Screen capture failed: \(detail)", tr: "Ekran yakalanamadı: \(detail)")
        }
    }
}

enum ScreenCapturer {
    @MainActor
    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(num.uint32Value)
    }

    @MainActor
    static func screenUnderCursor() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Captures crisp Retina snapshots for all currently connected displays via ScreenCaptureKit.
    /// Allocates buffers only on demand; caller releases them immediately after copy/save/cancel.
    @MainActor
    static func captureAllDisplays() async throws -> [CapturedDisplay] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            throw CaptureError.noDisplayFound
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !CGPreflightScreenCaptureAccess() {
                throw CaptureError.permissionDenied
            }
            throw CaptureError.captureFailed(error.localizedDescription)
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = content.applications.filter { $0.processID == ownPID }
        let displaysByID = Dictionary(uniqueKeysWithValues: content.displays.map { ($0.displayID, $0) })

        var targets: [(Int, CGDirectDisplayID, SingleCaptureRequest)] = []
        targets.reserveCapacity(screens.count)
        for (idx, screen) in screens.enumerated() {
            guard let id = displayID(for: screen), let scDisplay = displaysByID[id] else {
                continue
            }
            let filter = SCContentFilter(
                display: scDisplay,
                excludingApplications: excludedApps,
                exceptingWindows: []
            )
            let req = SingleCaptureRequest(
                filter: filter,
                frameSize: screen.frame.size,
                scaleFactor: screen.backingScaleFactor
            )
            targets.append((idx, id, req))
        }

        guard !targets.isEmpty else {
            throw CaptureError.noDisplayFound
        }

        // Fast path for single display; parallel capture across all monitors on multi-display setups.
        if targets.count == 1 {
            let t = targets[0]
            let image = try await captureSingle(t.2)
            return [CapturedDisplay(screen: screens[t.0], displayID: t.1, image: image)]
        }

        let capturedPairs: [(Int, CGDirectDisplayID, CGImage)] = try await withThrowingTaskGroup(
            of: (Int, CGDirectDisplayID, CGImage).self
        ) { group in
            for (idx, id, req) in targets {
                group.addTask {
                    let img = try await captureSingle(req)
                    return (idx, id, img)
                }
            }
            var collected: [(Int, CGDirectDisplayID, CGImage)] = []
            collected.reserveCapacity(targets.count)
            for try await pair in group {
                collected.append(pair)
            }
            return collected.sorted { $0.0 < $1.0 }
        }

        return capturedPairs.map { idx, id, img in
            CapturedDisplay(screen: screens[idx], displayID: id, image: img)
        }
    }

    /// Captures only the display currently containing the mouse cursor.
    @MainActor
    static func captureDisplayUnderCursor() async throws -> CapturedDisplay {
        guard let screen = screenUnderCursor(), let targetID = displayID(for: screen) else {
            throw CaptureError.noDisplayFound
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !CGPreflightScreenCaptureAccess() {
                throw CaptureError.permissionDenied
            }
            throw CaptureError.captureFailed(error.localizedDescription)
        }

        guard let scDisplay = content.displays.first(where: { $0.displayID == targetID }) else {
            throw CaptureError.noDisplayFound
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = content.applications.filter { $0.processID == ownPID }
        let filter = SCContentFilter(
            display: scDisplay,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )

        let req = SingleCaptureRequest(
            filter: filter,
            frameSize: screen.frame.size,
            scaleFactor: screen.backingScaleFactor
        )
        let image = try await captureSingle(req)
        return CapturedDisplay(screen: screen, displayID: targetID, image: image)
    }

    /// Captures an exact screen-space rectangle on the target display (used by Before/After Re-Shoot).
    @MainActor
    static func captureRect(_ screenRect: CGRect, on screen: NSScreen) async throws -> CGImage {
        let session = try await startSession(for: screen)
        return try await session.captureCropped(screenRect: screenRect)
    }

    /// Reusable ScreenCaptureKit session bound to a single display so Scrolling Capture, Re-Shoot,
    /// and Studio Clip Recorder can grab hardware-cropped frames without re-querying `SCShareableContent`.
    final class DisplayCaptureSession: @unchecked Sendable {
        let filter: SCContentFilter
        let screenFrame: CGRect
        let scaleFactor: CGFloat

        fileprivate init(filter: SCContentFilter, screenFrame: CGRect, scaleFactor: CGFloat) {
            self.filter = filter
            self.screenFrame = screenFrame
            self.scaleFactor = scaleFactor
        }

        func captureCropped(screenRect: CGRect) async throws -> CGImage {
            let localTopLeft = ScreenCapturer.displayLocalTopLeftRect(for: screenRect, in: screenFrame)
            let croppedReq = SingleCaptureRequest(
                filter: filter,
                frameSize: screenFrame.size,
                scaleFactor: scaleFactor,
                sourceRect: localTopLeft
            )
            if let directCrop = try? await ScreenCapturer.captureSingle(croppedReq) {
                return directCrop
            }
            // Fallback to full-display capture + CPU crop if WindowServer rejects an edge sourceRect
            let fullReq = SingleCaptureRequest(
                filter: filter,
                frameSize: screenFrame.size,
                scaleFactor: scaleFactor,
                sourceRect: nil
            )
            let fullImage = try await ScreenCapturer.captureSingle(fullReq)
            return ScreenCapturer.crop(fullImage: fullImage, screenRect: screenRect, in: screenFrame)
        }
    }

    @MainActor
    static func startSession(for screen: NSScreen) async throws -> DisplayCaptureSession {
        guard let targetID = displayID(for: screen) else {
            throw CaptureError.noDisplayFound
        }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !CGPreflightScreenCaptureAccess() {
                throw CaptureError.permissionDenied
            }
            throw CaptureError.captureFailed(error.localizedDescription)
        }
        guard let scDisplay = content.displays.first(where: { $0.displayID == targetID }) else {
            throw CaptureError.noDisplayFound
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = content.applications.filter { $0.processID == ownPID }
        let filter = SCContentFilter(
            display: scDisplay,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )
        return DisplayCaptureSession(
            filter: filter,
            screenFrame: screen.frame,
            scaleFactor: screen.backingScaleFactor
        )
    }

    /// Crops a bottom-left AppKit screen rect out of a top-left Retina display CGImage.
    static func crop(fullImage: CGImage, screenRect: CGRect, in screenFrame: CGRect) -> CGImage {
        let iw = CGFloat(fullImage.width)
        let ih = CGFloat(fullImage.height)
        guard screenFrame.width > 0, screenFrame.height > 0, iw > 0, ih > 0 else { return fullImage }

        let scaleX = iw / screenFrame.width
        let scaleY = ih / screenFrame.height

        let localX = screenRect.minX - screenFrame.minX
        let localTopFromBottom = (screenRect.maxY - screenFrame.minY)
        let topDownY = screenFrame.height - localTopFromBottom

        let cropX = max(0, min(iw - 1, floor(localX * scaleX)))
        let cropY = max(0, min(ih - 1, floor(topDownY * scaleY)))
        let cropW = max(1, min(iw - cropX, round(screenRect.width * scaleX)))
        let cropH = max(1, min(ih - cropY, round(screenRect.height * scaleY)))

        let pixelRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        return fullImage.cropping(to: pixelRect) ?? fullImage
    }

    /// Converts a bottom-left AppKit global `screenRect` into top-left display-local points for `SCStreamConfiguration.sourceRect`.
    static func displayLocalTopLeftRect(for screenRect: CGRect, in screenFrame: CGRect) -> CGRect {
        let clamped = screenRect.intersection(screenFrame)
        guard !clamped.isNull, clamped.width >= 1, clamped.height >= 1 else {
            return CGRect(x: 0, y: 0, width: max(1, screenFrame.width), height: max(1, screenFrame.height))
        }
        let localX = max(0, clamped.minX - screenFrame.minX)
        let localTopFromBottom = clamped.maxY - screenFrame.minY
        let topDownY = max(0, screenFrame.height - localTopFromBottom)
        let maxW = max(1, screenFrame.width - localX)
        let maxH = max(1, screenFrame.height - topDownY)
        return CGRect(
            x: localX,
            y: topDownY,
            width: max(1, min(maxW, clamped.width)),
            height: max(1, min(maxH, clamped.height))
        )
    }

    private struct SingleCaptureRequest: @unchecked Sendable {
        let filter: SCContentFilter
        let frameSize: CGSize
        let scaleFactor: CGFloat
        var sourceRect: CGRect? = nil
    }

    private static func captureSingle(_ request: SingleCaptureRequest) async throws -> CGImage {
        let config = SCStreamConfiguration()
        if let src = request.sourceRect {
            config.sourceRect = src
            config.width = max(1, Int(round(src.width * request.scaleFactor)))
            config.height = max(1, Int(round(src.height * request.scaleFactor)))
        } else {
            config.width = max(1, Int(round(request.frameSize.width * request.scaleFactor)))
            config.height = max(1, Int(round(request.frameSize.height * request.scaleFactor)))
        }
        config.scalesToFit = false
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.captureResolution = .best

        do {
            return try await SCScreenshotManager.captureImage(contentFilter: request.filter, configuration: config)
        } catch {
            if !CGPreflightScreenCaptureAccess() {
                throw CaptureError.permissionDenied
            }
            throw CaptureError.captureFailed(error.localizedDescription)
        }
    }
}
