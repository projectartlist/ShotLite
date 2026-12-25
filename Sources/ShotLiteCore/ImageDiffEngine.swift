import CoreGraphics
import CoreText
import Foundation

public struct PixelDiffResult: @unchecked Sendable {
    public let diffImage: CGImage
    public let normalizedBeforeImage: CGImage
    public let alignedAfterImage: CGImage
    public let alignmentDX: Int
    public let alignmentDY: Int
    public let changedPixelCount: Int
    public let totalPixelCount: Int
    public let changedPercent: Double

    public init(
        diffImage: CGImage,
        normalizedBeforeImage: CGImage,
        alignedAfterImage: CGImage,
        alignmentDX: Int = 0,
        alignmentDY: Int = 0,
        changedPixelCount: Int,
        totalPixelCount: Int
    ) {
        self.diffImage = diffImage
        self.normalizedBeforeImage = normalizedBeforeImage
        self.alignedAfterImage = alignedAfterImage
        self.alignmentDX = alignmentDX
        self.alignmentDY = alignmentDY
        self.changedPixelCount = changedPixelCount
        self.totalPixelCount = totalPixelCount
        self.changedPercent = totalPixelCount > 0
            ? (Double(changedPixelCount) / Double(totalPixelCount)) * 100.0
            : 0.0
    }
}

/// Pure CoreGraphics Before/After pixel-diff engine & clean presentation card compositor.
/// Supports arbitrary 2-region comparisons (aspect-safe shared canvas + automatic ±10 px 2D alignment).
public enum ImageDiffEngine {
    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Compares two same-sized or independently selected regions pixel-by-pixel.
    /// Preserves aspect ratios when dimensions differ, auto-aligns minor hand-selection offsets (`±maxAlignmentShift` px),
    /// dims unchanged areas to calm dark graphite, and highlights changed pixels in crisp vermilion.
    public static func computeDiff(
        before: CGImage,
        after: CGImage,
        channelThreshold: Int = 14,
        autoAlign: Bool = true,
        maxAlignmentShift: Int = 10
    ) -> PixelDiffResult? {
        guard before.width > 0, before.height > 0, after.width > 0, after.height > 0 else { return nil }
        let w = max(before.width, after.width)
        let h = max(before.height, after.height)

        let beforeRGBA = extractAspectFittedRGBA(from: before, canvasWidth: w, canvasHeight: h)
        let rawAfterRGBA = extractAspectFittedRGBA(from: after, canvasWidth: w, canvasHeight: h)
        guard beforeRGBA.count == w * h * 4, rawAfterRGBA.count == w * h * 4 else { return nil }

        let (dx, dy): (Int, Int)
        if autoAlign && maxAlignmentShift > 0 && w >= 16 && h >= 16 {
            (dx, dy) = findBestTranslation(
                beforeRGBA: beforeRGBA,
                afterRGBA: rawAfterRGBA,
                width: w,
                height: h,
                maxShift: min(maxAlignmentShift, min(w, h) / 4)
            )
        } else {
            (dx, dy) = (0, 0)
        }

        let alignedAfterRGBA: [UInt8]
        if dx == 0 && dy == 0 {
            alignedAfterRGBA = rawAfterRGBA
        } else {
            alignedAfterRGBA = shiftRGBA(rawAfterRGBA, fallbackRGBA: beforeRGBA, width: w, height: h, dx: dx, dy: dy)
        }

        // Exclude shifted uncovered border pixels from diff count so hand offsets never paint false edge borders
        let validMinX = max(0, dx)
        let validMaxX = min(w, w + dx)
        let validMinY = max(0, dy)
        let validMaxY = min(h, h + dy)

        var out = [UInt8](repeating: 255, count: w * h * 4)
        var changedCount = 0
        let validTotal = max(1, (validMaxX - validMinX) * (validMaxY - validMinY))

        beforeRGBA.withUnsafeBufferPointer { bPtr in
            alignedAfterRGBA.withUnsafeBufferPointer { aPtr in
                out.withUnsafeMutableBufferPointer { oPtr in
                    for y in 0..<h {
                        let inValidY = (y >= validMinY && y < validMaxY)
                        let rowOffset = y * w
                        for x in 0..<w {
                            let idx = (rowOffset + x) * 4
                            let inValidOverlap = inValidY && (x >= validMinX && x < validMaxX)
                            if inValidOverlap {
                                let dr = abs(Int(aPtr[idx]) - Int(bPtr[idx]))
                                let dg = abs(Int(aPtr[idx + 1]) - Int(bPtr[idx + 1]))
                                let db = abs(Int(aPtr[idx + 2]) - Int(bPtr[idx + 2]))
                                let delta = max(dr, max(dg, db))

                                if delta >= channelThreshold {
                                    changedCount += 1
                                    let strength = min(255, 165 + delta)
                                    let baseLum = (Int(aPtr[idx]) * 77 + Int(aPtr[idx + 1]) * 150 + Int(aPtr[idx + 2]) * 29) >> 8
                                    oPtr[idx] = UInt8(min(255, strength))
                                    oPtr[idx + 1] = UInt8(min(255, 52 + baseLum / 6))
                                    oPtr[idx + 2] = UInt8(min(255, 44 + baseLum / 6))
                                    oPtr[idx + 3] = 255
                                    continue
                                }
                            }
                            oPtr[idx] = UInt8((Int(aPtr[idx]) * 82) >> 8)
                            oPtr[idx + 1] = UInt8((Int(aPtr[idx + 1]) * 82) >> 8)
                            oPtr[idx + 2] = UInt8((Int(aPtr[idx + 2]) * 82) >> 8)
                            oPtr[idx + 3] = 255
                        }
                    }
                }
            }
        }

        let sameBeforeSize = (before.width == w && before.height == h)
        let sameAfterSizeAndAligned = (after.width == w && after.height == h && dx == 0 && dy == 0)

        guard let diffImg = makeRGBAImage(bytes: out, width: w, height: h),
              let normBefore = sameBeforeSize ? before : makeRGBAImage(bytes: beforeRGBA, width: w, height: h),
              let alignedAfter = sameAfterSizeAndAligned ? after : makeRGBAImage(bytes: alignedAfterRGBA, width: w, height: h) else {
            return nil
        }

        return PixelDiffResult(
            diffImage: diffImg,
            normalizedBeforeImage: normBefore,
            alignedAfterImage: alignedAfter,
            alignmentDX: dx,
            alignmentDY: dy,
            changedPixelCount: changedCount,
            totalPixelCount: validTotal
        )
    }

