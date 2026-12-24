import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore

/// Manages the ephemeral 1-Click "Beautify Studio" window and guarantees 0 KB idle RAM after closing.
@MainActor
final class BeautifyStudioManager {
    static let shared = BeautifyStudioManager()

    struct Callbacks {
        let onCopy: (CGImage, NSScreen) -> Void
        let onQuickSave: (CGImage, NSScreen) -> Void
        let onSaveAs: (CGImage, NSScreen) -> Void
        let onPin: (CGImage, CGSize, NSScreen) -> Void
    }

    private var activeController: BeautifyStudioWindowController?

    private init() {}

    func present(image: CGImage, on screen: NSScreen, callbacks: Callbacks) {
        closeIfOpen()
        let controller = BeautifyStudioWindowController(
            sourceImage: image,
            screen: screen,
            callbacks: callbacks
        ) { [weak self] closed in
            if self?.activeController === closed {
                self?.activeController = nil
            }
        }
        activeController = controller
        controller.show()
    }

    func closeIfOpen() {
        activeController?.closeAndRelease()
        activeController = nil
    }
}

// MARK: - Swatch Tile Control (8 Curated Mesh / Aurora Presets)

@MainActor
private final class PresetSwatchTile: NSView {
    let preset: BeautifyPreset
    var onSelect: ((BeautifyPreset) -> Void)?

    var isSelected: Bool = false {
        didSet {
            if oldValue != isSelected { updateVisuals(animated: true) }
        }
    }

    private let previewLayer = CALayer()
    private let titleLabel: NSTextField
    private let checkBadge = NSImageView()
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingDown = false

    init(preset: BeautifyPreset, swatchImage: CGImage?, onSelect: @escaping (BeautifyPreset) -> Void) {
        self.preset = preset
        self.titleLabel = NSTextField(labelWithString: preset.displayName)
        self.onSelect = onSelect
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = false
        translatesAutoresizingMaskIntoConstraints = false

        previewLayer.cornerRadius = 9
        previewLayer.masksToBounds = true
        previewLayer.contents = swatchImage
        previewLayer.contentsGravity = .resizeAspectFill
        previewLayer.borderWidth = 1.0
        previewLayer.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
        layer?.addSublayer(previewLayer)

        titleLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        titleLabel.textColor = preset.staticPalette.isLightSurface
            ? NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 0.92)
            : NSColor.white.withAlphaComponent(0.95)
        titleLabel.alignment = .center
        titleLabel.shadow = {
            let s = NSShadow()
            s.shadowColor = preset.staticPalette.isLightSurface
                ? NSColor.white.withAlphaComponent(0.6)
                : NSColor.black.withAlphaComponent(0.65)
            s.shadowBlurRadius = 3
            s.shadowOffset = NSSize(width: 0, height: -1)
            return s
        }()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        if let sym = NSImage(systemSymbolName: preset == .adaptive ? "wand.and.stars" : "checkmark.circle.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .bold)
            checkBadge.image = sym.withSymbolConfiguration(cfg)
        }
        checkBadge.contentTintColor = preset.staticPalette.isLightSurface
            ? NSColor(srgbRed: 0.08, green: 0.42, blue: 0.96, alpha: 1.0)
            : .white
        checkBadge.translatesAutoresizingMaskIntoConstraints = false
        checkBadge.isHidden = (preset != .adaptive)

