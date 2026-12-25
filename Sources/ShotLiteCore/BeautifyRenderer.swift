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

    /// Static normalized 128×128 deterministic monochrome noise tile generated once per process
    /// (zero 16K-iteration loop or 64 KB allocation per preview frame; strength controlled via `ctx.setAlpha`).
    private static let cachedGrainTile: CGImage? = {
        let size = 128
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        var state: UInt64 = 0x5EED_C0DE_1400_5417
        let spread = 48.0

        for i in 0..<(size * size) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let rand = Double((state >> 33) & 0xFF) / 255.0 - 0.5
            let v = UInt8(max(0, min(255, Int((128.0 + rand * spread * 2.0).rounded()))))
            let idx = i * 4
            bytes[idx] = v
            bytes[idx + 1] = v
            bytes[idx + 2] = v
            bytes[idx + 3] = 255
        }

        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: sRGBSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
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
            guard let ctx = CGContext(
                data: nil,
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bytesPerRow: outW * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else {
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

            // 1. Rich Multi-Orb Aurora Mesh Backdrop
            drawMeshBackdrop(in: ctx, rect: canvasRect, palette: palette, colorSpace: cs)

            // 2. Subtle organic film grain + anti-banding micro-dither from cached tile
            // (Even at 0% grain slider, a 1.6% overlay micro-dither breaks 8-bit dark mesh Mach bands imperceptibly)
            if let grainTile = cachedGrainTile {
                let grainAlpha = config.grainAmount > 0.01
                    ? min(0.42, config.grainAmount * 0.62)
                    : 0.016
                ctx.saveGState()
                ctx.setAlpha(grainAlpha)
                ctx.setBlendMode(.overlay)
                ctx.draw(grainTile, in: CGRect(x: 0, y: 0, width: 128, height: 128), byTiling: true)
                ctx.restoreGState()
            }

            // 3. Layout framed screenshot centered inside canvas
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
            let outerPath = CGPath(roundedRect: cardRect, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil)

            // 4. Dual-Layer Studio Elevation Shadow (wide soft ambient + crisp key shadow)
            if config.shadowIntensity > 0.01 {
                let s = max(0, min(1, config.shadowIntensity))

                // Wide ambient drop shadow
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -18 * unit * s),
                    blur: 42 * unit * s,
                    color: CGColor(srgbRed: 0.01, green: 0.02, blue: 0.06, alpha: 0.46 * s)
                )
                ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.85))
                ctx.addPath(outerPath)
                ctx.fillPath()
                ctx.restoreGState()

                // Tight contact key shadow
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -5 * unit * s),
                    blur: 14 * unit * s,
                    color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.36 * s)
                )
                ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.85))
                ctx.addPath(outerPath)
                ctx.fillPath()
                ctx.restoreGState()
            }

            // 5. Render Frame Style + Clipped Screenshot
            switch config.frameStyle {
            case .none:
                ctx.saveGState()
                ctx.addPath(outerPath)
                ctx.clip()
                ctx.draw(source, in: cardRect)
                ctx.restoreGState()

                // Crisp subtle specular rim
                ctx.saveGState()
                ctx.addPath(outerPath)
                ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: palette.isLightSurface ? 0.55 : 0.26))
                ctx.setLineWidth(max(1.0, 1.0 * unit))
                ctx.strokePath()
                ctx.restoreGState()

            case .glassBezel:
                // Frosted translucent glass surround
                ctx.saveGState()
                ctx.addPath(outerPath)
                ctx.clip()

                let bezelTop = palette.isLightSurface
                    ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.72)
                    : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22)
                let bezelBottom = palette.isLightSurface
                    ? CGColor(srgbRed: 0.90, green: 0.92, blue: 0.96, alpha: 0.52)
                    : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.08)
                if let bezelGrad = CGGradient(colorsSpace: cs, colors: [bezelTop, bezelBottom] as CFArray, locations: [0, 1]) {
                    ctx.drawLinearGradient(
                        bezelGrad,
                        start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
                        end: CGPoint(x: cardRect.midX, y: cardRect.minY),
                        options: []
                    )
                }
                ctx.restoreGState()

                // Outer glass rim highlight
                ctx.saveGState()
                ctx.addPath(outerPath)
                ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: palette.isLightSurface ? 0.85 : 0.42))
                ctx.setLineWidth(max(1.0, 1.25 * unit))
                ctx.strokePath()
                ctx.restoreGState()

                // Inner screenshot with concentric corner radius
                let innerRect = cardRect.insetBy(dx: bezelPad, dy: bezelPad)
                let innerRadius = max(2, outerRadius - bezelPad * 0.65)
                let innerPath = CGPath(roundedRect: innerRect, cornerWidth: innerRadius, cornerHeight: innerRadius, transform: nil)
                ctx.saveGState()
                ctx.addPath(innerPath)
                ctx.clip()
                ctx.draw(source, in: innerRect)
                ctx.restoreGState()

                ctx.saveGState()
                ctx.addPath(innerPath)
                ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.18))
                ctx.setLineWidth(max(0.75, 0.75 * unit))
                ctx.strokePath()
                ctx.restoreGState()

            case .macOSWindow:
                ctx.saveGState()
                ctx.addPath(outerPath)
                ctx.clip()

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

                ctx.restoreGState()

                // Outer crisp window bezel
                ctx.saveGState()
                ctx.addPath(outerPath)
                ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: palette.isLightSurface ? 0.68 : 0.26))
                ctx.setLineWidth(max(1.0, 1.0 * unit))
                ctx.strokePath()
                ctx.restoreGState()
            }

            return ctx.makeImage()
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