    /// Renders a studio-clean side-by-side (or stacked for ultra-wide frames) Before / After PNG card
    /// in neutral carbon typography — ready to paste directly into GitHub PRs or X.
    public static func renderBeforeAfterCard(
        before: CGImage,
        after: CGImage,
        beforeLabel: String? = nil,
        afterLabel: String? = nil
    ) -> CGImage? {
        let bTitle = beforeLabel ?? L10n.text(en: "BEFORE", tr: "ÖNCE")
        let aTitle = afterLabel ?? L10n.text(en: "AFTER", tr: "SONRA")

        let bw = CGFloat(before.width)
        let bh = CGFloat(before.height)
        let aw = CGFloat(after.width)
        let ah = CGFloat(after.height)
        guard bw > 1, bh > 1, aw > 1, ah > 1 else { return nil }

        let targetW = max(bw, aw)
        let targetH = max(bh, ah)
        let pad = max(32.0, min(64.0, round(min(targetW, targetH) * 0.06)))
        let gap = max(24.0, round(pad * 0.6))
        let headerH = max(40.0, min(58.0, round(pad * 1.04)))
        let cornerR = max(10.0, min(18.0, round(min(targetW, targetH) * 0.02)))

        let stackVertically = (targetW / max(1, targetH)) > 2.2
        let canvasW: CGFloat
        let canvasH: CGFloat
        let beforeRect: CGRect
        let afterRect: CGRect

        if stackVertically {
            canvasW = pad * 2 + targetW
            canvasH = pad * 2 + headerH * 2 + targetH * 2 + gap
            // CGContext bottom-left origin: Before on top, After below
            afterRect = CGRect(x: pad, y: pad, width: targetW, height: targetH)
            beforeRect = CGRect(x: pad, y: pad + targetH + headerH + gap, width: targetW, height: targetH)
        } else {
            canvasW = pad * 2 + targetW * 2 + gap
            canvasH = pad * 2 + headerH + targetH
            beforeRect = CGRect(x: pad, y: pad, width: targetW, height: targetH)
            afterRect = CGRect(x: pad + targetW + gap, y: pad, width: targetW, height: targetH)
        }

        let pw = Int(ceil(canvasW))
        let ph = Int(ceil(canvasH))
        guard let ctx = CGContext(
            data: nil,
            width: pw,
            height: ph,
            bitsPerComponent: 8,
            bytesPerRow: pw * 4,
            space: sRGBSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

        // Matte neutral carbon studio background (zero AI blue/purple tint)
        let bgColors = [
            CGColor(colorSpace: sRGBSpace, components: [0.095, 0.095, 0.104, 1.0])!,
            CGColor(colorSpace: sRGBSpace, components: [0.064, 0.064, 0.072, 1.0])!,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: sRGBSpace, colors: bgColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: canvasW * 0.5, y: canvasH),
                end: CGPoint(x: canvasW * 0.5, y: 0),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        drawFramedShot(ctx: ctx, image: before, rect: beforeRect, cornerR: cornerR, label: bTitle, headerH: headerH, isAfter: false)
        drawFramedShot(ctx: ctx, image: after, rect: afterRect, cornerR: cornerR, label: aTitle, headerH: headerH, isAfter: true)

        return ctx.makeImage()
    }

    private static func drawFramedShot(
        ctx: CGContext,
        image: CGImage,
        rect: CGRect,
        cornerR: CGFloat,
        label: String,
        headerH: CGFloat,
        isAfter: Bool
    ) {
        let clipPath = CGPath(roundedRect: rect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)

        // Subtle elevation shadow
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -10),
            blur: 24,
            color: CGColor(colorSpace: sRGBSpace, components: [0, 0, 0, 0.48])!
        )
        ctx.addPath(clipPath)
        ctx.setFillColor(CGColor(colorSpace: sRGBSpace, components: [0.08, 0.08, 0.09, 1.0])!)
        ctx.fillPath()
        ctx.restoreGState()

