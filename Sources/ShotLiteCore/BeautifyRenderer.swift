import CoreGraphics
import Foundation

// MARK: - Studio Beautify Configuration Models

public enum BeautifyPreset: String, CaseIterable, Sendable, Equatable, Codable {
    case adaptive
    case tahoeAurora
    case midnightMesh
    case sunsetCoral
    case emeraldMist
    case cyberPrism
    case obsidian
    case softPaper

    public var displayName: String {
        switch self {
        case .adaptive:     return L10n.text(en: "Adaptive", tr: "Akıllı")
        case .tahoeAurora:  return "Tahoe"
        case .midnightMesh: return L10n.text(en: "Midnight", tr: "Gece")
        case .sunsetCoral:  return L10n.text(en: "Sunset", tr: "Gün Batımı")
        case .emeraldMist:  return L10n.text(en: "Emerald", tr: "Zümrüt")
        case .cyberPrism:   return L10n.text(en: "Prism", tr: "Prizma")
        case .obsidian:     return L10n.text(en: "Obsidian", tr: "Obsidyen")
        case .softPaper:    return L10n.text(en: "Studio", tr: "Stüdyo")
        }
    }

    public struct Palette: Sendable, Equatable {
        public let baseStart: (CGFloat, CGFloat, CGFloat)
        public let baseEnd: (CGFloat, CGFloat, CGFloat)
        public let orb1: (CGFloat, CGFloat, CGFloat, CGFloat) // r,g,b,a
        public let orb2: (CGFloat, CGFloat, CGFloat, CGFloat)
        public let orb3: (CGFloat, CGFloat, CGFloat, CGFloat)
        public let isLightSurface: Bool

        public static func == (lhs: Palette, rhs: Palette) -> Bool {
            lhs.baseStart == rhs.baseStart &&
            lhs.baseEnd == rhs.baseEnd &&
            lhs.orb1 == rhs.orb1 &&
            lhs.orb2 == rhs.orb2 &&
            lhs.orb3 == rhs.orb3 &&
            lhs.isLightSurface == rhs.isLightSurface
        }
    }

    public var staticPalette: Palette {
        switch self {
        case .tahoeAurora, .adaptive:
            return Palette(
                baseStart: (0.06, 0.14, 0.36),
                baseEnd:   (0.11, 0.38, 0.78),
                orb1:      (0.18, 0.84, 0.98, 0.62),
                orb2:      (0.46, 0.24, 0.96, 0.52),
                orb3:      (0.08, 0.56, 1.00, 0.45),
                isLightSurface: false
            )
        case .midnightMesh:
            return Palette(
                baseStart: (0.04, 0.05, 0.12),
                baseEnd:   (0.12, 0.14, 0.30),
                orb1:      (0.24, 0.36, 0.96, 0.48),
                orb2:      (0.54, 0.18, 0.78, 0.40),
                orb3:      (0.08, 0.64, 0.86, 0.28),
                isLightSurface: false
            )
        case .sunsetCoral:
            return Palette(
                baseStart: (0.36, 0.10, 0.36),
                baseEnd:   (0.96, 0.44, 0.32),
                orb1:      (1.00, 0.74, 0.36, 0.60),
                orb2:      (0.92, 0.20, 0.54, 0.58),
                orb3:      (0.42, 0.18, 0.88, 0.42),
                isLightSurface: false
            )
        case .emeraldMist:
            return Palette(
                baseStart: (0.04, 0.18, 0.22),
                baseEnd:   (0.08, 0.48, 0.42),
                orb1:      (0.22, 0.92, 0.68, 0.50),
                orb2:      (0.08, 0.66, 0.86, 0.45),
                orb3:      (0.52, 0.96, 0.62, 0.28),
                isLightSurface: false
            )
        case .cyberPrism:
            return Palette(
                baseStart: (0.14, 0.06, 0.28),
                baseEnd:   (0.26, 0.12, 0.58),
                orb1:      (0.98, 0.24, 0.68, 0.58),
                orb2:      (0.12, 0.88, 1.00, 0.55),
                orb3:      (0.62, 0.28, 1.00, 0.46),
                isLightSurface: false
            )
        case .obsidian:
            return Palette(
                baseStart: (0.07, 0.08, 0.10),
                baseEnd:   (0.16, 0.18, 0.22),
                orb1:      (0.32, 0.42, 0.56, 0.28),
                orb2:      (0.20, 0.22, 0.28, 0.35),
                orb3:      (0.55, 0.64, 0.78, 0.14),
                isLightSurface: false
            )
        case .softPaper:
            return Palette(
                baseStart: (0.91, 0.93, 0.96),
                baseEnd:   (0.97, 0.97, 0.99),
                orb1:      (0.78, 0.86, 1.00, 0.48),
                orb2:      (0.96, 0.84, 0.94, 0.40),
                orb3:      (0.84, 0.96, 0.94, 0.36),
                isLightSurface: true
            )
        }
    }
}

public enum BeautifyAspectRatio: String, CaseIterable, Sendable, Equatable, Codable {
    case auto
    case ratio16x9
    case ratio4x3
    case ratio1x1

    public var displayName: String {
        switch self {
        case .auto:      return L10n.text(en: "Auto", tr: "Oto")
        case .ratio16x9: return "16:9"
        case .ratio4x3:  return "4:3"
        case .ratio1x1:  return "1:1"
        }
    }

    public var numericRatio: CGFloat? {
        switch self {
        case .auto:      return nil
        case .ratio16x9: return 16.0 / 9.0
        case .ratio4x3:  return 4.0 / 3.0
        case .ratio1x1:  return 1.0
        }
    }
}

public enum BeautifyFrameStyle: String, CaseIterable, Sendable, Equatable, Codable {
    case none
    case glassBezel
    case macOSWindow

    public var displayName: String {
        switch self {
        case .none:        return L10n.text(en: "Plain", tr: "Yalın")
        case .glassBezel:  return L10n.text(en: "Glass", tr: "Cam")
        case .macOSWindow: return "macOS"
        }
    }
}

public struct BeautifyConfig: Equatable, Sendable, Codable {
    public var preset: BeautifyPreset
    public var padding: CGFloat
    public var cornerRadius: CGFloat
    public var shadowIntensity: CGFloat
    public var aspectRatio: BeautifyAspectRatio
    public var frameStyle: BeautifyFrameStyle
    public var grainAmount: CGFloat

    public init(
        preset: BeautifyPreset = .tahoeAurora,
        padding: CGFloat = 64,
        cornerRadius: CGFloat = 18,
        shadowIntensity: CGFloat = 0.78,
        aspectRatio: BeautifyAspectRatio = .auto,
        frameStyle: BeautifyFrameStyle = .glassBezel,
        grainAmount: CGFloat = 0.16
    ) {
        self.preset = preset
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadowIntensity = shadowIntensity
        self.aspectRatio = aspectRatio
        self.frameStyle = frameStyle
        self.grainAmount = grainAmount
    }
}

// MARK: - Pure CoreGraphics Studio Beautifier (0 KB Idle RAM, Zero CoreImage/Metal)

public enum BeautifyRenderer {
    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Static 128×128 deterministic zero-mean signed noise LUT (`16 KB`, values in `[-48, +48]`)
    /// evaluated inline during fused backdrop + shadow scanline synthesis (zero 64 KB `CGImage` tile pass).
    private static let cachedGrainDeltas: [Int8] = {
        let count = 128 * 128
        var deltas = [Int8](repeating: 0, count: count)
        var state: UInt64 = 0x5EED_C0DE_1400_5417
        for i in 0..<count {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let centered = Int((state >> 33) & 0xFF) - 128 // [-128, +127]
            let scaled = max(-48, min(48, (centered * 48) / 128))
            deltas[i] = Int8(scaled)
        }
        return deltas
    }()

