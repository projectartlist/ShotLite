import AppKit
import CoreGraphics
import Foundation

/// Lightweight snapshot of a visible macOS desktop window in a specific display's AppKit `SelectionView` coordinates.
struct DetectedWindow: Sendable, Equatable {
    let windowID: CGWindowID
    let ownerName: String
    let title: String
    /// Window rectangle in the owning `SelectionView`'s local bottom-left AppKit coordinate space.
    let localRect: CGRect
    /// Pixel dimensions of the window on that display.
    let pixelSize: CGSize

    var displayLabel: String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty || cleanTitle == ownerName {
            return ownerName
        }
        let truncated = cleanTitle.count > 34 ? String(cleanTitle.prefix(33)) + "…" : cleanTitle
        return "\(ownerName) — \(truncated)"
    }
}

/// Zero-dependency window hit-test snapshot powered by CoreGraphics `CGWindowListCopyWindowInfo`.
/// Captures visible app windows right before the overlay appears, leaving 0 KB persistent RAM when idle.
@MainActor
enum WindowDetector {
    private static let ignoredOwners: Set<String> = [
        "Window Server",
        "Dock",
        "SystemUIServer",
        "Control Center",
        "Notification Center",
        "Spotlight",
        "Wallpaper",
        "ScreenSaverEngine",
        "ShotLite",
    ]

    /// Snapshots all visible top-level desktop windows mapped into each screen's local `SelectionView` space,
    /// preserving exact front-to-back z-order.
    static func captureWindows(for screens: [NSScreen]) -> [CGDirectDisplayID: [DetectedWindow]] {
        var result: [CGDirectDisplayID: [DetectedWindow]] = [:]
        guard !screens.isEmpty else { return result }

        // CoreGraphics global desktop coordinates originate at top-left of the primary display
        // (display with AppKit origin == (0, 0), or screens.first as fallback).
        let primaryScreen = screens.first(where: { $0.frame.origin == .zero }) ?? screens[0]
        let primaryHeight = primaryScreen.frame.height
        let ownPID = ProcessInfo.processInfo.processIdentifier

        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return result
        }

        let indexedScreens: [(CGDirectDisplayID, NSScreen)] = screens.compactMap { scr in
            guard let id = scr.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                return nil
            }
            result[id] = []
            return (id, scr)
        }

        for info in rawList {
            // Standard application windows live on layer 0
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha < 0.05 { continue }
            if let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == ownPID { continue }

            let owner = (info[kCGWindowOwnerName as String] as? String) ?? ""
            guard !owner.isEmpty, !ignoredOwners.contains(owner) else { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict),
                  cgRect.width >= 48,
                  cgRect.height >= 36 else {
                continue
            }

            let windowID = (info[kCGWindowNumber as String] as? CGWindowID) ?? 0
            let title = (info[kCGWindowName as String] as? String) ?? ""

            // Convert CG global top-left rect -> AppKit global bottom-left rect
            let appKitGlobalRect = CGRect(
                x: cgRect.origin.x,
                y: primaryHeight - (cgRect.origin.y + cgRect.height),
                width: cgRect.width,
                height: cgRect.height
            )

            for (displayID, screen) in indexedScreens {
                let clipped = appKitGlobalRect.intersection(screen.frame)
                guard !clipped.isNull, clipped.width >= 48, clipped.height >= 36 else { continue }

                let localRect = CGRect(
                    x: floor(clipped.minX - screen.frame.minX),
                    y: floor(clipped.minY - screen.frame.minY),
                    width: floor(clipped.width),
                    height: floor(clipped.height)
                )
                let scale = max(1.0, screen.backingScaleFactor)
                let pxSize = CGSize(
                    width: (localRect.width * scale).rounded(),
                    height: (localRect.height * scale).rounded()
                )
                result[displayID, default: []].append(
                    DetectedWindow(
                        windowID: windowID,
                        ownerName: owner,
                        title: title,
                        localRect: localRect,
                        pixelSize: pxSize
                    )
                )
            }
        }

        return result
    }

    /// Returns the topmost visible window under `localPoint`, if any.
    static func window(at localPoint: CGPoint, in windows: [DetectedWindow]) -> DetectedWindow? {
        for win in windows {
            if win.localRect.contains(localPoint) {
                return win
            }
        }
        return nil
    }
}
