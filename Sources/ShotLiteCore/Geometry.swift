import CoreGraphics
import Foundation

public enum ResizeHandle: CaseIterable, Sendable, Equatable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left
}

public enum SelectionGeometry {
    /// Normalizes a rectangle defined by two drag points and clamps it inside `bounds`.
    public static func normalizedRect(from start: CGPoint, to end: CGPoint, clampedTo bounds: CGRect) -> CGRect {
        let minX = min(start.x, end.x)
        let maxX = max(start.x, end.x)
        let minY = min(start.y, end.y)
        let maxY = max(start.y, end.y)
        let raw = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        return clampRect(raw, to: bounds)
    }

    /// Clamps a rectangle so it lies strictly inside `bounds`.
    public static func clampRect(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        let std = rect.standardized
        let x1 = max(bounds.minX, min(bounds.maxX, std.minX))
        let y1 = max(bounds.minY, min(bounds.maxY, std.minY))
        let x2 = max(bounds.minX, min(bounds.maxX, std.maxX))
        let y2 = max(bounds.minY, min(bounds.maxY, std.maxY))
        return CGRect(x: x1, y: y1, width: max(0, x2 - x1), height: max(0, y2 - y1))
    }

    /// Moves a rectangle by `(dx, dy)` while keeping its size intact and clamped within `bounds`.
    public static func movedRect(_ rect: CGRect, dx: CGFloat, dy: CGFloat, within bounds: CGRect) -> CGRect {
        let maxOriginX = max(bounds.minX, bounds.maxX - rect.width)
        let maxOriginY = max(bounds.minY, bounds.maxY - rect.height)
        let nx = max(bounds.minX, min(maxOriginX, rect.origin.x + dx))
        let ny = max(bounds.minY, min(maxOriginY, rect.origin.y + dy))
        return CGRect(x: nx, y: ny, width: rect.width, height: rect.height)
    }

