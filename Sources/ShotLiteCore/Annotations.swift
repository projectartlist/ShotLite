import CoreGraphics
import Foundation

public enum AnnotationTool: String, CaseIterable, Sendable, Equatable {
    case select
    case rectangle
    case oval
    case arrow
    case curvedArrow
    case line
    case pen
    case highlighter
    case step
    case spotlight
    case blur
    case mosaic
    case text
}

public struct AnnotationColor: Equatable, Sendable {
    public let r: CGFloat
    public let g: CGFloat
    public let b: CGFloat
    public let a: CGFloat

    public init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    public func withAlpha(_ alpha: CGFloat) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    public static let red    = AnnotationColor(r: 1.00, g: 0.23, b: 0.19)
    public static let orange = AnnotationColor(r: 1.00, g: 0.58, b: 0.00)
    public static let yellow = AnnotationColor(r: 1.00, g: 0.84, b: 0.04)
    public static let green  = AnnotationColor(r: 0.20, g: 0.78, b: 0.35)
    public static let blue   = AnnotationColor(r: 0.04, g: 0.52, b: 1.00)
    public static let pink   = AnnotationColor(r: 1.00, g: 0.22, b: 0.55)
    public static let white  = AnnotationColor(r: 1.00, g: 1.00, b: 1.00)
    public static let black  = AnnotationColor(r: 0.10, g: 0.10, b: 0.12)

    public static let palette: [AnnotationColor] = [
        .red, .orange, .yellow, .green, .blue, .pink, .white, .black
    ]
}

public enum StrokeSize: Int, CaseIterable, Sendable, Equatable {
    case small = 0
    case medium = 1
    case large = 2

    public var lineWidth: CGFloat {
        switch self {
        case .small:  return 2.0
        case .medium: return 3.5
        case .large:  return 6.0
        }
    }

    public var highlighterWidth: CGFloat {
        switch self {
        case .small:  return 14.0
        case .medium: return 22.0
        case .large:  return 32.0
        }
    }

    public var stepRadius: CGFloat {
        switch self {
        case .small:  return 12.0
        case .medium: return 15.0
        case .large:  return 19.0
        }
    }

    public var fontSize: CGFloat {
        switch self {
        case .small:  return 15.0
        case .medium: return 20.0
        case .large:  return 28.0
        }
    }

    public var mosaicBlockSize: CGFloat {
        switch self {
        case .small:  return 8.0
        case .medium: return 14.0
        case .large:  return 22.0
        }
    }

    public var blurRadius: CGFloat {
        switch self {
        case .small:  return 8.0
        case .medium: return 14.0
        case .large:  return 24.0
        }
    }
}

public enum AnnotationItem: Equatable, Sendable {
    case rectangle(rect: CGRect, color: AnnotationColor, lineWidth: CGFloat)
    case oval(rect: CGRect, color: AnnotationColor, lineWidth: CGFloat)
    case line(start: CGPoint, end: CGPoint, color: AnnotationColor, lineWidth: CGFloat)
    case arrow(start: CGPoint, end: CGPoint, color: AnnotationColor, lineWidth: CGFloat)
    case curvedArrow(start: CGPoint, control: CGPoint, end: CGPoint, color: AnnotationColor, lineWidth: CGFloat)
    case pen(points: [CGPoint], color: AnnotationColor, lineWidth: CGFloat)
    case highlighter(points: [CGPoint], color: AnnotationColor, lineWidth: CGFloat)
    case step(center: CGPoint, number: Int, color: AnnotationColor, radius: CGFloat)
    case spotlight(rect: CGRect)
    case blur(rect: CGRect, radius: CGFloat)
    case mosaic(rect: CGRect, blockSize: CGFloat)
    case text(origin: CGPoint, content: String, color: AnnotationColor, fontSize: CGFloat)
}

/// Pure undo/redo stack for annotations (value-type, zero retain cycles).
public struct AnnotationHistory: Sendable, Equatable {
    public private(set) var items: [AnnotationItem] = []
    private var redoStack: [AnnotationItem] = []

    public init() {}