    /// Extracts a harmonious adaptive palette from the image's edge pixels so the backdrop feels custom-tailored.
    public static func adaptivePalette(for image: CGImage) -> BeautifyPreset.Palette {
        let sampleW = 16
        let sampleH = 16
        var pixels = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
        let cs = sRGBSpace

        guard let ctx = CGContext(
            data: &pixels,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return BeautifyPreset.tahoeAurora.staticPalette
        }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        func avgColor(xRange: Range<Int>, yRange: Range<Int>) -> (CGFloat, CGFloat, CGFloat) {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, n: CGFloat = 0
            for y in yRange {
                for x in xRange {
                    let i = (y * sampleW + x) * 4
                    r += CGFloat(pixels[i]) / 255.0
                    g += CGFloat(pixels[i + 1]) / 255.0
                    b += CGFloat(pixels[i + 2]) / 255.0
                    n += 1
                }
            }
            guard n > 0 else { return (0.14, 0.36, 0.72) }
            return (r / n, g / n, b / n)
        }

        let tl = avgColor(xRange: 0..<8, yRange: 0..<8)
        let br = avgColor(xRange: 8..<16, yRange: 8..<16)
        let tr = avgColor(xRange: 8..<16, yRange: 0..<8)

        // Boost richness slightly so desaturated UI screenshots still get a studio-grade luminous backdrop
        func boost(_ c: (CGFloat, CGFloat, CGFloat), darken: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
            let avg = (c.0 + c.1 + c.2) / 3.0
            let sat: CGFloat = 1.45
            let nr = max(0.05, min(0.95, (avg + (c.0 - avg) * sat) * darken))
            let ng = max(0.05, min(0.95, (avg + (c.1 - avg) * sat) * darken))
            let nb = max(0.08, min(0.98, (avg + (c.2 - avg) * sat) * darken))
            return (nr, ng, nb)
        }

        let c1 = boost(tl, darken: 0.62)
        let c2 = boost(br, darken: 0.78)
        let c3 = boost(tr, darken: 1.05)

        let avgLum = (c1.0 + c1.1 + c1.2 + c2.0 + c2.1 + c2.2) / 6.0
        return BeautifyPreset.Palette(
            baseStart: c1,
            baseEnd: c2,
            orb1: (min(1, c3.0 + 0.14), min(1, c3.1 + 0.18), min(1, c3.2 + 0.24), 0.56),
            orb2: (min(1, c2.0 + 0.22), min(1, c2.1 + 0.10), min(1, c2.2 + 0.26), 0.46),
            orb3: (min(1, c1.0 + 0.12), min(1, c1.1 + 0.22), min(1, c1.2 + 0.20), 0.38),
            isLightSurface: avgLum > 0.78
        )
    }

    /// Computes output canvas dimensions (in pixels) for a given source image pixel size & config.
    public static func outputCanvasSize(
        for imagePixelSize: CGSize,
        config: BeautifyConfig,
        scaleFactor: CGFloat = 2.0
    ) -> CGSize {
        let padPx = max(0, config.padding) * scaleFactor
        let titleBarH: CGFloat = (config.frameStyle == .macOSWindow) ? (30.0 * scaleFactor) : 0
        let bezelPx: CGFloat = (config.frameStyle == .glassBezel) ? (10.0 * scaleFactor) : 0

        let contentW = imagePixelSize.width + bezelPx * 2
        let contentH = imagePixelSize.height + titleBarH + bezelPx * 2

        var canvasW = contentW + padPx * 2
        var canvasH = contentH + padPx * 2

        if let ratio = config.aspectRatio.numericRatio {
            let currentRatio = canvasW / max(1, canvasH)
            if currentRatio < ratio {
                canvasW = canvasH * ratio
            } else {
                canvasH = canvasW / ratio
            }
        }

        return CGSize(width: max(32, ceil(canvasW)), height: max(32, ceil(canvasH)))
    }

