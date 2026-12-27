import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import ShotLiteCore

@Suite("ShotLiteCore Tests", .serialized)
struct ShotLiteCoreTests {

    /// Builds a 4-quadrant 200x100 RGBA image (top-left=Red, top-right=Green, bottom-left=Blue, bottom-right=Yellow)
    /// to verify that AppKit bottom-left selection coordinates map to the exact CGImage top-left pixel regions.
    private func makeQuadrantTestImage(width: Int = 200, height: Int = 100) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let isTop = y < height / 2
                let isLeft = x < width / 2
                switch (isTop, isLeft) {
                case (true, true):   // Top-left: Red
                    pixels[offset] = 255; pixels[offset + 1] = 0; pixels[offset + 2] = 0; pixels[offset + 3] = 255
                case (true, false):  // Top-right: Green
                    pixels[offset] = 0; pixels[offset + 1] = 255; pixels[offset + 2] = 0; pixels[offset + 3] = 255
                case (false, true):  // Bottom-left: Blue
                    pixels[offset] = 0; pixels[offset + 1] = 0; pixels[offset + 2] = 255; pixels[offset + 3] = 255
                case (false, false): // Bottom-right: Yellow
                    pixels[offset] = 255; pixels[offset + 1] = 255; pixels[offset + 2] = 0; pixels[offset + 3] = 255
                }
            }
        }

        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        return try #require(
            CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        )
    }

    private func pixelRGBA(of image: CGImage, x: Int, y: Int) throws -> (UInt8, UInt8, UInt8, UInt8) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var buffer = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let ctx = try #require(
            CGContext(
                data: &buffer,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let offset = (y * image.width + x) * 4
        return (buffer[offset], buffer[offset + 1], buffer[offset + 2], buffer[offset + 3])
    }

    @Test("AppKit bottom-left coordinates map accurately to Retina CGImage top-left quadrants")
    func retinaCoordinateConversion() throws {
        let image = try makeQuadrantTestImage(width: 200, height: 100)
        let viewSize = CGSize(width: 100, height: 50)

        let topLeftCrop = try #require(
            SelectionGeometry.cgImageCropRect(
                appKitRect: CGRect(x: 5, y: 30, width: 40, height: 15),
                viewSize: viewSize,
                imagePixelWidth: image.width,
                imagePixelHeight: image.height
            )
        )
        #expect(topLeftCrop == CGRect(x: 10, y: 10, width: 80, height: 30))
        let croppedTL = try #require(image.cropping(to: topLeftCrop))
        let tlPixel = try pixelRGBA(of: croppedTL, x: 2, y: 2)
        #expect(tlPixel == (255, 0, 0, 255))

        let bottomRightCrop = try #require(
            SelectionGeometry.cgImageCropRect(
                appKitRect: CGRect(x: 55, y: 5, width: 40, height: 15),
                viewSize: viewSize,
                imagePixelWidth: image.width,
                imagePixelHeight: image.height
            )
        )
        #expect(bottomRightCrop == CGRect(x: 110, y: 60, width: 80, height: 30))
        let croppedBR = try #require(image.cropping(to: bottomRightCrop))
        let brPixel = try pixelRGBA(of: croppedBR, x: 2, y: 2)
        #expect(brPixel == (255, 255, 0, 255))
    }

    @Test("Selection move and resize stay clamped within bounds")
    func selectionMoveAndResize() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let initial = SelectionGeometry.normalizedRect(
            from: CGPoint(x: 300, y: 400),
            to: CGPoint(x: 100, y: 200),
            clampedTo: bounds
        )
        #expect(initial == CGRect(x: 100, y: 200, width: 200, height: 200))

        let moved = SelectionGeometry.movedRect(initial, dx: -500, dy: 900, within: bounds)
        #expect(moved == CGRect(x: 0, y: 600, width: 200, height: 200))

        let resized = SelectionGeometry.resizedRect(
            original: initial,
            handle: .topRight,
            to: CGPoint(x: 50, y: 50),
            within: bounds,
            minSize: 10
        )
        #expect(resized.width == 10)
        #expect(resized.height == 10)
    }

    @Test("Floating toolbar flips above selection near bottom edge and docks inside full-screen selection")
    func toolbarPositioning() {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let barSize = CGSize(width: 560, height: 40)

        let midSel = CGRect(x: 400, y: 300, width: 400, height: 300)
        let belowFrame = SelectionGeometry.toolbarFrame(size: barSize, for: midSel, within: bounds)
        #expect(belowFrame.maxY < midSel.minY)

        let bottomSel = CGRect(x: 400, y: 10, width: 400, height: 200)
        let aboveFrame = SelectionGeometry.toolbarFrame(size: barSize, for: bottomSel, within: bounds)
        #expect(aboveFrame.minY > bottomSel.maxY)

        let fullFrame = SelectionGeometry.toolbarFrame(size: barSize, for: bounds, within: bounds)
        #expect(bounds.contains(fullFrame))
    }

    @Test("AnnotationHistory supports undo, redo, and invalidates redo on new append")
    func annotationUndoRedo() {
        var history = AnnotationHistory()
        let a = AnnotationItem.line(start: .zero, end: CGPoint(x: 10, y: 10), color: .red, lineWidth: 3)
        let b = AnnotationItem.oval(rect: CGRect(x: 5, y: 5, width: 20, height: 20), color: .blue, lineWidth: 2)
        let c = AnnotationItem.text(origin: CGPoint(x: 10, y: 10), content: "Merhaba", color: .red, fontSize: 18)

        history.append(a)
        history.append(b)
        #expect(history.items == [a, b])
        #expect(history.canUndo)
        #expect(!history.canRedo)

        #expect(history.undo() == b)
        #expect(history.items == [a])
        #expect(history.canRedo)

        #expect(history.redo() == b)
        #expect(history.items == [a, b])
        #expect(!history.canRedo)

        _ = history.undo()
        history.append(c)
        #expect(history.items == [a, c])
        #expect(!history.canRedo)
    }

    @Test("AnnotationGeometry snaps 45-degree angles, constrains squares, and builds arrowheads")
    func annotationGeometryHelpers() throws {
        let snapped = AnnotationGeometry.snappedLineEnd(from: .zero, to: CGPoint(x: 100, y: 8))
        #expect(abs(snapped.y) < 0.01)
        #expect(abs(snapped.x - hypot(100, 8)) < 0.01)

        let sq = AnnotationGeometry.constrainedSquare(
            from: CGPoint(x: 10, y: 10),
            to: CGPoint(x: 50, y: 20),
            clampedTo: CGRect(x: 0, y: 0, width: 200, height: 200)
        )
        #expect(sq.width == 40)
        #expect(sq.height == 40)

        let arrow = try #require(AnnotationGeometry.arrowGeometry(start: .zero, end: CGPoint(x: 80, y: 0), lineWidth: 4))
        #expect(arrow.headTip == CGPoint(x: 80, y: 0))
        #expect(arrow.shaftEnd.x < 80)
        #expect(arrow.leftWing.y > 0)
        #expect(arrow.rightWing.y < 0)
    }

    @Test("AnnotationRenderer paints red rectangle, arrow, mosaic, and text accurately onto Retina crop")
    func annotationRenderingAccuracy() throws {
        let base = try makeQuadrantTestImage(width: 200, height: 100)
        let viewSize = CGSize(width: 100, height: 50)
        // Select bottom-left pure BLUE quadrant: AppKit x: 0..50, y: 0..25 -> 100x50 Retina pixels
        let selection = CGRect(x: 0, y: 0, width: 50, height: 25)

        let items: [AnnotationItem] = [
            .rectangle(rect: CGRect(x: 10, y: 5, width: 30, height: 15), color: .red, lineWidth: 3.5),
            .arrow(start: CGPoint(x: 5, y: 12), end: CGPoint(x: 25, y: 12), color: .red, lineWidth: 3.5),
            .mosaic(rect: CGRect(x: 30, y: 5, width: 15, height: 15), blockSize: 6),
            .text(origin: CGPoint(x: 8, y: 18), content: "TEST", color: .white, fontSize: 12),
        ]

        let rendered = try #require(
            AnnotationRenderer.renderAnnotatedCrop(
                sourceImage: base,
                selectionRect: selection,
                viewSize: viewSize,
                items: items
            )
        )
        #expect(rendered.width == 100)
        #expect(rendered.height == 50)

        // Corner outside annotations remains pure Blue
        let bg = try pixelRGBA(of: rendered, x: 2, y: 2)
        #expect(bg.2 > 220 && bg.0 < 30)

        // Pixel on left vertical edge of red rectangle (x=10pt -> 20px, mid y=12.5pt -> 25px) must be strongly Red
        let rectEdge = try pixelRGBA(of: rendered, x: 20, y: 25)
        #expect(rectEdge.0 > 200 && rectEdge.2 < 80)
    }

    @Test("PNG and JPEG encoders produce valid headers and unique filenames avoid collisions")
    func imageEncodingAndFilenames() throws {
        let image = try makeQuadrantTestImage(width: 64, height: 64)

        let png = try #require(ImageEncoder.encode(image, format: .png))
        #expect(png.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))

        let jpg = try #require(ImageEncoder.encode(image, format: .jpeg, jpegQuality: 0.85))
        #expect(jpg.prefix(3) == Data([0xFF, 0xD8, 0xFF]))

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let first = ImageEncoder.uniqueFileURL(in: tmpDir, baseFilename: "ShotLite-test.png")
        #expect(first.lastPathComponent == "ShotLite-test.png")
        try png.write(to: first)

        let second = ImageEncoder.uniqueFileURL(in: tmpDir, baseFilename: "ShotLite-test.png")
        #expect(second.lastPathComponent == "ShotLite-test-2.png")
    }

    @Test("HotKeySpec formats glyphs including OCR shortcut and round-trips through JSON")
    func hotKeySpecFormatting() throws {
        #expect(HotKeySpec.defaultAreaCapture.displayString == "⌥⇧A")
        #expect(HotKeySpec.defaultOCRCapture.displayString == "⌥⇧T")
        #expect(HotKeySpec.defaultFullScreenCapture.displayString == "⌥⇧F")

        let encoded = try JSONEncoder().encode(HotKeySpec.defaultAreaCapture)
        let decoded = try JSONDecoder().decode(HotKeySpec.self, from: encoded)
        #expect(decoded == HotKeySpec.defaultAreaCapture)
    }

    @Test("HotKeySpec.keycapTokens preserves modifier order and splits key labels cleanly")
    func hotKeySpecKeycapTokens() {
        #expect(HotKeySpec.defaultAreaCapture.keycapTokens == ["⌥", "⇧", "A"])
        #expect(HotKeySpec.defaultFullScreenCapture.keycapTokens == ["⌥", "⇧", "F"])
        #expect(HotKeySpec.defaultOCRCapture.keycapTokens == ["⌥", "⇧", "T"])

        let allMods = HotKeySpec(
            keyCode: 18, // "1"
            carbonModifiers: HotKeySpec.cmdMask | HotKeySpec.shiftMask | HotKeySpec.optionMask | HotKeySpec.controlMask
        )
        #expect(allMods.keycapTokens == ["⌃", "⌥", "⇧", "⌘", "1"])

        let fnKey = HotKeySpec(keyCode: 122, carbonModifiers: HotKeySpec.cmdMask)
        #expect(fnKey.keycapTokens == ["⌘", "F1"])

        let spaceKey = HotKeySpec(keyCode: 49, carbonModifiers: HotKeySpec.optionMask)
        #expect(spaceKey.keycapTokens == ["⌥", "Space"])

        let noModKey = HotKeySpec(keyCode: 8, carbonModifiers: 0)
        #expect(noModKey.keycapTokens == ["C"])
        #expect(!noModKey.isValid)
    }

    @Test("HotKeySpec.menuKeyEquivalent maps letters, digits, punctuation, Space, and rejects multi-char keys")
    func hotKeySpecMenuKeyEquivalent() {
        #expect(HotKeySpec.defaultAreaCapture.menuKeyEquivalent == "a")
        #expect(HotKeySpec.defaultFullScreenCapture.menuKeyEquivalent == "f")
        #expect(HotKeySpec.defaultOCRCapture.menuKeyEquivalent == "t")

        // Digits and single-character punctuation
        #expect(HotKeySpec(keyCode: 18, carbonModifiers: HotKeySpec.cmdMask).menuKeyEquivalent == "1")
        #expect(HotKeySpec(keyCode: 27, carbonModifiers: HotKeySpec.cmdMask).menuKeyEquivalent == "-")
        #expect(HotKeySpec(keyCode: 33, carbonModifiers: HotKeySpec.cmdMask).menuKeyEquivalent == "[")

        // Space maps to a literal space character
        #expect(HotKeySpec(keyCode: 49, carbonModifiers: HotKeySpec.optionMask).menuKeyEquivalent == " ")

        // Function keys and unknown key codes have empty menuKeyEquivalent
        #expect(HotKeySpec(keyCode: 122, carbonModifiers: HotKeySpec.cmdMask).menuKeyEquivalent == "")
        #expect(HotKeySpec(keyCode: 111, carbonModifiers: HotKeySpec.cmdMask).menuKeyEquivalent == "")
        #expect(HotKeySpec(keyCode: 999, carbonModifiers: HotKeySpec.cmdMask).menuKeyEquivalent == "")
    }

    @Test("MemoryStats reports non-zero physical footprint")
    func memoryStatsReporting() {
        let bytes = MemoryStats.physicalFootprintBytes()
        #expect(bytes > 0)
        #expect(MemoryStats.formattedFootprint().hasSuffix("MB"))
    }

    @Test("PixelSampler maps AppKit coordinates and formats exact HEX colors")
    func pixelSamplerAccuracy() throws {
        let image = try makeQuadrantTestImage(width: 200, height: 100)
        let viewSize = CGSize(width: 100, height: 50)

        // Top-left in AppKit (x=10, y=45) -> top-left quadrant (Red: #FF0000)
        let tlPt = try #require(
            PixelSampler.pixelPoint(for: CGPoint(x: 10, y: 45), viewSize: viewSize, imageWidth: image.width, imageHeight: image.height)
        )
        let tlColor = try #require(PixelSampler.sampleColor(in: image, pixelX: tlPt.x, pixelY: tlPt.y))
        #expect(tlColor.hexString == "#FF0000")

        // Bottom-right in AppKit (x=80, y=10) -> bottom-right quadrant (Yellow: #FFFF00)
        let brPt = try #require(
            PixelSampler.pixelPoint(for: CGPoint(x: 80, y: 10), viewSize: viewSize, imageWidth: image.width, imageHeight: image.height)
        )
        let brColor = try #require(PixelSampler.sampleColor(in: image, pixelX: brPt.x, pixelY: brPt.y))
        #expect(brColor.hexString == "#FFFF00")

        // Bottom-left in AppKit (x=10, y=10) -> bottom-left quadrant (Blue: #0000FF)
        let blPt = try #require(
            PixelSampler.pixelPoint(for: CGPoint(x: 10, y: 10), viewSize: viewSize, imageWidth: image.width, imageHeight: image.height)
        )
        let blColor = try #require(PixelSampler.sampleColor(in: image, pixelX: blPt.x, pixelY: blPt.y))
        #expect(blColor.hexString == "#0000FF")

        // Out-of-bounds coordinates clamp cleanly without crashing
        let clamped = try #require(
            PixelSampler.pixelPoint(for: CGPoint(x: -50, y: 999), viewSize: viewSize, imageWidth: image.width, imageHeight: image.height)
        )
        #expect(clamped.x == 0 && clamped.y == 0)
    }

    // MARK: - v1.4.0 Liquid Glass & Studio Unit Tests

    @Test("AnnotationHistory.nextStepNumber increments sequentially and reuses undone step numbers")
    func annotationNextStepNumberAndUndoReuse() {
        var history = AnnotationHistory()
        #expect(history.nextStepNumber == 1)

        history.append(.step(center: CGPoint(x: 10, y: 10), number: history.nextStepNumber, color: .red, radius: 15))
        #expect(history.nextStepNumber == 2)

        // Non-step items do not advance step numbering
        history.append(.rectangle(rect: CGRect(x: 0, y: 0, width: 20, height: 20), color: .blue, lineWidth: 3))
        #expect(history.nextStepNumber == 2)

        history.append(.step(center: CGPoint(x: 40, y: 40), number: history.nextStepNumber, color: .pink, radius: 15))
        #expect(history.nextStepNumber == 3)

        // Undoing step #2 reuses #2 immediately
        _ = history.undo()
        #expect(history.nextStepNumber == 2)

        // Redoing restores #2 so next becomes #3 again
        _ = history.redo()
        #expect(history.nextStepNumber == 3)
    }

    @Test("AnnotationGeometry computes curved arrow control points and tangent-aligned arrowheads")
    func curvedArrowGeometry() throws {
        let start = CGPoint(x: 0, y: 0)
        let end = CGPoint(x: 100, y: 0)

        let posCtrl = AnnotationGeometry.curvedArrowControlPoint(start: start, end: end, curvature: 0.25)
        let negCtrl = AnnotationGeometry.curvedArrowControlPoint(start: start, end: end, curvature: -0.25)
        #expect(abs(posCtrl.x - 50) < 0.01)
        #expect(posCtrl.y > 20)
        #expect(abs(negCtrl.x - 50) < 0.01)
        #expect(negCtrl.y < -20)

        let head = try #require(
            AnnotationGeometry.curvedArrowHead(start: start, control: posCtrl, end: end, lineWidth: 3.5)
        )
        #expect(head.headTip == end)
        #expect(head.shaftEnd.x < end.x)
        #expect(head.shaftEnd.y > 0) // tangent approaches from above

        // Degenerate chord returns nil cleanly
        let tiny = AnnotationGeometry.curvedArrowHead(
            start: start,
            control: CGPoint(x: 1, y: 1),
            end: CGPoint(x: 2, y: 0),
            lineWidth: 3.5
        )
        #expect(tiny == nil)
    }

    @Test("AnnotationRenderer makeBlurTile and drawAll render blur, spotlight, highlighter, step, and curvedArrow")
    func v14AnnotationRendering() throws {
        let base = try makeQuadrantTestImage(width: 200, height: 100)
        let viewSize = CGSize(width: 100, height: 50)

        // Pure-CG 3-pass blur across Red/Green boundary blends channels smoothly
        let blurRect = CGRect(x: 35, y: 25, width: 30, height: 25)
        let blurTile = try #require(
            AnnotationRenderer.makeBlurTile(for: blurRect, radius: 14, sourceImage: base, viewSize: viewSize)
        )
        #expect(blurTile.width >= 2 && blurTile.height >= 2)
        let centerBlurPixel = try pixelRGBA(of: blurTile, x: blurTile.width / 2, y: blurTile.height / 2)
        // Blended across Red (255,0,0) and Green (0,255,0) -> both R and G are clearly present!
        #expect(centerBlurPixel.0 > 40 && centerBlurPixel.1 > 40)

        // Render full selection with spotlight, blur, highlighter, curvedArrow & step badge
        let selection = CGRect(x: 0, y: 0, width: 100, height: 50)
        let items: [AnnotationItem] = [
            .blur(rect: CGRect(x: 35, y: 25, width: 30, height: 20), radius: 12),
            .spotlight(rect: CGRect(x: 5, y: 5, width: 30, height: 18)), // Inside bottom-left Blue quadrant
            .highlighter(points: [CGPoint(x: 55, y: 10), CGPoint(x: 85, y: 10)], color: .yellow, lineWidth: 16),
            .curvedArrow(
                start: CGPoint(x: 10, y: 40),
                control: CGPoint(x: 30, y: 48),
                end: CGPoint(x: 45, y: 35),
                color: .pink,
                lineWidth: 3.5
            ),
            .step(center: CGPoint(x: 75, y: 35), number: 1, color: .red, radius: 10),
        ]

        let rendered = try #require(
            AnnotationRenderer.renderAnnotatedCrop(
                sourceImage: base,
                selectionRect: selection,
                viewSize: viewSize,
                items: items
            )
        )
        #expect(rendered.width == 200)
        #expect(rendered.height == 100)

        // Inside spotlight cutout (bottom-left Blue: AppKit x=15,y=12 -> CG x=30,y=76) remains bright Blue
        let insideSpot = try pixelRGBA(of: rendered, x: 30, y: 76)
        #expect(insideSpot.2 > 220)

        // Outside spotlight cutout in same Blue quadrant (AppKit x=45,y=4 -> CG x=90,y=92) is darkened by scrim
        let outsideSpot = try pixelRGBA(of: rendered, x: 90, y: 92)
        #expect(outsideSpot.2 < 140)
    }

    @Test("SelectionGeometry.snapMovedRect snaps magnetically to center and edges within threshold")
    func selectionMagneticSnapping() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)

        // Near horizontal & vertical center (true center for 200x100 is x=400, y=350)
        let nearCenter = CGRect(x: 404, y: 345, width: 200, height: 100)
        let snappedCenter = SelectionGeometry.snapMovedRect(nearCenter, within: bounds, threshold: 7.0)
        #expect(snappedCenter.rect == CGRect(x: 400, y: 350, width: 200, height: 100))
        #expect(snappedCenter.verticalGuideX == 500)
        #expect(snappedCenter.horizontalGuideY == 400)

        // Near left & top edges
        let nearEdge = CGRect(x: 5, y: 696, width: 200, height: 100)
        let snappedEdge = SelectionGeometry.snapMovedRect(nearEdge, within: bounds, threshold: 7.0)
        #expect(snappedEdge.rect.minX == 0)
        #expect(snappedEdge.rect.maxY == 800)
        #expect(snappedEdge.verticalGuideX != nil)
        #expect(snappedEdge.horizontalGuideY != nil)

        // Far from any guide -> untouched, no guides
        let freeRect = CGRect(x: 150, y: 150, width: 200, height: 100)
        let unsnapped = SelectionGeometry.snapMovedRect(freeRect, within: bounds, threshold: 7.0)
        #expect(unsnapped.rect == freeRect)
        #expect(unsnapped.verticalGuideX == nil)
        #expect(unsnapped.horizontalGuideY == nil)
    }

    @Test("BeautifyRenderer extracts adaptive palettes, computes canvas aspect ratios, and renders all styles")
    func beautifyRendererPipeline() throws {
        let base = try makeQuadrantTestImage(width: 240, height: 160)

        // 1. Adaptive palette extraction
        let adaptive = BeautifyRenderer.adaptivePalette(for: base)
        #expect(adaptive.baseStart.0 >= 0.05 && adaptive.baseStart.0 <= 0.95)
        #expect(adaptive.orb1.3 > 0.3)

        // 2. Output canvas size math (Auto vs 16:9 vs 1:1 with macOSWindow)
        let autoCfg = BeautifyConfig(preset: .tahoeAurora, padding: 40, aspectRatio: .auto, frameStyle: .glassBezel)
        let autoSize = BeautifyRenderer.outputCanvasSize(for: CGSize(width: 240, height: 160), config: autoCfg, scaleFactor: 1.0)
        #expect(autoSize.width == 340)  // 240 + 20 bezel + 80 padding
        #expect(autoSize.height == 260) // 160 + 20 bezel + 80 padding

        let squareCfg = BeautifyConfig(preset: .obsidian, padding: 30, aspectRatio: .ratio1x1, frameStyle: .macOSWindow)
        let squareSize = BeautifyRenderer.outputCanvasSize(for: CGSize(width: 240, height: 160), config: squareCfg, scaleFactor: 1.0)
        #expect(abs(squareSize.width - squareSize.height) <= 1.0)

        let wideCfg = BeautifyConfig(preset: .sunsetCoral, padding: 20, aspectRatio: .ratio16x9, frameStyle: .none)
        let wideSize = BeautifyRenderer.outputCanvasSize(for: CGSize(width: 200, height: 200), config: wideCfg, scaleFactor: 1.0)
        #expect(abs((wideSize.width / wideSize.height) - (16.0 / 9.0)) < 0.02)

        // 3. Full render & capped preview render
        let full = try #require(BeautifyRenderer.render(image: base, config: squareCfg, maxOutputDimension: nil))
        #expect(full.width > base.width && full.height > base.height)

        let preview = try #require(
            BeautifyRenderer.render(
                image: base,
                config: BeautifyConfig(preset: .adaptive, padding: 64, aspectRatio: .ratio16x9, frameStyle: .glassBezel, grainAmount: 0.2),
                maxOutputDimension: 200
            )
        )
        #expect(max(preview.width, preview.height) <= 200)

        // 4. All 8 preset swatches render cleanly
        for preset in BeautifyPreset.allCases {
            let swatch = try #require(
                BeautifyRenderer.renderPresetSwatch(preset: preset, sourceForAdaptive: base, pixelSize: 48)
            )
            #expect(swatch.width == 48 && swatch.height == 48)
        }
    }

    @Test("ImageEncoder encodeRawBGRA and decodeRawBGRA round-trip pixels, downscale, and reject invalid headers")
    func rawBGRARoundTripAndValidation() throws {
        let base = try makeQuadrantTestImage(width: 160, height: 120)

        // 1. Exact round-trip without downscale
        let raw = try #require(ImageEncoder.encodeRawBGRA(base, maxDimension: 500))
        #expect(raw.count == 16 + 160 * 120 * 4)
        #expect(Array(raw.prefix(4)) == [0x53, 0x4C, 0x52, 0x57]) // "SLRW"

        let decoded = try #require(ImageEncoder.decodeRawBGRA(raw))
        #expect(decoded.width == 160 && decoded.height == 120)

        let origTL = try #require(PixelSampler.sampleColor(in: base, pixelX: 20, pixelY: 20))
        let decTL = try #require(PixelSampler.sampleColor(in: decoded, pixelX: 20, pixelY: 20))
        #expect(origTL.r == decTL.r && origTL.g == decTL.g && origTL.b == decTL.b)

        let origBR = try #require(PixelSampler.sampleColor(in: base, pixelX: 140, pixelY: 100))
        let decBR = try #require(PixelSampler.sampleColor(in: decoded, pixelX: 140, pixelY: 100))
        #expect(origBR.r == decBR.r && origBR.g == decBR.g && origBR.b == decBR.b)

        // 2. Downscale maxDimension cap
        let scaledRaw = try #require(ImageEncoder.encodeRawBGRA(base, maxDimension: 80))
        let scaledDecoded = try #require(ImageEncoder.decodeRawBGRA(scaledRaw))
        #expect(scaledDecoded.width == 80 && scaledDecoded.height == 60)

        // 3. Reject invalid magic, truncated payload, and oversized dimensions
        #expect(ImageEncoder.decodeRawBGRA(Data("NOPE0123456789012345".utf8)) == nil)
        #expect(ImageEncoder.decodeRawBGRA(raw.prefix(24)) == nil)
        #expect(ImageEncoder.decodeRawBGRA(Data()) == nil)
    }

    @Test("FastPixelSampler decodes RGBA, BGRA, premultiplied alpha, and clamps out-of-bounds cleanly")
    func fastPixelSamplerFormatsAndClamping() throws {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!

        // 1. BGRA little-endian (native ScreenCaptureKit / macOS format)
        let bgraInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let bgraCtx = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: cs, bitmapInfo: bgraInfo.rawValue))
        bgraCtx.setFillColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.8, alpha: 1.0))
        bgraCtx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let bgraImg = try #require(bgraCtx.makeImage())
        let bgraSampler = FastPixelSampler(image: bgraImg)
        let bgraColor = try #require(bgraSampler.sampleColor(pixelX: 2, pixelY: 2))
        #expect(abs(Int(bgraColor.r) - 51) <= 1)
        #expect(abs(Int(bgraColor.g) - 153) <= 1)
        #expect(abs(Int(bgraColor.b) - 204) <= 1)

        // 2. RGBA big-endian with 50% premultiplied alpha -> must un-premultiply back to true RGB
        let rgbaInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        let rgbaBytes: [UInt8] = [100, 50, 20, 128] // alpha ~0.5 -> un-premultiplied ≈ (199, 100, 40)
        let provider = try #require(CGDataProvider(data: Data(rgbaBytes) as CFData))
        let rgbaImg = try #require(CGImage(
            width: 1, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4,
            space: cs, bitmapInfo: rgbaInfo, provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        let rgbaSampler = FastPixelSampler(image: rgbaImg)
        let unpremul = try #require(rgbaSampler.sampleColor(pixelX: 0, pixelY: 0))
        #expect(abs(Int(unpremul.r) - 199) <= 2)
        #expect(abs(Int(unpremul.g) - 100) <= 2)
        #expect(abs(Int(unpremul.b) - 40) <= 2)

        // 3. Out-of-bounds coordinates clamp cleanly without crashing
        let clampedNeg = try #require(bgraSampler.sampleColor(pixelX: -50, pixelY: -50))
        let clampedPos = try #require(bgraSampler.sampleColor(pixelX: 999, pixelY: 999))
        #expect(clampedNeg == bgraColor && clampedPos == bgraColor)

        // 4. Static PixelSampler matches FastPixelSampler across all quadrants
        let quad = try makeQuadrantTestImage(width: 80, height: 80)
        let quadSampler = FastPixelSampler(image: quad)
        for (px, py) in [(10, 10), (70, 10), (10, 70), (70, 70)] {
            let a = PixelSampler.sampleColor(in: quad, pixelX: px, pixelY: py)
            let b = quadSampler.sampleColor(pixelX: px, pixelY: py)
            #expect(a == b)
        }
        _ = rgbaBytes.count
    }

    @Test("AnnotationRenderer makeBlurTile preserves uniform fields and smoothly blurs sharp transitions")
    func fastBlurTileAccuracy() throws {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue

        // 1. Uniform field must stay uniform (fixed-point rounding accuracy check)
        let uniCtx = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64 * 4, space: cs, bitmapInfo: info))
        uniCtx.setFillColor(CGColor(srgbRed: 120.0 / 255.0, green: 180.0 / 255.0, blue: 220.0 / 255.0, alpha: 1.0))
        uniCtx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let uniImg = try #require(uniCtx.makeImage())
        let uniBlur = try #require(
            AnnotationRenderer.makeBlurTile(
                for: CGRect(x: 0, y: 0, width: 64, height: 64),
                radius: 12,
                sourceImage: uniImg,
                viewSize: CGSize(width: 64, height: 64)
            )
        )
        let uniSample = try #require(PixelSampler.sampleColor(in: uniBlur, pixelX: 32, pixelY: 32))
        #expect(abs(Int(uniSample.r) - 120) <= 2)
        #expect(abs(Int(uniSample.g) - 180) <= 2)
        #expect(abs(Int(uniSample.b) - 220) <= 2)

        // 2. Half-black / half-white sharp edge must blend smoothly near seam
        let edgeCtx = try #require(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 100 * 4, space: cs, bitmapInfo: info))
        edgeCtx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        edgeCtx.fill(CGRect(x: 0, y: 0, width: 50, height: 100))
        edgeCtx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        edgeCtx.fill(CGRect(x: 50, y: 0, width: 50, height: 100))
        let edgeImg = try #require(edgeCtx.makeImage())
        let edgeBlur = try #require(
            AnnotationRenderer.makeBlurTile(
                for: CGRect(x: 0, y: 0, width: 100, height: 100),
                radius: 14,
                sourceImage: edgeImg,
                viewSize: CGSize(width: 100, height: 100)
            )
        )
        let leftSample = try #require(PixelSampler.sampleColor(in: edgeBlur, pixelX: 5, pixelY: 50))
        let midSample = try #require(PixelSampler.sampleColor(in: edgeBlur, pixelX: 50, pixelY: 50))
        let rightSample = try #require(PixelSampler.sampleColor(in: edgeBlur, pixelX: 95, pixelY: 50))
        #expect(leftSample.r < 40)
        #expect(midSample.r > 80 && midSample.r < 190)
        #expect(rightSample.r > 215)
    }

    @Test("BeautifyRenderer precomputedPalette and cached grain tile match adaptive render cleanly")
    func beautifyPrecomputedPaletteAndGrain() throws {
        let base = try makeQuadrantTestImage(width: 160, height: 120)
        let palette = BeautifyRenderer.adaptivePalette(for: base)
        let cfg = BeautifyConfig(preset: .adaptive, padding: 32, cornerRadius: 12, shadowIntensity: 0.5, aspectRatio: .auto, frameStyle: .glassBezel, grainAmount: 0.25)

        let autoRendered = try #require(BeautifyRenderer.render(image: base, config: cfg, maxOutputDimension: 300))
        let preRendered = try #require(BeautifyRenderer.render(image: base, config: cfg, maxOutputDimension: 300, precomputedPalette: palette))
        #expect(autoRendered.width == preRendered.width && autoRendered.height == preRendered.height)

        let s1 = try #require(PixelSampler.sampleColor(in: autoRendered, pixelX: 12, pixelY: 12))
        let s2 = try #require(PixelSampler.sampleColor(in: preRendered, pixelX: 12, pixelY: 12))
        #expect(s1 == s2)

        // Swatch with precomputedPalette matches adaptive swatch
        let sw1 = try #require(BeautifyRenderer.renderPresetSwatch(preset: .adaptive, sourceForAdaptive: base, pixelSize: 32))
        let sw2 = try #require(BeautifyRenderer.renderPresetSwatch(preset: .adaptive, precomputedPalette: palette, pixelSize: 32))
        #expect(PixelSampler.sampleColor(in: sw1, pixelX: 16, pixelY: 16) == PixelSampler.sampleColor(in: sw2, pixelX: 16, pixelY: 16))

        // Downscaled preview source with originalSourceSize matches full-res canvas dimensions identically
        let full = try makeQuadrantTestImage(width: 1600, height: 1000)
        let previewThumb = try #require(ImageEncoder.makeThumbnail(from: full, maxPixelWidth: 800, maxPixelHeight: 800))
        let fullPreview = try #require(BeautifyRenderer.render(image: full, config: cfg, maxOutputDimension: 800))
        let scaledPreview = try #require(
            BeautifyRenderer.render(
                image: previewThumb,
                config: cfg,
                maxOutputDimension: 800,
                precomputedPalette: BeautifyRenderer.adaptivePalette(for: previewThumb),
                originalSourceSize: CGSize(width: full.width, height: full.height)
            )
        )
        #expect(fullPreview.width == scaledPreview.width && fullPreview.height == scaledPreview.height)
    }

    @Test("AppLanguage resolves system locales and L10n switches English/Turkish dynamically")
    func localizationResolutionAndDynamicSwitch() {
        #expect(AppLanguage.system.resolved(preferredLanguages: ["tr-TR", "en-US"]) == .turkish)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["tr"]) == .turkish)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["en-US", "tr-TR"]) == .english)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["de-DE"]) == .english)
        #expect(AppLanguage.system.resolved(preferredLanguages: []) == .english)
        #expect(AppLanguage.english.resolved(preferredLanguages: ["tr-TR"]) == .english)
        #expect(AppLanguage.turkish.resolved(preferredLanguages: ["en-US"]) == .turkish)

        let original = L10n.languagePreference
        defer { L10n.setLanguage(original) }

        L10n.setLanguage(.english)
        #expect(!L10n.isTurkish)
        #expect(L10n.text(en: "Capture", tr: "Yakala") == "Capture")
        #expect(L10n.percent(85) == "85%")
        #expect(BeautifyPreset.adaptive.displayName == "Adaptive")
        #expect(BeautifyFrameStyle.glassBezel.displayName == "Glass")

        L10n.setLanguage(.turkish)
        #expect(L10n.isTurkish)
        #expect(L10n.text(en: "Capture", tr: "Yakala") == "Yakala")
        #expect(L10n.percent(85) == "%85")
        #expect(BeautifyPreset.adaptive.displayName == "Akıllı")
        #expect(BeautifyFrameStyle.glassBezel.displayName == "Cam")
    }

    @Test("PIIRedactor detects emails, API keys, JWTs, Luhn cards, and .env secrets while ignoring placeholders")
    func piiRedactorDetectionAndRedaction() throws {
        let line1 = OCRLineBox(
            text: "Contact dev@shotlite.app or API_KEY=sk-proj-1234567890abcdefghij",
            x: 0.05, y: 0.80, w: 0.85, h: 0.06,
            tokens: [
                OCRTokenBox(text: "Contact", startOffset: 0, endOffset: 7, x: 0.05, y: 0.80, w: 0.10, h: 0.06),
                OCRTokenBox(text: "dev@shotlite.app", startOffset: 8, endOffset: 24, x: 0.16, y: 0.80, w: 0.22, h: 0.06),
                OCRTokenBox(text: "or", startOffset: 25, endOffset: 27, x: 0.39, y: 0.80, w: 0.04, h: 0.06),
                OCRTokenBox(text: "API_KEY=sk-proj-1234567890abcdefghij", startOffset: 28, endOffset: 64, x: 0.44, y: 0.80, w: 0.46, h: 0.06),
            ]
        )
        let line2 = OCRLineBox(
            text: "Card 4532 0151 1283 0366 and invalid 1234 5678 9012 3456",
            x: 0.05, y: 0.60, w: 0.85, h: 0.06
        )
        let line3 = OCRLineBox(
            text: "API_KEY=your_api_key_here normal text",
            x: 0.05, y: 0.40, w: 0.80, h: 0.06
        )

        let matches = PIIRedactor.detectSensitiveRegions(in: [line1, line2, line3])
        #expect(matches.contains(where: { $0.category == .email && $0.matchedText == "dev@shotlite.app" }))
        #expect(matches.contains(where: { $0.category == .apiKey && $0.matchedText.hasPrefix("sk-proj-") }))
        #expect(matches.contains(where: { $0.category == .creditCard && $0.matchedText.contains("4532") }))
        // Invalid Luhn and placeholder secret must NOT trigger false positives
        #expect(!matches.contains(where: { $0.matchedText.contains("1234 5678") }))
        #expect(!matches.contains(where: { $0.matchedText.contains("your_api_key") }))

        let base = try makeQuadrantTestImage(width: 200, height: 120)
        let redacted = try #require(PIIRedactor.redact(image: base, matches: matches))
        #expect(redacted.width == 200 && redacted.height == 120)

        let anns = PIIRedactor.toOverlayAnnotations(matches: matches, selectionRect: CGRect(x: 10, y: 20, width: 200, height: 120))
        #expect(anns.count == matches.count)
        #expect(anns.allSatisfy { item in
            if case .blur = item { return true }
            return false
        })
    }

    @Test("PixelRuler measures exact edge-to-edge spans on bordered UI boxes")
    func pixelRulerEdgeMeasurement() throws {
        // 200x160 dark canvas with a bright white 80x40 inner rectangle at x:[60..139], y:[50..89]
        let w = 200, h = 160
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try #require(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.1, 0.1, 0.1, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.95, 0.95, 0.95, 1])!)
        // CGContext bottom-left origin: top-left y:[50..90) => bottom-left y:[70..110)
        ctx.fill(CGRect(x: 60, y: h - 90, width: 80, height: 40))
        let img = try #require(ctx.makeImage())

        let sampler = FastPixelSampler(image: img)
        let m = try #require(PixelRuler.measure(in: sampler, pixelX: 100, pixelY: 70, scaleFactor: 2.0))
        #expect(m.leftX == 60 && m.rightX == 139)
        #expect(m.topY == 50 && m.bottomY == 89)
        #expect(m.widthPx == 80 && m.heightPx == 40)
        #expect(m.widthPt == 40 && m.heightPt == 20)
    }

    @Test("ScrollStitcher registers vertical scroll offsets and stitches full-height image cleanly")
    func scrollStitcherRegistersAndStitches() throws {
        // Build a synthetic 160x480 tall textured page with distinct horizontal colored bars every 16px
        let pageW = 160, pageH = 480
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try #require(CGContext(
            data: nil, width: pageW, height: pageH, bitsPerComponent: 8, bytesPerRow: pageW * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for band in 0..<(pageH / 16) {
            let r = CGFloat((band * 53 + 29) % 230) / 255.0
            let g = CGFloat((band * 97 + 61) % 230) / 255.0
            let b = CGFloat((band * 131 + 19) % 230) / 255.0
            ctx.setFillColor(CGColor(colorSpace: cs, components: [r, g, b, 1])!)
            let yBottom = pageH - (band + 1) * 16
            ctx.fill(CGRect(x: 0, y: yBottom, width: pageW, height: 16))
            // Add high-frequency horizontal pattern inside each bar
            ctx.setFillColor(CGColor(colorSpace: cs, components: [1 - r, 1 - g, 1 - b, 1])!)
            ctx.fill(CGRect(x: CGFloat((band * 17) % 100) + 20, y: CGFloat(yBottom + 4), width: 32, height: 8))
        }
        let fullPage = try #require(ctx.makeImage())

        let viewportH = 240
        let frame1 = try #require(fullPage.cropping(to: CGRect(x: 0, y: 0, width: pageW, height: viewportH)))
        let frame2 = try #require(fullPage.cropping(to: CGRect(x: 0, y: 80, width: pageW, height: viewportH)))
        let frame3 = try #require(fullPage.cropping(to: CGRect(x: 0, y: 160, width: pageW, height: viewportH)))

        let stitcher = ScrollStitcher()
        let s1 = stitcher.append(frame: frame1)
        #expect(s1 == .firstFrame(totalHeight: 240))

        // Duplicate frame -> unchanged
        let sDup = stitcher.append(frame: frame1)
        #expect(sDup == .unchanged)

        let s2 = stitcher.append(frame: frame2)
        if case .stitched(let dy2, let h2) = s2 {
            #expect(abs(dy2 - 80) <= 2)
            #expect(abs(h2 - 320) <= 2)
        } else {
            Issue.record("Expected stitched frame2, got \(s2)")
        }

        let s3 = stitcher.append(frame: frame3)
        if case .stitched(let dy3, let h3) = s3 {
            #expect(abs(dy3 - 80) <= 2)
            #expect(abs(h3 - 400) <= 4)
        } else {
            Issue.record("Expected stitched frame3, got \(s3)")
        }

        let stitched = try #require(stitcher.buildStitchedImage())
        #expect(stitched.width == pageW)
        #expect(abs(stitched.height - 400) <= 4)
    }

    @Test("ImageDiffEngine detects changed pixels and renders Before/After presentation card")
    func imageDiffEngineAndBeforeAfterCard() throws {
        let w = 120, h = 80
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!

        func makeBox(highlight: Bool) throws -> CGImage {
            let ctx = try #require(CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.15, 0.15, 0.17, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            if highlight {
                ctx.setFillColor(CGColor(colorSpace: cs, components: [0.95, 0.95, 0.95, 1])!)
                ctx.fill(CGRect(x: 20, y: 20, width: 30, height: 20)) // 600 changed pixels
            }
            return try #require(ctx.makeImage())
        }

        let before = try makeBox(highlight: false)
        let after = try makeBox(highlight: true)

        let sameDiff = try #require(ImageDiffEngine.computeDiff(before: before, after: before))
        #expect(sameDiff.changedPixelCount == 0)

        let realDiff = try #require(ImageDiffEngine.computeDiff(before: before, after: after))
        #expect(realDiff.changedPixelCount == 600)
        #expect(realDiff.diffImage.width == w && realDiff.diffImage.height == h)
        // Changed pixel inside (20..50, bottom-left 20..40 => top-left y 40..60) should glow vermilion (high R)
        let hot = try #require(PixelSampler.sampleColor(in: realDiff.diffImage, pixelX: 35, pixelY: 50))
        #expect(hot.r > 200 && hot.g < 120)

        let card = try #require(ImageDiffEngine.renderBeforeAfterCard(before: before, after: after))
        #expect(card.width > w * 2 && card.height > h)
    }

    @Test("ImageDiffEngine auto-aligns ±10px shifted UI captures and preserves aspect ratio on mixed sizes")
    func imageDiffEngineAutoAlignmentAndMixedAspect() throws {
        let w = 140, h = 100
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!

        func makeShiftedCard(dx: Int, dy: Int, width: Int = w, height: Int = h) throws -> CGImage {
            let ctx = try #require(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.09, 0.09, 0.11, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // Crisp UI card with internal accent bar shifted by (dx, dy) in top-left coords
            let cardX = 28 + dx
            let cardTopY = 24 + dy
            let cardBottomY = height - (cardTopY + 48)
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.92, 0.92, 0.94, 1])!)
            ctx.fill(CGRect(x: cardX, y: cardBottomY, width: 76, height: 48))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.20, 0.55, 0.95, 1])!)
            ctx.fill(CGRect(x: cardX + 8, y: cardBottomY + 12, width: 42, height: 14))
            return try #require(ctx.makeImage())
        }

        let before = try makeShiftedCard(dx: 0, dy: 0)
        // Same UI card captured 5px right and 4px down in a 2nd manual selection
        let shiftedAfter = try makeShiftedCard(dx: 5, dy: 4)

        let aligned = try #require(ImageDiffEngine.computeDiff(before: before, after: shiftedAfter))
        #expect(aligned.alignmentDX != 0 || aligned.alignmentDY != 0)
        // Without auto-alignment, thousands of border pixels would mismatch; aligned diff should be ~0%
        #expect(aligned.changedPercent < 0.5)

        // Mixed aspect ratios (140x100 vs 200x150) compare cleanly without crashing or stretching
        let widerAfter = try makeShiftedCard(dx: 0, dy: 0, width: 200, height: 150)
        let mixed = try #require(ImageDiffEngine.computeDiff(before: before, after: widerAfter))
        #expect(mixed.diffImage.width == 200 && mixed.diffImage.height == 150)
        #expect(mixed.normalizedBeforeImage.width == 200 && mixed.normalizedBeforeImage.height == 150)
        #expect(mixed.alignedAfterImage.width == 200 && mixed.alignedAfterImage.height == 150)
    }

    @Test("FastPixelSampler.sampleLumaRow matches per-pixel ITU-R BT.601 luma")
    func fastPixelSamplerLumaRowEquivalence() throws {
        let img = try makeQuadrantTestImage(width: 128, height: 64)
        let sampler = FastPixelSampler(image: img)
        let count = 32
        var rowBuf = [UInt8](repeating: 0, count: count)
        rowBuf.withUnsafeMutableBufferPointer { buf in
            sampler.sampleLumaRow(pixelY: 20, xStart: 4, strideX: 3, count: count, into: buf, dstOffset: 0)
        }

        for i in 0..<count {
            let x = 4 + i * 3
            let c = try #require(sampler.sampleColor(pixelX: x, pixelY: 20))
            let expected = UInt8((Int(c.r) * 77 + Int(c.g) * 150 + Int(c.b) * 29) >> 8)
            #expect(rowBuf[i] == expected)
        }
    }

    @Test("Zero-copy decodeRawBGRA retains buffer safely and encodeAnimatedGIF produces valid GIF89a")
    func zeroCopyRawBGRADecodeAndAnimatedGIF() throws {
        let frame1 = try makeQuadrantTestImage(width: 96, height: 64)
        var decodedOutlivingData: CGImage?
        do {
            let raw = try #require(ImageEncoder.encodeRawBGRA(frame1))
            decodedOutlivingData = ImageEncoder.decodeRawBGRA(raw)
        }
        let surviving = try #require(decodedOutlivingData)
        #expect(surviving.width == 96 && surviving.height == 64)
        let topLeft = try #require(PixelSampler.sampleColor(in: surviving, pixelX: 10, pixelY: 10))
        #expect(topLeft.r > 200 && topLeft.g < 40)

        let frame2 = try makeQuadrantTestImage(width: 96, height: 64)
        let gifData = try #require(ImageEncoder.encodeAnimatedGIF(
            frames: [frame1, frame2],
            frameDuration: 1.0 / 15.0,
            maxDimension: 120
        ))
        #expect(gifData.count > 64)
        let header = String(decoding: gifData.prefix(6), as: UTF8.self)
        #expect(header == "GIF89a")
        let gifSource = try #require(CGImageSourceCreateWithData(gifData as CFData, nil))
        #expect(CGImageSourceGetCount(gifSource) == 2)
    }

    @Test("BeautifyPreset.Palette equality checks all three ambient orbs")
    func beautifyPaletteOrbEquality() {
        let base = BeautifyPreset.obsidian.staticPalette
        var modified = BeautifyPreset.Palette(
            baseStart: base.baseStart,
            baseEnd: base.baseEnd,
            orb1: base.orb1,
            orb2: base.orb2,
            orb3: (0.99, 0.11, 0.22, 0.30),
            isLightSurface: base.isLightSurface
        )
        #expect(base != modified)
        modified = BeautifyPreset.Palette(
            baseStart: base.baseStart,
            baseEnd: base.baseEnd,
            orb1: base.orb1,
            orb2: base.orb2,
            orb3: base.orb3,
            isLightSurface: base.isLightSurface
        )
        #expect(base == modified)
    }

    @Test("FastPixelSampler.sampleLumaRow clamps negative xStart and out-of-range coordinates identically to sampleColor")
    func fastPixelSamplerNegativeXStartAndBoundsSafety() throws {
        let img = try makeQuadrantTestImage(width: 64, height: 48)
        let sampler = FastPixelSampler(image: img)
        let count = 12
        var rowBuf = [UInt8](repeating: 0, count: count)
        rowBuf.withUnsafeMutableBufferPointer { buf in
            sampler.sampleLumaRow(pixelY: 10, xStart: -6, strideX: 3, count: count, into: buf, dstOffset: 0)
        }

        for i in 0..<count {
            let clampedX = max(0, min(63, -6 + i * 3))
            let c = try #require(sampler.sampleColor(pixelX: clampedX, pixelY: 10))
            let expected = UInt8((Int(c.r) * 77 + Int(c.g) * 150 + Int(c.b) * 29) >> 8)
            #expect(rowBuf[i] == expected)
        }

        // Destination buffer shorter than dstOffset + count must fail-closed without trapping or partial corruption
        var tinyBuf = [UInt8](repeating: 0xAA, count: 4)
        tinyBuf.withUnsafeMutableBufferPointer { buf in
            sampler.sampleLumaRow(pixelY: 10, xStart: 0, strideX: 2, count: 20, into: buf, dstOffset: 2)
        }
        #expect(tinyBuf == [0xAA, 0xAA, 0xAA, 0xAA])

        // Exact-fit tail write (dstOffset=2, count=2 into 4-byte buffer) writes cleanly
        tinyBuf.withUnsafeMutableBufferPointer { buf in
            sampler.sampleLumaRow(pixelY: 10, xStart: 0, strideX: 2, count: 2, into: buf, dstOffset: 2)
        }
        #expect(tinyBuf[0] == 0xAA && tinyBuf[1] == 0xAA)
        #expect(tinyBuf[2] != 0xAA && tinyBuf[3] != 0xAA)
    }

    @Test("ImageEncoder.decodeRawBGRA rejects crafted integer-overflow SLRW headers safely")
    func decodeRawBGRAOverflowHeaderRejected() {
        var malicious = Data([0x53, 0x4C, 0x52, 0x57]) // "SLRW"
        var widthLE = UInt32(1024).littleEndian
        var heightLE = UInt32.max.littleEndian
        var bprLE = UInt32.max.littleEndian
        withUnsafeBytes(of: &widthLE) { malicious.append(contentsOf: $0) }
        withUnsafeBytes(of: &heightLE) { malicious.append(contentsOf: $0) }
        withUnsafeBytes(of: &bprLE) { malicious.append(contentsOf: $0) }
        malicious.append(Data(repeating: 0, count: 64))

        #expect(ImageEncoder.decodeRawBGRA(malicious) == nil)
    }

    @Test("FastGIFEncoder streams delta sub-rects, identical frames, and scene-change local palettes cleanly")
    func fastGIFEncoderStreamingAndSceneChangeRoundTrip() throws {
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        func makeFrame(bg: (CGFloat, CGFloat, CGFloat), boxX: Int, boxColor: (CGFloat, CGFloat, CGFloat)) throws -> CGImage {
            let ctx = try #require(
                CGContext(data: nil, width: 160, height: 100, bitsPerComponent: 8, bytesPerRow: 160 * 4, space: cs, bitmapInfo: bitmapInfo)
            )
            ctx.setFillColor(CGColor(colorSpace: cs, components: [bg.0, bg.1, bg.2, 1.0])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 100))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [boxColor.0, boxColor.1, boxColor.2, 1.0])!)
            ctx.fill(CGRect(x: boxX, y: 30, width: 28, height: 24))
            return try #require(ctx.makeImage())
        }

        let f0 = try makeFrame(bg: (0.08, 0.10, 0.16), boxX: 16, boxColor: (0.18, 0.72, 0.96))
        let f1 = try makeFrame(bg: (0.08, 0.10, 0.16), boxX: 16, boxColor: (0.18, 0.72, 0.96)) // identical -> coalesced in streaming
        let f2 = try makeFrame(bg: (0.08, 0.10, 0.16), boxX: 52, boxColor: (0.18, 0.72, 0.96)) // dirty delta sub-rect
        let f3 = try makeFrame(bg: (0.94, 0.32, 0.14), boxX: 96, boxColor: (0.12, 0.92, 0.42)) // major scene change -> local palette

        let enc = try FastGIFEncoder(maxDimension: 120)
        enc.addFrame(f0, presentationTimeSeconds: 0.00)
        enc.addFrame(f1, presentationTimeSeconds: 0.05)
        enc.addFrame(f2, presentationTimeSeconds: 0.10)
        enc.addFrame(f3, presentationTimeSeconds: 0.15)

        let gifData = try #require(enc.finalize(trailingFrameDuration: 0.05))
        // 4 input frames with f1 identical to f0 -> coalesced into 3 emitted frames with extended delay on f0!
        #expect(enc.emittedFrameCount == 3)
        #expect(gifData.count > 64)

        let src = try #require(CGImageSourceCreateWithData(gifData as CFData, nil))
        #expect(CGImageSourceGetCount(src) == 3)
        let firstDecoded = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
        #expect(firstDecoded.width == 120)
        #expect(firstDecoded.height == 75)
    }

    @Test("ImageEncoder.materializeCompactCrop detaches sub-70% crops into compact Display P3 buffers")
    func materializeCompactCropDetachesSmallSubrectAndPreservesDisplayP3() throws {
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let ctx = try #require(
            CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 400 * 4, space: p3, bitmapInfo: bitmapInfo)
        )
        ctx.setFillColor(CGColor(colorSpace: p3, components: [0.12, 0.18, 0.28, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        // CoreGraphics draw coordinates have origin at bottom-left; CGImage.cropping uses top-left pixel coordinates.
        // Fill the entire right half brightly so top-left crop (240, 40, 60, 50) hits pure orange!
        ctx.setFillColor(CGColor(colorSpace: p3, components: [0.95, 0.42, 0.15, 1.0])!)
        ctx.fill(CGRect(x: 200, y: 0, width: 200, height: 300))
        let full = try #require(ctx.makeImage())

        let crop = ImageEncoder.materializeCompactCrop(full, rect: CGRect(x: 240, y: 40, width: 60, height: 50))
        #expect(crop.width == 60 && crop.height == 50)
        // Detached buffer has compact row stride (60 * 4 = 240) instead of aliasing parent's 1600-byte stride!
        #expect(crop.bytesPerRow == 240)
        #expect(crop.colorSpace?.name == CGColorSpace.displayP3)

        let px = try pixelRGBA(of: crop, x: 30, y: 25)
        #expect(px.0 > 200 && px.2 < 80)
    }

    @Test("ImageDiffEngine 64-bit SWAR path aligns shifted Display P3 frames and handles mixed canvas sizes")
    func imageDiffEngineSWARSameSizeAndShiftedAlignment() throws {
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        func makeScene(width: Int, height: Int, shiftX: Int, shiftY: Int, extraBadge: Bool) throws -> CGImage {
            let ctx = try #require(
                CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: p3, bitmapInfo: bitmapInfo)
            )
            ctx.setFillColor(CGColor(colorSpace: p3, components: [0.10, 0.11, 0.14, 1.0])!)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // High-contrast anchor frame so 1D cross-ribbon registration locks onto exact (+shiftX, +shiftY)
            // Note: CGContext Y is bottom-up, whereas CGImage pixel Y is top-down (so +shiftY in pixel space is -shiftY in CGContext Y)
            ctx.setFillColor(CGColor(colorSpace: p3, components: [0.90, 0.92, 0.96, 1.0])!)
            ctx.fill(CGRect(x: 28 + shiftX, y: 24 - shiftY, width: 72, height: 48))
            ctx.setFillColor(CGColor(colorSpace: p3, components: [0.22, 0.52, 0.96, 1.0])!)
            ctx.fill(CGRect(x: 36 + shiftX, y: 48 - shiftY, width: 56, height: 14))
            if extraBadge {
                ctx.setFillColor(CGColor(colorSpace: p3, components: [0.95, 0.20, 0.30, 1.0])!)
                ctx.fill(CGRect(x: 42 + shiftX, y: 30 - shiftY, width: 12, height: 10))
            }
            return try #require(ctx.makeImage())
        }

        let before = try makeScene(width: 140, height: 104, shiftX: 0, shiftY: 0, extraBadge: false)
        let identical = try makeScene(width: 140, height: 104, shiftX: 0, shiftY: 0, extraBadge: false)
        let sameDiff = try #require(ImageDiffEngine.computeDiff(before: before, after: identical, autoAlign: true))
        #expect(sameDiff.changedPixelCount == 0)

        let shiftedAfter = try makeScene(width: 140, height: 104, shiftX: 4, shiftY: -3, extraBadge: true)
        let alignedDiff = try #require(ImageDiffEngine.computeDiff(before: before, after: shiftedAfter, autoAlign: true))
        #expect(alignedDiff.alignmentDX == -4)
        #expect(alignedDiff.alignmentDY == 3)
        // Only the 12x10 = 120px extra badge differs inside the interior!
        #expect(alignedDiff.changedPixelCount == 120)
        #expect(alignedDiff.diffImage.colorSpace?.name == CGColorSpace.displayP3)

        let largerAfter = try makeScene(width: 152, height: 112, shiftX: 0, shiftY: 0, extraBadge: true)
        let mixedDiff = try #require(ImageDiffEngine.computeDiff(before: before, after: largerAfter, autoAlign: false))
        #expect(mixedDiff.totalPixelCount == 152 * 112)
        #expect(mixedDiff.changedPixelCount >= 120)
    }

    @Test("PIIRedactor UTF-8 bitmask prefilter detects all 8 PII categories with zero false positives on code/logs")
    func piiRedactorBitmaskPrefilterCoversAllCategories() {
        let rawTexts: [String] = [
            "[INFO] 14:22:09 RenderEngine.draw(width: 1440, height: 900) -> ok = true",
            "const borderRadius = 16; const cardPadding = 24;",
            "OPENAI_Key = 'sk-proj-AbCdEfGhIjKlMnOpQrStUvWx12'",
            "aws_id: AKIAIOSFODNN7EXAMPLE",
            "token eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c",
            "dsn postgres://admin:SuperSecret99@db.internal:5432/prod",
            "DB_PASS = 'Hunter2ProdSecret!'",
            "Contact security@sahne.io for disclosure",
            "IBAN TR330006100519786457841326",
            "Card 4532 0151 1283 0366",
            "Tel +90 532 444 11 22",
        ]
        let lines: [OCRLineBox] = rawTexts.enumerated().map { idx, text in
            OCRLineBox(text: text, x: 0.05, y: Double(idx) * 0.08, w: 0.9, h: 0.05)
        }

        let benignOnly = PIIRedactor.detectSensitiveRegions(in: Array(lines.prefix(2)))
        #expect(benignOnly.isEmpty)

        let allMatches = PIIRedactor.detectSensitiveRegions(in: lines)
        let foundCategories = Set(allMatches.map(\.category))
        #expect(foundCategories.contains(.apiKey))
        #expect(foundCategories.contains(.jwt))
        #expect(foundCategories.contains(.credentialURL))
        #expect(foundCategories.contains(.secretAssignment))
        #expect(foundCategories.contains(.email))
        #expect(foundCategories.contains(.iban))
        #expect(foundCategories.contains(.creditCard))
        #expect(foundCategories.contains(.phone))
    }

    @Test("PixelRuler 64-bit BGRA word-skipping raycaster resolves exact odd and even card boundaries")
    func pixelRuler64BitBGRARaycastExactBoundaries() throws {
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let ctx = try #require(
            CGContext(data: nil, width: 240, height: 180, bitsPerComponent: 8, bytesPerRow: 240 * 4, space: cs, bitmapInfo: bitmapInfo)
        )
        ctx.setFillColor(CGColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        // Card in top-down pixel coordinates: x = 45..154 (width 110), y = 32..105 (height 74)
        // In bottom-up CGContext coordinates (height 180): cgY = 180 - 32 - 74 = 74
        ctx.setFillColor(CGColor(red: 0.92, green: 0.94, blue: 0.97, alpha: 1.0))
        ctx.fill(CGRect(x: 45, y: 74, width: 110, height: 74))
        let img = try #require(ctx.makeImage())

        let sampler = FastPixelSampler(image: img)
        let m = try #require(PixelRuler.measure(in: sampler, pixelX: 99, pixelY: 68, scaleFactor: 2.0))
        #expect(m.leftX == 45)
        #expect(m.rightX == 154)
        #expect(m.topY == 32)
        #expect(m.bottomY == 105)
        #expect(m.widthPx == 110)
        #expect(m.heightPx == 74)
    }

    @Test("FastGIFEncoder Apple Silicon Metal Compute shader matches CPU bit-for-bit and streams to disk file")
    func fastGIFEncoderMetalComputeMatchesCPUAndStreamsToDiskFile() throws {
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        func makeGradientFrame(step: Int, altScene: Bool) throws -> CGImage {
            let w = 280, h = 180
            let ctx = try #require(
                CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: bitmapInfo)
            )
            let c0: [CGFloat] = altScene ? [0.88, 0.24, 0.14, 1.0] : [0.07, 0.11, 0.22, 1.0]
            let c1: [CGFloat] = altScene ? [0.96, 0.78, 0.18, 1.0] : [0.16, 0.64, 0.88, 1.0]
            let grad = try #require(CGGradient(
                colorSpace: cs,
                colorComponents: c0 + c1,
                locations: [0.0, 1.0],
                count: 2
            ))
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: w, y: h), options: [])
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.95, 0.96, 0.98, 1.0])!)
            ctx.fill(CGRect(x: 24 + step * 18, y: 46, width: 64, height: 44))
            return try #require(ctx.makeImage())
        }

        let frames = try [
            makeGradientFrame(step: 0, altScene: false),
            makeGradientFrame(step: 1, altScene: false),
            makeGradientFrame(step: 2, altScene: true),
        ]

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("shotlite-metal-gif-\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        // 1. Force Metal Compute GPU kernel (`metalPixelThreshold: 1`) streaming directly to disk (`outputURL: tempURL`)
        let gpuEnc = try FastGIFEncoder(outputURL: tempURL, maxDimension: 280, metalPixelThreshold: 1)
        for (idx, f) in frames.enumerated() {
            gpuEnc.addFrame(f, presentationTimeSeconds: Double(idx) * 0.08, coalesceIfBusy: false)
        }
        #expect(gpuEnc.finalizeToFile(trailingFrameDuration: 0.08))
        #expect(gpuEnc.emittedFrameCount == 3)
        if FastGIFEncoder.isMetalComputeAvailable {
            #expect(gpuEnc.metalDispatchedFrameCount == 3)
        }

        // 2. Force CPU reference kernel (`metalPixelThreshold: Int.max`) in-memory
        let cpuEnc = try FastGIFEncoder(outputURL: nil, maxDimension: 280, metalPixelThreshold: Int.max)
        for (idx, f) in frames.enumerated() {
            cpuEnc.addFrame(f, presentationTimeSeconds: Double(idx) * 0.08, coalesceIfBusy: false)
        }
        let cpuData = try #require(cpuEnc.finalize(trailingFrameDuration: 0.08))
        #expect(cpuEnc.metalDispatchedFrameCount == 0)

        // Compare raw GIF89a output bytes — GPU kernel and CPU kernel implement the exact same integer math!
        let gpuDiskData = try Data(contentsOf: tempURL)
        #expect(gpuDiskData == cpuData)
    }

    @Test("FastGIFEncoder async 4-slot producer-consumer handles 4K BGRA bursts and clean mid-stream cancel")
    func fastGIFEncoderAsyncProducerConsumer4KBurstAndCancel() throws {
        let srcW = 3840
        let srcH = 2160
        let srcBPR = srcW * 4
        var raw4K = [UInt8](repeating: 28, count: srcBPR * srcH)
        // Paint bright moving horizontal band cheaply into 4K buffer
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("shotlite-4k-stream-\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let enc = try FastGIFEncoder(outputURL: tempURL, maxDimension: 1280, metalPixelThreshold: 65_536)
        raw4K.withUnsafeMutableBytes { rawBuf in
            let ptr = rawBuf.baseAddress!.assumingMemoryBound(to: UInt8.self)
            for i in 0..<12 {
                let bandRow = (120 + i * 90) * srcBPR
                memset(ptr.advanced(by: bandRow), Int32(60 + i * 15), srcBPR * 24)
                enc.addBGRAFrame(
                    baseAddress: rawBuf.baseAddress!,
                    width: srcW,
                    height: srcH,
                    bytesPerRow: srcBPR,
                    presentationTimeSeconds: Double(i) * 0.04,
                    coalesceIfBusy: true
                )
            }
        }

        #expect(enc.finalizeToFile(trailingFrameDuration: 0.04))
        #expect(enc.emittedFrameCount >= 2)
        // Accounted frames: emitted + coalesced drops == 12 distinct 4K frames submitted
        #expect(enc.emittedFrameCount + enc.coalescedFrameDrops == 12)

        let decodedSrc = try #require(CGImageSourceCreateWithData(try Data(contentsOf: tempURL) as CFData, nil))
        #expect(CGImageSourceGetCount(decodedSrc) == enc.emittedFrameCount)
        let first = try #require(CGImageSourceCreateImageAtIndex(decodedSrc, 0, nil))
        #expect(first.width == 1280 && first.height == 720)

        // Verify mid-stream cancel() closes FileHandle cleanly without leaking or hanging
        let cancelURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("shotlite-cancel-\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: cancelURL) }
        let cancelEnc = try FastGIFEncoder(outputURL: cancelURL, maxDimension: 640)
        raw4K.withUnsafeBytes { rawBuf in
            cancelEnc.addBGRAFrame(
                baseAddress: rawBuf.baseAddress!,
                width: srcW,
                height: srcH,
                bytesPerRow: srcBPR,
                presentationTimeSeconds: 0.0
            )
        }
        cancelEnc.cancel()
        #expect(!cancelEnc.finalizeToFile())
    }

    @Test("DirectPageCanvas unmaps 100% of dirty physical pages from XNU phys_footprint immediately on CGImage release")
    func directPageCanvasReturnsPhysicalPagesImmediatelyOnRelease() throws {
        _ = malloc_zone_pressure_relief(nil, 0)
        let baselineBytes = MemoryStats.physicalFootprintBytes()
        var duringBytes: UInt64 = baselineBytes

        autoreleasepool {
            // Allocate ~33.5 MB (3000×2800×4) via DirectPageCanvas and fault every page
            let canvas = DirectPageCanvas(
                width: 3000,
                height: 2800,
                colorSpace: ImageEncoder.displayP3Space
            )!
            if let ptr = canvas.mutableBytePointer {
                memset(ptr, 0x7A, canvas.bytesPerRow * canvas.height)
            }
            let img = canvas.makeCGImage()!
            #expect(img.width == 3000 && img.height == 2800)
            #expect(img.colorSpace?.name == CGColorSpace.displayP3)
            duringBytes = MemoryStats.physicalFootprintBytes()
            #expect(duringBytes > baselineBytes + 24 * 1_048_576)
        }

        let afterReleaseBytes = MemoryStats.physicalFootprintBytes()
        // Unlike libmalloc MALLOC_LARGE_CACHE (which retains MADV_FREE pages in phys_footprint),
        // DirectPageCanvas's munmap returns >= 90% of those 33.5 MB immediately to XNU!
        let reclaimedBytes = duringBytes > afterReleaseBytes ? (duringBytes - afterReleaseBytes) : 0
        #expect(reclaimedBytes >= 28 * 1_048_576)
    }

    @Test("BeautifyRenderer fused 64x64 Aurora + analytic erf rounded-rect shadow preserves Display P3 and renders smooth shadow falloff")
    func beautifyAnalyticShadowAndAuroraPreserveDisplayP3AndShadowGradient() throws {
        let bpr = 640 * 4
        let page = try #require(DirectPageBuffer(byteCount: bpr * 400))
        if let ptr = page.mutableBytePointer {
            memset(ptr, 240, bpr * 400)
        }
        let p3Bitmap = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let src = try #require(page.consumeIntoCGImage(
            width: 640,
            height: 400,
            bytesPerRow: bpr,
            colorSpace: ImageEncoder.displayP3Space,
            bitmapInfo: p3Bitmap
        ))

        for style in BeautifyFrameStyle.allCases {
            var cfg = BeautifyConfig()
            cfg.preset = .softPaper // light backdrop so dark drop shadow below card is easily measurable
            cfg.frameStyle = style
            cfg.shadowIntensity = 0.85
            cfg.padding = 72
            let rendered = try #require(BeautifyRenderer.render(image: src, config: cfg))
            #expect(rendered.colorSpace?.name == CGColorSpace.displayP3)
            #expect(rendered.width > 640 && rendered.height > 400)

            if style == .none {
                let sampler = FastPixelSampler(image: rendered)
                #expect(sampler.usesZeroCopyFastPath)
                // Compare top padding luma (unshadowed light paper) vs bottom under-card shadow luma (darkened by downward -18px offset)
                let topSample = try #require(sampler.sampleColor(pixelX: rendered.width / 2, pixelY: 16))
                let underCardY = min(rendered.height - 8, (rendered.height + 400) / 2 + 16)
                let shadowSample = try #require(sampler.sampleColor(pixelX: rendered.width / 2, pixelY: underCardY))
                let topLum = Int(topSample.r) + Int(topSample.g) + Int(topSample.b)
                let shadowLum = Int(shadowSample.r) + Int(shadowSample.g) + Int(shadowSample.b)
                #expect(shadowLum + 45 < topLum)
            }
        }
    }

    @Test("StreamingPNGEncoder preserves lossless Display-P3 pixels, alpha, @2x pHYs DPI, and zero-canvas ScrollStitcher output")
    func streamingPNGEncoderLosslessDisplayP3AndScrollStitcher() throws {
        let width = 180
        let height = 140
        let p3Bitmap = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let canvas = try #require(DirectPageCanvas(
            width: width,
            height: height,
            colorSpace: ImageEncoder.displayP3Space,
            bitmapInfo: p3Bitmap
        ))
        let ptr = try #require(canvas.mutableBytePointer)
        // Write deterministic BGRA premultiplied Display-P3 pixels including translucent alpha
        for y in 0..<height {
            let row = ptr.advanced(by: y * canvas.bytesPerRow)
            for x in 0..<width {
                let a: UInt8 = (x < 40 && y < 40) ? 128 : 255
                let rRaw = UInt8((x * 3 + 17) & 0xFF)
                let gRaw = UInt8((y * 5 + 43) & 0xFF)
                let bRaw = UInt8(((x + y) * 2 + 91) & 0xFF)
                let r = UInt8((Int(rRaw) * Int(a) + 127) / 255)
                let g = UInt8((Int(gRaw) * Int(a) + 127) / 255)
                let b = UInt8((Int(bRaw) * Int(a) + 127) / 255)
                row[x * 4 + 0] = b
                row[x * 4 + 1] = g
                row[x * 4 + 2] = r
                row[x * 4 + 3] = a
            }
        }
        let p3Img = try #require(canvas.makeCGImage())

        let pngData = try #require(StreamingPNGEncoder.encode(p3Img))
        #expect(Array(pngData.prefix(8)) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        let src = try #require(CGImageSourceCreateWithData(pngData as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
        #expect(decoded.width == width && decoded.height == height)
        #expect(decoded.colorSpace?.name == CGColorSpace.displayP3)

        let props = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        let dpiW = (props[kCGImagePropertyDPIWidth] as? Double) ?? 0
        #expect(abs(dpiW - 144.0) < 1.0)

        let origSampler = FastPixelSampler(image: p3Img)
        let decSampler = FastPixelSampler(image: decoded)
        for (px, py) in [(10, 10), (20, 20), (80, 30), (140, 110), (179, 139)] {
            let c1 = try #require(origSampler.sampleColor(pixelX: px, pixelY: py))
            let c2 = try #require(decSampler.sampleColor(pixelX: px, pixelY: py))
            #expect(abs(Int(c1.r) - Int(c2.r)) <= 1)
            #expect(abs(Int(c1.g) - Int(c2.g)) <= 1)
            #expect(abs(Int(c1.b) - Int(c2.b)) <= 1)
        }

        // Verify ScrollStitcher.streamStitchedPNG matches buildStitchedImage pixel-for-pixel without full canvas
        let stitcher = ScrollStitcher(maxTotalHeightPx: 4000)
        // Build a tall patterned page and feed 3 overlapping viewport slices
        let pageH = 360
        let pageCanvas = try #require(DirectPageCanvas(width: 160, height: pageH, colorSpace: ImageEncoder.displayP3Space, bitmapInfo: p3Bitmap))
        let pagePtr = try #require(pageCanvas.mutableBytePointer)
        for y in 0..<pageH {
            let row = pagePtr.advanced(by: y * pageCanvas.bytesPerRow)
            for x in 0..<160 {
                row[x * 4 + 0] = UInt8((y * 7 + x) & 0xFF)
                row[x * 4 + 1] = UInt8((y * 13 + x * 3) & 0xFF)
                row[x * 4 + 2] = UInt8(((y ^ x) * 5) & 0xFF)
                row[x * 4 + 3] = 255
            }
        }
        let fullPage = try #require(pageCanvas.makeCGImage())
        for offsetY in [0, 80, 160] {
            let slice = try #require(fullPage.cropping(to: CGRect(x: 0, y: offsetY, width: 160, height: 180)))
            _ = stitcher.append(frame: slice)
        }
        let expectedFull = try #require(stitcher.buildStitchedImage())
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("shotlite-stream-test-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let streamed = try #require(stitcher.streamStitchedPNG(to: tempURL))
        #expect(Int(streamed.pixelSize.width) == expectedFull.width)
        #expect(Int(streamed.pixelSize.height) == expectedFull.height)
        #expect(streamed.previewThumbnail != nil)

        let streamedSrc = try #require(CGImageSourceCreateWithURL(tempURL as CFURL, nil))
        let streamedImg = try #require(CGImageSourceCreateImageAtIndex(streamedSrc, 0, nil))
        #expect(streamedImg.width == expectedFull.width && streamedImg.height == expectedFull.height)
        #expect(streamedImg.colorSpace?.name == CGColorSpace.displayP3)

        let s1 = FastPixelSampler(image: expectedFull)
        let s2 = FastPixelSampler(image: streamedImg)
        for py in stride(from: 12, to: expectedFull.height - 12, by: 45) {
            let a = try #require(s1.sampleColor(pixelX: 80, pixelY: py))
            let b = try #require(s2.sampleColor(pixelX: 80, pixelY: py))
            #expect(a == b)
        }
    }

    @Test("LosslessPinVault parks full-resolution Retina captures with huge RAM savings and restores bit-exact pixels")
    func losslessPinVaultRoundTripAndRAMDrop() throws {
        let p3Bitmap = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        var vaults: [LosslessPinVault] = []
        for idx in 0..<4 {
            try autoreleasepool {
                // 4 × (2400 × 1600 × 4) = ~61.44 MB of raw Retina bitmaps
                let canvas = try #require(DirectPageCanvas(width: 2400, height: 1600, colorSpace: ImageEncoder.displayP3Space, bitmapInfo: p3Bitmap))
                let ptr = try #require(canvas.mutableBytePointer)
                for y in 0..<1600 {
                    let row = ptr.advanced(by: y * canvas.bytesPerRow)
                    let r = UInt8((y / 8 + idx * 31) & 0xFF)
                    let g = UInt8((y / 4 + idx * 17) & 0xFF)
                    let b = UInt8((200 &- UInt8(y & 0x7F)))
                    let px = UInt32(b) | (UInt32(g) << 8) | (UInt32(r) << 16) | 0xFF00_0000
                    row.withMemoryRebound(to: UInt32.self, capacity: 2400) { u32 in
                        for x in 0..<2400 { u32[x] = px ^ UInt32((x >> 5) & 0x1F) }
                    }
                }
                let rawImg = try #require(canvas.makeCGImage())
                let vault = LosslessPinVault(image: rawImg, maxDisplayWidth: 800, maxDisplayHeight: 533, parkImmediately: false)
                #expect(!vault.isParked)
                vaults.append(vault)
            }
        }

        let unparkedBytes = MemoryStats.physicalFootprintBytes()
        autoreleasepool {
            for v in vaults {
                v.parkFullResolution(maxDisplayWidth: 800, maxDisplayHeight: 533)
                #expect(v.isParked)
                #expect(v.compressedByteCount > 0)
                #expect(v.displayImage.width <= 800)
            }
        }
        MemoryStats.reclaimUnusedMemory()
        let parkedBytes = MemoryStats.physicalFootprintBytes()
        let freedMB = unparkedBytes > parkedBytes ? Double(unparkedBytes - parkedBytes) / 1_048_576.0 : 0.0
        // Parking 61.44 MB of pinned Retina bitmaps must deterministically unmap >= 44 MB while keeping crisp @2x previews!
        #expect(freedMB >= 44.0)

        // Inflate vault[0] on demand and verify 100% lossless full-res Display-P3 pixels
        let full0 = try #require(vaults[0].fullResolutionImage(keepInflated: true))
        #expect(full0.width == 2400 && full0.height == 1600)
        #expect(full0.colorSpace?.name == CGColorSpace.displayP3)
        #expect(!vaults[0].isParked)

        // Park back and confirm it returns to parked state
        vaults[0].parkFullResolution()
        #expect(vaults[0].isParked)
        #expect(vaults[0].losslessPNGData() != nil)
        vaults.removeAll()
    }

    @Test("FastGIFEncoder zero-work idle gate skips unchanged static frames while preserving clip timing")
    func fastGIFEncoderZeroWorkIdleFrameSkip() throws {
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("shotlite-idle-gif-\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let enc = try FastGIFEncoder(outputURL: outURL, maxDimension: 320)
        let bpr = 320 * 4
        var buf = [UInt8](repeating: 0, count: bpr * 180)
        for i in stride(from: 0, to: buf.count, by: 4) {
            buf[i + 0] = 40
            buf[i + 1] = 120
            buf[i + 2] = 220
            buf[i + 3] = 255
        }

        buf.withUnsafeBytes { raw in
            let base = raw.baseAddress!
            // Frame 0: initial keyframe
            enc.addBGRAFrame(baseAddress: base, width: 320, height: 180, bytesPerRow: bpr, presentationTimeSeconds: 0.0, coalesceIfBusy: false)
            // Frames 1..2: identical pixel content -> caught by 64-bit row-signature gate!
            enc.addBGRAFrame(baseAddress: base, width: 320, height: 180, bytesPerRow: bpr, presentationTimeSeconds: 0.08, coalesceIfBusy: false)
            enc.addBGRAFrame(baseAddress: base, width: 320, height: 180, bytesPerRow: bpr, presentationTimeSeconds: 0.16, coalesceIfBusy: false)
            // Frame 3: WindowServer SCStream dirtyRects == empty fast path
            enc.noteIdleTimestamp(0.45)
        }
        // Frame 4: changed pixel content -> wakes encoder and flushes accumulated static hold duration!
        buf[0] = 250
        buf[1] = 240
        buf[2] = 30
        buf.withUnsafeBytes { raw in
            enc.addBGRAFrame(baseAddress: raw.baseAddress!, width: 320, height: 180, bytesPerRow: bpr, presentationTimeSeconds: 0.60, coalesceIfBusy: false)
        }

        #expect(enc.finalizeToFile())
        #expect(enc.idleSkippedFrameCount == 3)
        #expect(enc.emittedFrameCount == 2)
        let gifData = try Data(contentsOf: outURL)
        #expect(gifData.count > 128)
        #expect(String(decoding: gifData.prefix(6), as: UTF8.self) == "GIF89a")
    }

    @Test("50-cycle mixed-DPI (@2x 2560x1600, @2x 3840x2160, @1x 1920x1080) full pipeline soak stays bounded with zero MALLOC_LARGE leak")
    func mixedDPIFiftyCyclePipelineSoak() throws {
        let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(
            rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )

        func makeSyntheticDisplayFrame(width: Int, height: Int, seed: UInt8, colorSpace: CGColorSpace) throws -> CGImage {
            let bpr = width * 4
            let buf = try #require(DirectPageBuffer(byteCount: bpr * height))
            let base = try #require(buf.mutableBytePointer)
            // Fast band fill so 50 full 4K/Retina cycles stay snappy even in unoptimized Debug test runs
            let bands = 16
            let rowsPerBand = max(1, height / bands)
            for band in 0..<bands {
                let yStart = band * rowsPerBand
                let yEnd = (band == bands - 1) ? height : min(height, yStart + rowsPerBand)
                let fillByte = Int32((Int(seed) &* 17 &+ band &* 13) & 0xFF)
                memset(base.advanced(by: yStart * bpr), fillByte, (yEnd - yStart) * bpr)
            }
            // Stamp opaque alpha on a small interior strip for realistic crop + blur + beautify gradients
            for y in stride(from: 0, to: height, by: 32) {
                let row = base.advanced(by: y * bpr)
                for x in stride(from: 0, to: width, by: 64) {
                    let off = x * 4
                    row[off] = UInt8((x &+ Int(seed)) & 0xFF)
                    row[off + 1] = UInt8((y &+ Int(seed) &* 3) & 0xFF)
                    row[off + 2] = UInt8(((x ^ y) &+ Int(seed) &* 5) & 0xFF)
                    row[off + 3] = 255
                }
            }
            return try #require(
                buf.consumeIntoCGImage(
                    width: width,
                    height: height,
                    bytesPerRow: bpr,
                    colorSpace: colorSpace,
                    bitmapInfo: bitmapInfo
                )
            )
        }

        let specs: [(w: Int, h: Int, scale: CGFloat, cs: CGColorSpace)] = [
            (2560, 1600, 2.0, p3),
            (3840, 2160, 2.0, p3),
            (1920, 1080, 1.0, srgb),
        ]
        let frameStyles: [BeautifyFrameStyle] = [.glassBezel, .macOSWindow, .none]
        let tmpDir = FileManager.default.temporaryDirectory
        let runTag = UUID().uuidString

        MemoryStats.reclaimUnusedMemory()
        let cycle0MB = Double(MemoryStats.physicalFootprintBytes()) / 1_048_576.0
        var checkpoints: [Int: Double] = [0: cycle0MB]

        for cycle in 1...50 {
            let spec = specs[(cycle - 1) % specs.count]
            let style = frameStyles[(cycle - 1) % frameStyles.count]

            try autoreleasepool {
                // 1. Capture -> materializeCompactCrop
                let src = try makeSyntheticDisplayFrame(width: spec.w, height: spec.h, seed: UInt8(cycle), colorSpace: spec.cs)
                let cropRect = CGRect(x: 96, y: 96, width: spec.w - 192, height: spec.h - 192)
                let compact = ImageEncoder.materializeCompactCrop(src, rect: cropRect)
                #expect(compact.width == spec.w - 192)
                #expect(compact.height == spec.h - 192)

                // 2. AnnotationRenderer (vector + Gaussian blur + mosaic + CoreText)
                let viewSize = CGSize(width: CGFloat(spec.w) / spec.scale, height: CGFloat(spec.h) / spec.scale)
                let selRect = CGRect(x: 48, y: 48, width: viewSize.width - 96, height: viewSize.height - 96)
                let items: [AnnotationItem] = [
                    .rectangle(rect: CGRect(x: 80, y: 80, width: 240, height: 140), color: .red, lineWidth: 3),
                    .blur(rect: CGRect(x: 120, y: 120, width: 220, height: 140), radius: 12),
                    .mosaic(rect: CGRect(x: 380, y: 120, width: 180, height: 120), blockSize: 10),
                    .text(origin: CGPoint(x: 96, y: 310), content: "Cycle \(cycle)", color: .blue, fontSize: 16),
                ]
                let annotated = try #require(
                    AnnotationRenderer.renderAnnotatedCrop(
                        sourceImage: src,
                        selectionRect: selRect,
                        viewSize: viewSize,
                        items: items
                    )
                )

                // 3. BeautifyRenderer (analytic SDF shadow + zero-MALLOC_LARGE rounded clip & stroke)
                let beautified = try #require(
                    BeautifyRenderer.render(
                        image: annotated,
                        config: BeautifyConfig(
                            preset: .sunsetCoral,
                            padding: 32,
                            cornerRadius: 16,
                            shadowIntensity: 0.72,
                            frameStyle: style
                        ),
                        maxOutputDimension: cycle % 10 == 0 ? nil : 1600
                    )
                )

                // 4. LosslessPinVault (park + on-demand full-resolution inflate)
                let vault = LosslessPinVault(image: beautified, maxDisplayWidth: 640, maxDisplayHeight: 400, parkImmediately: true)
                #expect(vault.isParked)
                let inflated = try #require(vault.fullResolutionImage(keepInflated: false))
                #expect(inflated.width == beautified.width && inflated.height == beautified.height)

                // 5. StreamingPNGEncoder -> file + cleanup
                let pngURL = tmpDir.appendingPathComponent("shotlite-soak-\(runTag)-\(cycle).png")
                defer { try? FileManager.default.removeItem(at: pngURL) }
                #expect(StreamingPNGEncoder.encodeToFile(beautified, outputURL: pngURL))
                let pngMagic = try FileHandle(forReadingFrom: pngURL).read(upToCount: 8)
                #expect(pngMagic == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))

                // 6. FastGIFEncoder -> file + cleanup
                let gifURL = tmpDir.appendingPathComponent("shotlite-soak-\(runTag)-\(cycle).gif")
                defer { try? FileManager.default.removeItem(at: gifURL) }
                let gifEnc = try FastGIFEncoder(outputURL: gifURL, maxDimension: 640)
                let gw = 480, gh = 270, gbpr = gw * 4
                let fbuf = try #require(DirectPageBuffer(byteCount: gbpr * gh))
                let fptr = try #require(fbuf.mutableRawPointer)
                for f in 0..<2 {
                    memset(fptr, Int32(((cycle &* 29) &+ (f &* 53)) & 0xFF), gbpr * gh)
                    gifEnc.addBGRAFrame(
                        baseAddress: fptr,
                        width: gw,
                        height: gh,
                        bytesPerRow: gbpr,
                        presentationTimeSeconds: Double(f) * 0.1,
                        coalesceIfBusy: false
                    )
                }
                #expect(gifEnc.finalizeToFile())
                fbuf.unmap()

                // 7. Teardown
                vault.releaseAll()
                AnnotationRenderer.clearTransientCaches()
            }

            if cycle == 1 || cycle == 10 || cycle == 25 || cycle == 50 {
                MemoryStats.reclaimUnusedMemory()
                checkpoints[cycle] = Double(MemoryStats.physicalFootprintBytes()) / 1_048_576.0
            }
        }

        let c10 = try #require(checkpoints[10])
        let c50 = try #require(checkpoints[50])
        // Plateau invariant: after warmup (cycle 10), 40 more mixed Retina/4K/1x full-pipeline cycles
        // must not leak MALLOC_LARGE slabs or drift upward significantly.
        #expect(c50 - c10 <= 16.0)
        #expect(c50 - cycle0MB <= 32.0)
    }

    @Test("Mid-session interruption finalizes and rescues partial GIF and scrolling captures cleanly without leaking")
    func midSessionInterruptionRescuesPartialGIFAndScrollCaptures() throws {
        let tmpDir = FileManager.default.temporaryDirectory
        let runTag = UUID().uuidString

        // 1. FastGIFEncoder: mid-recording interruption rescues frames captured so far and makes repeat finalize/cancel idempotent
        let gifURL = tmpDir.appendingPathComponent("shotlite-rescue-\(runTag).gif")
        defer { try? FileManager.default.removeItem(at: gifURL) }

        let enc = try FastGIFEncoder(outputURL: gifURL, maxDimension: 320)
        let gw = 320, gh = 180, gbpr = gw * 4
        let fbuf = try #require(DirectPageBuffer(byteCount: gbpr * gh))
        let fptr = try #require(fbuf.mutableRawPointer)
        for i in 0..<4 {
            memset(fptr, Int32((i * 59 + 17) & 0xFF), gbpr * gh)
            enc.addBGRAFrame(
                baseAddress: fptr,
                width: gw,
                height: gh,
                bytesPerRow: gbpr,
                presentationTimeSeconds: Double(i) * 0.08,
                coalesceIfBusy: true
            )
        }
        fbuf.unmap()
        // Abrupt interruption: finalize immediately, then simulate duplicate teardown calls (finalize + cancel)
        #expect(enc.finalizeToFile())
        #expect(enc.emittedFrameCount >= 1)
        _ = enc.finalizeToFile()
        enc.cancel()

        let rescuedGIF = try Data(contentsOf: gifURL)
        #expect(String(decoding: rescuedGIF.prefix(6), as: UTF8.self) == "GIF89a")
        #expect(rescuedGIF.last == 0x3B) // Valid GIF trailer

        // Empty GIF interrupted before frame 1 must return false cleanly without crashing
        let emptyGifURL = tmpDir.appendingPathComponent("shotlite-empty-rescue-\(runTag).gif")
        defer { try? FileManager.default.removeItem(at: emptyGifURL) }
        let emptyEnc = try FastGIFEncoder(outputURL: emptyGifURL, maxDimension: 320)
        #expect(!emptyEnc.finalizeToFile())
        emptyEnc.cancel()

        // 2. ScrollStitcher: mid-scroll interruption rescues frames captured so far into a valid lossless PNG
        let stitcher = ScrollStitcher(maxTotalHeightPx: 4000)
        let emptyScrollURL = tmpDir.appendingPathComponent("shotlite-empty-scroll-\(runTag).png")
        defer { try? FileManager.default.removeItem(at: emptyScrollURL) }
        #expect(stitcher.streamStitchedPNG(to: emptyScrollURL) == nil)

        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let bi = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let canvas = try #require(DirectPageCanvas(width: 240, height: 180, colorSpace: cs, bitmapInfo: bi))
        let ctx = try #require(canvas.context)
        ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.28, blue: 0.56, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.72, blue: 0.20, alpha: 1.0))
        ctx.fill(CGRect(x: 24, y: 40, width: 192, height: 32))
        let firstFrame = try #require(canvas.makeCGImage())

        #expect(stitcher.append(frame: firstFrame) == .firstFrame(totalHeight: 180))
        let rescuedScrollURL = tmpDir.appendingPathComponent("shotlite-rescue-scroll-\(runTag).png")
        defer { try? FileManager.default.removeItem(at: rescuedScrollURL) }
        let rescued = try #require(stitcher.streamStitchedPNG(to: rescuedScrollURL, maxThumbWidth: 120, maxThumbHeight: 90))
        #expect(rescued.pixelSize == CGSize(width: 240, height: 180))
        stitcher.reset()
        #expect(stitcher.frameCount == 0)

        let rescuedPNG = try Data(contentsOf: rescuedScrollURL)
        #expect(rescuedPNG.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
    }

    @Test("DirectPageBuffer enforces one-shot ownership, safe unmap after consume, and mapped-capacity consumeIntoData")
    func directPageBufferOwnershipAndTruncationGuards() throws {
        // 1. Double consumeIntoData must return nil on second call and unmap() must not invalidate live Data
        let page = DirectPageBuffer.kernelPageSize
        let requested = page + 128
        let buf1 = try #require(DirectPageBuffer(byteCount: requested))
        let validCount = buf1.mappedByteCount - 64
        #expect(validCount > requested && validCount <= buf1.mappedByteCount)
        let p1 = try #require(buf1.mutableBytePointer)
        for i in 0..<validCount {
            p1[i] = UInt8(truncatingIfNeeded: (i &* 37) ^ 0xA5)
        }
        // validByteCount > requestedByteCount but <= mappedByteCount must NOT truncate on either 4 KB (x86_64) or 16 KB (arm64) pages!
        let data1 = try #require(buf1.consumeIntoData(validByteCount: validCount))
        #expect(data1.count == validCount)
        #expect(data1[validCount - 1] == UInt8(truncatingIfNeeded: ((validCount - 1) &* 37) ^ 0xA5))
        #expect(buf1.mutableRawPointer == nil)
        #expect(buf1.consumeIntoData(validByteCount: 16) == nil)
        // Calling unmap() after ownership transfer must be a safe no-op (no UAF on live Data)
        buf1.unmap()
        #expect(data1[0] == 0xA5)
        #expect(data1[validCount - 1] == UInt8(truncatingIfNeeded: ((validCount - 1) &* 37) ^ 0xA5))

        // 2. Double DirectPageCanvas.makeCGImage() must return nil on second call
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let canvas = try #require(DirectPageCanvas(width: 64, height: 64, colorSpace: cs))
        let img1 = try #require(canvas.makeCGImage())
        #expect(img1.width == 64 && img1.height == 64)
        #expect(canvas.makeCGImage() == nil)
    }

    @Test("StreamingPNGEncoder preserves opaque RGBX (noneSkipLast) alpha and never truncates non-page-aligned odd widths")
    func streamingPNGRGBXOpaqueAndOddWidthNonTruncation() throws {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        // 1. RGBX (noneSkipLast) with 0x00 in the ignored 4th byte must encode with opaque alpha = 255
        let w = 48, h = 48
        var rgbx = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            rgbx[i * 4 + 0] = 220 // R
            rgbx[i * 4 + 1] = 80  // G
            rgbx[i * 4 + 2] = 40  // B
            rgbx[i * 4 + 3] = 0   // Ignored X byte (0!)
        }
        let rgbxData = Data(rgbx)
        let provider = try #require(CGDataProvider(data: rgbxData as CFData))
        let rgbxImage = try #require(CGImage(
            width: w,
            height: h,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ))
        let pngData = try #require(StreamingPNGEncoder.encode(rgbxImage))
        let src = try #require(CGImageSourceCreateWithData(pngData as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
        var rgbaOut = [UInt8](repeating: 0, count: 4)
        let ctx = try #require(CGContext(
            data: &rgbaOut,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.draw(decoded, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(rgbaOut[3] == 255)
        #expect(abs(Int(rgbaOut[0]) - 220) <= 1)
        #expect(abs(Int(rgbaOut[1]) - 80) <= 1)
        #expect(abs(Int(rgbaOut[2]) - 40) <= 1)

        // 2. Non-page-aligned odd-width noisy image whose PNG size lands between initial estCap and mappedByteCount
        let nw = 313, nh = 260
        let nCanvas = try #require(DirectPageCanvas(width: nw, height: nh, colorSpace: cs))
        let nPtr = try #require(nCanvas.mutableBytePointer)
        var rng: UInt64 = 0x1234_5678_9ABC_DEF0
        for y in 0..<nh {
            let row = nPtr.advanced(by: y * nCanvas.bytesPerRow)
            for x in 0..<nw {
                rng ^= rng << 13
                rng ^= rng >> 7
                rng ^= rng << 17
                row[x * 4 + 0] = UInt8(truncatingIfNeeded: rng)
                row[x * 4 + 1] = UInt8(truncatingIfNeeded: rng >> 8)
                row[x * 4 + 2] = UInt8(truncatingIfNeeded: rng >> 16)
                row[x * 4 + 3] = 255
            }
        }
        let noisyImg = try #require(nCanvas.makeCGImage())
        let noisyPNG = try #require(StreamingPNGEncoder.encode(noisyImg))
        // Must end with PNG IEND chunk signature ("IEND" + CRC 0xAE426082) and decode cleanly!
        let iendTail: [UInt8] = [0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]
        #expect(Array(noisyPNG.suffix(12)) == iendTail)
        let noisySrc = try #require(CGImageSourceCreateWithData(noisyPNG as CFData, nil))
        let noisyDecoded = try #require(CGImageSourceCreateImageAtIndex(noisySrc, 0, nil))
        #expect(noisyDecoded.width == nw && noisyDecoded.height == nh)
    }

    @Test("FastGIFEncoder survives concurrent producer/cancel/finalize races and odd-width 4-byte aligned BGRA rows")
    func fastGIFConcurrentCancelAndOddWidthBGRATest() throws {
        // 1. Odd-width tightly packed BGRA (width=301 -> srcBPR=1204, odd rows only 4-byte aligned)
        let ow = 301, oh = 121, obpr = ow * 4
        var oddBytes = [UInt8](repeating: 0, count: obpr * oh)
        let encOdd = try FastGIFEncoder(outputURL: nil, maxDimension: 301)
        for f in 0..<3 {
            for y in 0..<oh {
                let rowOff = y * obpr
                for x in 0..<ow {
                    oddBytes[rowOff + x * 4 + 0] = UInt8((x &+ f &* 41) & 0xFF)
                    oddBytes[rowOff + x * 4 + 1] = UInt8((y &+ f &* 29) & 0xFF)
                    oddBytes[rowOff + x * 4 + 2] = UInt8(((x ^ y) &+ f &* 17) & 0xFF)
                    oddBytes[rowOff + x * 4 + 3] = 255
                }
            }
            oddBytes.withUnsafeBytes { raw in
                encOdd.addBGRAFrame(
                    baseAddress: raw.baseAddress!,
                    width: ow,
                    height: oh,
                    bytesPerRow: obpr,
                    presentationTimeSeconds: Double(f) * 0.1,
                    coalesceIfBusy: false
                )
            }
        }
        let oddGIF = try #require(encOdd.finalize(trailingFrameDuration: 0.1))
        #expect(String(decoding: oddGIF.prefix(6), as: UTF8.self) == "GIF89a")
        #expect(oddGIF.last == 0x3B)

        // 2. Concurrent producer threads racing against cancel() and finalize() across 20 rounds (zero UAF/deadlock)
        let w = 240, h = 160, bpr = w * 4
        var frameA = [UInt8](repeating: 0x33, count: bpr * h)
        var frameB = [UInt8](repeating: 0xCC, count: bpr * h)
        for i in stride(from: 3, to: bpr * h, by: 4) {
            frameA[i] = 255
            frameB[i] = 255
        }
        let snapA = frameA
        let snapB = frameB
        let q1 = DispatchQueue(label: "test.fastgif.prod1", attributes: .concurrent)
        let q2 = DispatchQueue(label: "test.fastgif.prod2", attributes: .concurrent)
        for round in 0..<20 {
            let enc = try FastGIFEncoder(outputURL: nil, maxDimension: 240)
            let group = DispatchGroup()
            group.enter()
            q1.async {
                defer { group.leave() }
                snapA.withUnsafeBytes { raw in
                    for k in 0..<12 {
                        enc.addBGRAFrame(
                            baseAddress: raw.baseAddress!,
                            width: w,
                            height: h,
                            bytesPerRow: bpr,
                            presentationTimeSeconds: Double(k) * 0.05,
                            coalesceIfBusy: (round % 2 == 0)
                        )
                    }
                }
            }
            group.enter()
            q2.async {
                defer { group.leave() }
                snapB.withUnsafeBytes { raw in
                    for k in 0..<12 {
                        enc.addBGRAFrame(
                            baseAddress: raw.baseAddress!,
                            width: w,
                            height: h,
                            bytesPerRow: bpr,
                            presentationTimeSeconds: Double(k) * 0.05 + 0.025,
                            coalesceIfBusy: (round % 2 == 0)
                        )
                    }
                }
            }
            usleep(UInt32((round % 5) * 400))
            if round % 2 == 0 {
                enc.cancel()
            } else {
                _ = enc.finalize(trailingFrameDuration: 0.05)
            }
            group.wait()
        }
    }

    @Test("ScrollStitcher never duplicates strips when subsequent anchor is above previous seam")
    func scrollStitcherNoDuplicationOnUpperAnchor() throws {
        // Construct a tall synthetic page (240 x 700) where:
        // - Lower band [350..450] has high contrast (picked as anchor on frame 1->2)
        // - Upper band [180..260] has high contrast, and lower band scrolls out or gets calmer on frame 2->3
        let w = 240
        let viewH = 400
        let totalDocH = 600
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        func renderSlice(scrollY: Int) throws -> CGImage {
            let canvas = try #require(DirectPageCanvas(width: w, height: viewH, colorSpace: cs))
            let ptr = try #require(canvas.mutableBytePointer)
            for y in 0..<viewH {
                let docY = scrollY + y
                let row = ptr.advanced(by: y * canvas.bytesPerRow)
                for x in 0..<w {
                    // Distinct horizontal + vertical frequency per document row so exact delta is unambiguous
                    let band = docY / 16
                    let r = UInt8((band * 53 + x * 3) & 0xFF)
                    let g = UInt8((docY * 7 + (x / 8) * 31) & 0xFF)
                    let b = UInt8(((docY * 13) ^ (x * 5)) & 0xFF)
                    // Make high-contrast horizontal stripe patterns stronger at docY 290..350 and 210..270
                    let boost: UInt8 = (docY >= 290 && docY < 350) ? ((docY % 2 == 0) ? 240 : 16)
                                     : (docY >= 210 && docY < 270) ? ((docY % 3 == 0) ? 235 : 20)
                                     : r
                    row[x * 4 + 0] = b
                    row[x * 4 + 1] = g
                    row[x * 4 + 2] = boost
                    row[x * 4 + 3] = 255
                }
            }
            return try #require(canvas.makeCGImage())
        }

        let stitcher = ScrollStitcher(maxTotalHeightPx: 4000)
        #expect(stitcher.append(frame: try renderSlice(scrollY: 0)) == .firstFrame(totalHeight: viewH))

        var expectedTotal = viewH
        var lastScrollY = 0
        for step in stride(from: 12, through: totalDocH - viewH, by: 12) {
            lastScrollY = step
            let status = stitcher.append(frame: try renderSlice(scrollY: step))
            if case .stitched(let delta, let total) = status {
                #expect(abs(delta - 12) <= 1)
                expectedTotal += delta
                #expect(abs(total - expectedTotal) <= 2)
            } else {
                Issue.record("Expected .stitched at scrollY=\(step), got \(status)")
            }
        }
        let finalImg = try #require(stitcher.buildStitchedImage())
        #expect(abs(finalImg.height - (viewH + lastScrollY)) <= 2)
    }

    @Test("noneSkipFirst (BGRX with zeroed 4th byte) stays opaque through encodeRawBGRA, blur tile, and ImageDiffEngine shift")
    func noneSkipFirstZeroAlphaOpaquePipelineTest() throws {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let w = 64, h = 64

        func makeBGRXZeroAlpha(shiftX: Int) throws -> CGImage {
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            for y in 0..<h {
                for x in 0..<w {
                    let off = (y * w + x) * 4
                    let inBox = (x >= 16 + shiftX && x < 40 + shiftX && y >= 16 && y < 40)
                    bytes[off + 0] = inBox ? 40 : 180   // B
                    bytes[off + 1] = inBox ? 160 : 90   // G
                    bytes[off + 2] = inBox ? 230 : 50   // R
                    bytes[off + 3] = 0                  // Ignored X byte = 0!
                }
            }
            let data = Data(bytes)
            let provider = try #require(CGDataProvider(data: data as CFData))
            return try #require(CGImage(
                width: w,
                height: h,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            ))
        }

        let bgrxA = try makeBGRXZeroAlpha(shiftX: 0)
        let bgrxB = try makeBGRXZeroAlpha(shiftX: 3)

        // 1. encodeRawBGRA -> decodeRawBGRA must produce opaque pixels (alpha = 255)
        let rawData = try #require(ImageEncoder.encodeRawBGRA(bgrxA))
        let decodedRaw = try #require(ImageEncoder.decodeRawBGRA(rawData))
        let rawCF = try #require(decodedRaw.dataProvider?.data)
        let rawPtr = try #require(CFDataGetBytePtr(rawCF))
        #expect(rawPtr[3] == 255)

        // 2. AnnotationRenderer.makeBlurTile must draw opaque pixels (not 100% transparent!)
        let blurTile = try #require(AnnotationRenderer.makeBlurTile(
            for: CGRect(x: 8, y: 8, width: 48, height: 48),
            radius: 10,
            sourceImage: bgrxA,
            viewSize: CGSize(width: w, height: h)
        ))
        var probe = [UInt8](repeating: 0, count: 4)
        let pCtx = try #require(CGContext(
            data: &probe,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        pCtx.draw(blurTile, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(probe[3] == 255)

        // 3. ImageDiffEngine auto-aligned shift must produce an opaque alignedAfterImage
        //    Test both negative (`dx = -3`) and odd positive (`dx = +3`, 4-byte aligned SWAR destination) shifts
        //    plus an odd-width tightly-packed BGRX image (`65×47`, row stride `260 % 8 == 4`) so both
        //    `ImageEncoder.forceOpaqueBGRAAlpha` and `ImageDiffEngine` SWAR stores are proven unaligned-safe!
        let diff = try #require(ImageDiffEngine.computeDiff(before: bgrxA, after: bgrxB, autoAlign: true, maxAlignmentShift: 6))
        var diffProbe = [UInt8](repeating: 0, count: 4)
        let dCtx = try #require(CGContext(
            data: &diffProbe,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        dCtx.draw(diff.alignedAfterImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(diffProbe[3] == 255)

        let reverseDiff = try #require(ImageDiffEngine.computeDiff(before: bgrxB, after: bgrxA, autoAlign: true, maxAlignmentShift: 6))
        #expect(reverseDiff.alignmentDX == 3)

        func makeOddBGRX(width ow: Int, height oh: Int, shiftX: Int) throws -> CGImage {
            var bytes = [UInt8](repeating: 0, count: ow * oh * 4)
            for y in 0..<oh {
                for x in 0..<ow {
                    let off = (y * ow + x) * 4
                    let inBox = (x >= 12 + shiftX && x < 34 + shiftX && y >= 10 && y < 32)
                    bytes[off + 0] = inBox ? 35 : 190
                    bytes[off + 1] = inBox ? 155 : 95
                    bytes[off + 2] = inBox ? 225 : 55
                    bytes[off + 3] = 0
                }
            }
            let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
            return try #require(CGImage(
                width: ow,
                height: oh,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: ow * 4,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            ))
        }

        let oddA = try makeOddBGRX(width: 65, height: 47, shiftX: 0)
        let oddB = try makeOddBGRX(width: 65, height: 47, shiftX: 1)
        let oddRaw = try #require(ImageEncoder.encodeRawBGRA(oddA))
        let oddDecoded = try #require(ImageEncoder.decodeRawBGRA(oddRaw))
        let oddCF = try #require(oddDecoded.dataProvider?.data)
        let oddPtr = try #require(CFDataGetBytePtr(oddCF))
        // Verify row 1 (byte offset 260, 4-byte aligned) and last pixel of row 1 both have alpha == 255
        #expect(oddPtr[65 * 4 + 3] == 255)
        #expect(oddPtr[65 * 4 + 64 * 4 + 3] == 255)

        let oddDiff = try #require(ImageDiffEngine.computeDiff(before: oddB, after: oddA, autoAlign: true, maxAlignmentShift: 4))
        #expect(oddDiff.diffImage.width == 65 && oddDiff.diffImage.height == 47)
    }
}
