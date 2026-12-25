import CoreGraphics
import Foundation

/// Pure CoreGraphics vertical scrolling capture stitcher with sticky header/footer resilience
/// and coarse-to-fine Normalized SAD overlap registration.
public final class ScrollStitcher {
    public enum AppendStatus: Sendable, Equatable {
        case firstFrame(totalHeight: Int)
        case stitched(deltaPx: Int, totalHeight: Int)
        case unchanged
        case noMatch
        case maxHeightReached(totalHeight: Int)
    }

    private struct Strip {
        let image: CGImage
        /// Top pixel Y inside `image` to begin drawing (top-left coordinates).
        let sourceTopY: Int
        /// Height in pixels to copy from `image`.
        let copyHeight: Int
    }

    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    public let maxTotalHeightPx: Int
    public private(set) var widthPx: Int = 0
    public private(set) var totalHeightPx: Int = 0
    public private(set) var frameCount: Int = 0

    private var lastFrame: CGImage?
    private var lastGray: [UInt8] = []
    private var lastGrayWidth: Int = 0
    private var lastGrayHeight: Int = 0

    /// Committed upper strips; the final bottom tail comes from `lastFrame`.
    private var committedStrips: [Strip] = []
    /// Top pixel Y in `lastFrame` where its uncommitted content starts.
    private var lastFrameStartY: Int = 0

    public init(maxTotalHeightPx: Int = 16000) {
        self.maxTotalHeightPx = max(1000, maxTotalHeightPx)
    }

    public func append(frame: CGImage) -> AppendStatus {
        guard frame.width >= 20, frame.height >= 40 else { return .noMatch }

        let (gray, gw, gh) = Self.extractLumaGrid(from: frame)
        guard !gray.isEmpty else { return .noMatch }

        guard let prevFrame = lastFrame else {
            self.widthPx = frame.width
            self.totalHeightPx = frame.height
            self.frameCount = 1
            self.lastFrame = frame
            self.lastGray = gray
            self.lastGrayWidth = gw
            self.lastGrayHeight = gh
            self.lastFrameStartY = 0
            return .firstFrame(totalHeight: frame.height)
        }

        guard frame.width == widthPx, gw == lastGrayWidth, gh == lastGrayHeight else {
            return .noMatch
        }

        if totalHeightPx >= maxTotalHeightPx {
            return .maxHeightReached(totalHeight: totalHeightPx)
        }

        guard let match = Self.findVerticalScrollDelta(
            prevGray: lastGray,
            currGray: gray,
            width: gw,
            height: gh
        ) else {
            return .noMatch
        }

        if match.deltaPx < 4 {
            return .unchanged
        }

        let remainingCapacity = maxTotalHeightPx - totalHeightPx
        let acceptedDelta = min(match.deltaPx, remainingCapacity)
        guard acceptedDelta >= 4 else {
            return .maxHeightReached(totalHeight: totalHeightPx)
        }

        // Split seamlessly at the verified matched seam (`match.currAnchorY` in `currFrame`
        // aligns to `match.prevAnchorY` in `prevFrame`, where `prevAnchorY - currAnchorY == deltaPx`).
        // Fixed sticky headers above `currAnchorY` and fixed sticky footers below `prevAnchorY`
        // are naturally skipped in intermediate frames!
        let prevCutEndY = min(prevFrame.height, match.prevAnchorY)
        if prevCutEndY > lastFrameStartY {
            let copyH = prevCutEndY - lastFrameStartY
            committedStrips.append(Strip(
                image: prevFrame,
                sourceTopY: lastFrameStartY,
                copyHeight: copyH
            ))
        }

        let newCurrStartY = max(0, prevCutEndY - acceptedDelta)
        lastFrame = frame
        lastGray = gray
        lastFrameStartY = newCurrStartY
        frameCount += 1

        let committedHeight = committedStrips.reduce(0) { $0 + $1.copyHeight }
        let tailHeight = max(0, frame.height - lastFrameStartY)
        totalHeightPx = min(maxTotalHeightPx, committedHeight + tailHeight)

        return .stitched(deltaPx: acceptedDelta, totalHeight: totalHeightPx)
    }

