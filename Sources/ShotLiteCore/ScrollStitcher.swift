import CoreGraphics
import Foundation

/// Pure CoreGraphics vertical scrolling capture stitcher with sticky header/footer resilience,
/// 1D-signature + 2D fine overlap registration, and compact detached strip storage (6–10× lower RAM).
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

    private struct LumaFrame {
        let bytes: [UInt8]
        let rowMean: [UInt16]
        let rowEdge: [UInt16]
        let width: Int
        let height: Int
    }

    public let maxTotalHeightPx: Int
    public private(set) var widthPx: Int = 0
    public private(set) var totalHeightPx: Int = 0
    public private(set) var frameCount: Int = 0

    private var lastFrame: CGImage?
    private var lastLuma: LumaFrame?

    /// Committed upper strips detached from full-screen captures; the final bottom tail comes from `lastFrame`.
    private var committedStrips: [Strip] = []
    /// Top pixel Y in `lastFrame` where its uncommitted content starts.
    private var lastFrameStartY: Int = 0

    public init(maxTotalHeightPx: Int = 16000) {
        self.maxTotalHeightPx = max(1000, maxTotalHeightPx)
    }

    public func append(frame: CGImage) -> AppendStatus {
        guard frame.width >= 20, frame.height >= 40 else { return .noMatch }

        let luma = Self.extractLumaGrid(from: frame)
        guard !luma.bytes.isEmpty else { return .noMatch }

        guard let prevFrame = lastFrame, let prevLuma = lastLuma else {
            self.widthPx = frame.width
            self.totalHeightPx = frame.height
            self.frameCount = 1
            self.lastFrame = frame
            self.lastLuma = luma
            self.lastFrameStartY = 0
            return .firstFrame(totalHeight: frame.height)
        }

        guard frame.width == widthPx, luma.width == prevLuma.width, luma.height == prevLuma.height else {
            return .noMatch
        }

        if totalHeightPx >= maxTotalHeightPx {
            return .maxHeightReached(totalHeight: totalHeightPx)
        }

        guard let match = Self.findVerticalScrollDelta(prev: prevLuma, curr: luma) else {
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
        // If `match.prevAnchorY <= lastFrameStartY` (anchor selected above already-committed pixels),
        // advance `lastFrameStartY` by `match.deltaPx` instead of resetting backwards to avoid duplicating strips.
        let prevCutEndY = min(prevFrame.height, match.prevAnchorY)
        let effectiveCutEndY = max(lastFrameStartY, prevCutEndY)
        if prevCutEndY > lastFrameStartY {
            let copyH = prevCutEndY - lastFrameStartY
            let stripRect = CGRect(x: 0, y: lastFrameStartY, width: prevFrame.width, height: copyH)
            let compactStrip = ImageEncoder.materializeCompactCrop(prevFrame, rect: stripRect)
            if compactStrip.height == copyH && compactStrip.width == prevFrame.width {
                committedStrips.append(Strip(
                    image: compactStrip,
                    sourceTopY: 0,
                    copyHeight: copyH
                ))
            } else {
                committedStrips.append(Strip(
                    image: prevFrame,
                    sourceTopY: lastFrameStartY,
                    copyHeight: copyH
                ))
            }
        }

        // Always subtract the true geometric `match.deltaPx` so seam alignment stays pixel-exact even
        // when `maxTotalHeightPx` clamps the trailing tail at the bottom of the stitched canvas.
        let newCurrStartY = max(0, effectiveCutEndY - match.deltaPx)
        lastFrame = frame
        lastLuma = luma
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

        let colorSpace = ImageEncoder.preferredRGBColorSpace(for: tailFrame)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        guard let canvas = DirectPageCanvas(
            width: widthPx,
            height: finalHeight,
            colorSpace: colorSpace,
            bitmapInfo: bitmapInfo
        ), let ctx = canvas.context else {
            return nil
        }

        ctx.interpolationQuality = .none

        // Draw top-to-bottom (CGContext uses bottom-left origin)
        var currentTopY = 0
        for strip in allStrips {
            let remaining = finalHeight - currentTopY
            guard remaining > 0 else { break }
            let drawH = min(strip.copyHeight, remaining)
            let destY = finalHeight - currentTopY - drawH
            if strip.sourceTopY == 0 && drawH == strip.image.height {
                ctx.draw(strip.image, in: CGRect(x: 0, y: destY, width: widthPx, height: drawH))
            } else if let cropped = strip.image.cropping(to: CGRect(x: 0, y: strip.sourceTopY, width: widthPx, height: drawH)) {
                ctx.draw(cropped, in: CGRect(x: 0, y: destY, width: widthPx, height: drawH))
            }
            currentTopY += drawH
        }

        return canvas.makeCGImage()
    }

    /// Zero-Canvas Lossless Display-P3 Streaming PNG Export:
    /// Streams all committed strips + tail directly to `outputURL` one scanline at a time (`< 256 KB` encoder scratch RAM,
    /// `0 MB` full-height `CGImage` allocation!) while simultaneously rendering a compact preview thumbnail (`< 600 KB`).
    public func streamStitchedPNG(
        to outputURL: URL,
        maxThumbWidth: Int = 500,
        maxThumbHeight: Int = 300
    ) -> (pixelSize: CGSize, previewThumbnail: CGImage?)? {
        guard let tailFrame = lastFrame, widthPx > 0 else { return nil }

        var allStrips = committedStrips
        let tailHeight = max(0, tailFrame.height - lastFrameStartY)
        if committedStrips.isEmpty {
            allStrips = [Strip(image: tailFrame, sourceTopY: 0, copyHeight: tailFrame.height)]
        } else if tailHeight > 0 {
            allStrips.append(Strip(
                image: tailFrame,
                sourceTopY: lastFrameStartY,
                copyHeight: tailHeight
            ))
        }

        let finalHeight = min(maxTotalHeightPx, allStrips.reduce(0) { $0 + $1.copyHeight })
        guard finalHeight > 0 else { return nil }

        let colorSpace = ImageEncoder.preferredRGBColorSpace(for: tailFrame)
        guard let png = StreamingPNGEncoder(
            width: widthPx,
            height: finalHeight,
            colorSpace: colorSpace,
            outputURL: outputURL
        ) else {
            return nil
        }

        // Prepare tiny preview thumbnail canvas directly from strips (no giant full-height CGImage needed!)
        let scale = min(
            1.0,
            min(Double(max(1, maxThumbWidth)) / Double(widthPx), Double(max(1, maxThumbHeight)) / Double(finalHeight))
        )
        let thumbW = max(1, Int((Double(widthPx) * scale).rounded()))
        let thumbH = max(1, Int((Double(finalHeight) * scale).rounded()))
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let thumbCanvas = DirectPageCanvas(width: thumbW, height: thumbH, colorSpace: colorSpace, bitmapInfo: bitmapInfo)
        thumbCanvas?.context?.interpolationQuality = .medium

        var currentTopY = 0
        for strip in allStrips {
            let remaining = finalHeight - currentTopY
            guard remaining > 0 else { break }
            let drawH = min(strip.copyHeight, remaining)

            guard png.appendCGImageRows(strip.image, topY: strip.sourceTopY, copyHeight: drawH) else {
                return nil
            }

            if let tCtx = thumbCanvas?.context {
                let y0 = Double(finalHeight - currentTopY - drawH) * scale
                let y1 = Double(finalHeight - currentTopY) * scale
                let dstRect = CGRect(x: 0, y: y0, width: Double(thumbW), height: max(1.0, y1 - y0))
                if strip.sourceTopY == 0 && drawH == strip.image.height {
                    tCtx.draw(strip.image, in: dstRect)
                } else if let cropped = strip.image.cropping(to: CGRect(x: 0, y: strip.sourceTopY, width: widthPx, height: drawH)) {
                    tCtx.draw(cropped, in: dstRect)
                }
            }

            currentTopY += drawH
        }

        guard png.finalizeToFile() else { return nil }
        let thumbImage = thumbCanvas?.makeCGImage()
        return (CGSize(width: widthPx, height: finalHeight), thumbImage)
    }

    public func reset() {
        committedStrips.removeAll(keepingCapacity: false)
        lastFrame = nil
        lastLuma = nil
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
    /// into a compact horizontal-strided luma grid + 1D row mean/edge signatures in a single cache-hot pass.
    private static func extractLumaGrid(from image: CGImage) -> LumaFrame {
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
        var rowMean = [UInt16](repeating: 0, count: h)
        var rowEdge = [UInt16](repeating: 0, count: h)
        let invCols = max(1, actualCols)

        grid.withUnsafeMutableBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            for y in 0..<h {
                let rowOffset = y * actualCols
                sampler.sampleLumaRow(
                    pixelY: y,
                    xStart: xStart,
                    strideX: strideX,
                    count: actualCols,
                    into: buf,
                    dstOffset: rowOffset
                )
                let rowPtr = base.advanced(by: rowOffset)
                var sum = 0
                var edgeSum = 0
                var prevVal = Int(rowPtr[0])
                for x in 0..<actualCols {
                    let v = Int(rowPtr[x])
                    sum &+= v
                    edgeSum &+= abs(v &- prevVal)
                    prevVal = v
                }
                rowMean[y] = UInt16(truncatingIfNeeded: sum / invCols)
                rowEdge[y] = UInt16(truncatingIfNeeded: edgeSum / invCols)
            }
        }
        return LumaFrame(bytes: grid, rowMean: rowMean, rowEdge: rowEdge, width: actualCols, height: h)
    }

    /// Detects downward scroll offset `deltaPx >= 0` using O(bandH) 1D signature pre-ranking across
    /// every 1-px offset followed by exact 2D MAD refinement around the top separated minima.
    private static func findVerticalScrollDelta(prev: LumaFrame, curr: LumaFrame) -> ScrollMatch? {
        let width = prev.width
        let height = prev.height

        // Fast check if virtually identical first (dy == 0)
        let centerStart = height / 4
        let centerEnd = (height * 3) / 4
        let zeroMAD = bandMAD(
            prev: prev.bytes,
            prevY: centerStart,
            curr: curr.bytes,
            currY: centerStart,
            width: width,
            bandHeight: max(1, centerEnd - centerStart),
            rowStep: 4
        )
        if zeroMAD < 1.2 {
            return ScrollMatch(deltaPx: 0, prevAnchorY: centerStart, currAnchorY: centerStart, mad: zeroMAD)
        }

        let bandH = max(24, min(72, height / 6))
        let minAnchor = max(bandH, Int(Double(height) * 0.42))
        let maxAnchor = min(height - bandH - 4, Int(Double(height) * 0.84) - bandH)
        guard minAnchor <= maxAnchor else { return nil }

        // O(bandH) anchor selection from precomputed 1D row features
        var bestAnchorY = (minAnchor + maxAnchor) / 2
        var bestVariance = -1
        prev.rowMean.withUnsafeBufferPointer { meanPtr in
            prev.rowEdge.withUnsafeBufferPointer { edgePtr in
                for candidateY in stride(from: minAnchor, through: maxAnchor, by: max(4, bandH / 4)) {
                    var score = 0
                    var prevM = -1
                    var dy = 0
                    while dy < bandH {
                        let m = Int(meanPtr[candidateY &+ dy])
                        if prevM >= 0 { score &+= abs(m &- prevM) }
                        score &+= Int(edgePtr[candidateY &+ dy])
                        prevM = m
                        dy &+= 2
                    }
                    if score > bestVariance {
                        bestVariance = score
                        bestAnchorY = candidateY
                    }
                }
            }
        }
        guard bestVariance >= 4 else { return nil }

        let minCurrY = max(2, Int(Double(height) * 0.04))
        let maxCurrY = bestAnchorY
        guard minCurrY <= maxCurrY else { return nil }

        // Stage 1: Full 1-px 1D signature scan across [minCurrY...maxCurrY], keeping top-3 separated local candidates
        var topY0 = bestAnchorY, topY1 = -1, topY2 = -1
        var topS0 = Int.max, topS1 = Int.max, topS2 = Int.max

        prev.rowMean.withUnsafeBufferPointer { pMean in
            prev.rowEdge.withUnsafeBufferPointer { pEdge in
                curr.rowMean.withUnsafeBufferPointer { cMean in
                    curr.rowEdge.withUnsafeBufferPointer { cEdge in
                        var currY = maxCurrY
                        while currY >= minCurrY {
                            var sigDiff = 0
                            var dy = 0
                            while dy < bandH {
                                sigDiff &+= abs(Int(pMean[bestAnchorY &+ dy]) &- Int(cMean[currY &+ dy])) &* 2
                                sigDiff &+= abs(Int(pEdge[bestAnchorY &+ dy]) &- Int(cEdge[currY &+ dy]))
                                dy &+= 2
                            }
                            if sigDiff < topS0 {
                                if abs(currY - topY0) <= 4 {
                                    topY0 = currY; topS0 = sigDiff
                                } else {
                                    topY2 = topY1; topS2 = topS1
                                    topY1 = topY0; topS1 = topS0
                                    topY0 = currY; topS0 = sigDiff
                                }
                            } else if abs(currY - topY0) > 4 && sigDiff < topS1 {
                                if topY1 >= 0 && abs(currY - topY1) <= 4 {
                                    topY1 = currY; topS1 = sigDiff
                                } else {
                                    topY2 = topY1; topS2 = topS1
                                    topY1 = currY; topS1 = sigDiff
                                }
                            } else if abs(currY - topY0) > 4 && (topY1 < 0 || abs(currY - topY1) > 4) && sigDiff < topS2 {
                                topY2 = currY; topS2 = sigDiff
                            }
                            currY &-= 1
                        }
                    }
                }
            }
        }

        // Stage 2: Exact 1-px 2D MAD verification on ±2 px around each top candidate
        var bestY = topY0
        var bestMAD = Double.greatestFiniteMagnitude
        let candidates = [topY0, topY1, topY2]
        for cand in candidates where cand >= minCurrY {
            let lo = max(minCurrY, cand - 2)
            let hi = min(maxCurrY, cand + 2)
            for currY in lo...hi {
                let mad = bandMAD(
                    prev: prev.bytes,
                    prevY: bestAnchorY,
                    curr: curr.bytes,
                    currY: currY,
                    width: width,
                    bandHeight: bandH,
                    rowStep: 1
                )
                if mad < bestMAD {
                    bestMAD = mad
                    bestY = currY
                }
            }
        }

        guard bestMAD <= 12.5 else { return nil }

        return ScrollMatch(
            deltaPx: bestAnchorY - bestY,
            prevAnchorY: bestAnchorY + bandH / 2,
            currAnchorY: bestY + bandH / 2,
            mad: bestMAD
        )
    }

    @inline(__always)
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
        var samples = 0
        let step = max(1, rowStep)
        prev.withUnsafeBufferPointer { pBuf in
            curr.withUnsafeBufferPointer { cBuf in
                guard let pBase = pBuf.baseAddress, let cBase = cBuf.baseAddress else { return }
                var dy = 0
                while dy < bandHeight {
                    let pRow = pBase.advanced(by: (prevY &+ dy) &* width)
                    let cRow = cBase.advanced(by: (currY &+ dy) &* width)
                    for x in 0..<width {
                        totalDiff &+= abs(Int(pRow[x]) &- Int(cRow[x]))
                    }
                    samples &+= width
                    dy &+= step
                }
            }
        }
        guard samples > 0 else { return .greatestFiniteMagnitude }
        return Double(totalDiff) / Double(samples)
    }
}