    public var canUndo: Bool { !items.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// Computes the next sequential numbered step badge (`1`, `2`, `3`...).
    /// Automatically reuses undone step numbers seamlessly.
    public var nextStepNumber: Int {
        var maxNum = 0
        for item in items {
            if case .step(_, let num, _, _) = item, num > maxNum {
                maxNum = num
            }
        }
        return maxNum + 1
    }

    public mutating func append(_ item: AnnotationItem) {
        items.append(item)
        redoStack.removeAll(keepingCapacity: false)
    }

    @discardableResult
    public mutating func undo() -> AnnotationItem? {
        guard let last = items.popLast() else { return nil }
        redoStack.append(last)
        return last
    }

    @discardableResult
    public mutating func redo() -> AnnotationItem? {
        guard let restored = redoStack.popLast() else { return nil }
        items.append(restored)
        return restored
    }

    public mutating func clear() {
        items.removeAll(keepingCapacity: false)
        redoStack.removeAll(keepingCapacity: false)
    }
}

public enum AnnotationGeometry {
    /// Snaps `end` to the nearest 45-degree angle from `start` (used when Shift is held on Line/Arrow).
    public static func snappedLineEnd(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0.001 else { return end }
        let angle = atan2(dy, dx)
        let snapped = (angle / (.pi / 4.0)).rounded() * (.pi / 4.0)
        return CGPoint(x: start.x + cos(snapped) * length, y: start.y + sin(snapped) * length)
    }

    /// Constrains a rectangle to a 1:1 square anchored at `start` (used when Shift is held on Rect/Oval).
    public static func constrainedSquare(from start: CGPoint, to end: CGPoint, clampedTo bounds: CGRect) -> CGRect {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let side = max(abs(dx), abs(dy))
        let target = CGPoint(
            x: start.x + (dx >= 0 ? side : -side),
            y: start.y + (dy >= 0 ? side : -side)
        )
        return SelectionGeometry.normalizedRect(from: start, to: target, clampedTo: bounds)
    }

    /// Computes a graceful quadratic Bezier control point perpendicular to the line `start -> end`.
    /// Passing a negative `curvature` bows the curve to the opposite side (e.g. when Option is held).
    public static func curvedArrowControlPoint(
        start: CGPoint,
        end: CGPoint,
        curvature: CGFloat = 0.24
    ) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else {
            return CGPoint(x: (start.x + end.x) * 0.5, y: (start.y + end.y) * 0.5)
        }
        let midX = (start.x + end.x) * 0.5
        let midY = (start.y + end.y) * 0.5
        let nx = -dy / length
        let ny = dx / length
        let offset = min(96.0, length * curvature)
        return CGPoint(x: midX + nx * offset, y: midY + ny * offset)
    }

    /// Computes crisp triangular arrowhead vertices and shortened shaft endpoint.
    public static func arrowGeometry(
        start: CGPoint,
        end: CGPoint,
        lineWidth: CGFloat
    ) -> (shaftEnd: CGPoint, headTip: CGPoint, leftWing: CGPoint, rightWing: CGPoint)? {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length >= 2.0 else { return nil }

        let ux = dx / length
        let uy = dy / length
        let headLength = min(length * 0.55, max(13.0, lineWidth * 4.4))
        let headHalfWidth = headLength * 0.44

        let baseX = end.x - ux * headLength
        let baseY = end.y - uy * headLength
        let shaftEnd = CGPoint(
            x: end.x - ux * (headLength * 0.72),
            y: end.y - uy * (headLength * 0.72)
        )

        // Perpendicular unit vector (-uy, ux)
        let leftWing = CGPoint(x: baseX - uy * headHalfWidth, y: baseY + ux * headHalfWidth)
        let rightWing = CGPoint(x: baseX + uy * headHalfWidth, y: baseY - ux * headHalfWidth)
        return (shaftEnd, end, leftWing, rightWing)
    }

    /// Computes arrowhead aligned to the end tangent of a quadratic Bezier curve (`control -> end`).
    public static func curvedArrowHead(
        start: CGPoint,
        control: CGPoint,
        end: CGPoint,
        lineWidth: CGFloat
    ) -> (shaftEnd: CGPoint, headTip: CGPoint, leftWing: CGPoint, rightWing: CGPoint)? {
        // Tangent at t=1 is 2*(end - control); fall back to (end - start) if degenerate.
        var dx = end.x - control.x
        var dy = end.y - control.y
        if hypot(dx, dy) < 1.0 {
            dx = end.x - start.x
            dy = end.y - start.y
        }
        let tangentLen = hypot(dx, dy)
        let chordLen = hypot(end.x - start.x, end.y - start.y)
        guard tangentLen >= 1.0, chordLen >= 4.0 else { return nil }

        let ux = dx / tangentLen
        let uy = dy / tangentLen
        let headLength = min(chordLen * 0.45, max(14.0, lineWidth * 4.5))
        let headHalfWidth = headLength * 0.44

        let baseX = end.x - ux * headLength
        let baseY = end.y - uy * headLength
        let shaftEnd = CGPoint(
            x: end.x - ux * (headLength * 0.68),
            y: end.y - uy * (headLength * 0.68)
        )

        let leftWing = CGPoint(x: baseX - uy * headHalfWidth, y: baseY + ux * headHalfWidth)
        let rightWing = CGPoint(x: baseX + uy * headHalfWidth, y: baseY - ux * headHalfWidth)
        return (shaftEnd, end, leftWing, rightWing)
    }
}
