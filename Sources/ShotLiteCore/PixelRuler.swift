import CoreGraphics
import Foundation

/// Edge-to-edge measurement computed directly from the zero-copy `FastPixelSampler` buffer.
public struct RulerMeasurement: Sendable, Equatable {
    /// Cursor position in top-left image pixel coordinates.
    public let cursorX: Int
    public let cursorY: Int
    /// Detected horizontal bounds `[leftX, rightX]` in top-left pixel coordinates.
    public let leftX: Int
    public let rightX: Int
    /// Detected vertical bounds `[topY, bottomY]` in top-left pixel coordinates.
    public let topY: Int
    public let bottomY: Int
    /// Display scale factor used to convert raw pixels into logical points (`pt`).
    public let scaleFactor: CGFloat

    public init(
        cursorX: Int,
        cursorY: Int,
        leftX: Int,
        rightX: Int,
        topY: Int,
        bottomY: Int,
        scaleFactor: CGFloat
    ) {
        self.cursorX = cursorX
        self.cursorY = cursorY
        self.leftX = leftX
        self.rightX = rightX
        self.topY = topY
        self.bottomY = bottomY
        self.scaleFactor = max(1.0, scaleFactor)
    }

    public var widthPx: Int { max(1, rightX - leftX + 1) }
    public var heightPx: Int { max(1, bottomY - topY + 1) }
    public var widthPt: Int { max(1, Int((CGFloat(widthPx) / scaleFactor).rounded())) }
    public var heightPt: Int { max(1, Int((CGFloat(heightPx) / scaleFactor).rounded())) }
}

/// Ultra-fast (< 0.05 ms) 4-directional edge detector for live Screen Ruler measurements.
/// Casts horizontal and vertical rays across `FastPixelSampler` with zero heap allocations.
public enum PixelRuler {
    public static func measure(
        in sampler: FastPixelSampler,
        pixelX: Int,
        pixelY: Int,
        scaleFactor: CGFloat = 2.0,
        seedThreshold: Int = 28,
        stepThreshold: Int = 22
    ) -> RulerMeasurement? {
        guard sampler.width > 0, sampler.height > 0 else { return nil }
        let cx = max(0, min(sampler.width - 1, pixelX))
        let cy = max(0, min(sampler.height - 1, pixelY))
        guard let seed = sampler.sampleColor(pixelX: cx, pixelY: cy) else { return nil }

        let sr = Int(seed.r)
        let sg = Int(seed.g)
        let sb = Int(seed.b)

        // Scan Left
        var leftX = cx
        var prevR = sr, prevG = sg, prevB = sb
        if cx > 0 {
            for x in stride(from: cx - 1, through: 0, by: -1) {
                guard let c = sampler.sampleColor(pixelX: x, pixelY: cy) else { break }
                let r = Int(c.r), g = Int(c.g), b = Int(c.b)
                let seedDiff = abs(r - sr) + abs(g - sg) + abs(b - sb)
                let stepDiff = abs(r - prevR) + abs(g - prevG) + abs(b - prevB)
                if seedDiff >= seedThreshold || stepDiff >= stepThreshold {
                    break
                }
                leftX = x
                prevR = r; prevG = g; prevB = b
            }
        }

        // Scan Right
        var rightX = cx
        prevR = sr; prevG = sg; prevB = sb
        if cx + 1 < sampler.width {
            for x in (cx + 1)..<sampler.width {
                guard let c = sampler.sampleColor(pixelX: x, pixelY: cy) else { break }
                let r = Int(c.r), g = Int(c.g), b = Int(c.b)
                let seedDiff = abs(r - sr) + abs(g - sg) + abs(b - sb)
                let stepDiff = abs(r - prevR) + abs(g - prevG) + abs(b - prevB)
                if seedDiff >= seedThreshold || stepDiff >= stepThreshold {
                    break
                }
                rightX = x
                prevR = r; prevG = g; prevB = b
            }
        }

        // Scan Up (smaller Y in top-left image coords)
        var topY = cy
        prevR = sr; prevG = sg; prevB = sb
        if cy > 0 {
            for y in stride(from: cy - 1, through: 0, by: -1) {
                guard let c = sampler.sampleColor(pixelX: cx, pixelY: y) else { break }
                let r = Int(c.r), g = Int(c.g), b = Int(c.b)
                let seedDiff = abs(r - sr) + abs(g - sg) + abs(b - sb)
                let stepDiff = abs(r - prevR) + abs(g - prevG) + abs(b - prevB)
                if seedDiff >= seedThreshold || stepDiff >= stepThreshold {
                    break
                }
                topY = y
                prevR = r; prevG = g; prevB = b
            }
        }

        // Scan Down (larger Y in top-left image coords)
        var bottomY = cy
        prevR = sr; prevG = sg; prevB = sb
        if cy + 1 < sampler.height {
            for y in (cy + 1)..<sampler.height {
                guard let c = sampler.sampleColor(pixelX: cx, pixelY: y) else { break }
                let r = Int(c.r), g = Int(c.g), b = Int(c.b)
                let seedDiff = abs(r - sr) + abs(g - sg) + abs(b - sb)
                let stepDiff = abs(r - prevR) + abs(g - prevG) + abs(b - prevB)
                if seedDiff >= seedThreshold || stepDiff >= stepThreshold {
                    break
                }
                bottomY = y
                prevR = r; prevG = g; prevB = b
            }
        }

        return RulerMeasurement(
            cursorX: cx,
            cursorY: cy,
            leftX: leftX,
            rightX: rightX,
            topY: topY,
            bottomY: bottomY,
            scaleFactor: scaleFactor
        )
    }
}