    /// Renders a studio-beautified CGImage (Mesh Aurora backdrop + subtle grain + multi-layer shadow +
    /// macOS window / glass bezel + squircle corners). Set `maxOutputDimension` for rapid live previewing,
    /// `precomputedPalette` to avoid re-sampling adaptive edge pixels on every slider drag, and
    /// `originalSourceSize` when passing a pre-downscaled preview source so padding, bezel, and titlebar
    /// proportions match the full-resolution export identically.
    public static func render(
        image source: CGImage,
        config: BeautifyConfig,
        maxOutputDimension: Int? = nil,
        precomputedPalette: BeautifyPreset.Palette? = nil,
        originalSourceSize: CGSize? = nil
    ) -> CGImage? {
        autoreleasepool {
            let srcW = originalSourceSize?.width ?? CGFloat(source.width)
            let srcH = originalSourceSize?.height ?? CGFloat(source.height)
            guard srcW >= 2, srcH >= 2 else { return nil }

            // Normalize scale relative to typical Retina captures so padding/radius look proportional on any crop
            let baseScale: CGFloat = max(1.0, min(2.0, min(srcW, srcH) / 420.0 + 0.6))
            let fullCanvas = outputCanvasSize(
                for: CGSize(width: srcW, height: srcH),
                config: config,
                scaleFactor: baseScale
            )

            var previewScale: CGFloat = 1.0
            if let maxDim = maxOutputDimension {
                let longest = max(fullCanvas.width, fullCanvas.height)
                if longest > CGFloat(maxDim) {
                    previewScale = CGFloat(maxDim) / longest
                }
            }

            let outW = max(32, Int((fullCanvas.width * previewScale).rounded()))
            let outH = max(32, Int((fullCanvas.height * previewScale).rounded()))
            let unit = baseScale * previewScale

            let cs = ImageEncoder.preferredRGBColorSpace(for: source)
            let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            guard let canvas = DirectPageCanvas(
                width: outW,
                height: outH,
                colorSpace: cs,
                bitmapInfo: bitmapInfo
            ), let ctx = canvas.context, let canvasBytes = canvas.mutableBytePointer else {
                return nil
            }

            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.interpolationQuality = .high

            let canvasRect = CGRect(x: 0, y: 0, width: CGFloat(outW), height: CGFloat(outH))
            let palette: BeautifyPreset.Palette
            if let precomputedPalette {
                palette = precomputedPalette
            } else if config.preset == .adaptive {
                palette = adaptivePalette(for: source)
            } else {
                palette = config.preset.staticPalette
            }

            // Layout framed screenshot centered inside canvas
            let drawImgW = srcW * previewScale
            let drawImgH = srcH * previewScale
            let titleBarH: CGFloat = (config.frameStyle == .macOSWindow) ? (30.0 * unit) : 0
            let bezelPad: CGFloat = (config.frameStyle == .glassBezel) ? (10.0 * unit) : 0

            let totalCardW = drawImgW + bezelPad * 2
            let totalCardH = drawImgH + titleBarH + bezelPad * 2
            let cardRect = CGRect(
                x: floor((canvasRect.width - totalCardW) * 0.5),
                y: floor((canvasRect.height - totalCardH) * 0.5),
                width: totalCardW,
                height: totalCardH
            )
            let outerRadius = min(config.cornerRadius * unit, min(cardRect.width, cardRect.height) * 0.25)

            // 1–4. Fused Single-Pass Synthesis (ARM64 4-Wide SIMD + Theorem-Exact Constant Span Partitioning):
            //   - Band-limited 64×64 Display-P3 Aurora Mesh bilinearly interpolated to full Retina
            //   - Organic midtone-weighted film grain + 1.6% anti-banding micro-dither
            //   - Closed-form analytic dual Gaussian rounded-rect drop shadows (`0 KB` offscreen shadow buffers!)
            //   - Inline analytic sub-pixel SDF frosted glass bezel & outer specular rim for `.glassBezel` (`0 KB` clip mask!)
            synthesizeBackdropGrainAndShadows(
                dstBase: canvasBytes,
                dstBytesPerRow: canvas.bytesPerRow,
                outW: outW,
                outH: outH,
                palette: palette,
                colorSpace: cs,
                grainAmount: config.grainAmount,
                shadowIntensity: config.shadowIntensity,
                cardRect: cardRect,
                cornerRadius: outerRadius,
                unit: unit,
                synthesizeGlassBezel: config.frameStyle == .glassBezel
            )

            // 5. Render Frame Style + Analytically Rounded Screenshot (0 KB CoreGraphics clip/stroke masks -> 0 KB MALLOC_LARGE!)
            switch config.frameStyle {
            case .none:
                drawWithAnalyticRoundedClip(
                    rect: cardRect,
                    cornerRadius: outerRadius,
                    canvasBytes: canvasBytes,
                    bytesPerRow: canvas.bytesPerRow,
                    outW: outW,
                    outH: outH
                ) {
                    ctx.draw(source, in: cardRect)
                }

                // Crisp subtle specular rim (analytic SDF — avoids CoreGraphics' ~8 MB full-canvas stroke mask)
                drawAnalyticRoundedRectStroke(
                    rect: cardRect,
                    cornerRadius: outerRadius,
                    lineWidth: max(1.0, 1.0 * unit),
                    r: 1, g: 1, b: 1,
                    alpha: palette.isLightSurface ? 0.55 : 0.26,
                    canvasBytes: canvasBytes,
                    bytesPerRow: canvas.bytesPerRow,
                    outW: outW,
                    outH: outH
                )

            case .glassBezel:
                // Frosted glass surround + outer specular rim were already synthesized analytically with 0 clip buffers!
                // Now draw only the inner screenshot + inner hairline using analytic corner masking (0 KB MALLOC_LARGE).
                let innerRect = cardRect.insetBy(dx: bezelPad, dy: bezelPad)
                let innerRadius = max(2, outerRadius - bezelPad * 0.65)
                drawWithAnalyticRoundedClip(
                    rect: innerRect,
                    cornerRadius: innerRadius,
                    canvasBytes: canvasBytes,
                    bytesPerRow: canvas.bytesPerRow,
                    outW: outW,
                    outH: outH
                ) {
                    ctx.draw(source, in: innerRect)
                }

                drawAnalyticRoundedRectStroke(
                    rect: innerRect,
                    cornerRadius: innerRadius,
                    lineWidth: max(0.75, 0.75 * unit),
                    r: 0, g: 0, b: 0,
                    alpha: 0.18,
                    canvasBytes: canvasBytes,
                    bytesPerRow: canvas.bytesPerRow,
                    outW: outW,
                    outH: outH
                )

            case .macOSWindow:
                drawWithAnalyticRoundedClip(
                    rect: cardRect,
                    cornerRadius: outerRadius,
                    canvasBytes: canvasBytes,
                    bytesPerRow: canvas.bytesPerRow,
                    outW: outW,
                    outH: outH
                ) {
                    // Screenshot sits below titlebar (AppKit bottom-left coordinates)
                    let imgRect = CGRect(x: cardRect.minX, y: cardRect.minY, width: drawImgW, height: drawImgH)
                    ctx.draw(source, in: imgRect)

                    // Sleek macOS window chrome header bar
                    let barRect = CGRect(x: cardRect.minX, y: cardRect.maxY - titleBarH, width: cardRect.width, height: titleBarH)
                    let topCol = palette.isLightSurface
                        ? CGColor(srgbRed: 0.96, green: 0.97, blue: 0.98, alpha: 0.98)
                        : CGColor(srgbRed: 0.16, green: 0.17, blue: 0.20, alpha: 0.96)
                    let botCol = palette.isLightSurface
                        ? CGColor(srgbRed: 0.91, green: 0.92, blue: 0.94, alpha: 0.98)
                        : CGColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 0.96)
                    if let barGrad = CGGradient(colorsSpace: cs, colors: [topCol, botCol] as CFArray, locations: [0, 1]) {
                        ctx.saveGState()
                        ctx.clip(to: barRect)
                        ctx.drawLinearGradient(
                            barGrad,
                            start: CGPoint(x: barRect.midX, y: barRect.maxY),
                            end: CGPoint(x: barRect.midX, y: barRect.minY),
                            options: []
                        )
                        ctx.restoreGState()
                    }

                    // Hairline divider under titlebar
                    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: palette.isLightSurface ? 0.45 : 0.10))
                    ctx.fill(CGRect(x: barRect.minX, y: barRect.minY, width: barRect.width, height: max(1, 1 * unit)))

                    // Authentic macOS traffic lights (Red, Yellow, Green)
                    let dotR = 5.4 * unit
                    let dotY = barRect.midY
                    let startX = barRect.minX + 16.0 * unit
                    let stepX = 18.5 * unit
                    let lights: [(CGFloat, CGFloat, CGFloat)] = [
                        (1.00, 0.37, 0.34),
                        (1.00, 0.74, 0.18),
                        (0.16, 0.79, 0.25),
                    ]
                    for (idx, col) in lights.enumerated() {
                        let cx = startX + CGFloat(idx) * stepX
                        let dotRect = CGRect(x: cx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2)
                        ctx.setFillColor(CGColor(srgbRed: col.0, green: col.1, blue: col.2, alpha: 1.0))
                        ctx.fillEllipse(in: dotRect)
                        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.18))
                        ctx.setLineWidth(max(0.5, 0.6 * unit))
                        ctx.strokeEllipse(in: dotRect)
                    }
                }

                // Outer crisp window bezel (analytic SDF — avoids CoreGraphics' ~8 MB full-canvas stroke mask)
                drawAnalyticRoundedRectStroke(
                    rect: cardRect,
                    cornerRadius: outerRadius,
                    lineWidth: max(1.0, 1.0 * unit),
                    r: 1, g: 1, b: 1,
                    alpha: palette.isLightSurface ? 0.68 : 0.26,
                    canvasBytes: canvasBytes,
                    bytesPerRow: canvas.bytesPerRow,
                    outW: outW,
                    outH: outH
                )
            }

            return canvas.makeCGImage()
        }
    }

    // MARK: - Zero-MALLOC_LARGE Analytic Rounded-Rect Compositing & Rim Stroke

    /// Saves only the 4 small corner patches of `canvasBytes` covering `rect`'s rounded corners (`~16–32 KB`),
    /// invokes `drawContent()` unclipped (completely avoiding CoreGraphics' `~8–10 MB` `MALLOC_LARGE` clip mask),
    /// then blends only those 4 corner patches back using exact analytic sub-pixel SDF coverage.
    private static func drawWithAnalyticRoundedClip(
        rect: CGRect,
        cornerRadius: CGFloat,
        canvasBytes: UnsafeMutablePointer<UInt8>,
        bytesPerRow: Int,
        outW: Int,
        outH: Int,
        drawContent: () -> Void
    ) {
        let r = Float(max(0, min(cornerRadius, min(rect.width, rect.height) * 0.5)))
        let xMin = max(0, Int(floor(rect.minX)))
        let xMax = min(outW, Int(ceil(rect.maxX)))
        let yMin = max(0, Int(floor(CGFloat(outH) - rect.maxY)))
        let yMax = min(outH, Int(ceil(CGFloat(outH) - rect.minY)))

        guard r > 0.25, xMin < xMax, yMin < yMax else {
            drawContent()
            return
        }

        let pad = Int(ceil(r)) + 2
        let leftEnd = min(xMax, xMin + pad)
        let rightStart = max(leftEnd, xMax - pad)
        let topEnd = min(yMax, yMin + pad)
        let botStart = max(topEnd, yMax - pad)

        let boxes: [(Int, Int, Int, Int)] = [
            (xMin, leftEnd, yMin, topEnd),
            (rightStart, xMax, yMin, topEnd),
            (xMin, leftEnd, botStart, yMax),
            (rightStart, xMax, botStart, yMax),
        ]

        var totalSaved = 0
        for (bx0, bx1, by0, by1) in boxes where bx0 < bx1 && by0 < by1 {
            totalSaved += (bx1 - bx0) * (by1 - by0)
        }
        var savedBackdrop = [UInt32](repeating: 0, count: totalSaved)
        var cursor = 0
        for (bx0, bx1, by0, by1) in boxes where bx0 < bx1 && by0 < by1 {
            let bw = bx1 - bx0
            for y in by0..<by1 {
                let row32 = UnsafeRawPointer(canvasBytes.advanced(by: y * bytesPerRow))
                    .assumingMemoryBound(to: UInt32.self)
                for dx in 0..<bw {
                    savedBackdrop[cursor] = row32[bx0 + dx]
                    cursor += 1
                }
            }
        }

        drawContent()

        let cx = Float(rect.midX)
        let cyCG = Float(rect.midY)
        let innerHX = max(0, Float(rect.width * 0.5) - r)
        let innerHY = max(0, Float(rect.height * 0.5) - r)

        cursor = 0
        for (bx0, bx1, by0, by1) in boxes where bx0 < bx1 && by0 < by1 {
            for y in by0..<by1 {
                let pyCG = Float(outH - 1 - y) + 0.5
                let dy = abs(pyCG - cyCG)
                let row32 = UnsafeMutableRawPointer(canvasBytes.advanced(by: y * bytesPerRow))
                    .assumingMemoryBound(to: UInt32.self)
                for x in bx0..<bx1 {
                    let bgPx = savedBackdrop[cursor]
                    cursor += 1
                    let pxCG = Float(x) + 0.5
                    let sdf = roundedRectSDF(dx: abs(pxCG - cx), dy: dy, innerHX: innerHX, innerHY: innerHY, radius: r)
                    let cov = min(1.0, max(0.0, 0.5 - sdf))
                    if cov >= 0.996 {
                        continue
                    } else if cov <= 0.004 {
                        row32[x] = bgPx
                    } else {
                        let aQ = Int((cov * 256.0).rounded())
                        let invQ = 256 - aQ
                        let fgPx = row32[x]
                        let fb = Int(fgPx & 0xFF)
                        let fg = Int((fgPx >> 8) & 0xFF)
                        let fr = Int((fgPx >> 16) & 0xFF)
                        let fa = Int((fgPx >> 24) & 0xFF)
                        let bb = Int(bgPx & 0xFF)
                        let bg = Int((bgPx >> 8) & 0xFF)
                        let br = Int((bgPx >> 16) & 0xFF)
                        let ba = Int((bgPx >> 24) & 0xFF)
                        let ob = (fb * aQ + bb * invQ + 128) >> 8
                        let og = (fg * aQ + bg * invQ + 128) >> 8
                        let or_ = (fr * aQ + br * invQ + 128) >> 8
                        let oa = (fa * aQ + ba * invQ + 128) >> 8
                        row32[x] = UInt32(ob) | (UInt32(og) << 8) | (UInt32(or_) << 16) | (UInt32(oa) << 24)
                    }
                }
            }
        }
    }

    /// Draws an anti-aliased rounded-rect rim stroke directly onto `canvasBytes` using the exact analytic SDF,
    /// avoiding CoreGraphics' `~8–10 MB` `MALLOC_LARGE` full-canvas stroke coverage mask (`0` heap allocations).
    private static func drawAnalyticRoundedRectStroke(
        rect: CGRect,
        cornerRadius: CGFloat,
        lineWidth: CGFloat,
        r red: CGFloat,
        g green: CGFloat,
        b blue: CGFloat,
        alpha: CGFloat,
        canvasBytes: UnsafeMutablePointer<UInt8>,
        bytesPerRow: Int,
        outW: Int,
        outH: Int
    ) {
        guard alpha > 0.002, lineWidth > 0.05 else { return }

        let r = Float(max(0, min(cornerRadius, min(rect.width, rect.height) * 0.5)))
        let halfW = Float(lineWidth * 0.5)
        let reach = halfW + 1.0
        let margin = Int(ceil(reach)) + 1

        let bx0 = max(0, Int(floor(rect.minX)) - margin)
        let bx1 = min(outW, Int(ceil(rect.maxX)) + margin)
        let by0 = max(0, Int(floor(CGFloat(outH) - rect.maxY)) - margin)
        let by1 = min(outH, Int(ceil(CGFloat(outH) - rect.minY)) + margin)
        guard bx0 < bx1, by0 < by1 else { return }

        let cx = Float(rect.midX)
        let cyCG = Float(rect.midY)
        let innerHX = max(0, Float(rect.width * 0.5) - r)
        let innerHY = max(0, Float(rect.height * 0.5) - r)

        let sB = Int((max(0, min(1, blue)) * 255.0).rounded())
        let sG = Int((max(0, min(1, green)) * 255.0).rounded())
        let sR = Int((max(0, min(1, red)) * 255.0).rounded())
        let alphaScale256 = Float(max(0, min(1, alpha))) * 256.0

        let cornerBandY = Int(ceil(r)) + margin + 1
        let topBandEnd = min(by1, by0 + cornerBandY)
        let botBandStart = max(topBandEnd, by1 - cornerBandY)
        let sideBandX = margin * 2 + 2
        let leftEdgeEnd = min(bx1, bx0 + sideBandX)
        let rightEdgeStart = max(leftEdgeEnd, bx1 - sideBandX)

        @inline(__always)
        func blendPixel(_ row32: UnsafeMutablePointer<UInt32>, x: Int, aQ: Int) {
            if aQ <= 0 { return }
            let inv = 256 - aQ
            let px = row32[x]
            let ob = (Int(px & 0xFF) * inv + sB * aQ + 128) >> 8
            let og = (Int((px >> 8) & 0xFF) * inv + sG * aQ + 128) >> 8
            let or_ = (Int((px >> 16) & 0xFF) * inv + sR * aQ + 128) >> 8
            row32[x] = UInt32(ob) | (UInt32(og) << 8) | (UInt32(or_) << 16) | (px & 0xFF00_0000)
        }

        @inline(__always)
        func renderSpan(row32: UnsafeMutablePointer<UInt32>, dy: Float, x0: Int, x1: Int) {
            for x in x0..<x1 {
                let pxCG = Float(x) + 0.5
                let sdf = roundedRectSDF(dx: abs(pxCG - cx), dy: dy, innerHX: innerHX, innerHY: innerHY, radius: r)
                let dist = abs(sdf)
                if dist < halfW + 0.5 {
                    let cov = min(1.0, max(0.0, (halfW + 0.5) - dist))
                    blendPixel(row32, x: x, aQ: min(256, Int((cov * alphaScale256).rounded())))
                }
            }
        }

        for y in by0..<by1 {
            let pyCG = Float(outH - 1 - y) + 0.5
            let dy = abs(pyCG - cyCG)
            let row32 = UnsafeMutableRawPointer(canvasBytes.advanced(by: y * bytesPerRow))
                .assumingMemoryBound(to: UInt32.self)
            if y < topBandEnd || y >= botBandStart {
                renderSpan(row32: row32, dy: dy, x0: bx0, x1: bx1)
            } else {
                renderSpan(row32: row32, dy: dy, x0: bx0, x1: leftEdgeEnd)
                renderSpan(row32: row32, dy: dy, x0: rightEdgeStart, x1: bx1)
            }
        }
    }

    // MARK: - Fused Multi-Scale Aurora + Film Grain + Analytic Closed-Form SDF Gaussian Shadow

    /// Branchless Abramowitz & Stegun 7.1.27 rational `erf(x)` approximation (`0` `exp()` calls, max error `< 5e-4`).
    @inline(__always)
    private static func fastErf(_ x: Float) -> Float {
        let a = abs(x)
        if a >= 3.6 { return x >= 0 ? 1.0 : -1.0 }
        let t = 1.0 + a * (0.278393 + a * (0.230389 + a * (0.000972 + a * 0.078108)))
        let t2 = t * t
        let val = 1.0 - (1.0 / (t2 * t2))
        return x >= 0 ? val : -val
    }

    /// 4-wide ARM64 NEON vectorized `erf(x)` (`SIMD4<Float>`, `0` branches, `0` `exp()` calls).
    @inline(__always)
    private static func fastErf4(_ x: SIMD4<Float>) -> SIMD4<Float> {
        let negMask = x .< SIMD4<Float>.zero
        let absX = x.replacing(with: -x, where: negMask)
        let a = pointwiseMin(absX, SIMD4<Float>(repeating: 3.6))
        var t = SIMD4<Float>(repeating: 0.078108)
        t = t * a + SIMD4<Float>(repeating: 0.000972)
        t = t * a + SIMD4<Float>(repeating: 0.230389)
        t = t * a + SIMD4<Float>(repeating: 0.278393)
        t = t * a + SIMD4<Float>(repeating: 1.0)
        let t2 = t * t
        let val = SIMD4<Float>(repeating: 1.0) - (SIMD4<Float>(repeating: 1.0) / (t2 * t2))
        return val.replacing(with: -val, where: negMask)
    }

    @inline(__always)
    private static func roundedRectSDF(
        dx: Float,
        dy: Float,
        innerHX: Float,
        innerHY: Float,
        radius: Float
    ) -> Float {
        let qx = dx - innerHX
        let qy = dy - innerHY
        if qx > 0 && qy > 0 {
            return sqrtf(qx * qx + qy * qy) - radius
        }
        return max(qx, qy) - radius
    }

    /// 4-wide ARM64 NEON vectorized 2D rounded-box SDF (`fsqrt.4s` only when corners overlap).
    @inline(__always)
    private static func roundedRectSDF4(
        dx: SIMD4<Float>,
        dy: Float,
        innerHX: Float,
        innerHY: Float,
        radius: Float
    ) -> SIMD4<Float> {
        let qx = dx - SIMD4<Float>(repeating: innerHX)
        let qyScalar = dy - innerHY
        let qy = SIMD4<Float>(repeating: qyScalar)
        let box = pointwiseMax(qx, qy) - SIMD4<Float>(repeating: radius)
        if qyScalar <= 0 {
            return box
        }
        let cornerMask = qx .> SIMD4<Float>.zero
        if cornerMask == SIMDMask<SIMD4<Float.SIMDMaskScalar>>(repeating: false) {
            return box
        }
        let cornerDist = (qx * qx + qy * qy).squareRoot() - SIMD4<Float>(repeating: radius)
        return box.replacing(with: cornerDist, where: cornerMask)
    }

    /// Evaluates the exact 2D rounded-box signed distance and Gaussian `erfc` shadow falloff with `0` `sqrt` calls
    /// outside the 4 small outer corner quadrants and `0 KB` offscreen buffers.
    @inline(__always)
    private static func roundedRectGaussianShadowAlpha(
        dx: Float,
        dy: Float,
        innerHX: Float,
        innerHY: Float,
        radius: Float,
        invSqrt2Sigma: Float,
        maxAlpha: Float
    ) -> Float {
        let sdf = roundedRectSDF(dx: dx, dy: dy, innerHX: innerHX, innerHY: innerHY, radius: radius)
        let z = sdf * invSqrt2Sigma
        if z >= 3.5 { return 0 }
        if z <= -3.5 { return maxAlpha }
        return maxAlpha * 0.5 * (1.0 - fastErf(z))
    }

    @inline(__always)
    private static func roundedRectGaussianShadowAlphaQ8_4(
        dx: SIMD4<Float>,
        dy: Float,
        innerHX: Float,
        innerHY: Float,
        radius: Float,
        invSqrt2Sigma: Float,
        maxAlphaScale256: Float
    ) -> SIMD4<Int32> {
        let sdf = roundedRectSDF4(dx: dx, dy: dy, innerHX: innerHX, innerHY: innerHY, radius: radius)
        let z = sdf * SIMD4<Float>(repeating: invSqrt2Sigma)
        let clampedZ = pointwiseMin(pointwiseMax(z, SIMD4<Float>(repeating: -3.5)), SIMD4<Float>(repeating: 3.5))
        let a256 = SIMD4<Float>(repeating: maxAlphaScale256 * 0.5) * (SIMD4<Float>(repeating: 1.0) - fastErf4(clampedZ))
        return SIMD4<Int32>(
            Int32(a256[0].rounded()),
            Int32(a256[1].rounded()),
            Int32(a256[2].rounded()),
            Int32(a256[3].rounded())
        )
    }

    private static func synthesizeBackdropGrainAndShadows(
        dstBase: UnsafeMutablePointer<UInt8>,
        dstBytesPerRow: Int,
        outW: Int,
        outH: Int,
        palette: BeautifyPreset.Palette,
        colorSpace: CGColorSpace,
        grainAmount: CGFloat,
        shadowIntensity: CGFloat,
        cardRect: CGRect,
        cornerRadius: CGFloat,
        unit: CGFloat,
        synthesizeGlassBezel: Bool = false
    ) {
        // Sample the low-frequency Aurora mesh into a 64×64 Display-P3/sRGB LUT (4,096 px vs 7,000,000 px!)
        let gridW = 64
        let gridH = 64
        var auroraGrid = [UInt8](repeating: 0, count: gridW * gridH * 4)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        auroraGrid.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let lowCtx = CGContext(
                      data: base,
                      width: gridW,
                      height: gridH,
                      bitsPerComponent: 8,
                      bytesPerRow: gridW * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return
            }
            drawMeshBackdrop(
                in: lowCtx,
                rect: CGRect(x: 0, y: 0, width: gridW, height: gridH),
                palette: palette,
                colorSpace: colorSpace
            )
        }

        // Precompute fixed-point horizontal grid column indices (0..<64, stride 3) & weights (Q8: 0..256)
        var xIdx0 = [Int](repeating: 0, count: outW)
        var xIdx1 = [Int](repeating: 0, count: outW)
        var xFrac = [Int](repeating: 0, count: outW)
        let xScale = outW > 1 ? Float(gridW - 1) / Float(outW - 1) : 0
        for x in 0..<outW {
            let gx = Float(x) * xScale
            let i0 = min(gridW - 1, Int(gx))
            let i1 = min(gridW - 1, i0 + 1)
            xIdx0[x] = i0 * 3
            xIdx1[x] = i1 * 3
            xFrac[x] = Int(((gx - Float(i0)) * 256.0).rounded())
        }
        let yScale = outH > 1 ? Float(gridH - 1) / Float(outH - 1) : 0

        let grainAlpha = grainAmount > 0.01
            ? Float(min(0.42, grainAmount * 0.62))
            : Float(0.016)
        // Q8 grain strength; even at 0% grain slider, a 1.6% micro-dither eliminates 8-bit dark gradient Mach bands
        let grainStrengthQ8 = max(5, Int((grainAlpha * 340.0).rounded()))

        let s = Float(max(0, min(1, shadowIntensity)))
        let hasShadow = s > 0.01
        let cx = Float(cardRect.midX)
        let cyCG = Float(cardRect.midY)
        let hx = Float(cardRect.width * 0.5)
        let hy = Float(cardRect.height * 0.5)
        let r = Float(max(0, min(cornerRadius, min(cardRect.width, cardRect.height) * 0.5)))
        let innerHX = max(0, hx - r)
        let innerHY = max(0, hy - r)

        // Shadow 1: wide ambient drop shadow (offset -18*unit*s, blur 42*unit*s, tint rgb(3, 5, 15))
        let cy1 = cyCG - Float(18.0 * unit) * s
        let sigma1 = max(0.5, Float(42.0 * unit) * s * 0.5)
        let invS1: Float = 0.70710678 / sigma1
        let reach1 = 3.5 * sigma1
        let atten1 = min(1.0, fastErf(hx * invS1)) * min(1.0, fastErf(hy * invS1))
        let maxA1: Float = 0.42 * s * atten1
        let maxA1Scale256: Float = maxA1 * 256.0

        // Shadow 2: tight contact key shadow (offset -5*unit*s, blur 14*unit*s, pure black)
        let cy2 = cyCG - Float(5.0 * unit) * s
        let sigma2 = max(0.5, Float(14.0 * unit) * s * 0.5)
        let invS2: Float = 0.70710678 / sigma2
        let reach2 = 3.5 * sigma2
        let atten2 = min(1.0, fastErf(hx * invS2)) * min(1.0, fastErf(hy * invS2))
        let maxA2: Float = 0.33 * s * atten2
        let maxA2Scale256: Float = maxA2 * 256.0

        // Analytic frosted-glass bezel & outer specular rim parameters (0 KB offscreen clip mask!)
        let rimHalfW = Float(max(1.0, 1.25 * unit)) * 0.5
        let glassMargin = rimHalfW + 1.0
        let rimMaxAlpha256 = Float(palette.isLightSurface ? 0.85 : 0.42) * 256.0
        let cardMaxY = Float(cardRect.maxY)
        let cardInvH = 1.0 / max(1.0, Float(cardRect.height))
        let isLight = palette.isLightSurface

        let maxReachX = max(hasShadow ? max(reach1, reach2) : 0, synthesizeGlassBezel ? glassMargin : 0)
        // Theorem-exact horizontal half-span where clamped SDF(dx, dy) == clamped SDF(0, dy)
        let constHalfSpan = min(innerHX, hx - maxReachX)

        let activeLeftX = max(0, Int(floor(cx - hx - maxReachX - 1.0)))
        let activeRightX = min(outW, Int(ceil(cx + hx + maxReachX + 1.0)))
        let constLeftX: Int
        let constRightX: Int
        if constHalfSpan > 1.0 {
            constLeftX = max(activeLeftX, min(activeRightX, Int(ceil(cx - constHalfSpan))))
            constRightX = max(constLeftX, min(activeRightX, Int(floor(cx + constHalfSpan))))
        } else {
            constLeftX = activeLeftX
            constRightX = activeLeftX
        }

        struct ScanlineContext: @unchecked Sendable {
            let gPtr: UnsafePointer<UInt8>
            let nPtr: UnsafePointer<Int8>
            let pX0: UnsafePointer<Int>
            let pX1: UnsafePointer<Int>
            let pXF: UnsafePointer<Int>
            let dstPtr: UnsafeMutablePointer<UInt8>
        }

        auroraGrid.withUnsafeBufferPointer { gridBuf in
            cachedGrainDeltas.withUnsafeBufferPointer { grainBuf in
                xIdx0.withUnsafeBufferPointer { x0Buf in
                    xIdx1.withUnsafeBufferPointer { x1Buf in
                        xFrac.withUnsafeBufferPointer { xfBuf in
                            let sc = ScanlineContext(
                                gPtr: gridBuf.baseAddress!,
                                nPtr: grainBuf.baseAddress!,
                                pX0: x0Buf.baseAddress!,
                                pX1: x1Buf.baseAddress!,
                                pXF: xfBuf.baseAddress!,
                                dstPtr: dstBase
                            )

                            let renderRowRange: @Sendable (Int, Int) -> Void = { yStart, yEnd in
                                // Thread-local 64-column vertically pre-collapsed Q8 Aurora buffer (`64 * 3 = 192` ints in L1!)
                                var rowAuroraQ8 = [Int](repeating: 0, count: gridW * 3)

                                rowAuroraQ8.withUnsafeMutableBufferPointer { aurBuf in
                                    let aur = aurBuf.baseAddress!

                                    for y in yStart..<yEnd {
                                        let gy = Float(y) * yScale
                                        let gy0 = min(gridH - 1, Int(gy))
                                        let gy1 = min(gridH - 1, gy0 + 1)
                                        let fy = Int(((gy - Float(gy0)) * 256.0).rounded())
                                        let invFY = 256 - fy

                                        let row0 = sc.gPtr.advanced(by: gy0 * gridW * 4)
                                        let row1 = sc.gPtr.advanced(by: gy1 * gridW * 4)
                                        // Separable vertical Q8 pre-collapse across only 64 grid columns (bit-identical to full 2D 4-tap!)
                                        for col in 0..<gridW {
                                            let c4 = col * 4
                                            let c3 = col * 3
                                            aur[c3]     = Int(row0[c4])     * invFY + Int(row1[c4])     * fy
                                            aur[c3 + 1] = Int(row0[c4 + 1]) * invFY + Int(row1[c4 + 1]) * fy
                                            aur[c3 + 2] = Int(row0[c4 + 2]) * invFY + Int(row1[c4 + 2]) * fy
                                        }

                                        let noiseRow = sc.nPtr.advanced(by: (y & 127) << 7)
                                        let outRow32 = UnsafeMutableRawPointer(sc.dstPtr.advanced(by: y * dstBytesPerRow))
                                            .assumingMemoryBound(to: UInt32.self)

                                        let pyCG = Float(outH - 1 - y) + 0.5
                                        let dy1 = abs(pyCG - cy1)
                                        let dy2 = abs(pyCG - cy2)
                                        let dyCard = abs(pyCG - cyCG)
                                        let rowHasS1 = hasShadow && (dy1 < hy + reach1)
                                        let rowHasS2 = hasShadow && (dy2 < hy + reach2)
                                        let rowHasGlass = synthesizeGlassBezel && (dyCard < hy + glassMargin)

                                        @inline(__always)
                                        func basePixelRGB(at x: Int) -> (Int, Int, Int) {
                                            let o0 = sc.pX0[x]
                                            let o1 = sc.pX1[x]
                                            let fx = sc.pXF[x]
                                            let invFX = 256 - fx
                                            let d = (Int(noiseRow[x & 127]) * grainStrengthQ8 + 128) >> 8
                                            let b = max(0, min(255, ((aur[o0]     * invFX + aur[o1]     * fx + 32_768) >> 16) + d))
                                            let g = max(0, min(255, ((aur[o0 + 1] * invFX + aur[o1 + 1] * fx + 32_768) >> 16) + d))
                                            let rC = max(0, min(255, ((aur[o0 + 2] * invFX + aur[o1 + 2] * fx + 32_768) >> 16) + d))
                                            return (b, g, rC)
                                        }

                                        @inline(__always)
                                        func packBGRA32(_ b: Int, _ g: Int, _ rC: Int) -> UInt32 {
                                            UInt32(truncatingIfNeeded: b)
                                                | (UInt32(truncatingIfNeeded: g) << 8)
                                                | (UInt32(truncatingIfNeeded: rC) << 16)
                                                | 0xFF00_0000
                                        }

                                        if !rowHasS1 && !rowHasS2 && !rowHasGlass {
                                            // Pure backdrop row: 0 shadow/bezel branches across entire scanline!
                                            for x in 0..<outW {
                                                let (b, g, rC) = basePixelRGB(at: x)
                                                outRow32[x] = packBGRA32(b, g, rC)
                                            }
                                            continue
                                        }

                                        // Precompute row-constant frosted-glass color (vertical linear gradient from cardRect.maxY to minY)
                                        let glassColB: Int
                                        let glassColG: Int
                                        let glassColR: Int
                                        let glassBaseAlpha256: Float
                                        if rowHasGlass {
                                            let t = min(1.0, max(0.0, (cardMaxY - pyCG) * cardInvH))
                                            if isLight {
                                                glassColR = Int(((1.0 + (0.90 - 1.0) * t) * 255.0).rounded())
                                                glassColG = Int(((1.0 + (0.92 - 1.0) * t) * 255.0).rounded())
                                                glassColB = Int(((1.0 + (0.96 - 1.0) * t) * 255.0).rounded())
                                                glassBaseAlpha256 = (0.72 + (0.52 - 0.72) * t) * 256.0
                                            } else {
                                                glassColR = 255
                                                glassColG = 255
                                                glassColB = 255
                                                glassBaseAlpha256 = (0.22 + (0.08 - 0.22) * t) * 256.0
                                            }
                                        } else {
                                            glassColB = 255; glassColG = 255; glassColR = 255; glassBaseAlpha256 = 0
                                        }

                                        @inline(__always)
                                        func applyOverlaysAndPack(
                                            x: Int,
                                            s1Q: Int,
                                            s2Q: Int,
                                            glassFillQ: Int,
                                            rimQ: Int
                                        ) -> UInt32 {
                                            var (b, g, rC) = basePixelRGB(at: x)
                                            if s1Q > 0 {
                                                let inv = 256 - s1Q
                                                b  = (b  * inv + 15 * s1Q + 128) >> 8
                                                g  = (g  * inv + 5  * s1Q + 128) >> 8
                                                rC = (rC * inv + 3  * s1Q + 128) >> 8
                                            }
                                            if s2Q > 0 {
                                                let inv = 256 - s2Q
                                                b  = (b  * inv + 128) >> 8
                                                g  = (g  * inv + 128) >> 8
                                                rC = (rC * inv + 128) >> 8
                                            }
                                            if glassFillQ > 0 {
                                                let inv = 256 - glassFillQ
                                                b  = (b  * inv + glassColB * glassFillQ + 128) >> 8
                                                g  = (g  * inv + glassColG * glassFillQ + 128) >> 8
                                                rC = (rC * inv + glassColR * glassFillQ + 128) >> 8
                                            }
                                            if rimQ > 0 {
                                                let inv = 256 - rimQ
                                                let add = 255 * rimQ + 128
                                                b  = (b  * inv + add) >> 8
                                                g  = (g  * inv + add) >> 8
                                                rC = (rC * inv + add) >> 8
                                            }
                                            return packBGRA32(b, g, rC)
                                        }

                                        // Helper to SIMD-evaluate a narrow left/right fringe range `[x0 ..< x1]` 4 pixels at a time
                                        @inline(__always)
                                        func renderFringe(from x0: Int, to x1: Int) {
                                            var x = x0
                                            while x + 4 <= x1 {
                                                let xVec = SIMD4<Float>(
                                                    Float(x) + 0.5,
                                                    Float(x + 1) + 0.5,
                                                    Float(x + 2) + 0.5,
                                                    Float(x + 3) + 0.5
                                                )
                                                let diffX = xVec - SIMD4<Float>(repeating: cx)
                                                let dx4 = diffX.replacing(with: -diffX, where: diffX .< SIMD4<Float>.zero)

                                                let s1Vec = rowHasS1
                                                    ? roundedRectGaussianShadowAlphaQ8_4(
                                                        dx: dx4, dy: dy1,
                                                        innerHX: innerHX, innerHY: innerHY, radius: r,
                                                        invSqrt2Sigma: invS1, maxAlphaScale256: maxA1Scale256
                                                    )
                                                    : SIMD4<Int32>.zero

                                                let s2Vec = rowHasS2
                                                    ? roundedRectGaussianShadowAlphaQ8_4(
                                                        dx: dx4, dy: dy2,
                                                        innerHX: innerHX, innerHY: innerHY, radius: r,
                                                        invSqrt2Sigma: invS2, maxAlphaScale256: maxA2Scale256
                                                    )
                                                    : SIMD4<Int32>.zero

                                                var gfVec = SIMD4<Int32>.zero
                                                var rmVec = SIMD4<Int32>.zero
                                                if rowHasGlass {
                                                    let sdf4 = roundedRectSDF4(
                                                        dx: dx4, dy: dyCard,
                                                        innerHX: innerHX, innerHY: innerHY, radius: r
                                                    )
                                                    let cov4 = pointwiseMin(
                                                        SIMD4<Float>(repeating: 1.0),
                                                        pointwiseMax(SIMD4<Float>.zero, SIMD4<Float>(repeating: 0.5) - sdf4)
                                                    ) * SIMD4<Float>(repeating: glassBaseAlpha256)
                                                    let absSdf4 = sdf4.replacing(with: -sdf4, where: sdf4 .< SIMD4<Float>.zero)
                                                    let rCov4 = pointwiseMin(
                                                        SIMD4<Float>(repeating: 1.0),
                                                        pointwiseMax(SIMD4<Float>.zero, SIMD4<Float>(repeating: rimHalfW + 0.5) - absSdf4)
                                                    ) * SIMD4<Float>(repeating: rimMaxAlpha256)
                                                    gfVec = SIMD4<Int32>(
                                                        Int32(cov4[0].rounded()), Int32(cov4[1].rounded()),
                                                        Int32(cov4[2].rounded()), Int32(cov4[3].rounded())
                                                    )
                                                    rmVec = SIMD4<Int32>(
                                                        Int32(rCov4[0].rounded()), Int32(rCov4[1].rounded()),
                                                        Int32(rCov4[2].rounded()), Int32(rCov4[3].rounded())
                                                    )
                                                }

                                                outRow32[x]     = applyOverlaysAndPack(x: x,     s1Q: Int(s1Vec[0]), s2Q: Int(s2Vec[0]), glassFillQ: Int(gfVec[0]), rimQ: Int(rmVec[0]))
                                                outRow32[x + 1] = applyOverlaysAndPack(x: x + 1, s1Q: Int(s1Vec[1]), s2Q: Int(s2Vec[1]), glassFillQ: Int(gfVec[1]), rimQ: Int(rmVec[1]))
                                                outRow32[x + 2] = applyOverlaysAndPack(x: x + 2, s1Q: Int(s1Vec[2]), s2Q: Int(s2Vec[2]), glassFillQ: Int(gfVec[2]), rimQ: Int(rmVec[2]))
                                                outRow32[x + 3] = applyOverlaysAndPack(x: x + 3, s1Q: Int(s1Vec[3]), s2Q: Int(s2Vec[3]), glassFillQ: Int(gfVec[3]), rimQ: Int(rmVec[3]))
                                                x += 4
                                            }
                                            while x < x1 {
                                                let dx = abs(Float(x) + 0.5 - cx)
                                                let s1Q = rowHasS1
                                                    ? Int((roundedRectGaussianShadowAlpha(dx: dx, dy: dy1, innerHX: innerHX, innerHY: innerHY, radius: r, invSqrt2Sigma: invS1, maxAlpha: maxA1) * 256.0).rounded())
                                                    : 0
                                                let s2Q = rowHasS2
                                                    ? Int((roundedRectGaussianShadowAlpha(dx: dx, dy: dy2, innerHX: innerHX, innerHY: innerHY, radius: r, invSqrt2Sigma: invS2, maxAlpha: maxA2) * 256.0).rounded())
                                                    : 0
                                                var gfQ = 0
                                                var rmQ = 0
                                                if rowHasGlass {
                                                    let sdf = roundedRectSDF(dx: dx, dy: dyCard, innerHX: innerHX, innerHY: innerHY, radius: r)
                                                    let cov = min(1.0, max(0.0, 0.5 - sdf))
                                                    let rCov = min(1.0, max(0.0, (rimHalfW + 0.5) - abs(sdf)))
                                                    gfQ = Int((cov * glassBaseAlpha256).rounded())
                                                    rmQ = Int((rCov * rimMaxAlpha256).rounded())
                                                }
                                                outRow32[x] = applyOverlaysAndPack(x: x, s1Q: s1Q, s2Q: s2Q, glassFillQ: gfQ, rimQ: rmQ)
                                                x += 1
                                            }
                                        }

                                        // Zone 1: Left outer margin (`0 ..< activeLeftX`) — pure integer Aurora + grain
                                        for x in 0..<activeLeftX {
                                            let (b, g, rC) = basePixelRGB(at: x)
                                            outRow32[x] = packBGRA32(b, g, rC)
                                        }

                                        if constLeftX < constRightX {
                                            // Zone 2: Left rounded-corner fringe (`activeLeftX ..< constLeftX`) — 4-wide NEON SIMD
                                            renderFringe(from: activeLeftX, to: constLeftX)

                                            // Zone 3: Theorem-exact center straight span (`constLeftX ..< constRightX`) — 1 evaluation for ~2,400 px!
                                            let cS1Q = rowHasS1
                                                ? Int((roundedRectGaussianShadowAlpha(dx: 0, dy: dy1, innerHX: innerHX, innerHY: innerHY, radius: r, invSqrt2Sigma: invS1, maxAlpha: maxA1) * 256.0).rounded())
                                                : 0
                                            let cS2Q = rowHasS2
                                                ? Int((roundedRectGaussianShadowAlpha(dx: 0, dy: dy2, innerHX: innerHX, innerHY: innerHY, radius: r, invSqrt2Sigma: invS2, maxAlpha: maxA2) * 256.0).rounded())
                                                : 0
                                            var cGFQ = 0
                                            var cRMQ = 0
                                            if rowHasGlass {
                                                let sdf0 = roundedRectSDF(dx: 0, dy: dyCard, innerHX: innerHX, innerHY: innerHY, radius: r)
                                                cGFQ = Int((min(1.0, max(0.0, 0.5 - sdf0)) * glassBaseAlpha256).rounded())
                                                cRMQ = Int((min(1.0, max(0.0, (rimHalfW + 0.5) - abs(sdf0))) * rimMaxAlpha256).rounded())
                                            }
                                            for x in constLeftX..<constRightX {
                                                outRow32[x] = applyOverlaysAndPack(x: x, s1Q: cS1Q, s2Q: cS2Q, glassFillQ: cGFQ, rimQ: cRMQ)
                                            }

                                            // Zone 4: Right rounded-corner fringe (`constRightX ..< activeRightX`) — 4-wide NEON SIMD
                                            renderFringe(from: constRightX, to: activeRightX)
                                        } else {
                                            renderFringe(from: activeLeftX, to: activeRightX)
                                        }

                                        // Zone 5: Right outer margin (`activeRightX ..< outW`) — pure integer Aurora + grain
                                        for x in activeRightX..<outW {
                                            let (b, g, rC) = basePixelRGB(at: x)
                                            outRow32[x] = packBGRA32(b, g, rC)
                                        }
                                    }
                                }
                            }

                            if outW * outH >= 100_000 && outH >= 32 {
                                let chunks = min(8, max(2, outH / 48))
                                let rowsPerChunk = (outH + chunks - 1) / chunks
                                DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
                                    let y0 = chunk * rowsPerChunk
                                    let y1 = min(outH, y0 + rowsPerChunk)
                                    if y0 < y1 {
                                        renderRowRange(y0, y1)
                                    }
                                }
                            } else {
                                renderRowRange(0, outH)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Renders a miniature swatch preview for the Beautify Studio preset selector.
    public static func renderPresetSwatch(
        preset: BeautifyPreset,
        sourceForAdaptive: CGImage? = nil,
        precomputedPalette: BeautifyPreset.Palette? = nil,
        pixelSize: Int = 96
    ) -> CGImage? {
        let cs = sRGBSpace
        guard let ctx = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: pixelSize * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }
        let palette: BeautifyPreset.Palette
        if let precomputedPalette {
            palette = precomputedPalette
        } else if preset == .adaptive, let src = sourceForAdaptive {
            palette = adaptivePalette(for: src)
        } else {
            palette = preset.staticPalette
        }
        drawMeshBackdrop(
            in: ctx,
            rect: CGRect(x: 0, y: 0, width: CGFloat(pixelSize), height: CGFloat(pixelSize)),
            palette: palette,
            colorSpace: cs
        )
        return ctx.makeImage()
    }

    private static func drawMeshBackdrop(
        in ctx: CGContext,
        rect: CGRect,
        palette: BeautifyPreset.Palette,
        colorSpace: CGColorSpace
    ) {
        // Base diagonal gradient
        let baseColors = [
            CGColor(srgbRed: palette.baseStart.0, green: palette.baseStart.1, blue: palette.baseStart.2, alpha: 1.0),
            CGColor(srgbRed: palette.baseEnd.0, green: palette.baseEnd.1, blue: palette.baseEnd.2, alpha: 1.0),
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: baseColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.maxX, y: rect.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Three soft overlapping radial aurora orbs for authentic macOS mesh depth
        let maxR = max(rect.width, rect.height)
        let orbs: [(CGPoint, CGFloat, (CGFloat, CGFloat, CGFloat, CGFloat))] = [
            (CGPoint(x: rect.width * 0.18, y: rect.height * 0.84), maxR * 0.72, palette.orb1),
            (CGPoint(x: rect.width * 0.84, y: rect.height * 0.24), maxR * 0.68, palette.orb2),
            (CGPoint(x: rect.width * 0.56, y: rect.height * 0.66), maxR * 0.58, palette.orb3),
        ]

        for (center, radius, c) in orbs {
            let colors = [
                CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3),
                CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3 * 0.32),
                CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 0.0),
            ] as CFArray
            if let rGrad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.48, 1.0]) {
                ctx.drawRadialGradient(
                    rGrad,
                    startCenter: center,
                    startRadius: 0,
                    endCenter: center,
                    endRadius: radius,
                    options: []
                )
            }
        }
    }
}
