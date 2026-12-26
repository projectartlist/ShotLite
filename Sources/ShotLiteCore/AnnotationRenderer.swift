import Accelerate
import CoreGraphics
import CoreText
import Foundation

/// Single-source-of-truth CoreGraphics renderer for both live overlay preview and Retina export.
/// Uses pure CoreGraphics (zero CoreImage / Metal CIContext overhead!) so blur, mosaic & shapes take ~0 KB persistent RAM.
public enum AnnotationRenderer {
    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private nonisolated(unsafe) static let stepBadgeSheenGradient: CGGradient? = {
        let sheenColors = [
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.36),
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0),
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22),
        ] as CFArray
        return CGGradient(colorsSpace: sRGBSpace, colors: sheenColors, locations: [0.0, 0.52, 1.0])
    }()

    private static let fontCacheLock = NSLock()
    private nonisolated(unsafe) static var boldFontCache: [Int: CTFont] = [:]

    /// Frees transient CoreText font instances after an overlay session tears down.
    public static func clearTransientCaches() {
        fontCacheLock.lock()
        boldFontCache.removeAll(keepingCapacity: false)
        fontCacheLock.unlock()
    }

    private static func cachedBoldFont(size: CGFloat) -> CTFont {
        let key = Int((size * 10).rounded())
        fontCacheLock.lock()
        if let hit = boldFontCache[key] {
            fontCacheLock.unlock()
            return hit
        }
        fontCacheLock.unlock()

        let base = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
        let bold = CTFontCreateCopyWithSymbolicTraits(base, size, nil, .boldTrait, .boldTrait) ?? base

        fontCacheLock.lock()
        if boldFontCache.count > 64 { boldFontCache.removeAll(keepingCapacity: true) }
        boldFontCache[key] = bold
        fontCacheLock.unlock()
        return bold
    }

    /// Creates a tiny downsampled mosaic image for `rect` (in AppKit view points) directly from `sourceImage`.
    public static func makeMosaicTile(
        for appKitRect: CGRect,
        blockSize: CGFloat,
        sourceImage: CGImage,
        viewSize: CGSize
    ) -> CGImage? {
        guard let cropRect = SelectionGeometry.cgImageCropRect(
            appKitRect: appKitRect,
            viewSize: viewSize,
            imagePixelWidth: sourceImage.width,
            imagePixelHeight: sourceImage.height
        ),
        let subImage = sourceImage.cropping(to: cropRect) else {
            return nil
        }

        let scale = max(1.0, CGFloat(sourceImage.width) / max(1.0, viewSize.width))
        let blockPx = max(2.0, blockSize * scale)
        let smallW = max(1, Int(round(CGFloat(subImage.width) / blockPx)))
        let smallH = max(1, Int(round(CGFloat(subImage.height) / blockPx)))

        let preferredSpace = subImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let ctx = CGContext(
            data: nil,
            width: smallW,
            height: smallH,
            bitsPerComponent: 8,
            bytesPerRow: smallW * 4,
            space: preferredSpace,
            bitmapInfo: bitmapInfo
        ) ?? CGContext(
            data: nil,
            width: smallW,
            height: smallH,
            bitsPerComponent: 8,
            bytesPerRow: smallW * 4,
            space: sRGBSpace,
            bitmapInfo: bitmapInfo
        )
        guard let ctx else { return nil }

        ctx.interpolationQuality = .low
        ctx.draw(subImage, in: CGRect(x: 0, y: 0, width: smallW, height: smallH))
        return ctx.makeImage()
    }

    /// Creates a silky Gaussian-converged blurred tile using Apple Silicon Accelerate (`vImage`) 3-pass SIMD convolution.
    /// Zero CoreImage / Metal CIContext overhead — leaves 0 KB persistent GPU memory behind!
    public static func makeBlurTile(
        for appKitRect: CGRect,
        radius: CGFloat,
        sourceImage: CGImage,
        viewSize: CGSize
    ) -> CGImage? {
        guard let cropRect = SelectionGeometry.cgImageCropRect(
            appKitRect: appKitRect,
            viewSize: viewSize,
            imagePixelWidth: sourceImage.width,
            imagePixelHeight: sourceImage.height
        ) else {
            return nil
        }

        let cropX = max(0, Int(cropRect.origin.x.rounded()))
        let cropY = max(0, Int(cropRect.origin.y.rounded()))
        let srcW = min(sourceImage.width - cropX, Int(cropRect.width.rounded()))
        let srcH = min(sourceImage.height - cropY, Int(cropRect.height.rounded()))
        guard srcW >= 2, srcH >= 2 else { return nil }

        // Downsample moderately for O(1) instant silky blur even on giant 5K selections
        let maxDim = 220
        let downsample = max(1.0, max(Double(srcW), Double(srcH)) / Double(maxDim))
        let w = max(2, Int((Double(srcW) / downsample).rounded()))
        let h = max(2, Int((Double(srcH) / downsample).rounded()))

        let colorSpace = ImageEncoder.preferredRGBColorSpace(for: sourceImage)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let rowBytes = w * 4
        let totalBytes = rowBytes * h

        guard let pageA = DirectPageBuffer(byteCount: totalBytes),
              let pageB = DirectPageBuffer(byteCount: totalBytes),
              let ptrA = pageA.mutableBytePointer,
              let ptrB = pageB.mutableBytePointer else {
            return nil
        }
        defer { pageA.unmap() }

        // Fast zero-copy direct vImage downsample from sourceImage BGRA8888 slice (with CGContext fallback).
        // Uses DirectPageBuffer.withZeroCopyBytes first so large Retina/4K frames NEVER call
        // CGDataProviderCopyData (which copies multi-MB frames into libmalloc MALLOC_LARGE_CACHE).
        var didDirectScale = false
        if ImageEncoder.isDirectBGRA8888(sourceImage) {
            let srcBPR = sourceImage.bytesPerRow
            let maxOffset = (cropY + srcH - 1) * srcBPR + (cropX + srcW) * 4
            let zeroCopyScaled = DirectPageBuffer.withZeroCopyBytes(of: sourceImage) { srcPtr, totalLen -> Bool in
                guard maxOffset <= totalLen else { return false }
                var srcBuf = vImage_Buffer(
                    data: UnsafeMutableRawPointer(mutating: srcPtr.advanced(by: cropY * srcBPR + cropX * 4)),
                    height: vImagePixelCount(srcH),
                    width: vImagePixelCount(srcW),
                    rowBytes: srcBPR
                )
                var dstBuf = vImage_Buffer(
                    data: ptrA,
                    height: vImagePixelCount(h),
                    width: vImagePixelCount(w),
                    rowBytes: rowBytes
                )
                return vImageScale_ARGB8888(&srcBuf, &dstBuf, nil, vImage_Flags(kvImageDoNotTile)) == kvImageNoError
            }
            if zeroCopyScaled == true {
                didDirectScale = true
            } else if sourceImage.width * sourceImage.height <= 65_536,
                      let srcData = sourceImage.dataProvider?.data,
                      let srcPtr = CFDataGetBytePtr(srcData),
                      maxOffset <= CFDataGetLength(srcData) {
                var srcBuf = vImage_Buffer(
                    data: UnsafeMutableRawPointer(mutating: srcPtr.advanced(by: cropY * srcBPR + cropX * 4)),
                    height: vImagePixelCount(srcH),
                    width: vImagePixelCount(srcW),
                    rowBytes: srcBPR
                )
                var dstBuf = vImage_Buffer(
                    data: ptrA,
                    height: vImagePixelCount(h),
                    width: vImagePixelCount(w),
                    rowBytes: rowBytes
                )
                if vImageScale_ARGB8888(&srcBuf, &dstBuf, nil, vImage_Flags(kvImageDoNotTile)) == kvImageNoError {
                    didDirectScale = true
                }
            }
        }

        if !didDirectScale {
            guard let subImage = sourceImage.cropping(to: CGRect(x: cropX, y: cropY, width: srcW, height: srcH)),
                  let ctx = CGContext(
                      data: ptrA,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: rowBytes,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            ctx.interpolationQuality = .medium
            ctx.draw(subImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        }

        let scale = max(1.0, CGFloat(sourceImage.width) / max(1.0, viewSize.width))
        let scaledRadius = Int(max(2.0, min(28.0, (radius * scale) / CGFloat(downsample) * 0.45)).rounded())
        let kw = UInt32(min(scaledRadius, max(1, w - 1)) * 2 + 1)
        let kh = UInt32(min(scaledRadius, max(1, h - 1)) * 2 + 1)

        var bufA = vImage_Buffer(data: ptrA, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: rowBytes)
        var bufB = vImage_Buffer(data: ptrB, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: rowBytes)
        let convFlags = vImage_Flags(kvImageEdgeExtend | kvImageDoNotTile)

        let tempSize = vImageBoxConvolve_ARGB8888(&bufA, &bufB, nil, 0, 0, kh, kw, nil, convFlags | vImage_Flags(kvImageGetTempBufferSize))
        let scratch: UnsafeMutableRawPointer? = tempSize > 0
            ? UnsafeMutableRawPointer.allocate(byteCount: Int(tempSize), alignment: 64)
            : nil
        defer { scratch?.deallocate() }

        // 3 separable SIMD box-blur passes converge to an exact true Gaussian kernel (ptrA -> ptrB -> ptrA -> ptrB)
        _ = vImageBoxConvolve_ARGB8888(&bufA, &bufB, scratch, 0, 0, kh, kw, nil, convFlags)
        _ = vImageBoxConvolve_ARGB8888(&bufB, &bufA, scratch, 0, 0, kh, kw, nil, convFlags)
        _ = vImageBoxConvolve_ARGB8888(&bufA, &bufB, scratch, 0, 0, kh, kw, nil, convFlags)

        let outBitmapInfo: UInt32 = (didDirectScale && sourceImage.alphaInfo == .noneSkipFirst)
            ? (CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            : bitmapInfo

        return pageB.consumeIntoCGImage(
            width: w,
            height: h,
            bytesPerRow: rowBytes,
            colorSpace: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: outBitmapInfo),
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    /// Draws an entire list of annotations cleanly, layering Spotlights together in one unified `.evenOdd` cutout pass
    /// before vector annotations so multiple spotlights never double-darken each other!
    public static func drawAll(
        _ items: [AnnotationItem],
        draft: AnnotationItem? = nil,
        within selectionRect: CGRect,
        in ctx: CGContext,
        sourceImage: CGImage?,
        viewSize: CGSize,
        mosaicTileProvider: ((CGRect, CGFloat) -> CGImage?)? = nil,
        blurTileProvider: ((CGRect, CGFloat) -> CGImage?)? = nil
    ) {
        var allItems = items
        if let draft { allItems.append(draft) }

        // Pass 1: Privacy tiles (blur & mosaic) underneath spotlights and vector marks
        for item in allItems {
            switch item {
            case .blur, .mosaic:
                draw(
                    item,
                    in: ctx,
                    sourceImage: sourceImage,
                    viewSize: viewSize,
                    mosaicTileProvider: mosaicTileProvider,
                    blurTileProvider: blurTileProvider
                )
            default:
                break
            }
        }

        // Pass 2: Unified Spotlight cutouts (all spotlight rects shine through one sleek dark scrim)
        let spotlightRects: [CGRect] = allItems.compactMap { item in
            if case .spotlight(let rect) = item, rect.width >= 4, rect.height >= 4 {
                return rect
            }
            return nil
        }
        if !spotlightRects.isEmpty {
            drawUnifiedSpotlights(spotlightRects, within: selectionRect, in: ctx)
        }

        // Pass 3: All vector annotations, highlighters, badges & text on top
        for item in allItems {
            switch item {
            case .blur, .mosaic, .spotlight:
                continue
            default:
                draw(
                    item,
                    in: ctx,
                    sourceImage: sourceImage,
                    viewSize: viewSize,
                    mosaicTileProvider: mosaicTileProvider,
                    blurTileProvider: blurTileProvider
                )
            }
        }
    }

    private static func drawUnifiedSpotlights(_ rects: [CGRect], within selectionRect: CGRect, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        ctx.setFillColor(CGColor(srgbRed: 0.03, green: 0.04, blue: 0.07, alpha: 0.56))
        ctx.beginPath()
        ctx.addRect(selectionRect)
        for rect in rects {
            let corner = min(10.0, min(rect.width, rect.height) * 0.18)
            let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            ctx.addPath(path)
        }
        ctx.fillPath(using: .evenOdd)

        // Luminous glass rim around each spotlighted region
        for rect in rects {
            let corner = min(10.0, min(rect.width, rect.height) * 0.18)
            let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 8, color: CGColor(srgbRed: 0.25, green: 0.78, blue: 1.0, alpha: 0.65))
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.90))
            ctx.setLineWidth(1.6)
            ctx.addPath(path)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// Draws a single `AnnotationItem` into `ctx` (in unflipped AppKit view-point space).
    public static func draw(
        _ item: AnnotationItem,
        in ctx: CGContext,
        sourceImage: CGImage?,
        viewSize: CGSize,
        mosaicTileProvider: ((CGRect, CGFloat) -> CGImage?)? = nil,
        blurTileProvider: ((CGRect, CGFloat) -> CGImage?)? = nil
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        switch item {
        case .rectangle(let rect, let color, let lineWidth):
            guard rect.width >= 1, rect.height >= 1 else { return }
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineJoin(.round)
            let corner = min(5.0, min(rect.width, rect.height) * 0.16)
            let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            ctx.addPath(path)
            ctx.strokePath()

        case .oval(let rect, let color, let lineWidth):
            guard rect.width >= 1, rect.height >= 1 else { return }
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.strokeEllipse(in: rect)

        case .line(let start, let end, let color, let lineWidth):
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineCap(.round)
            ctx.move(to: start)
            ctx.addLine(to: end)
            ctx.strokePath()

        case .arrow(let start, let end, let color, let lineWidth):
            guard let geom = AnnotationGeometry.arrowGeometry(start: start, end: end, lineWidth: lineWidth) else {
                return
            }
            ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34))
            ctx.setStrokeColor(color.cgColor)
            ctx.setFillColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineCap(.round)
            ctx.move(to: start)
            ctx.addLine(to: geom.shaftEnd)
            ctx.strokePath()

            ctx.beginPath()
            ctx.move(to: geom.headTip)
            ctx.addLine(to: geom.leftWing)
            ctx.addLine(to: geom.shaftEnd)
            ctx.addLine(to: geom.rightWing)
            ctx.closePath()
            ctx.fillPath()

        case .curvedArrow(let start, let control, let end, let color, let lineWidth):
            guard let geom = AnnotationGeometry.curvedArrowHead(
                start: start,
                control: control,
                end: end,
                lineWidth: lineWidth
            ) else {
                return
            }
            ctx.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 4, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.38))
            ctx.setStrokeColor(color.cgColor)
            ctx.setFillColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineCap(.round)

            ctx.beginPath()
            ctx.move(to: start)
            ctx.addQuadCurve(to: geom.shaftEnd, control: control)
            ctx.strokePath()

            ctx.beginPath()
            ctx.move(to: geom.headTip)
            ctx.addLine(to: geom.leftWing)
            ctx.addLine(to: geom.shaftEnd)
            ctx.addLine(to: geom.rightWing)
            ctx.closePath()
            ctx.fillPath()

        case .pen(let points, let color, let lineWidth):
            drawSmoothStroke(points: points, color: color.cgColor, lineWidth: lineWidth, in: ctx)

        case .highlighter(let points, let color, let lineWidth):
            ctx.setBlendMode(.multiply)
            drawSmoothStroke(points: points, color: color.withAlpha(0.42), lineWidth: lineWidth, in: ctx)

        case .step(let center, let number, let color, let radius):
            drawStepBadge(center: center, number: number, color: color, radius: radius, in: ctx)

        case .spotlight(let rect):
            // Standalone fallback if called directly outside `drawAll`
            guard rect.width >= 4, rect.height >= 4 else { return }
            let corner = min(10.0, min(rect.width, rect.height) * 0.18)
            let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.90))
            ctx.setLineWidth(1.6)
            ctx.addPath(path)
            ctx.strokePath()

        case .blur(let rect, let radius):
            guard rect.width >= 4, rect.height >= 4 else { return }
            let tile = blurTileProvider?(rect, radius)
                ?? sourceImage.flatMap { makeBlurTile(for: rect, radius: radius, sourceImage: $0, viewSize: viewSize) }
            guard let tile else { return }
            let corner = min(6.0, min(rect.width, rect.height) * 0.18)
            let clipPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            ctx.addPath(clipPath)
            ctx.clip()
            ctx.interpolationQuality = .high
            ctx.draw(tile, in: rect)

        case .mosaic(let rect, let blockSize):
            guard rect.width >= 2, rect.height >= 2 else { return }
            let tile = mosaicTileProvider?(rect, blockSize)
                ?? sourceImage.flatMap { makeMosaicTile(for: rect, blockSize: blockSize, sourceImage: $0, viewSize: viewSize) }
            guard let tile else { return }
            ctx.interpolationQuality = .none
            ctx.draw(tile, in: rect)

        case .text(let origin, let content, let color, let fontSize):
            guard !content.isEmpty else { return }
            drawText(content, at: origin, color: color, fontSize: fontSize, in: ctx)
        }
    }

    /// Fast direct draw helper for in-progress freehand pen/highlighter strokes (avoids O(N²) array copies).
    public static func drawLiveStroke(
        points: [CGPoint],
        isHighlighter: Bool,
        color: AnnotationColor,
        lineWidth: CGFloat,
        in ctx: CGContext
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if isHighlighter {
            ctx.setBlendMode(.multiply)
            drawSmoothStroke(points: points, color: color.withAlpha(0.42), lineWidth: lineWidth, in: ctx)
        } else {
            drawSmoothStroke(points: points, color: color.cgColor, lineWidth: lineWidth, in: ctx)
        }
    }

    private static func drawSmoothStroke(
        points: [CGPoint],
        color: CGColor,
        lineWidth: CGFloat,
        in ctx: CGContext
    ) {
        guard points.count >= 2 else {
            if let pt = points.first {
                let r = lineWidth / 2
                ctx.setFillColor(color)
                ctx.fillEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: lineWidth, height: lineWidth))
            }
            return
        }
        ctx.setStrokeColor(color)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.beginPath()
        ctx.move(to: points[0])
        for idx in 1..<points.count {
            let prev = points[idx - 1]
            let curr = points[idx]
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            ctx.addQuadCurve(to: mid, control: prev)
        }
        if let last = points.last {
            ctx.addLine(to: last)
        }
        ctx.strokePath()
    }

    private static func drawStepBadge(
        center: CGPoint,
        number: Int,
        color: AnnotationColor,
        radius: CGFloat,
        in ctx: CGContext
    ) {
        let badgeRect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        // 1. Soft 3D elevation shadow
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -2.5),
            blur: 7,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.48)
        )
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: badgeRect)
        ctx.restoreGState()

        // 2. Subtle top-lit glossy dome gradient inside circle
        ctx.saveGState()
        ctx.addEllipse(in: badgeRect)
        ctx.clip()
        if let grad = stepBadgeSheenGradient {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: badgeRect.midX, y: badgeRect.maxY),
                end: CGPoint(x: badgeRect.midX, y: badgeRect.minY),
                options: []
            )
        }
        ctx.restoreGState()

        // 3. Crisp white halo border
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.94))
        ctx.setLineWidth(max(1.8, radius * 0.14))
        ctx.strokeEllipse(in: badgeRect.insetBy(dx: 0.9, dy: 0.9))
        ctx.restoreGState()

        // 4. Centered crisp digit (auto-contrasts dark ink on light yellow/white badges!)
        let luminance = 0.299 * color.r + 0.587 * color.g + 0.114 * color.b
        let textColor: CGColor = luminance > 0.72
            ? CGColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
            : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1.0)

        let label = "\(number)"
        let fontSize = radius * (label.count > 1 ? 0.95 : 1.12)
        let boldFont = cachedBoldFont(size: fontSize)

        let attrs: [CFString: Any] = [
            kCTFontAttributeName: boldFont,
            kCTForegroundColorAttributeName: textColor,
        ]
        let attrStr = CFAttributedStringCreate(nil, label as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(
            x: center.x - bounds.midX,
            y: center.y - bounds.midY
        )
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawText(
        _ content: String,
        at origin: CGPoint,
        color: AnnotationColor,
        fontSize: CGFloat,
        in ctx: CGContext
    ) {
        let boldFont = cachedBoldFont(size: fontSize)

        let lines = content.components(separatedBy: .newlines)
        let lineHeight = fontSize * 1.24

        let shadowColor = (color.r + color.g + color.b) < 0.6
            ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.70)
            : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.75)
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 2.5, color: shadowColor)
        ctx.textMatrix = .identity

        let attrs: [CFString: Any] = [
            kCTFontAttributeName: boldFont,
            kCTForegroundColorAttributeName: color.cgColor,
        ]

        for (index, lineText) in lines.enumerated() {
            let attrStr = CFAttributedStringCreate(nil, lineText as CFString, attrs as CFDictionary)!
            let ctLine = CTLineCreateWithAttributedString(attrStr)
            let baselineY = origin.y - CGFloat(index) * lineHeight
            ctx.textPosition = CGPoint(x: origin.x, y: baselineY)
            CTLineDraw(ctLine, ctx)
        }
    }

    /// Renders the final cropped Retina `CGImage` with all annotations baked in.
    /// When `items` is empty, detaches small crops into a compact buffer so 20–60 MB fullscreen buffers are freed immediately!
    public static func renderAnnotatedCrop(
        sourceImage: CGImage,
        selectionRect: CGRect,
        viewSize: CGSize,
        items: [AnnotationItem]
    ) -> CGImage? {
        autoreleasepool {
            guard let cropRect = SelectionGeometry.cgImageCropRect(
                appKitRect: selectionRect,
                viewSize: viewSize,
                imagePixelWidth: sourceImage.width,
                imagePixelHeight: sourceImage.height
            ) else {
                return nil
            }

            if items.isEmpty {
                return ImageEncoder.materializeCompactCrop(sourceImage, rect: cropRect)
            }

            guard let croppedBase = sourceImage.cropping(to: cropRect) else {
                return nil
            }

            let outW = croppedBase.width
            let outH = croppedBase.height
            let preferredSpace = ImageEncoder.preferredRGBColorSpace(for: sourceImage)
            let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

            let canvas = DirectPageCanvas(width: outW, height: outH, colorSpace: preferredSpace, bitmapInfo: bitmapInfo)
                ?? DirectPageCanvas(width: outW, height: outH, colorSpace: sRGBSpace, bitmapInfo: bitmapInfo)

            guard let canvas, let ctx = canvas.context else {
                return croppedBase
            }

            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.draw(croppedBase, in: CGRect(x: 0, y: 0, width: outW, height: outH))

            // Map AppKit view-point coordinates into cropped Retina pixel space
            let scaleX = CGFloat(outW) / max(1.0, selectionRect.width)
            let scaleY = CGFloat(outH) / max(1.0, selectionRect.height)
            ctx.scaleBy(x: scaleX, y: scaleY)
            ctx.translateBy(x: -selectionRect.minX, y: -selectionRect.minY)

            drawAll(
                items,
                within: selectionRect,
                in: ctx,
                sourceImage: sourceImage,
                viewSize: viewSize
            )

            return canvas.makeCGImage() ?? croppedBase
        }
    }
}
