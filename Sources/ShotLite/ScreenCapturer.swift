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
    @MainActor private static var cachedDisplaysByID: [CGDirectDisplayID: SCDisplay]?
    @MainActor private static var cachedExcludedApps: [SCRunningApplication] = []
    @MainActor private static var didInstallScreenObserver = false
    @MainActor private static var cacheEvictionTask: Task<Void, Never>?

    @MainActor
    static func invalidateDisplayCache() {
        cacheEvictionTask?.cancel()
        cacheEvictionTask = nil
        cachedDisplaysByID = nil
        cachedExcludedApps.removeAll(keepingCapacity: false)
    }

    /// Automatically sheds cached `SCDisplay` / `SCRunningApplication` XPC wrappers after 20s of inactivity
    /// so long-running idle RAM settles back to bedrock.
    @MainActor
    static func scheduleIdleCacheEviction(afterSeconds delay: TimeInterval = 20.0) {
        cacheEvictionTask?.cancel()
        let nanos = UInt64(max(0.0, delay) * 1_000_000_000.0)
        cacheEvictionTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            cacheEvictionTask = nil
            invalidateDisplayCache()
            MemoryStats.reclaimUnusedMemory()
        }
    }

    /// Pre-warms `SCShareableContent` display descriptors when Screen Recording permission is already granted,
    /// eliminating 40–95 ms cross-process IPC latency on the user's first capture hotkey press.
    @MainActor
    static func prewarm() {
        installScreenObserverIfNeeded()
        guard CGPreflightScreenCaptureAccess() else { return }
        Task { @MainActor in
            _ = try? await resolveDisplaysAndExclusions(forceRefresh: false)
        }
    }

    @MainActor
    private static func installScreenObserverIfNeeded() {
        guard !didInstallScreenObserver else { return }
        didInstallScreenObserver = true

        let handleInvalidation: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated {
                invalidateDisplayCache()
                MemoryStats.reclaimUnusedMemory()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main,
            using: handleInvalidation
        )

        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.didWakeNotification,
        ] {
            wsCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main,
                using: handleInvalidation
            )
        }
    }

    @MainActor
    private static func resolveDisplaysAndExclusions(
        forceRefresh: Bool
    ) async throws -> (displaysByID: [CGDirectDisplayID: SCDisplay], excludedApps: [SCRunningApplication], fromCache: Bool) {
        installScreenObserverIfNeeded()

        if !forceRefresh, let cached = cachedDisplaysByID {
            let activeIDs = NSScreen.screens.compactMap { displayID(for: $0) }
            if !activeIDs.isEmpty && activeIDs.allSatisfy({ cached[$0] != nil }) {
                return (cached, cachedExcludedApps, true)
            }
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            invalidateDisplayCache()
            if !CGPreflightScreenCaptureAccess() {
                throw CaptureError.permissionDenied
            }
            throw CaptureError.captureFailed(error.localizedDescription)
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excluded = content.applications.filter { $0.processID == ownPID }
        let byID = Dictionary(uniqueKeysWithValues: content.displays.map { ($0.displayID, $0) })
        cachedDisplaysByID = byID
        cachedExcludedApps = excluded
        scheduleIdleCacheEviction()
        return (byID, excluded, false)
    }

    @MainActor
    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(num.uint32Value)
    }

    @MainActor
    static func preferredColorSpaceName(for screen: NSScreen) -> CFString {
        if let name = screen.colorSpace?.cgColorSpace?.name {
            return name
        }
        return CGColorSpace.displayP3
    }

    @MainActor
    static func screenUnderCursor() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Captures crisp wide-gamut Retina snapshots for all currently connected displays via ScreenCaptureKit.
    /// Uses warm `SCDisplay` descriptors with automatic cache-refresh retry on topology changes.
    @MainActor
    static func captureAllDisplays() async throws -> [CapturedDisplay] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            throw CaptureError.noDisplayFound
        }

        let resolved = try await resolveDisplaysAndExclusions(forceRefresh: false)
        do {
            return try await performCaptureAll(
                screens: screens,
                displaysByID: resolved.displaysByID,
                excludedApps: resolved.excludedApps
            )
        } catch {
            guard resolved.fromCache else { throw error }
            let fresh = try await resolveDisplaysAndExclusions(forceRefresh: true)
            return try await performCaptureAll(
                screens: screens,
                displaysByID: fresh.displaysByID,
                excludedApps: fresh.excludedApps
            )
        }
    }

    @MainActor
    private static func performCaptureAll(
        screens: [NSScreen],
        displaysByID: [CGDirectDisplayID: SCDisplay],
        excludedApps: [SCRunningApplication]
    ) async throws -> [CapturedDisplay] {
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
                scaleFactor: screen.backingScaleFactor,
                colorSpaceName: preferredColorSpaceName(for: screen)
            )
            targets.append((idx, id, req))
        }

        guard !targets.isEmpty else {
            throw CaptureError.noDisplayFound
        }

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

        let csName = preferredColorSpaceName(for: screen)
        let resolved = try await resolveDisplaysAndExclusions(forceRefresh: false)

        if let scDisplay = resolved.displaysByID[targetID] {
            let filter = SCContentFilter(
                display: scDisplay,
                excludingApplications: resolved.excludedApps,
                exceptingWindows: []
            )
            let req = SingleCaptureRequest(
                filter: filter,
                frameSize: screen.frame.size,
                scaleFactor: screen.backingScaleFactor,
                colorSpaceName: csName
            )
            if let img = try? await captureSingle(req) {
                return CapturedDisplay(screen: screen, displayID: targetID, image: img)
            }
            if !resolved.fromCache {
                let image = try await captureSingle(req)
                return CapturedDisplay(screen: screen, displayID: targetID, image: image)
            }
        }

        let fresh = try await resolveDisplaysAndExclusions(forceRefresh: true)
        guard let scDisplay = fresh.displaysByID[targetID] else {
            throw CaptureError.noDisplayFound
        }
        let filter = SCContentFilter(
            display: scDisplay,
            excludingApplications: fresh.excludedApps,
            exceptingWindows: []
        )
        let req = SingleCaptureRequest(
            filter: filter,
            frameSize: screen.frame.size,
            scaleFactor: screen.backingScaleFactor,
            colorSpaceName: csName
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
        let displayID: CGDirectDisplayID
        let filter: SCContentFilter
        let screenFrame: CGRect
        let scaleFactor: CGFloat
        let colorSpaceName: CFString

        fileprivate init(
            displayID: CGDirectDisplayID,
            filter: SCContentFilter,
            screenFrame: CGRect,
            scaleFactor: CGFloat,
            colorSpaceName: CFString
        ) {
            self.displayID = displayID
            self.filter = filter
            self.screenFrame = screenFrame
            self.scaleFactor = scaleFactor
            self.colorSpaceName = colorSpaceName
        }

        func captureCropped(screenRect: CGRect) async throws -> CGImage {
            let localTopLeft = ScreenCapturer.displayLocalTopLeftRect(for: screenRect, in: screenFrame)
            let croppedReq = SingleCaptureRequest(
                filter: filter,
                frameSize: screenFrame.size,
                scaleFactor: scaleFactor,
                colorSpaceName: colorSpaceName,
                sourceRect: localTopLeft
            )
            if let directCrop = try? await ScreenCapturer.captureSingle(croppedReq) {
                return directCrop
            }
            let fullReq = SingleCaptureRequest(
                filter: filter,
                frameSize: screenFrame.size,
                scaleFactor: scaleFactor,
                colorSpaceName: colorSpaceName,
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
        let resolved = try await resolveDisplaysAndExclusions(forceRefresh: false)
        let scDisplay: SCDisplay
        let excludedApps: [SCRunningApplication]
        if let hit = resolved.displaysByID[targetID] {
            scDisplay = hit
            excludedApps = resolved.excludedApps
        } else {
            let fresh = try await resolveDisplaysAndExclusions(forceRefresh: true)
            guard let freshHit = fresh.displaysByID[targetID] else {
                throw CaptureError.noDisplayFound
            }
            scDisplay = freshHit
            excludedApps = fresh.excludedApps
        }

        let filter = SCContentFilter(
            display: scDisplay,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )
        return DisplayCaptureSession(
            displayID: targetID,
            filter: filter,
            screenFrame: screen.frame,
            scaleFactor: screen.backingScaleFactor,
            colorSpaceName: preferredColorSpaceName(for: screen)
        )
    }

    /// Crops a bottom-left AppKit screen rect out of a top-left Retina display CGImage,
    /// detaching into a compact buffer so 20–60 MB fullscreen buffers are never pinned in RAM.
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
        return ImageEncoder.materializeCompactCrop(fullImage, rect: pixelRect)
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
        let colorSpaceName: CFString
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
        config.colorSpaceName = request.colorSpaceName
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