        // Image clipped cleanly inside rounded frame (aspect-fitted so mixed-size comparisons never stretch)
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()
        let fittedRect = aspectFittedRect(imageWidth: CGFloat(image.width), imageHeight: CGFloat(image.height), in: rect)
        ctx.draw(image, in: fittedRect)
        ctx.restoreGState()

        // Razor-thin neutral hairline rim
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.setStrokeColor(CGColor(colorSpace: sRGBSpace, components: [1, 1, 1, isAfter ? 0.22 : 0.13])!)
        ctx.setLineWidth(max(1.0, rect.width * 0.0012))
        ctx.strokePath()
        ctx.restoreGState()

        // Clean label pill above top-left of each frame
        let fontSize = max(15.0, min(24.0, headerH * 0.48))
        let font = CTFontCreateWithName("SFProText-Semibold" as CFString, fontSize, nil)
        let textColor = isAfter
            ? CGColor(colorSpace: sRGBSpace, components: [0.96, 0.96, 0.98, 1.0])!
            : CGColor(colorSpace: sRGBSpace, components: [0.68, 0.68, 0.72, 1.0])!

        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: textColor,
            kCTKernAttributeName: fontSize * 0.08,
        ]
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, label as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)

        let pillPadX = fontSize * 0.75
        let pillH = max(24.0, fontSize * 1.72)
        let pillW = bounds.width + pillPadX * 2
        let pillY = rect.maxY + (headerH - pillH) * 0.5
        let pillRect = CGRect(x: rect.minX, y: pillY, width: pillW, height: pillH)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)

        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.setFillColor(CGColor(
            colorSpace: sRGBSpace,
            components: isAfter ? [0.18, 0.18, 0.20, 1.0] : [0.12, 0.12, 0.135, 1.0]
        )!)
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(CGColor(colorSpace: sRGBSpace, components: [1, 1, 1, isAfter ? 0.20 : 0.10])!)
        ctx.setLineWidth(1.0)
        ctx.strokePath()

        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(
            x: pillRect.minX + pillPadX - bounds.minX,
            y: pillRect.midY - bounds.midY
        )
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func aspectFittedRect(imageWidth: CGFloat, imageHeight: CGFloat, in container: CGRect) -> CGRect {
        guard imageWidth > 0, imageHeight > 0, container.width > 0, container.height > 0 else { return container }
        if abs(imageWidth - container.width) < 0.5 && abs(imageHeight - container.height) < 0.5 {
            return container
        }
        let scale = min(container.width / imageWidth, container.height / imageHeight)
        let drawW = round(imageWidth * scale)
        let drawH = round(imageHeight * scale)
        let drawX = container.minX + round((container.width - drawW) * 0.5)
        let drawY = container.minY + round((container.height - drawH) * 0.5)
        return CGRect(x: drawX, y: drawY, width: drawW, height: drawH)
    }

    private static func extractAspectFittedRGBA(from image: CGImage, canvasWidth: Int, canvasHeight: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: canvasWidth * canvasHeight * 4)
        guard let ctx = CGContext(
            data: &bytes,
            width: canvasWidth,
            height: canvasHeight,
            bitsPerComponent: 8,
            bytesPerRow: canvasWidth * 4,
            space: sRGBSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return []
        }
        let container = CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
        if image.width != canvasWidth || image.height != canvasHeight {
            ctx.setFillColor(CGColor(colorSpace: sRGBSpace, components: [0.078, 0.078, 0.086, 1.0])!)
            ctx.fill(container)
            ctx.interpolationQuality = .high
        } else {
            ctx.interpolationQuality = .none
        }
        let fitted = aspectFittedRect(imageWidth: CGFloat(image.width), imageHeight: CGFloat(image.height), in: container)
        ctx.draw(image, in: fitted)
        return bytes
    }

    /// Fast coarse-to-fine 2D translation search (`(dx, dy)` in `[-maxShift, +maxShift]`) on an interior sample grid.
    /// Returns `(dx, dy)` such that `alignedAfter[x, y] = rawAfter[x - dx, y - dy]` best matches `before[x, y]`.
    private static func findBestTranslation(
        beforeRGBA: [UInt8],
        afterRGBA: [UInt8],
        width: Int,
        height: Int,
        maxShift: Int
    ) -> (Int, Int) {
        let marginX = max(maxShift + 1, width / 12)
        let marginY = max(maxShift + 1, height / 12)
        let x0 = marginX
        let x1 = width - marginX
        let y0 = marginY
        let y1 = height - marginY
        guard x1 - x0 >= 8, y1 - y0 >= 8 else { return (0, 0) }

        let stepX = max(1, (x1 - x0) / 72)
        let stepY = max(1, (y1 - y0) / 72)

        func madForShift(dx: Int, dy: Int) -> Double {
            var sum = 0
            var count = 0
            beforeRGBA.withUnsafeBufferPointer { bPtr in
                afterRGBA.withUnsafeBufferPointer { aPtr in
                    var y = y0
                    while y < y1 {
                        let ay = y - dy
                        let bRow = y * width
                        let aRow = ay * width
                        var x = x0
                        while x < x1 {
                            let ax = x - dx
                            let bIdx = (bRow + x) * 4
                            let aIdx = (aRow + ax) * 4
                            let bLum = (Int(bPtr[bIdx]) * 77 + Int(bPtr[bIdx + 1]) * 150 + Int(bPtr[bIdx + 2]) * 29) >> 8
                            let aLum = (Int(aPtr[aIdx]) * 77 + Int(aPtr[aIdx + 1]) * 150 + Int(aPtr[aIdx + 2]) * 29) >> 8
                            sum += abs(aLum - bLum)
                            count += 1
                            x += stepX
                        }
                        y += stepY
                    }
                }
            }
            return count > 0 ? Double(sum) / Double(count) : .greatestFiniteMagnitude
        }

        let zeroScore = madForShift(dx: 0, dy: 0)
        if zeroScore <= 1.2 {
            return (0, 0)
        }

        // Stage 1: Coarse search (step 3 px)
        var bestDX = 0
        var bestDY = 0
        var bestScore = zeroScore
        let coarseStep = max(1, min(3, maxShift))
        var cy = -maxShift
        while cy <= maxShift {
            var cx = -maxShift
            while cx <= maxShift {
                if cx != 0 || cy != 0 {
                    let s = madForShift(dx: cx, dy: cy)
                    if s < bestScore {
                        bestScore = s
                        bestDX = cx
                        bestDY = cy
                    }
                }
                cx += coarseStep
            }
            cy += coarseStep
        }

        // Stage 2: Fine 1-px refinement around coarse winner
        let fineMinX = max(-maxShift, bestDX - coarseStep)
        let fineMaxX = min(maxShift, bestDX + coarseStep)
        let fineMinY = max(-maxShift, bestDY - coarseStep)
        let fineMaxY = min(maxShift, bestDY + coarseStep)
        for fy in fineMinY...fineMaxY {
            for fx in fineMinX...fineMaxX {
                let s = madForShift(dx: fx, dy: fy)
                if s < bestScore {
                    bestScore = s
                    bestDX = fx
                    bestDY = fy
                }
            }
        }

        // Require meaningful improvement over (0, 0) so already-aligned frames never drift
        guard bestScore < zeroScore * 0.88 && (zeroScore - bestScore) >= 1.2 else {
            return (0, 0)
        }
        return (bestDX, bestDY)
    }

    private static func shiftRGBA(
        _ src: [UInt8],
        fallbackRGBA: [UInt8],
        width: Int,
        height: Int,
        dx: Int,
        dy: Int
    ) -> [UInt8] {
        var dst = fallbackRGBA
        src.withUnsafeBufferPointer { sPtr in
            dst.withUnsafeMutableBufferPointer { dPtr in
                let minY = max(0, dy)
                let maxY = min(height, height + dy)
                let minX = max(0, dx)
                let maxX = min(width, width + dx)
                guard minY < maxY, minX < maxX else { return }
                let rowBytes = (maxX - minX) * 4
                for y in minY..<maxY {
                    let sy = y - dy
                    let dstStart = (y * width + minX) * 4
                    let srcStart = (sy * width + (minX - dx)) * 4
                    dPtr.baseAddress!.advanced(by: dstStart)
                        .update(from: sPtr.baseAddress!.advanced(by: srcStart), count: rowBytes)
                }
            }
        }
        return dst
    }

    private static func makeRGBAImage(bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: sRGBSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
