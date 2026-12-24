import CoreGraphics
import Foundation
import Testing
@testable import ShotLiteCore

@Suite("ShotLiteCore Tests")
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
}
