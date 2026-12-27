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
/// Features a zero-copy 64-bit SWAR (2-pixels-per-cycle) fast path + 1D projection alignment for same-size Retina captures,
/// and an aspect-safe shared canvas fallback for arbitrary mixed-dimension comparisons.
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

        // Zero-copy 64-bit SWAR fast path when both captures have matching dimensions (eliminates ~49 MB intermediate RGBA arrays!)
        if before.width == w, before.height == h, after.width == w, after.height == h {
            let bSampler = FastPixelSampler(image: before)
            let aSampler = FastPixelSampler(image: after)
            if let fastResult = computeDirectSameSizeDiff(
                before: before,
                after: after,
                bSampler: bSampler,
                aSampler: aSampler,
                width: w,
                height: h,
                channelThreshold: channelThreshold,
                autoAlign: autoAlign,
                maxAlignmentShift: maxAlignmentShift
            ) {
                return fastResult
            }
        }

        // Fallback path for mixed-dimension aspect-fitted comparisons or exotic pixel formats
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
        let cs = ImageEncoder.preferredRGBColorSpace(for: after)

        guard let diffImg = makeRGBAImage(bytes: out, width: w, height: h, colorSpace: cs),
              let normBefore = sameBeforeSize ? before : makeRGBAImage(bytes: beforeRGBA, width: w, height: h, colorSpace: cs),
              let alignedAfter = sameAfterSizeAndAligned ? after : makeRGBAImage(bytes: alignedAfterRGBA, width: w, height: h, colorSpace: cs) else {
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

    // MARK: - Zero-Copy 64-Bit SWAR Same-Size Fast Path

    private static func computeDirectSameSizeDiff(
        before: CGImage,
        after: CGImage,
        bSampler: FastPixelSampler,
        aSampler: FastPixelSampler,
        width w: Int,
        height h: Int,
        channelThreshold: Int,
        autoAlign: Bool,
        maxAlignmentShift: Int
    ) -> PixelDiffResult? {
        let nested: PixelDiffResult??? = bSampler.withDirectPixels { bPtr, bLen, bBPR, bLayout -> PixelDiffResult?? in
            aSampler.withDirectPixels { aPtr, aLen, aBPR, aLayout -> PixelDiffResult? in
                guard bBPR >= w * 4, aBPR >= w * 4,
                      (h - 1) * bBPR + w * 4 <= bLen,
                      (h - 1) * aBPR + w * 4 <= aLen else {
                    return nil
                }

                let bOffsets = channelOffsets(for: bLayout)
                let aOffsets = channelOffsets(for: aLayout)

                let (dx, dy): (Int, Int)
                if autoAlign && maxAlignmentShift > 0 && w >= 16 && h >= 16 {
                    (dx, dy) = findBestTranslationDirect(
                        bPtr: bPtr, bBPR: bBPR, bOff: bOffsets,
                        aPtr: aPtr, aBPR: aBPR, aOff: aOffsets,
                        width: w, height: h,
                        maxShift: min(maxAlignmentShift, min(w, h) / 4)
                    )
                } else {
                    (dx, dy) = (0, 0)
                }

                let validMinX = max(0, dx)
                let validMaxX = min(w, w + dx)
                let validMinY = max(0, dy)
                let validMaxY = min(h, h + dy)
                let validTotal = max(1, (validMaxX - validMinX) * (validMaxY - validMinY))

                let outRowBytes = w * 4
                let (outByteCount, outOverflow) = outRowBytes.multipliedReportingOverflow(by: h)
                guard !outOverflow,
                      let outPage = DirectPageBuffer(byteCount: outByteCount),
                      let outBase = outPage.mutableBytePointer else {
                    return nil
                }

                // Output in native macOS BGRA8888 when after is BGRA, otherwise RGBA8888
                let outputIsBGRA: Bool
                switch aLayout {
                case .bgra: outputIsBGRA = true
                default:    outputIsBGRA = false
                }
                let outROff = outputIsBGRA ? 2 : 0
                let outBOff = outputIsBGRA ? 0 : 2

                let canUse64BitSWAR: Bool = {
                    switch (bLayout, aLayout) {
                    case (.bgra, .bgra), (.rgba, .rgba): return true
                    default: return false
                    }
                }()

                var changedCount = 0

                @inline(__always)
                func writeDimmedFromFallback(_ bPixel: UnsafePointer<UInt8>, to dst: UnsafeMutablePointer<UInt8>) {
                    dst[outROff] = UInt8((Int(bPixel[bOffsets.r]) &* 82) >> 8)
                    dst[1]       = UInt8((Int(bPixel[bOffsets.g]) &* 82) >> 8)
                    dst[outBOff] = UInt8((Int(bPixel[bOffsets.b]) &* 82) >> 8)
                    dst[3]       = 255
                }

                @inline(__always)
                func diffSinglePixel(_ bPixel: UnsafePointer<UInt8>, _ aPixel: UnsafePointer<UInt8>, to dst: UnsafeMutablePointer<UInt8>) {
                    let ar = Int(aPixel[aOffsets.r])
                    let ag = Int(aPixel[aOffsets.g])
                    let ab = Int(aPixel[aOffsets.b])
                    let dr = abs(ar &- Int(bPixel[bOffsets.r]))
                    let dg = abs(ag &- Int(bPixel[bOffsets.g]))
                    let db = abs(ab &- Int(bPixel[bOffsets.b]))
                    let delta = max(dr, max(dg, db))

                    if delta >= channelThreshold {
                        changedCount &+= 1
                        let strength = min(255, 165 &+ delta)
                        let baseLum = (ar &* 77 &+ ag &* 150 &+ ab &* 29) >> 8
                        dst[outROff] = UInt8(truncatingIfNeeded: strength)
                        dst[1]       = UInt8(truncatingIfNeeded: min(255, 52 &+ baseLum / 6))
                        dst[outBOff] = UInt8(truncatingIfNeeded: min(255, 44 &+ baseLum / 6))
                        dst[3]       = 255
                    } else {
                        dst[outROff] = UInt8(truncatingIfNeeded: (ar &* 82) >> 8)
                        dst[1]       = UInt8(truncatingIfNeeded: (ag &* 82) >> 8)
                        dst[outBOff] = UInt8(truncatingIfNeeded: (ab &* 82) >> 8)
                        dst[3]       = 255
                    }
                }

                for y in 0..<h {
                    let bRow = bPtr.advanced(by: y * bBPR)
                    let oRow = outBase.advanced(by: y * outRowBytes)

                    if y < validMinY || y >= validMaxY {
                        var x = 0
                        while x < w {
                            writeDimmedFromFallback(bRow.advanced(by: x * 4), to: oRow.advanced(by: x * 4))
                            x &+= 1
                        }
                        continue
                    }

                    // Left uncovered border (0 ..< validMinX) uses fallback `before` dimmed
                    var x = 0
                    while x < validMinX {
                        writeDimmedFromFallback(bRow.advanced(by: x * 4), to: oRow.advanced(by: x * 4))
                        x &+= 1
                    }

                    // Valid overlap region: 64-bit SWAR (2 pixels per iteration!)
                    let aRow = aPtr.advanced(by: (y - dy) * aBPR)
                    if canUse64BitSWAR && validMinX < validMaxX {
                        var bp = bRow.advanced(by: validMinX * 4)
                        var ap = aRow.advanced(by: (validMinX - dx) * 4)
                        var op = oRow.advanced(by: validMinX * 4)
                        let pairCount = (validMaxX - validMinX) >> 1
                        var p = 0
                        while p < pairCount {
                            let wB = UnsafeRawPointer(bp).loadUnaligned(as: UInt64.self)
                            let wA = UnsafeRawPointer(ap).loadUnaligned(as: UInt64.self)
                            if wB == wA {
                                let even = (((wA & 0x00FF_00FF_00FF_00FF) &* 82) >> 8) & 0x00FF_00FF_00FF_00FF
                                let odd  = (((wA >> 8) & 0x0000_00FF_0000_00FF) &* 82) & 0x0000_FF00_0000_FF00
                                var dimmedPair = even | odd | 0xFF00_0000_FF00_0000
                                // Odd-width rows or odd positive dx shifts leave `op` 4-byte aligned;
                                // use alignment-safe copyMemory instead of storeBytes(as: UInt64.self).
                                withUnsafeBytes(of: &dimmedPair) { src in
                                    UnsafeMutableRawPointer(op).copyMemory(from: src.baseAddress!, byteCount: 8)
                                }
                            } else {
                                diffSinglePixel(bp, ap, to: op)
                                diffSinglePixel(bp.advanced(by: 4), ap.advanced(by: 4), to: op.advanced(by: 4))
                            }
                            bp = bp.advanced(by: 8)
                            ap = ap.advanced(by: 8)
                            op = op.advanced(by: 8)
                            p &+= 1
                        }
                        x = validMinX + (pairCount << 1)
                    }

                    while x < validMaxX {
                        diffSinglePixel(
                            bRow.advanced(by: x * 4),
                            aRow.advanced(by: (x - dx) * 4),
                            to: oRow.advanced(by: x * 4)
                        )
                        x &+= 1
                    }

                    // Right uncovered border (validMaxX ..< w)
                    while x < w {
                        writeDimmedFromFallback(bRow.advanced(by: x * 4), to: oRow.advanced(by: x * 4))
                        x &+= 1
                    }
                }

                let cs = ImageEncoder.preferredRGBColorSpace(for: after)
                let outBitmapInfo: CGBitmapInfo = outputIsBGRA
                    ? CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                    : CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

                guard let diffImg = outPage.consumeIntoCGImage(
                          width: w,
                          height: h,
                          bytesPerRow: outRowBytes,
                          colorSpace: cs,
                          bitmapInfo: outBitmapInfo,
                          shouldInterpolate: true,
                          intent: .defaultIntent
                      ) else {
                    outPage.unmap()
                    return nil
                }

                let alignedAfter: CGImage
                if dx == 0 && dy == 0 {
                    alignedAfter = after
                } else if let shifted = makeShiftedDirectImage(
                    beforeAlpha: before.alphaInfo,
                    afterAlpha: after.alphaInfo,
                    bPtr: bPtr, bBPR: bBPR, bOff: bOffsets, bLayout: bLayout,
                    aPtr: aPtr, aBPR: aBPR, aOff: aOffsets, aLayout: aLayout,
                    width: w, height: h, dx: dx, dy: dy, colorSpace: cs
                ) {
                    alignedAfter = shifted
                } else {
                    return nil
                }

                return PixelDiffResult(
                    diffImage: diffImg,
                    normalizedBeforeImage: before,
                    alignedAfterImage: alignedAfter,
                    alignmentDX: dx,
                    alignmentDY: dy,
                    changedPixelCount: changedCount,
                    totalPixelCount: validTotal
                )
            }
        }
        return nested?.flatMap { $0 } ?? nil
    }

    private struct ChannelOffsets {
        let r: Int
        let g: Int
        let b: Int
    }

    @inline(__always)
    private static func channelOffsets(for layout: FastPixelSampler.ChannelLayout) -> ChannelOffsets {
        switch layout {
        case .bgra: return ChannelOffsets(r: 2, g: 1, b: 0)
        case .rgba: return ChannelOffsets(r: 0, g: 1, b: 2)
        case .argb: return ChannelOffsets(r: 1, g: 2, b: 3)
        case .abgr: return ChannelOffsets(r: 3, g: 2, b: 1)
        }
    }

    /// Hybrid 1D cross-ribbon luma projection + sparse 2D coarse-to-fine registration (~0.12 ms on 2560×1600).
    private static func findBestTranslationDirect(
        bPtr: UnsafePointer<UInt8>, bBPR: Int, bOff: ChannelOffsets,
        aPtr: UnsafePointer<UInt8>, aBPR: Int, aOff: ChannelOffsets,
        width: Int, height: Int,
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

        @inline(__always)
        func madForShift(dx: Int, dy: Int, gridMul: Int = 1) -> Double {
            var sum = 0
            var count = 0
            let sx = stepX * gridMul
            let sy = stepY * gridMul
            var y = y0
            while y < y1 {
                let bRow = bPtr.advanced(by: y * bBPR)
                let aRow = aPtr.advanced(by: (y - dy) * aBPR)
                var x = x0
                while x < x1 {
                    let bp = bRow.advanced(by: x * 4)
                    let ap = aRow.advanced(by: (x - dx) * 4)
                    let bLum = (Int(bp[bOff.r]) &* 77 &+ Int(bp[bOff.g]) &* 150 &+ Int(bp[bOff.b]) &* 29) >> 8
                    let aLum = (Int(ap[aOff.r]) &* 77 &+ Int(ap[aOff.g]) &* 150 &+ Int(ap[aOff.b]) &* 29) >> 8
                    sum &+= abs(aLum &- bLum)
                    count &+= 1
                    x &+= sx
                }
                y &+= sy
            }
            return count > 0 ? Double(sum) / Double(count) : .greatestFiniteMagnitude
        }

        let zeroScore = madForShift(dx: 0, dy: 0)
        if zeroScore <= 1.2 {
            return (0, 0)
        }

        // Fast 1D Vertical & Horizontal Ribbon Projections (16 sample lines each)
        let ribbonCount = 16
        let spanX = x1 - x0
        let spanY = y1 - y0
        let aYLo = y0 - maxShift
        let aYHi = y1 + maxShift
        let aYCount = aYHi - aYLo
        var bRowProj = [Int](repeating: 0, count: spanY)
        var aRowProj = [Int](repeating: 0, count: aYCount)

        for r in 0..<ribbonCount {
            let rx = x0 + (spanX * (r * 2 + 1)) / (ribbonCount * 2)
            let rxOff = rx * 4
            for iy in 0..<aYCount {
                let y = aYLo + iy
                let ap = aPtr.advanced(by: y * aBPR + rxOff)
                aRowProj[iy] &+= (Int(ap[aOff.r]) &* 77 &+ Int(ap[aOff.g]) &* 150 &+ Int(ap[aOff.b]) &* 29) >> 8
                if y >= y0 && y < y1 {
                    let bp = bPtr.advanced(by: y * bBPR + rxOff)
                    bRowProj[y - y0] &+= (Int(bp[bOff.r]) &* 77 &+ Int(bp[bOff.g]) &* 150 &+ Int(bp[bOff.b]) &* 29) >> 8
                }
            }
        }

        var best1DDY = 0
        var best1DDYScore = Int.max
        for dy in -maxShift...maxShift {
            var sad = 0
            let baseIdx = maxShift - dy
            for iy in 0..<spanY {
                sad &+= abs(bRowProj[iy] &- aRowProj[baseIdx &+ iy])
            }
            if sad < best1DDYScore {
                best1DDYScore = sad
                best1DDY = dy
            }
        }

        let aXLo = x0 - maxShift
        let aXHi = x1 + maxShift
        let aXCount = aXHi - aXLo
        var bColProj = [Int](repeating: 0, count: spanX)
        var aColProj = [Int](repeating: 0, count: aXCount)

        for r in 0..<ribbonCount {
            let ry = y0 + (spanY * (r * 2 + 1)) / (ribbonCount * 2)
            let ay = max(0, min(height - 1, ry - best1DDY))
            let bRow = bPtr.advanced(by: ry * bBPR)
            let aRow = aPtr.advanced(by: ay * aBPR)
            for ix in 0..<aXCount {
                let x = aXLo + ix
                let ap = aRow.advanced(by: x * 4)
                aColProj[ix] &+= (Int(ap[aOff.r]) &* 77 &+ Int(ap[aOff.g]) &* 150 &+ Int(ap[aOff.b]) &* 29) >> 8
                if x >= x0 && x < x1 {
                    let bp = bRow.advanced(by: x * 4)
                    bColProj[x - x0] &+= (Int(bp[bOff.r]) &* 77 &+ Int(bp[bOff.g]) &* 150 &+ Int(bp[bOff.b]) &* 29) >> 8
                }
            }
        }

        var best1DDX = 0
        var best1DDXScore = Int.max
        for dx in -maxShift...maxShift {
            var sad = 0
            let baseIdx = maxShift - dx
            for ix in 0..<spanX {
                sad &+= abs(bColProj[ix] &- aColProj[baseIdx &+ ix])
            }
            if sad < best1DDXScore {
                best1DDXScore = sad
                best1DDX = dx
            }
        }

        var bestDX = 0
        var bestDY = 0
        var bestScore = zeroScore

        // Also run an ultra-light 24×24 sparse coarse 2D sweep (step 3, gridMul 3) so tiny isolated synthetic shapes never miss
        let coarseStep = max(1, min(3, maxShift))
        var coarseDX = best1DDX
        var coarseDY = best1DDY
        var coarseBest = madForShift(dx: best1DDX, dy: best1DDY, gridMul: 3)

        var cy = -maxShift
        while cy <= maxShift {
            var cx = -maxShift
            while cx <= maxShift {
                let s = madForShift(dx: cx, dy: cy, gridMul: 3)
                if s < coarseBest {
                    coarseBest = s
                    coarseDX = cx
                    coarseDY = cy
                }
                cx += coarseStep
            }
            cy += coarseStep
        }

        // Refine 1-px exact grid around both 1D projection peak (±1) and sparse coarse peak (±coarseStep)
        for fy in max(-maxShift, best1DDY - 1)...min(maxShift, best1DDY + 1) {
            for fx in max(-maxShift, best1DDX - 1)...min(maxShift, best1DDX + 1) {
                let s = madForShift(dx: fx, dy: fy)
                if s < bestScore {
                    bestScore = s
                    bestDX = fx
                    bestDY = fy
                }
            }
        }

        if abs(coarseDX - best1DDX) > 1 || abs(coarseDY - best1DDY) > 1 {
            for fy in max(-maxShift, coarseDY - coarseStep)...min(maxShift, coarseDY + coarseStep) {
                for fx in max(-maxShift, coarseDX - coarseStep)...min(maxShift, coarseDX + coarseStep) {
                    let s = madForShift(dx: fx, dy: fy)
                    if s < bestScore {
                        bestScore = s
                        bestDX = fx
                        bestDY = fy
                    }
                }
            }
        }

        guard bestScore < zeroScore * 0.88 && (zeroScore - bestScore) >= 1.2 else {
            return (0, 0)
        }
        return (bestDX, bestDY)
    }

    private static func makeShiftedDirectImage(
        beforeAlpha: CGImageAlphaInfo,
        afterAlpha: CGImageAlphaInfo,
        bPtr: UnsafePointer<UInt8>, bBPR: Int, bOff: ChannelOffsets, bLayout: FastPixelSampler.ChannelLayout,
        aPtr: UnsafePointer<UInt8>, aBPR: Int, aOff: ChannelOffsets, aLayout: FastPixelSampler.ChannelLayout,
        width w: Int, height h: Int, dx: Int, dy: Int,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        let rowBytes = w * 4
        let (totalBytes, overflow) = rowBytes.multipliedReportingOverflow(by: h)
        guard !overflow,
              let outPage = DirectPageBuffer(byteCount: totalBytes),
              let dstBase = outPage.mutableBytePointer else {
            return nil
        }

        let minY = max(0, dy)
        let maxY = min(h, h + dy)
        let minX = max(0, dx)
        let maxX = min(w, w + dx)

        let outputIsBGRA: Bool
        switch aLayout {
        case .bgra: outputIsBGRA = true
        default:    outputIsBGRA = false
        }

        let expectedPremulAlpha: CGImageAlphaInfo = outputIsBGRA ? .premultipliedFirst : .premultipliedLast
        let canRawCopy = (bLayout == aLayout)
            && beforeAlpha == expectedPremulAlpha
            && afterAlpha == expectedPremulAlpha

        if canRawCopy {
            // Fast row-memcpy when before & after share exact byte layout
            for y in 0..<h {
                memcpy(dstBase.advanced(by: y * rowBytes), bPtr.advanced(by: y * bBPR), rowBytes)
            }
            if minY < maxY && minX < maxX {
                let copyBytes = (maxX - minX) * 4
                for y in minY..<maxY {
                    memcpy(
                        dstBase.advanced(by: y * rowBytes + minX * 4),
                        aPtr.advanced(by: (y - dy) * aBPR + (minX - dx) * 4),
                        copyBytes
                    )
                }
            }
        } else {
            let outR = outputIsBGRA ? 2 : 0
            let outB = outputIsBGRA ? 0 : 2
            for y in 0..<h {
                let bRow = bPtr.advanced(by: y * bBPR)
                let dRow = dstBase.advanced(by: y * rowBytes)
                let inY = (y >= minY && y < maxY)
                let aRow = inY ? aPtr.advanced(by: (y - dy) * aBPR) : bRow
                for x in 0..<w {
                    let dp = dRow.advanced(by: x * 4)
                    if inY && x >= minX && x < maxX {
                        let ap = aRow.advanced(by: (x - dx) * 4)
                        dp[outR] = ap[aOff.r]; dp[1] = ap[aOff.g]; dp[outB] = ap[aOff.b]; dp[3] = 255
                    } else {
                        let bp = bRow.advanced(by: x * 4)
                        dp[outR] = bp[bOff.r]; dp[1] = bp[bOff.g]; dp[outB] = bp[bOff.b]; dp[3] = 255
                    }
                }
            }
        }

        let bitmapInfo: CGBitmapInfo = outputIsBGRA
            ? CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            : CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

        return outPage.consumeIntoCGImage(
            width: w,
            height: h,
            bytesPerRow: rowBytes,
            colorSpace: colorSpace,
            bitmapInfo: bitmapInfo,
            shouldInterpolate: true,
            intent: .defaultIntent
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
        let cardSpace = ImageEncoder.preferredRGBColorSpace(for: after)
        let cardBitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let canvas = DirectPageCanvas(
            width: pw,
            height: ph,
            colorSpace: cardSpace,
            bitmapInfo: cardBitmapInfo
        ), let ctx = canvas.context else {
            return nil
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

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

        return canvas.makeCGImage()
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

        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()
        let fittedRect = aspectFittedRect(imageWidth: CGFloat(image.width), imageHeight: CGFloat(image.height), in: rect)
        ctx.draw(image, in: fittedRect)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.setStrokeColor(CGColor(colorSpace: sRGBSpace, components: [1, 1, 1, isAfter ? 0.22 : 0.13])!)
        ctx.setLineWidth(max(1.0, rect.width * 0.0012))
        ctx.strokePath()
        ctx.restoreGState()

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

    private static func makeRGBAImage(bytes: [UInt8], width: Int, height: Int, colorSpace: CGColorSpace = sRGBSpace) -> CGImage? {
        guard width > 0, height > 0 else { return nil }
        let rowBytes = width * 4
        let (totalBytes, overflow) = rowBytes.multipliedReportingOverflow(by: height)
        guard !overflow, bytes.count >= totalBytes,
              let page = DirectPageBuffer(byteCount: totalBytes),
              let dst = page.mutableRawPointer else {
            return nil
        }
        bytes.withUnsafeBytes { src in
            if let base = src.baseAddress {
                memcpy(dst, base, totalBytes)
            }
        }
        return page.consumeIntoCGImage(
            width: width,
            height: height,
            bytesPerRow: rowBytes,
            colorSpace: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