    /// Returns center points for the 8 resize handles in AppKit (unflipped: bottom-left origin) coordinates.
    public static func handlePoint(_ handle: ResizeHandle, for rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft:     return CGPoint(x: rect.minX, y: rect.maxY)
        case .top:         return CGPoint(x: rect.midX, y: rect.maxY)
        case .topRight:    return CGPoint(x: rect.maxX, y: rect.maxY)
        case .right:       return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottom:      return CGPoint(x: rect.midX, y: rect.minY)
        case .bottomLeft:  return CGPoint(x: rect.minX, y: rect.minY)
        case .left:        return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    /// Hit-tests which resize handle (if any) is near `point`.
    public static func hitTestHandle(at point: CGPoint, for rect: CGRect, tolerance: CGFloat = 8) -> ResizeHandle? {
        for handle in ResizeHandle.allCases {
            let hp = handlePoint(handle, for: rect)
            if abs(point.x - hp.x) <= tolerance && abs(point.y - hp.y) <= tolerance {
                return handle
            }
        }
        return nil
    }

    /// Resizes `original` by dragging `handle` to `point` (unflipped AppKit coordinates), enforcing minimum size.
    public static func resizedRect(
        original: CGRect,
        handle: ResizeHandle,
        to point: CGPoint,
        within bounds: CGRect,
        minSize: CGFloat = 8
    ) -> CGRect {
        let px = max(bounds.minX, min(bounds.maxX, point.x))
        let py = max(bounds.minY, min(bounds.maxY, point.y))

        var minX = original.minX
        var maxX = original.maxX
        var minY = original.minY
        var maxY = original.maxY

        switch handle {
        case .left, .topLeft, .bottomLeft:
            minX = min(px, maxX - minSize)
        case .right, .topRight, .bottomRight:
            maxX = max(px, minX + minSize)
        case .top, .bottom:
            break
        }

        switch handle {
        case .top, .topLeft, .topRight:
            maxY = max(py, minY + minSize)
        case .bottom, .bottomLeft, .bottomRight:
            minY = min(py, maxY - minSize)
        case .left, .right:
            break
        }

        return CGRect(x: minX, y: minY, width: max(minSize, maxX - minX), height: max(minSize, maxY - minY))
    }

    /// Converts an AppKit (bottom-left origin, points) selection rectangle into CoreGraphics
    /// `CGImage.cropping(to:)` (top-left origin, integer pixels) coordinates.
    public static func cgImageCropRect(
        appKitRect: CGRect,
        viewSize: CGSize,
        imagePixelWidth: Int,
        imagePixelHeight: Int
    ) -> CGRect? {
        guard viewSize.width > 0, viewSize.height > 0, imagePixelWidth > 0, imagePixelHeight > 0 else {
            return nil
        }

        let clamped = clampRect(appKitRect, to: CGRect(origin: .zero, size: viewSize))
        guard clamped.width >= 1, clamped.height >= 1 else {
            return nil
        }

        let scaleX = CGFloat(imagePixelWidth) / viewSize.width
        let scaleY = CGFloat(imagePixelHeight) / viewSize.height

        let px = Int(floor(clamped.minX * scaleX))
        let py = Int(floor((viewSize.height - clamped.maxY) * scaleY))
        let pw = max(1, Int(round(clamped.width * scaleX)))
        let ph = max(1, Int(round(clamped.height * scaleY)))

        let safeX = max(0, min(imagePixelWidth - 1, px))
        let safeY = max(0, min(imagePixelHeight - 1, py))
        let safeW = max(1, min(imagePixelWidth - safeX, pw))
        let safeH = max(1, min(imagePixelHeight - safeY, ph))

        return CGRect(x: safeX, y: safeY, width: safeW, height: safeH)
    }

    /// Places a floating toolbar below the selection (right-aligned), flipping above or inside if near screen edges.
    public static func toolbarFrame(
        size: CGSize,
        for selection: CGRect,
        within bounds: CGRect,
        gap: CGFloat = 10,
        margin: CGFloat = 12
    ) -> CGRect {
        var x = selection.maxX - size.width
        x = max(bounds.minX + margin, min(bounds.maxX - margin - size.width, x))

        let belowY = selection.minY - gap - size.height
        let aboveY = selection.maxY + gap

        let y: CGFloat
        if belowY >= bounds.minY + margin {
            y = belowY
        } else if aboveY + size.height <= bounds.maxY - margin {
            y = aboveY
        } else {
            // Selection fills vertically: dock cleanly inside bottom-right of selection.
            y = max(bounds.minY + margin, selection.minY + margin)
            x = max(bounds.minX + margin, min(selection.maxX - margin - size.width, bounds.maxX - margin - size.width))
        }

        return CGRect(x: floor(x), y: floor(y), width: size.width, height: size.height)
    }

    /// Result of magnetic snap evaluation (Figma-style center & edge guides).
    public struct SnapResult: Equatable, Sendable {
        public let rect: CGRect
        public let verticalGuideX: CGFloat?
        public let horizontalGuideY: CGFloat?

        public init(rect: CGRect, verticalGuideX: CGFloat? = nil, horizontalGuideY: CGFloat? = nil) {
            self.rect = rect
            self.verticalGuideX = verticalGuideX
            self.horizontalGuideY = horizontalGuideY
        }
    }

    /// Gently snaps a moving selection rect to horizontal/vertical screen centers or safe edges.
    public static func snapMovedRect(
        _ rect: CGRect,
        within bounds: CGRect,
        threshold: CGFloat = 7.0
    ) -> SnapResult {
        var x = rect.origin.x
        var y = rect.origin.y
        var guideX: CGFloat?
        var guideY: CGFloat?

        // Horizontal center snap
        let centerDX = bounds.midX - (x + rect.width * 0.5)
        if abs(centerDX) <= threshold {
            x += centerDX
            guideX = bounds.midX
        } else if abs(x - bounds.minX) <= threshold {
            x = bounds.minX
            guideX = bounds.minX + 0.5
        } else if abs((x + rect.width) - bounds.maxX) <= threshold {
            x = bounds.maxX - rect.width
            guideX = bounds.maxX - 0.5
        }

        // Vertical center snap
        let centerDY = bounds.midY - (y + rect.height * 0.5)
        if abs(centerDY) <= threshold {
            y += centerDY
            guideY = bounds.midY
        } else if abs(y - bounds.minY) <= threshold {
            y = bounds.minY
            guideY = bounds.minY + 0.5
        } else if abs((y + rect.height) - bounds.maxY) <= threshold {
            y = bounds.maxY - rect.height
            guideY = bounds.maxY - 0.5
        }

        let clamped = clampRect(CGRect(x: x, y: y, width: rect.width, height: rect.height), to: bounds)
        return SnapResult(rect: clamped, verticalGuideX: guideX, horizontalGuideY: guideY)
    }
}