    public func buildStitchedImage() -> CGImage? {
        guard let tailFrame = lastFrame, widthPx > 0 else { return nil }
        if committedStrips.isEmpty {
            return tailFrame
        }

        var allStrips = committedStrips
        let tailHeight = max(0, tailFrame.height - lastFrameStartY)
        if tailHeight > 0 {
            allStrips.append(Strip(
                image: tailFrame,
                sourceTopY: lastFrameStartY,
                copyHeight: tailHeight
            ))
        }

        let finalHeight = min(maxTotalHeightPx, allStrips.reduce(0) { $0 + $1.copyHeight })
        guard finalHeight > 0 else { return nil }

        guard let ctx = CGContext(
            data: nil,
            width: widthPx,
            height: finalHeight,
            bitsPerComponent: 8,
            bytesPerRow: widthPx * 4,
            space: Self.sRGBSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .none

        // Draw top-to-bottom (CGContext uses bottom-left origin)
        var currentTopY = 0
        for strip in allStrips {
            let remaining = finalHeight - currentTopY
            guard remaining > 0 else { break }
            let drawH = min(strip.copyHeight, remaining)
            let cropRect = CGRect(x: 0, y: strip.sourceTopY, width: widthPx, height: drawH)
            if let cropped = strip.image.cropping(to: cropRect) {
                let destY = finalHeight - currentTopY - drawH
                ctx.draw(cropped, in: CGRect(x: 0, y: destY, width: widthPx, height: drawH))
            }
            currentTopY += drawH
        }

        return ctx.makeImage()
    }

    public func reset() {
        committedStrips.removeAll(keepingCapacity: false)
        lastFrame = nil
        lastGray.removeAll(keepingCapacity: false)
        widthPx = 0
        totalHeightPx = 0
        frameCount = 0
        lastFrameStartY = 0
    }

    // MARK: - Registration Core

    private struct ScrollMatch {
        let deltaPx: Int
        let prevAnchorY: Int
        let currAnchorY: Int
        let mad: Double
    }

    /// Downsamples the inner content band (12%..84% width to exclude macOS scrollbars/sidebars)
    /// into a compact horizontal-strided luma grid while preserving full 1:1 vertical resolution.
    private static func extractLumaGrid(from image: CGImage) -> (bytes: [UInt8], width: Int, height: Int) {
        let h = image.height
        let fullW = image.width
        let xStart = max(0, Int(Double(fullW) * 0.12))
        let xEnd = min(fullW, max(xStart + 8, Int(Double(fullW) * 0.84)))
        let spanW = xEnd - xStart
        let sampleCols = min(spanW, 128)
        let strideX = max(1, spanW / sampleCols)
        let actualCols = (spanW + strideX - 1) / strideX

        let sampler = FastPixelSampler(image: image)
        var grid = [UInt8](repeating: 0, count: actualCols * h)

        grid.withUnsafeMutableBufferPointer { buf in
            for y in 0..<h {
                sampler.sampleLumaRow(
                    pixelY: y,
                    xStart: xStart,
                    strideX: strideX,
                    count: actualCols,
                    into: buf,
                    dstOffset: y * actualCols
                )
            }
        }
        return (grid, actualCols, h)
    }

    /// Detects downward scroll offset `deltaPx >= 0` by matching an informative anchor band
    /// from the lower-middle of `prevGray` against `currGray` (coarse-to-fine MAD).
    private static func findVerticalScrollDelta(
        prevGray: [UInt8],
        currGray: [UInt8],
        width: Int,
        height: Int
    ) -> ScrollMatch? {
        // Check if virtually identical first (dy == 0)
        let centerStart = height / 4
        let centerEnd = (height * 3) / 4
        let zeroMAD = bandMAD(prev: prevGray, prevY: centerStart, curr: currGray, currY: centerStart, width: width, bandHeight: max(1, centerEnd - centerStart), rowStep: 4)
        if zeroMAD < 1.2 {
            return ScrollMatch(deltaPx: 0, prevAnchorY: centerStart, currAnchorY: centerStart, mad: zeroMAD)
        }

        let bandH = max(24, min(72, height / 6))
        // Pick an anchor band in the lower half of prevFrame with highest vertical variance (avoids flat backgrounds!)
        let minAnchor = max(bandH, Int(Double(height) * 0.42))
        let maxAnchor = min(height - bandH - 4, Int(Double(height) * 0.84) - bandH)
        guard minAnchor <= maxAnchor else { return nil }

        var bestAnchorY = (minAnchor + maxAnchor) / 2
        var bestVariance = -1
        for candidateY in stride(from: minAnchor, through: maxAnchor, by: max(4, bandH / 4)) {
            let v = bandContrastScore(gray: prevGray, startY: candidateY, width: width, bandHeight: bandH)
            if v > bestVariance {
                bestVariance = v
                bestAnchorY = candidateY
            }
        }
        guard bestVariance >= 4 else { return nil }

        // Search upward in currGray (`currY <= bestAnchorY`) for downward scrolling (`delta = bestAnchorY - currY`)
        let minCurrY = max(2, Int(Double(height) * 0.04))
        let maxCurrY = bestAnchorY

        // Stage 1: Coarse search (step 4 px)
        var bestCoarseY = bestAnchorY
        var bestCoarseMAD = Double.greatestFiniteMagnitude
        for currY in stride(from: maxCurrY, through: minCurrY, by: -4) {
            let mad = bandMAD(prev: prevGray, prevY: bestAnchorY, curr: currGray, currY: currY, width: width, bandHeight: bandH, rowStep: 2)
            if mad < bestCoarseMAD {
                bestCoarseMAD = mad
                bestCoarseY = currY
            }
        }

        // Stage 2: Exact 1-px refinement around coarse winner
        let refineLo = max(minCurrY, bestCoarseY - 5)
        let refineHi = min(maxCurrY, bestCoarseY + 5)
        var bestY = bestCoarseY
        var bestMAD = Double.greatestFiniteMagnitude
        for currY in refineLo...refineHi {
            let mad = bandMAD(prev: prevGray, prevY: bestAnchorY, curr: currGray, currY: currY, width: width, bandHeight: bandH, rowStep: 1)
            if mad < bestMAD {
                bestMAD = mad
                bestY = currY
            }
        }

        // Reject noisy/unrelated frames
        guard bestMAD <= 12.5 else { return nil }

        return ScrollMatch(
            deltaPx: bestAnchorY - bestY,
            prevAnchorY: bestAnchorY + bandH / 2,
            currAnchorY: bestY + bandH / 2,
            mad: bestMAD
        )
    }

    private static func bandContrastScore(gray: [UInt8], startY: Int, width: Int, bandHeight: Int) -> Int {
        var score = 0
        var prevRowMean = -1
        for dy in stride(from: 0, to: bandHeight, by: 2) {
            let rowOffset = (startY + dy) * width
            var sum = 0
            var edgeSum = 0
            var prevVal = Int(gray[rowOffset])
            for x in 0..<width {
                let v = Int(gray[rowOffset + x])
                sum += v
                edgeSum += abs(v - prevVal)
                prevVal = v
            }
            let mean = sum / max(1, width)
            if prevRowMean >= 0 {
                score += abs(mean - prevRowMean)
            }
            score += edgeSum / max(1, width)
            prevRowMean = mean
        }
        return score
    }

    private static func bandMAD(
        prev: [UInt8],
        prevY: Int,
        curr: [UInt8],
        currY: Int,
        width: Int,
        bandHeight: Int,
        rowStep: Int
    ) -> Double {
        var totalDiff = 0
        var count = 0
        for dy in stride(from: 0, to: bandHeight, by: max(1, rowStep)) {
            let pOff = (prevY + dy) * width
            let cOff = (currY + dy) * width
            for x in 0..<width {
                totalDiff += abs(Int(prev[pOff + x]) - Int(curr[cOff + x]))
            }
            count += width
        }
        return count > 0 ? Double(totalDiff) / Double(count) : 255.0
    }
}