        addSubview(titleLabel)
        addSubview(checkBadge)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            checkBadge.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            checkBadge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            checkBadge.widthAnchor.constraint(equalToConstant: 13),
            checkBadge.heightAnchor.constraint(equalToConstant: 13),
        ])

        updateVisuals(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateVisuals(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if !trackingDown { isPressed = false }
        updateVisuals(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        trackingDown = true
        isPressed = true
        updateVisuals(animated: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard trackingDown else { return }
        trackingDown = false
        let pt = convert(event.locationInWindow, from: nil)
        let shouldFire = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        isPressed = false
        isHovered = bounds.contains(pt)
        updateVisuals(animated: true)
        if shouldFire {
            Motion.animateSpringBounce(layer, bounds: bounds, peakScale: 1.07)
            onSelect?(preset)
        }
    }

    private func updateVisuals(animated: Bool) {
        let scale: CGFloat = isPressed ? 0.93 : (isHovered ? 1.04 : 1.0)
        let transform = (scale == 1.0)
            ? CATransform3DIdentity
            : Motion.centeredScaleTransform(scale, in: bounds)

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.14 : 0.0)
        CATransaction.setAnimationTimingFunction(isHovered ? Motion.elasticOut : Motion.snappyOut)
        layer?.transform = transform
        previewLayer.borderWidth = isSelected ? 2.2 : (isHovered ? 1.4 : 0.9)
        previewLayer.borderColor = isSelected
            ? NSColor.white.cgColor
            : NSColor.white.withAlphaComponent(isHovered ? 0.65 : 0.24).cgColor
        layer?.shadowColor = isSelected
            ? NSColor(srgbRed: 0.22, green: 0.72, blue: 1.0, alpha: 1.0).cgColor
            : NSColor.black.cgColor
        layer?.shadowOpacity = isSelected ? 0.65 : (isHovered ? 0.35 : 0.18)
        layer?.shadowRadius = isSelected ? 9 : 4
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        CATransaction.commit()

        checkBadge.isHidden = !(isSelected || preset == .adaptive)
    }

    func teardown() {
        onSelect = nil
        previewLayer.contents = nil
        layer?.removeAllAnimations()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Studio Preview Canvas View (GPU-Composited Layer + Tiled Dot Grid)

@MainActor
private final class BeautifyPreviewCanvas: NSView {
    private static let dotPatternColor: CGColor = {
        let tile = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.white.withAlphaComponent(0.055).setFill()
            NSBezierPath(rect: NSRect(x: 8.25, y: 8.25, width: 1.5, height: 1.5)).fill()
            return true
        }
        return NSColor(patternImage: tile).cgColor
    }()

    private let dotGridLayer = CALayer()
    private let previewShadowLayer = CALayer()
    private let previewImageLayer = CALayer()

    var previewImage: CGImage? {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewImageLayer.contents = previewImage
            let hasImage = (previewImage != nil)
            previewShadowLayer.isHidden = !hasImage
            previewImageLayer.isHidden = !hasImage
            CATransaction.commit()
            layoutPreviewLayers()
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(srgbRed: 0.04, green: 0.05, blue: 0.08, alpha: 0.52).cgColor
        layer?.borderWidth = 0.85
        layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        let noActions: [String: CAAction] = [
            "bounds": NSNull(),
            "position": NSNull(),
            "contents": NSNull(),
            "hidden": NSNull(),
            "shadowPath": NSNull(),
        ]

        dotGridLayer.backgroundColor = Self.dotPatternColor
        dotGridLayer.actions = noActions
        layer?.addSublayer(dotGridLayer)

        previewShadowLayer.backgroundColor = NSColor.black.cgColor
        previewShadowLayer.cornerRadius = 10
        previewShadowLayer.shadowColor = NSColor.black.cgColor
        previewShadowLayer.shadowOpacity = 0.55
        previewShadowLayer.shadowRadius = 24
        previewShadowLayer.shadowOffset = CGSize(width: 0, height: -10)
        previewShadowLayer.actions = noActions
        previewShadowLayer.isHidden = true
        layer?.addSublayer(previewShadowLayer)

        previewImageLayer.cornerRadius = 10
        previewImageLayer.masksToBounds = true
        previewImageLayer.contentsGravity = .resizeAspect
        previewImageLayer.minificationFilter = .trilinear
        previewImageLayer.magnificationFilter = .linear
        previewImageLayer.borderWidth = 0.85
        previewImageLayer.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        previewImageLayer.actions = noActions
        previewImageLayer.isHidden = true
        layer?.addSublayer(previewImageLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dotGridLayer.frame = bounds
        CATransaction.commit()
        layoutPreviewLayers()
    }

    private func layoutPreviewLayers() {
        guard let image = previewImage else { return }
        let insetRect = bounds.insetBy(dx: 22, dy: 22)
        guard insetRect.width > 20, insetRect.height > 20 else { return }
        let iw = CGFloat(image.width)
        let ih = CGFloat(image.height)
        guard iw > 0, ih > 0 else { return }

        let scale = min(insetRect.width / iw, insetRect.height / ih)
        let dw = floor(iw * scale)
        let dh = floor(ih * scale)
        let drawRect = CGRect(
            x: floor(insetRect.minX + (insetRect.width - dw) * 0.5),
            y: floor(insetRect.minY + (insetRect.height - dh) * 0.5),
            width: dw,
            height: dh
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewShadowLayer.frame = drawRect
        previewShadowLayer.shadowPath = CGPath(
            roundedRect: CGRect(origin: .zero, size: drawRect.size),
            cornerWidth: 10,
            cornerHeight: 10,
            transform: nil
        )
        previewImageLayer.frame = drawRect
        CATransaction.commit()
    }
}

// MARK: - Keyboard-Aware Beautify Studio Window

@MainActor
private final class BeautifyStudioPanel: NSPanel {
    var onKeyAction: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKeyAction?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor
private final class BeautifyStudioWindowController: NSObject, NSWindowDelegate {
    private static let previewRenderQueue = DispatchQueue(
        label: "com.shotlite.beautify.preview",
        qos: .userInitiated
    )

    private var panel: BeautifyStudioPanel?
    private var sourceImage: CGImage?
    private var previewSource: CGImage?
    private var cachedAdaptivePalette: BeautifyPreset.Palette?
    private weak var screenRef: NSScreen?
    private var callbacks: BeautifyStudioManager.Callbacks?
    private var onClosed: ((BeautifyStudioWindowController) -> Void)?

    private var config: BeautifyConfig
    private var isPreviewRendering = false
    private var pendingPreviewConfig: BeautifyConfig?
    private var previewGeneration: UInt64 = 0
    private var configSaveWorkItem: DispatchWorkItem?
    private var isExporting = false

    private var previewCanvas: BeautifyPreviewCanvas?
    private var outputBadgeLabel: NSTextField?
    private var swatchTiles: [PresetSwatchTile] = []
    private var frameSegmented: NSSegmentedControl?
    private var aspectSegmented: NSSegmentedControl?

    private var paddingSlider: NSSlider?
    private var paddingValueLabel: NSTextField?
    private var radiusSlider: NSSlider?
    private var radiusValueLabel: NSTextField?
    private var shadowSlider: NSSlider?
    private var shadowValueLabel: NSTextField?
    private var grainSlider: NSSlider?
    private var grainValueLabel: NSTextField?

    private var footerButtons: [GlassIconButton] = []
    private var copyButton: GlassPrimaryButton?

    init(
        sourceImage: CGImage,
        screen: NSScreen,
        callbacks: BeautifyStudioManager.Callbacks,
        onClosed: @escaping (BeautifyStudioWindowController) -> Void
    ) {
        self.sourceImage = sourceImage
        let downscaled = ImageEncoder.makeThumbnail(from: sourceImage, maxPixelWidth: 1100, maxPixelHeight: 1100) ?? sourceImage
        self.previewSource = downscaled
        self.cachedAdaptivePalette = BeautifyRenderer.adaptivePalette(for: downscaled)
        self.screenRef = screen
        self.callbacks = callbacks
        self.onClosed = onClosed
        self.config = Preferences.shared.beautifyConfig
        super.init()
        buildWindow(on: screen)
    }

    private func buildWindow(on screen: NSScreen) {
        let width: CGFloat = 900
        let height: CGFloat = 580
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: floor(visible.midX - width / 2),
            y: floor(visible.midY - height / 2)
        )

        let win = BeautifyStudioPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: width, height: height)),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = L10n.text(en: "ShotLite Studio — Beautify", tr: "ShotLite Stüdyo — Güzelleştir")
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.minSize = NSSize(width: 780, height: 520)
        win.level = .floating
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.isReleasedWhenClosed = false
        win.colorSpace = .sRGB
        win.depthLimit = .twentyfourBitRGB
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.onKeyAction = { [weak self] event in self?.handleKeyEvent(event) ?? false }

        let rootHost = NSView(frame: NSRect(origin: .zero, size: NSSize(width: width, height: height)))
        rootHost.wantsLayer = true
        rootHost.layer?.backgroundColor = NSColor(srgbRed: 0.082, green: 0.088, blue: 0.106, alpha: 0.93).cgColor
        rootHost.translatesAutoresizingMaskIntoConstraints = false

        let vev = NSVisualEffectView(frame: NSRect(origin: .zero, size: NSSize(width: width, height: height)))
        vev.material = .hudWindow
        vev.blendingMode = .behindWindow
        vev.state = .active
        vev.appearance = NSAppearance(named: .darkAqua)
        vev.addSubview(rootHost)
        NSLayoutConstraint.activate([
            rootHost.leadingAnchor.constraint(equalTo: vev.leadingAnchor),
            rootHost.trailingAnchor.constraint(equalTo: vev.trailingAnchor),
            rootHost.topAnchor.constraint(equalTo: vev.topAnchor),
            rootHost.bottomAnchor.constraint(equalTo: vev.bottomAnchor),
        ])
        let surface: NSView = vev

        // Top studio header strip (inside titlebar zone)
        let titleBadge = NSTextField(labelWithString: L10n.text(en: "Beautify Studio", tr: "Stüdyo Güzelleştir"))
        titleBadge.font = NSFont.systemFont(ofSize: 13.5, weight: .bold)
        titleBadge.textColor = .white
        titleBadge.translatesAutoresizingMaskIntoConstraints = false

        let outBadge = NSTextField(labelWithString: "")
        outBadge.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        outBadge.textColor = NSColor.white.withAlphaComponent(0.64)
        outBadge.translatesAutoresizingMaskIntoConstraints = false
        self.outputBadgeLabel = outBadge

        // Left: Live Preview Stage
        let canvas = BeautifyPreviewCanvas(frame: .zero)
        canvas.translatesAutoresizingMaskIntoConstraints = false
        self.previewCanvas = canvas

        // Right: Inspector Sidebar
        let sidebar = buildSidebar()
        sidebar.translatesAutoresizingMaskIntoConstraints = false

        // Bottom: Action Footer
        let footer = buildFooterBar()
        footer.translatesAutoresizingMaskIntoConstraints = false

        rootHost.addSubview(titleBadge)
        rootHost.addSubview(outBadge)
        rootHost.addSubview(canvas)
        rootHost.addSubview(sidebar)
        rootHost.addSubview(footer)

        NSLayoutConstraint.activate([
            titleBadge.topAnchor.constraint(equalTo: rootHost.topAnchor, constant: 12),
            titleBadge.leadingAnchor.constraint(equalTo: rootHost.leadingAnchor, constant: 78),

            outBadge.centerYAnchor.constraint(equalTo: titleBadge.centerYAnchor),
            outBadge.trailingAnchor.constraint(equalTo: rootHost.trailingAnchor, constant: -18),

            sidebar.topAnchor.constraint(equalTo: titleBadge.bottomAnchor, constant: 14),
            sidebar.trailingAnchor.constraint(equalTo: rootHost.trailingAnchor, constant: -16),
            sidebar.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),
            sidebar.widthAnchor.constraint(equalToConstant: 272),

            canvas.topAnchor.constraint(equalTo: titleBadge.bottomAnchor, constant: 14),
            canvas.leadingAnchor.constraint(equalTo: rootHost.leadingAnchor, constant: 16),
            canvas.trailingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: -14),
            canvas.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),

            footer.leadingAnchor.constraint(equalTo: rootHost.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: rootHost.trailingAnchor, constant: -16),
            footer.bottomAnchor.constraint(equalTo: rootHost.bottomAnchor, constant: -14),
            footer.heightAnchor.constraint(equalToConstant: 38),
        ])

        win.contentView = surface
        self.panel = win

        refreshPreview()
    }

    private func buildSidebar() -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 14
        card.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
        card.layer?.borderWidth = 0.75
        card.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        // 1. Theme Swatches (4x2 grid)
        stack.addArrangedSubview(makeSectionHeader(L10n.text(en: "Background Theme", tr: "Arka Plan Teması")))

        var row1Views: [NSView] = []
        var row2Views: [NSView] = []
        for (idx, preset) in BeautifyPreset.allCases.enumerated() {
            let swatchImg = BeautifyRenderer.renderPresetSwatch(
                preset: preset,
                sourceForAdaptive: previewSource,
                precomputedPalette: (preset == .adaptive) ? cachedAdaptivePalette : nil,
                pixelSize: 96
            )
            let tile = PresetSwatchTile(preset: preset, swatchImage: swatchImg) { [weak self] picked in
                guard let self else { return }
                self.config.preset = picked
                self.syncSwatchSelection()
                self.saveConfigAndRefresh()
            }
            tile.isSelected = (preset == config.preset)
            swatchTiles.append(tile)
            if idx < 4 { row1Views.append(tile) } else { row2Views.append(tile) }
        }

        let row1 = NSStackView(views: row1Views)
        row1.orientation = .horizontal
        row1.distribution = .fillEqually
        row1.spacing = 6
        row1.translatesAutoresizingMaskIntoConstraints = false

        let row2 = NSStackView(views: row2Views)
        row2.orientation = .horizontal
        row2.distribution = .fillEqually
        row2.spacing = 6
        row2.translatesAutoresizingMaskIntoConstraints = false

        let gridStack = NSStackView(views: [row1, row2])
        gridStack.orientation = .vertical
        gridStack.spacing = 6
        gridStack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(gridStack)

        // 2. Frame Style selector
        stack.addArrangedSubview(makeSectionHeader(L10n.text(en: "Frame Style", tr: "Çerçeve Stili")))
        let frameSeg = NSSegmentedControl(
            labels: BeautifyFrameStyle.allCases.map(\.displayName),
            trackingMode: .selectOne,
            target: self,
            action: #selector(frameStyleChanged(_:))
        )
        frameSeg.selectedSegment = BeautifyFrameStyle.allCases.firstIndex(of: config.frameStyle) ?? 1
        frameSeg.translatesAutoresizingMaskIntoConstraints = false
        self.frameSegmented = frameSeg
        stack.addArrangedSubview(frameSeg)

        // 3. Aspect Ratio selector
        stack.addArrangedSubview(makeSectionHeader(L10n.text(en: "Aspect Ratio", tr: "En-Boy Oranı")))
        let aspectSeg = NSSegmentedControl(
            labels: BeautifyAspectRatio.allCases.map(\.displayName),
            trackingMode: .selectOne,
            target: self,
            action: #selector(aspectRatioChanged(_:))
        )
        aspectSeg.selectedSegment = BeautifyAspectRatio.allCases.firstIndex(of: config.aspectRatio) ?? 0
        aspectSeg.translatesAutoresizingMaskIntoConstraints = false
        self.aspectSegmented = aspectSeg
        stack.addArrangedSubview(aspectSeg)

        // 4. Live Sliders
        let (padRow, padSlider, padVal) = makeSliderRow(
            title: L10n.text(en: "Padding", tr: "Dolgu"),
            min: 0, max: 140, value: Double(config.padding),
            action: #selector(paddingChanged(_:))
        )
        paddingSlider = padSlider
        paddingValueLabel = padVal
        stack.addArrangedSubview(padRow)

        let (radRow, radSlider, radVal) = makeSliderRow(
            title: L10n.text(en: "Corners", tr: "Köşe"),
            min: 0, max: 36, value: Double(config.cornerRadius),
            action: #selector(radiusChanged(_:))
        )
        radiusSlider = radSlider
        radiusValueLabel = radVal
        stack.addArrangedSubview(radRow)

        let (shdRow, shdSlider, shdVal) = makeSliderRow(
            title: L10n.text(en: "Shadow", tr: "Gölge"),
            min: 0, max: 100, value: Double(config.shadowIntensity * 100),
            action: #selector(shadowChanged(_:))
        )
        shadowSlider = shdSlider
        shadowValueLabel = shdVal
        stack.addArrangedSubview(shdRow)

        let (grnRow, grnSlider, grnVal) = makeSliderRow(
            title: L10n.text(en: "Grain", tr: "Doku (Grain)"),
            min: 0, max: 100, value: Double(config.grainAmount * 100),
            action: #selector(grainChanged(_:))
        )
        grainSlider = grnSlider
        grainValueLabel = grnVal
        stack.addArrangedSubview(grnRow)

        updateSliderLabels()

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),

            gridStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
            row1.widthAnchor.constraint(equalTo: gridStack.widthAnchor),
            row2.widthAnchor.constraint(equalTo: gridStack.widthAnchor),
            frameSeg.widthAnchor.constraint(equalTo: stack.widthAnchor),
            aspectSeg.widthAnchor.constraint(equalTo: stack.widthAnchor),
            padRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            radRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            shdRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            grnRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        return card
    }

    private func buildFooterBar() -> NSView {
        let resetBtn = GlassIconButton(
            symbol: "arrow.counterclockwise",
            tooltip: L10n.text(en: "Reset Studio Defaults", tr: "Varsayılan Stüdyo Ayarları"),
            size: 30,
            iconPointSize: 13,
            iconBox: 16,
            cornerRadius: 8
        ) { [weak self] in
            self?.resetToDefaults()
        }

        let hintLabel = NSTextField(labelWithString: L10n.text(
            en: "Enter: Copy · ⌘S: Save · P: Pin · Esc: Close",
            tr: "Enter: Kopyala · ⌘S: Kaydet · P: Sabitle · Esc: Kapat"
        ))
        hintLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        hintLabel.textColor = NSColor.white.withAlphaComponent(0.46)
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false

        let pinBtn = GlassIconButton(
            symbol: "pin.fill",
            tooltip: L10n.text(en: "Pin to Screen (P)", tr: "Ekrana Sabitle (P)"),
            size: 30,
            iconPointSize: 13,
            iconBox: 16,
            cornerRadius: 8
        ) { [weak self] in self?.triggerPin() }

        let saveAsBtn = GlassIconButton(
            symbol: "folder.badge.plus",
            tooltip: L10n.text(en: "Save As… (⇧⌘S)", tr: "Farklı Kaydet… (⇧⌘S)"),
            size: 30,
            iconPointSize: 13,
            iconBox: 16,
            cornerRadius: 8
        ) { [weak self] in self?.triggerSaveAs() }

        let quickSaveBtn = GlassIconButton(
            symbol: "square.and.arrow.down",
            tooltip: L10n.text(en: "Quick Save (⌘S)", tr: "Hızlı Kaydet (⌘S)"),
            size: 30,
            iconPointSize: 13,
            iconBox: 16,
            cornerRadius: 8
        ) { [weak self] in self?.triggerQuickSave() }

        let copyBtn = GlassPrimaryButton(
            title: L10n.text(en: "Copy Studio", tr: "Stüdyo Kopyala"),
            symbol: "doc.on.doc.fill",
            keycap: "↵",
            tooltip: L10n.text(en: "Copy Full Resolution to Clipboard (Enter / ⌘C)", tr: "Tam Çözünürlükte Panoya Kopyala (Enter / ⌘C)")
        ) { [weak self] in
            self?.triggerCopy()
        }

        footerButtons = [resetBtn, pinBtn, saveAsBtn, quickSaveBtn]
        copyButton = copyBtn

        let bar = NSStackView(views: [resetBtn, hintLabel, spacer, pinBtn, saveAsBtn, quickSaveBtn, GlassDivider(height: 18), copyBtn])
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.spacing = 8
        return bar
    }

    private func makeSectionHeader(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        label.textColor = NSColor.white.withAlphaComponent(0.62)
        return label
    }

    private func makeSliderRow(
        title: String,
        min: Double,
        max: Double,
        value: Double,
        action: Selector
    ) -> (NSView, NSSlider, NSTextField) {
        let nameLabel = NSTextField(labelWithString: title)
        nameLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        nameLabel.textColor = NSColor.white.withAlphaComponent(0.86)

        let valLabel = NSTextField(labelWithString: "")
        valLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        valLabel.textColor = NSColor(srgbRed: 0.36, green: 0.80, blue: 1.0, alpha: 0.96)
        valLabel.alignment = .right

        let spacer = NSView()
        let topRow = NSStackView(views: [nameLabel, spacer, valLabel])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY

        let slider = NSSlider(value: value, minValue: min, maxValue: max, target: self, action: action)
        slider.isContinuous = true
        slider.controlSize = .small

        let wrapper = NSStackView(views: [topRow, slider])
        wrapper.orientation = .vertical
        wrapper.alignment = .leading
        wrapper.spacing = 3
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topRow.widthAnchor.constraint(equalTo: wrapper.widthAnchor),
            slider.widthAnchor.constraint(equalTo: wrapper.widthAnchor),
        ])
        return (wrapper, slider, valLabel)
    }

    func show() {
        guard let panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if let rootLayer = panel.contentView?.layer, let bounds = panel.contentView?.bounds {
            Motion.animateSpringPopIn(
                rootLayer,
                bounds: bounds,
                fromYOffset: -12,
                fromScale: 0.94,
                stiffness: 340,
                damping: 22
            )
        }
    }

    private func syncSwatchSelection() {
        for tile in swatchTiles {
            tile.isSelected = (tile.preset == config.preset)
        }
    }

    private func updateSliderLabels() {
        paddingValueLabel?.stringValue = "\(Int(config.padding.rounded())) px"
        radiusValueLabel?.stringValue = "\(Int(config.cornerRadius.rounded())) px"
        shadowValueLabel?.stringValue = L10n.percent(Int((config.shadowIntensity * 100).rounded()))
        grainValueLabel?.stringValue = L10n.percent(Int((config.grainAmount * 100).rounded()))
    }

    private func saveConfigAndRefresh() {
        scheduleDebouncedConfigSave()
        updateSliderLabels()
        refreshPreview()
    }

    private func scheduleDebouncedConfigSave() {
        configSaveWorkItem?.cancel()
        let snapshot = config
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard self != nil else { return }
                Preferences.shared.beautifyConfig = snapshot
            }
        }
        configSaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func flushPendingConfigSave() {
        if let work = configSaveWorkItem {
            work.cancel()
            configSaveWorkItem = nil
            Preferences.shared.beautifyConfig = config
        }
    }

    private func refreshPreview() {
        guard let source = sourceImage else { return }
        let baseScale: CGFloat = max(1.0, min(2.0, min(CGFloat(source.width), CGFloat(source.height)) / 420.0 + 0.6))
        let outSize = BeautifyRenderer.outputCanvasSize(
            for: CGSize(width: source.width, height: source.height),
            config: config,
            scaleFactor: baseScale
        )
        outputBadgeLabel?.stringValue = "\(config.preset.displayName)  ·  \(Int(outSize.width)) × \(Int(outSize.height)) px"

        // First render synchronously if canvas is empty so window opens with instant preview,
        // then run all interactive slider updates coalesced (latest-wins) on a serial background queue.
        if previewCanvas?.previewImage == nil, let previewSrc = previewSource {
            let palette = (config.preset == .adaptive) ? cachedAdaptivePalette : nil
            let origSize = CGSize(width: source.width, height: source.height)
            previewCanvas?.previewImage = BeautifyRenderer.render(
                image: previewSrc,
                config: config,
                maxOutputDimension: 1100,
                precomputedPalette: palette,
                originalSourceSize: origSize
            )
            return
        }

        if isPreviewRendering {
            pendingPreviewConfig = config
            return
        }
        dispatchPreviewRender(for: config)
    }

    private func dispatchPreviewRender(for renderConfig: BeautifyConfig) {
        guard let previewSrc = previewSource, let source = sourceImage else { return }
        isPreviewRendering = true
        pendingPreviewConfig = nil
        previewGeneration &+= 1
        let gen = previewGeneration
        let palette = (renderConfig.preset == .adaptive) ? cachedAdaptivePalette : nil
        let origSize = CGSize(width: source.width, height: source.height)

        Self.previewRenderQueue.async { [weak self] in
            let rendered = BeautifyRenderer.render(
                image: previewSrc,
                config: renderConfig,
                maxOutputDimension: 1100,
                precomputedPalette: palette,
                originalSourceSize: origSize
            )
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.panel != nil else { return }
                    self.isPreviewRendering = false
                    if gen == self.previewGeneration, let rendered {
                        self.previewCanvas?.previewImage = rendered
                    }
                    if let nextConfig = self.pendingPreviewConfig {
                        self.dispatchPreviewRender(for: nextConfig)
                    }
                }
            }
        }
    }

    private func resetToDefaults() {
        config = BeautifyConfig()
        paddingSlider?.doubleValue = Double(config.padding)
        radiusSlider?.doubleValue = Double(config.cornerRadius)
        shadowSlider?.doubleValue = Double(config.shadowIntensity * 100)
        grainSlider?.doubleValue = Double(config.grainAmount * 100)
        frameSegmented?.selectedSegment = BeautifyFrameStyle.allCases.firstIndex(of: config.frameStyle) ?? 1
        aspectSegmented?.selectedSegment = BeautifyAspectRatio.allCases.firstIndex(of: config.aspectRatio) ?? 0
        syncSwatchSelection()
        saveConfigAndRefresh()
    }

    private enum ExportAction {
        case copy, quickSave, saveAs, pin
    }

    private func triggerExport(_ action: ExportAction) {
        guard !isExporting,
              let source = sourceImage,
              let screen = panel?.screen ?? screenRef ?? NSScreen.main else { return }
        isExporting = true
        flushPendingConfigSave()
        let renderConfig = config
        let palette = (renderConfig.preset == .adaptive) ? cachedAdaptivePalette : nil
        let cb = callbacks
        let scale = max(1.0, screen.backingScaleFactor)

        closeAndRelease()

        Task { @MainActor in
            let rendered = await Task.detached(priority: .userInitiated) {
                BeautifyRenderer.render(
                    image: source,
                    config: renderConfig,
                    maxOutputDimension: nil,
                    precomputedPalette: palette
                )
            }.value
            guard let rendered else { return }
            switch action {
            case .copy:
                cb?.onCopy(rendered, screen)
            case .quickSave:
                cb?.onQuickSave(rendered, screen)
            case .saveAs:
                cb?.onSaveAs(rendered, screen)
            case .pin:
                let sz = CGSize(width: CGFloat(rendered.width) / scale, height: CGFloat(rendered.height) / scale)
                cb?.onPin(rendered, sz, screen)
            }
        }
    }

    private func triggerCopy() { triggerExport(.copy) }
    private func triggerQuickSave() { triggerExport(.quickSave) }
    private func triggerSaveAs() { triggerExport(.saveAs) }
    private func triggerPin() { triggerExport(.pin) }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 53 || (flags == .command && key == "w") {
            closeAndRelease()
            return true
        }
        if event.keyCode == 36 || event.keyCode == 76 || (flags == .command && key == "c") {
            triggerCopy()
            return true
        }
        if flags == .command && key == "s" {
            triggerQuickSave()
            return true
        }
        if flags == [.command, .shift] && key == "s" {
            triggerSaveAs()
            return true
        }
        if flags.isEmpty && key == "p" {
            triggerPin()
            return true
        }
        return false
    }

    @objc private func frameStyleChanged(_ sender: NSSegmentedControl) {
        let all = BeautifyFrameStyle.allCases
        if sender.selectedSegment >= 0, sender.selectedSegment < all.count {
            config.frameStyle = all[sender.selectedSegment]
            saveConfigAndRefresh()
        }
    }

    @objc private func aspectRatioChanged(_ sender: NSSegmentedControl) {
        let all = BeautifyAspectRatio.allCases
        if sender.selectedSegment >= 0, sender.selectedSegment < all.count {
            config.aspectRatio = all[sender.selectedSegment]
            saveConfigAndRefresh()
        }
    }

    @objc private func paddingChanged(_ sender: NSSlider) {
        config.padding = CGFloat(sender.doubleValue.rounded())
        saveConfigAndRefresh()
    }

    @objc private func radiusChanged(_ sender: NSSlider) {
        config.cornerRadius = CGFloat(sender.doubleValue.rounded())
        saveConfigAndRefresh()
    }

    @objc private func shadowChanged(_ sender: NSSlider) {
        config.shadowIntensity = CGFloat(sender.doubleValue / 100.0)
        saveConfigAndRefresh()
    }

    @objc private func grainChanged(_ sender: NSSlider) {
        config.grainAmount = CGFloat(sender.doubleValue / 100.0)
        saveConfigAndRefresh()
    }

    func closeAndRelease() {
        guard panel != nil || sourceImage != nil else { return }
        flushPendingConfigSave()
        pendingPreviewConfig = nil
        previewGeneration &+= 1
        autoreleasepool {
            swatchTiles.forEach { $0.teardown() }
            swatchTiles.removeAll(keepingCapacity: false)
            footerButtons.forEach { $0.teardown() }
            footerButtons.removeAll(keepingCapacity: false)
            copyButton?.teardown()
            copyButton = nil
            previewCanvas?.previewImage = nil
            previewCanvas = nil
            outputBadgeLabel = nil
            frameSegmented = nil
            aspectSegmented = nil
            paddingSlider = nil
            radiusSlider = nil
            shadowSlider = nil
            grainSlider = nil
            panel?.onKeyAction = nil
            panel?.delegate = nil
            panel?.releaseBackingStoreAndClose()
            panel = nil
            sourceImage = nil
            previewSource = nil
            cachedAdaptivePalette = nil
            callbacks = nil
            CATransaction.flush()
        }
        MemoryStats.reclaimUnusedMemory()
        let done = onClosed
        onClosed = nil
        done?(self)
    }

    func windowWillClose(_ notification: Notification) {
        closeAndRelease()
    }
}
