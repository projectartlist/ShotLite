import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore

enum OverlayMode: Equatable {
    case capture
    case windowCapture
    case ocrOnly
    case eyedropper
    case ruler
    case scrollSelect
    case beforeAfterSelect
    case beforeAfterSelectSecond(CGSize)
    case clipSelect

    var isInteractiveCapture: Bool {
        self == .capture || self == .windowCapture
    }

    var supportsWindowPickToggle: Bool {
        switch self {
        case .capture, .windowCapture, .clipSelect, .beforeAfterSelect, .beforeAfterSelectSecond:
            return true
        default:
            return false
        }
    }
}

enum OverlayAction {
    case copy(CGImage, CGRect, NSScreen)
    case quickSave(CGImage, CGRect, NSScreen)
    case saveAs(CGImage, NSScreen)
    case pin(CGImage, CGSize, CGRect?, NSScreen)
    case beautify(CGImage, CGRect, NSScreen)
    case ocr(CGImage, NSScreen)
    case copyColor(SampledColor, NSScreen)
    case scrollRegion(CGRect, NSScreen)
    case beforeAfterStart(CGImage, CGRect, NSScreen)
    case beforeAfterSecond(CGImage, CGRect, NSScreen)
    case clipRegion(CGRect, NSScreen)
    case copyRulerMeasurement(String, NSScreen)
    case cancel
}

/// Borderless fullscreen window capable of receiving keyboard shortcuts (`Esc`, `Enter`, `⌘C`, `⌘S`, `⌘Z`, `C`).
@MainActor
final class CaptureOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// GPU-backed static backdrop view holding the frozen display CGImage in its CALayer.
/// Keeps `SelectionView` as a transparent child subview on top so mouse drags and 120 FPS drawing
/// never re-blit 7M+ pixels on the CPU.
@MainActor
final class CaptureBackdropView: NSView {
    let selectionView: SelectionView

    init(frame: NSRect, image: CGImage, scaleFactor: CGFloat, selectionView: SelectionView) {
        self.selectionView = selectionView
        super.init(frame: frame)

        wantsLayer = true
        layer?.isOpaque = true
        layer?.contents = image
        layer?.contentsScale = scaleFactor
        layer?.contentsGravity = .resize
        layer?.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "contents": NSNull(),
        ]

        selectionView.frame = bounds
        selectionView.autoresizingMask = [.width, .height]
        addSubview(selectionView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func teardown() {
        selectionView.teardown()
        selectionView.removeFromSuperview()
        layer?.contents = nil
    }
}

// MARK: - Style Sub-bar Controls (Color Swatches & Stroke Size Dots)

@MainActor
private final class ColorSwatchControl: NSView {
    let color: AnnotationColor
    var onSelect: ((AnnotationColor) -> Void)?

    var isSelected: Bool = false {
        didSet {
            if oldValue != isSelected { updateVisuals(animated: true) }
        }
    }

    private let ringView = NSView()
    private let dotView = NSView()
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingDown = false

    init(color: AnnotationColor, onSelect: @escaping (AnnotationColor) -> Void) {
        self.color = color
        self.onSelect = onSelect
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        ringView.wantsLayer = true
        ringView.layer?.cornerRadius = 11
        ringView.layer?.borderWidth = 2.0
        ringView.layer?.borderColor = NSColor.white.cgColor
        ringView.layer?.backgroundColor = NSColor.clear.cgColor
        ringView.translatesAutoresizingMaskIntoConstraints = false

        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = 8
        dotView.layer?.backgroundColor = color.cgColor
        dotView.layer?.borderWidth = 1.0
        dotView.layer?.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
        dotView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(ringView)
        addSubview(dotView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 22),
            heightAnchor.constraint(equalToConstant: 22),

            ringView.centerXAnchor.constraint(equalTo: centerXAnchor),
            ringView.centerYAnchor.constraint(equalTo: centerYAnchor),
            ringView.widthAnchor.constraint(equalToConstant: 22),
            ringView.heightAnchor.constraint(equalToConstant: 22),

            dotView.centerXAnchor.constraint(equalTo: centerXAnchor),
            dotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotView.widthAnchor.constraint(equalToConstant: 16),
            dotView.heightAnchor.constraint(equalToConstant: 16),
        ])

        updateVisuals(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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
        if shouldFire { onSelect?(color) }
    }

    private func updateVisuals(animated: Bool) {
        let scale: CGFloat = isPressed ? 0.90 : (isHovered ? 1.08 : 1.0)
        let transform = (scale == 1.0)
            ? CATransform3DIdentity
            : Motion.centeredScaleTransform(scale, in: bounds)

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.12 : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        layer?.transform = transform
        ringView.layer?.opacity = isSelected ? 1.0 : 0.0
        dotView.layer?.shadowOpacity = 0.0
        dotView.layer?.borderColor = isSelected
            ? NSColor.black.withAlphaComponent(0.45).cgColor
            : NSColor.white.withAlphaComponent(isHovered ? 0.65 : 0.28).cgColor
        CATransaction.commit()
    }

    func teardown() {
        onSelect = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

@MainActor
private final class StrokeSizeControl: NSView {
    let strokeSize: StrokeSize
    var onSelect: ((StrokeSize) -> Void)?

    var isSelected: Bool = false {
        didSet {
            if oldValue != isSelected { updateVisuals(animated: true) }
        }
    }

    private let dotView = NSView()
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingDown = false

    init(size: StrokeSize, dotDiameter: CGFloat, tooltip: String, onSelect: @escaping (StrokeSize) -> Void) {
        self.strokeSize = size
        self.onSelect = onSelect
        super.init(frame: .zero)

        toolTip = tooltip
        wantsLayer = true
        layer?.cornerRadius = 13
        translatesAutoresizingMaskIntoConstraints = false

        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = dotDiameter / 2
        dotView.layer?.backgroundColor = NSColor.white.cgColor
        dotView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dotView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 26),
            heightAnchor.constraint(equalToConstant: 26),
            dotView.centerXAnchor.constraint(equalTo: centerXAnchor),
            dotView.centerYAnchor.constraint(equalTo: centerYAnchor),
            dotView.widthAnchor.constraint(equalToConstant: dotDiameter),
            dotView.heightAnchor.constraint(equalToConstant: dotDiameter),
        ])

        updateVisuals(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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
        if shouldFire { onSelect?(strokeSize) }
    }

    private func updateVisuals(animated: Bool) {
        let bg: CGColor
        let border: CGColor
        let borderW: CGFloat
        if isSelected {
            bg = StudioTheme.accent.cgColor
            border = NSColor.white.withAlphaComponent(0.20).cgColor
            borderW = 0.75
        } else if isHovered {
            bg = StudioTheme.hover.cgColor
            border = NSColor.clear.cgColor
            borderW = 0
        } else {
            bg = NSColor.clear.cgColor
            border = NSColor.clear.cgColor
            borderW = 0
        }

        let scale: CGFloat = isPressed ? 0.92 : (isHovered ? 1.05 : 1.0)
        let transform = (scale == 1.0)
            ? CATransform3DIdentity
            : Motion.centeredScaleTransform(scale, in: bounds)

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.12 : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        layer?.backgroundColor = bg
        layer?.borderColor = border
        layer?.borderWidth = borderW
        layer?.transform = transform
        CATransaction.commit()
    }

    func teardown() {
        onSelect = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Floating Style Sub-bar (Tool Chip + Colors + Stroke/Mosaic Size)

@MainActor
private final class StyleSubBar: GlassDockContainer {
    var onColorSelected: ((AnnotationColor) -> Void)?
    var onSizeSelected: ((StrokeSize) -> Void)?

    private let toolBadgeLabel = NSTextField(labelWithString: "")
    private let toolHintLabel = NSTextField(labelWithString: "")
    private var colorControls: [ColorSwatchControl] = []
    private var sizeControls: [StrokeSizeControl] = []
    private var colorGroupStack: NSStackView?
    private var sizeGroupStack: NSStackView?
    private var leftDivider: GlassDivider?
    private var colorDivider: GlassDivider?

    private var currentColor: AnnotationColor = .red
    private var currentSize: StrokeSize = .medium

    init() {
        super.init(cornerRadius: 11)
        setupControls()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupControls() {
        toolBadgeLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        toolBadgeLabel.textColor = NSColor.white.withAlphaComponent(0.92)
        toolBadgeLabel.setContentHuggingPriority(.required, for: .horizontal)
        toolBadgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        toolHintLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        toolHintLabel.textColor = NSColor.white.withAlphaComponent(0.56)
        toolHintLabel.setContentHuggingPriority(.required, for: .horizontal)
        toolHintLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        toolHintLabel.isHidden = true

        let lDiv = GlassDivider(height: 15)
        self.leftDivider = lDiv

        for color in AnnotationColor.palette {
            let swatch = ColorSwatchControl(color: color) { [weak self] picked in
                guard let self else { return }
                self.currentColor = picked
                self.refreshAppearance()
                self.onColorSelected?(picked)
            }
            colorControls.append(swatch)
        }

        let colorsStack = NSStackView(views: colorControls)
        colorsStack.orientation = .horizontal
        colorsStack.alignment = .centerY
        colorsStack.spacing = 5
        self.colorGroupStack = colorsStack

        let div = GlassDivider(height: 15)
        self.colorDivider = div

        let dotDiameters: [CGFloat] = [6, 10, 14]
        let sizeTitles = [
            L10n.text(en: "Thin", tr: "İnce"),
            L10n.text(en: "Medium", tr: "Orta"),
            L10n.text(en: "Bold", tr: "Kalın"),
        ]
        for (index, size) in StrokeSize.allCases.enumerated() {
            let ctrl = StrokeSizeControl(
                size: size,
                dotDiameter: dotDiameters[index],
                tooltip: sizeTitles[index]
            ) { [weak self] picked in
                guard let self else { return }
                self.currentSize = picked
                self.refreshAppearance()
                self.onSizeSelected?(picked)
            }
            sizeControls.append(ctrl)
        }

        let sizesStack = NSStackView(views: sizeControls)
        sizesStack.orientation = .horizontal
        sizesStack.alignment = .centerY
        sizesStack.spacing = 3
        self.sizeGroupStack = sizesStack

        let rootStack = NSStackView(views: [toolBadgeLabel, lDiv, colorsStack, div, sizesStack, toolHintLabel])
        rootStack.orientation = .horizontal
        rootStack.alignment = .centerY
        rootStack.spacing = 8
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        effectView.addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 11),
            rootStack.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -10),
            rootStack.topAnchor.constraint(equalTo: effectView.topAnchor, constant: 5),
            rootStack.bottomAnchor.constraint(equalTo: effectView.bottomAnchor, constant: -5),
        ])

        // Pre-size StyleSubBar immediately so its initial frame is NEVER .zero (prevents Auto Layout height==0 warning).
        update(tool: .rectangle, color: .red, size: .medium, nextStepNumber: 1)
    }

    func update(tool: AnnotationTool, color: AnnotationColor, size: StrokeSize, nextStepNumber: Int = 1) {
        currentColor = color
        currentSize = size

        let hidesColor = (tool == .mosaic || tool == .blur || tool == .spotlight)
        let hidesSize = (tool == .spotlight)

        if tool == .step {
            toolBadgeLabel.stringValue = L10n.text(en: "Step #\(nextStepNumber)", tr: "Adım #\(nextStepNumber)")
        } else {
            toolBadgeLabel.stringValue = Self.displayName(for: tool)
        }

        colorGroupStack?.isHidden = hidesColor
        sizeGroupStack?.isHidden = hidesSize
        leftDivider?.isHidden = hidesColor && hidesSize
        colorDivider?.isHidden = hidesColor || hidesSize

        switch tool {
        case .spotlight:
            toolHintLabel.stringValue = L10n.text(en: "Drag area to highlight", tr: "Öne çıkarılacak alanı sürükleyin")
            toolHintLabel.isHidden = false
        case .curvedArrow:
            toolHintLabel.stringValue = L10n.text(en: "⌥ Flip curve", tr: "⌥ Kavis yönü")
            toolHintLabel.isHidden = false
        case .step:
            toolHintLabel.stringValue = L10n.text(en: "Click to place", tr: "Tıklayıp bırakın")
            toolHintLabel.isHidden = false
        default:
            toolHintLabel.isHidden = true
        }

        refreshAppearance()
        layoutSubtreeIfNeeded()
        frame.size = fittingSize
    }

    private func refreshAppearance() {
        for ctrl in colorControls {
            ctrl.isSelected = (ctrl.color == currentColor)
        }
        for ctrl in sizeControls {
            ctrl.isSelected = (ctrl.strokeSize == currentSize)
        }
    }

    static func displayName(for tool: AnnotationTool) -> String {
        switch tool {
        case .select:      return L10n.text(en: "Select", tr: "Seç")
        case .rectangle:   return L10n.text(en: "Rectangle", tr: "Dikdörtgen")
        case .oval:        return L10n.text(en: "Oval", tr: "Oval")
        case .arrow:       return L10n.text(en: "Arrow", tr: "Ok")
        case .curvedArrow: return L10n.text(en: "Curved Arrow", tr: "Kavisli Ok")
        case .line:        return L10n.text(en: "Line", tr: "Çizgi")
        case .pen:         return L10n.text(en: "Pen", tr: "Kalem")
        case .highlighter: return L10n.text(en: "Highlighter", tr: "Fosforlu")
        case .step:        return L10n.text(en: "Step", tr: "Adım")
        case .spotlight:   return L10n.text(en: "Spotlight", tr: "Spot Işığı")
        case .blur:        return L10n.text(en: "Blur", tr: "Bulanık")
        case .mosaic:      return L10n.text(en: "Mosaic", tr: "Mozaik")
        case .text:        return L10n.text(en: "Text", tr: "Metin")
        }
    }

    func teardown() {
        onColorSelected = nil
        onSizeSelected = nil
        colorControls.forEach { $0.teardown() }
        sizeControls.forEach { $0.teardown() }
        teardownGlass()
    }
}

// MARK: - Main Floating Action & Annotation Toolbar

@MainActor
private final class FloatingActionBar: GlassDockContainer {
    var onToolSelected: ((AnnotationTool) -> Void)?
    var onAutoRedact: (() -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onBeautify: (() -> Void)?
    var onPin: (() -> Void)?
    var onOCR: (() -> Void)?
    var onQuickSave: (() -> Void)?
    var onSaveAs: (() -> Void)?
    var onCopy: (() -> Void)?
    var onCancel: (() -> Void)?

    private var toolButtons: [AnnotationTool: GlassIconButton] = [:]
    private var iconButtons: [GlassIconButton] = []
    private var autoRedactButton: GlassIconButton?
    private var undoButton: GlassIconButton?
    private var redoButton: GlassIconButton?
    private var copyButton: GlassPrimaryButton?

    init() {
        super.init(cornerRadius: 13.5)
        setupControls()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupControls() {
        let toolsSpec: [(AnnotationTool, String, String)] = [
            (.rectangle, "rectangle", L10n.text(en: "Rectangle (1)", tr: "Dikdörtgen (1)")),
            (.oval, "oval", L10n.text(en: "Oval (2)", tr: "Oval (2)")),
            (.arrow, "arrow.up.right", L10n.text(en: "Arrow (3)", tr: "Ok (3)")),
            (.curvedArrow, "arrow.turn.up.right", L10n.text(en: "Curved Arrow (4 · ⌥ Flip)", tr: "Kavisli Ok (4 · ⌥ Yön)")),
            (.line, "line.diagonal", L10n.text(en: "Line (5)", tr: "Çizgi (5)")),
            (.pen, "pencil.tip", L10n.text(en: "Pen (6)", tr: "Kalem (6)")),
            (.highlighter, "highlighter", L10n.text(en: "Highlighter (7)", tr: "Fosforlu Kalem (7)")),
            (.step, "1.circle.fill", L10n.text(en: "Numbered Step ①②③ (8)", tr: "Numaralı Adım ①②③ (8)")),
            (.spotlight, "light.beacon.max", L10n.text(en: "Spotlight (9)", tr: "Spot Işığı (9)")),
            (.blur, "drop.halffull", L10n.text(en: "Blur (B)", tr: "Bulanıklaştır (B)")),
            (.mosaic, "squareshape.split.3x3", L10n.text(en: "Mosaic Redact (M)", tr: "Mozaik Sansür (M)")),
            (.text, "textformat", L10n.text(en: "Add Text (T)", tr: "Metin Ekle (T)")),
        ]

        var views: [NSView] = []
        for (tool, symbol, tip) in toolsSpec {
            let btn = GlassIconButton(
                symbol: symbol,
                tooltip: tip,
                size: 28,
                iconPointSize: 13,
                iconBox: 17,
                cornerRadius: 7.5,
                showActiveIndicator: true
            ) { [weak self] in
                self?.onToolSelected?(tool)
            }
            toolButtons[tool] = btn
            iconButtons.append(btn)
            views.append(btn)
        }

        let autoRedactBtn = GlassIconButton(
            symbol: "lock.shield",
            tooltip: L10n.text(en: "Auto-Redact PII & Secrets (R)", tr: "Hassas Verileri Otomatik Sansürle (R)"),
            size: 28,
            iconPointSize: 13,
            iconBox: 17,
            cornerRadius: 7.5
        ) { [weak self] in
            self?.onAutoRedact?()
        }
        autoRedactButton = autoRedactBtn
        iconButtons.append(autoRedactBtn)
        views.append(autoRedactBtn)

        views.append(GlassDivider())

        let undoBtn = GlassIconButton(symbol: "arrow.uturn.backward", tooltip: L10n.text(en: "Undo (⌘Z)", tr: "Geri Al (⌘Z)"), size: 28, iconPointSize: 13, iconBox: 17) { [weak self] in
            self?.onUndo?()
        }
        let redoBtn = GlassIconButton(symbol: "arrow.uturn.forward", tooltip: L10n.text(en: "Redo (⇧⌘Z)", tr: "İleri Al (⇧⌘Z)"), size: 28, iconPointSize: 13, iconBox: 17) { [weak self] in
            self?.onRedo?()
        }
        undoButton = undoBtn
        redoButton = redoBtn
        iconButtons.append(contentsOf: [undoBtn, redoBtn])
        views.append(contentsOf: [undoBtn, redoBtn])

        views.append(GlassDivider())

        let beautifyBtn = GlassIconButton(symbol: "sparkles", tooltip: L10n.text(en: "Beautify Studio (G)", tr: "Güzelleştir Stüdyosu (G)"), size: 28, iconPointSize: 13.5, iconBox: 17) { [weak self] in
            self?.onBeautify?()
        }
        let pinBtn = GlassIconButton(symbol: "pin", tooltip: L10n.text(en: "Pin to Screen (P)", tr: "Ekrana Sabitle (P)"), size: 28, iconPointSize: 13, iconBox: 17) { [weak self] in
            self?.onPin?()
        }
        let ocrBtn = GlassIconButton(symbol: "text.viewfinder", tooltip: L10n.text(en: "Copy Text / OCR (O)", tr: "Metni Kopyala / OCR (O)"), size: 28, iconPointSize: 13, iconBox: 17) { [weak self] in
            self?.onOCR?()
        }
        let quickSaveBtn = GlassIconButton(symbol: "square.and.arrow.down", tooltip: L10n.text(en: "Quick Save (⌘S)", tr: "Hızlı Kaydet (⌘S)"), size: 28, iconPointSize: 13, iconBox: 17) { [weak self] in
            self?.onQuickSave?()
        }
        let saveAsBtn = GlassIconButton(symbol: "folder.badge.plus", tooltip: L10n.text(en: "Save As… (⇧⌘S)", tr: "Farklı Kaydet… (⇧⌘S)"), size: 28, iconPointSize: 13, iconBox: 17) { [weak self] in
            self?.onSaveAs?()
        }
        let copyBtn = GlassPrimaryButton(
            title: L10n.text(en: "Copy", tr: "Kopyala"),
            symbol: "doc.on.doc.fill",
            keycap: "↵",
            tooltip: L10n.text(en: "Copy to Clipboard (Enter / ⌘C)", tr: "Panoya Kopyala (Enter / ⌘C)")
        ) { [weak self] in
            self?.onCopy?()
        }
        let cancelBtn = GlassIconButton(
            symbol: "xmark",
            tooltip: L10n.text(en: "Cancel (Esc)", tr: "İptal (Esc)"),
            size: 28,
            iconPointSize: 13,
            iconBox: 17,
            isDestructive: true
        ) { [weak self] in
            self?.onCancel?()
        }

        copyButton = copyBtn
        iconButtons.append(contentsOf: [beautifyBtn, pinBtn, ocrBtn, quickSaveBtn, saveAsBtn, cancelBtn])
        views.append(contentsOf: [beautifyBtn, pinBtn, ocrBtn, quickSaveBtn, saveAsBtn, GlassDivider(), copyBtn, cancelBtn])

        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false

        effectView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: effectView.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: effectView.bottomAnchor, constant: -6),
        ])

        updateState(activeTool: .select, canUndo: false, canRedo: false)
        layoutSubtreeIfNeeded()
        frame.size = fittingSize
    }

    func updateState(activeTool: AnnotationTool, canUndo: Bool, canRedo: Bool) {
        for (tool, btn) in toolButtons {
            btn.isSelected = (tool == activeTool)
        }
        undoButton?.isEnabled = canUndo
        redoButton?.isEnabled = canRedo
    }

    func setAutoRedacting(_ busy: Bool) {
        autoRedactButton?.isEnabled = !busy
    }

    func teardown() {
        onToolSelected = nil
        onAutoRedact = nil
        onUndo = nil
        onRedo = nil
        onBeautify = nil
        onPin = nil
        onOCR = nil
        onQuickSave = nil
        onSaveAs = nil
        onCopy = nil
        onCancel = nil
        iconButtons.forEach { $0.teardown() }
        copyButton?.teardown()
        teardownGlass()
    }
}

// MARK: - Compact GPU-Friendly Overlay Subviews (Zero Fullscreen CPU Backing Store)

/// Compact circular optical magnifier loupe (~188×221pt including shadow pad) backed by zero-copy FastPixelSampler.
@MainActor
private final class OverlayLoupeView: NSView {
    static let shadowPad: CGFloat = 26
    static let contentWidth: CGFloat = 136
    static let lensDiameter: CGFloat = 124
    static let gap: CGFloat = 7
    static let pillHeight: CGFloat = 38
    static let contentHeight: CGFloat = lensDiameter + gap + pillHeight
    static let totalSize = CGSize(
        width: contentWidth + shadowPad * 2,
        height: contentHeight + shadowPad * 2
    )

    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let vignetteGradient: CGGradient? = {
        let vigColors = [
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.0),
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.0),
            CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.24),
        ] as CFArray
        return CGGradient(colorsSpace: sRGBSpace, colors: vigColors, locations: [0.0, 0.78, 1.0])
    }()

    private static let shadowColor = NSColor.black.withAlphaComponent(0.55).cgColor
    private static let bgColor = StudioTheme.hudSurface.cgColor
    private static let gridColor = NSColor.white.withAlphaComponent(0.10).cgColor
    private static let reticleDark = NSColor.black.withAlphaComponent(0.75).cgColor
    private static let reticleCyan = StudioTheme.accent.cgColor
    private static let reticleCoral = StudioTheme.vermilion.cgColor
    private static let bezelColor = StudioTheme.hairlineStrong.cgColor
    private static let swatchBorderColor = NSColor.white.withAlphaComponent(0.72).cgColor
    private static let keycapFillColor = NSColor.white.withAlphaComponent(0.14).cgColor
    private static let outerRingCyan = StudioTheme.hairlineHover.cgColor
    private static let outerRingCoral = StudioTheme.vermilion.withAlphaComponent(0.72).cgColor
    private static let innerRimWhite = NSColor.white.withAlphaComponent(0.50).cgColor
    private static let hexAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
        .foregroundColor: NSColor.white.withAlphaComponent(0.96),
    ]
    private static let capAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
        .foregroundColor: NSColor.white.withAlphaComponent(0.88),
    ]
    private static let coordAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
        .foregroundColor: NSColor.white.withAlphaComponent(0.64),
    ]
    private static let keycapCString = "C" as NSString
    private static let keycapClickString = "↵" as NSString

    private var image: CGImage?
    private var sampler: FastPixelSampler?
    private var mode: OverlayMode = .capture
    private var centerPxX: Int = 0
    private var centerPxY: Int = 0
    private var sampledColor: SampledColor?

    init() {
        super.init(frame: NSRect(origin: .zero, size: Self.totalSize))
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(image: CGImage, sampler: FastPixelSampler?, mode: OverlayMode) {
        self.image = image
        self.sampler = sampler
        self.mode = mode
    }

    func update(pixelX: Int, pixelY: Int, sampled: SampledColor?, contentOrigin: CGPoint) {
        let newOrigin = CGPoint(
            x: floor(contentOrigin.x - Self.shadowPad),
            y: floor(contentOrigin.y - Self.shadowPad)
        )
        if frame.origin != newOrigin {
            frame.origin = newOrigin
        }
        let changed = (centerPxX != pixelX || centerPxY != pixelY || sampledColor != sampled || isHidden)
        centerPxX = pixelX
        centerPxY = pixelY
        sampledColor = sampled
        isHidden = false
        if changed {
            needsDisplay = true
        }
    }

    func teardown() {
        image = nil
        sampler = nil
        sampledColor = nil
        isHidden = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let image else { return }

        let containerRect = CGRect(
            x: Self.shadowPad,
            y: Self.shadowPad,
            width: Self.contentWidth,
            height: Self.contentHeight
        )
        let lensDiameter = Self.lensDiameter
        let lensRect = CGRect(
            x: floor(containerRect.midX - lensDiameter * 0.5),
            y: containerRect.maxY - lensDiameter,
            width: lensDiameter,
            height: lensDiameter
        )
        let pillRect = CGRect(
            x: containerRect.minX,
            y: containerRect.minY,
            width: containerRect.width,
            height: Self.pillHeight
        )

        let patchHalf = 7
        let patchSize = patchHalf * 2 + 1
        let pxX = max(0, min(image.width - patchSize, centerPxX - patchHalf))
        let pxY = max(0, min(image.height - patchSize, centerPxY - patchHalf))
        let patchRect = CGRect(
            x: pxX,
            y: pxY,
            width: min(patchSize, image.width),
            height: min(patchSize, image.height)
        )

        // 1. Elevation shadow behind circular optical lens
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: Self.shadowColor)
        ctx.setFillColor(Self.bgColor)
        ctx.fillEllipse(in: lensRect)
        ctx.restoreGState()

        // 2. Clipped circular 15×15 pixel magnifier body
        ctx.saveGState()
        ctx.addEllipse(in: lensRect)
        ctx.clip()

        ctx.setFillColor(Self.bgColor)
        ctx.fill(lensRect)

        if let patch = image.cropping(to: patchRect) {
            ctx.interpolationQuality = .none
            ctx.draw(patch, in: lensRect)
        }

        // Crisp 15×15 pixel grid
        let cellSize = lensDiameter / CGFloat(patchSize)
        ctx.setStrokeColor(Self.gridColor)
        ctx.setLineWidth(0.5)
        for i in 1..<patchSize {
            let gx = lensRect.minX + CGFloat(i) * cellSize
            ctx.move(to: CGPoint(x: gx, y: lensRect.minY))
            ctx.addLine(to: CGPoint(x: gx, y: lensRect.maxY))
            let gy = lensRect.minY + CGFloat(i) * cellSize
            ctx.move(to: CGPoint(x: lensRect.minX, y: gy))
            ctx.addLine(to: CGPoint(x: lensRect.maxX, y: gy))
        }
        ctx.strokePath()

        // High-contrast center pixel reticle
        let centerCol = centerPxX - pxX
        let centerRowFromTop = centerPxY - pxY
        let centerRowFromBottom = (Int(patchRect.height) - 1) - centerRowFromTop
        let centerBox = CGRect(
            x: lensRect.minX + CGFloat(centerCol) * cellSize,
            y: lensRect.minY + CGFloat(centerRowFromBottom) * cellSize,
            width: cellSize,
            height: cellSize
        )
        ctx.setStrokeColor(Self.reticleDark)
        ctx.setLineWidth(2.6)
        ctx.stroke(centerBox)
        ctx.setStrokeColor(mode == .eyedropper ? Self.reticleCoral : Self.reticleCyan)
        ctx.setLineWidth(1.5)
        ctx.stroke(centerBox)

        // Cached edge vignette gradient (zero per-frame CGGradient/CGColorSpace allocation!)
        if let vigGrad = Self.vignetteGradient {
            let center = CGPoint(x: lensRect.midX, y: lensRect.midY)
            ctx.drawRadialGradient(
                vigGrad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: lensDiameter * 0.5,
                options: []
            )
        }
        ctx.restoreGState()

        // 3. Chromatic optical glass bezel rings
        ctx.saveGState()
        ctx.setStrokeColor(mode == .eyedropper ? Self.outerRingCoral : Self.outerRingCyan)
        ctx.setLineWidth(2.2)
        ctx.strokeEllipse(in: lensRect.insetBy(dx: 0.5, dy: 0.5))
        ctx.setStrokeColor(Self.innerRimWhite)
        ctx.setLineWidth(1.0)
        ctx.strokeEllipse(in: lensRect.insetBy(dx: 1.8, dy: 1.8))
        ctx.restoreGState()

        // 4. Floating dark glass HEX & X/Y capsule pill below lens
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 11, cornerHeight: 11, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 14, color: Self.shadowColor)
        ctx.addPath(pillPath)
        ctx.setFillColor(Self.bgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(Self.bezelColor)
        ctx.setLineWidth(0.9)
        ctx.strokePath()
        ctx.restoreGState()

        let lx = pillRect.minX
        let ly = pillRect.minY
        let loupeW = pillRect.width

        let hexString = (sampledColor?.hexString ?? "#000000") as NSString
        let swatchRect = CGRect(x: lx + 10, y: ly + 21, width: 11, height: 11)
        ctx.saveGState()
        ctx.setFillColor(sampledColor?.cgColor ?? NSColor.black.cgColor)
        ctx.fillEllipse(in: swatchRect)
        ctx.setStrokeColor(Self.swatchBorderColor)
        ctx.setLineWidth(1.0)
        ctx.strokeEllipse(in: swatchRect)
        ctx.restoreGState()

        hexString.draw(at: CGPoint(x: lx + 26, y: ly + 19.5), withAttributes: Self.hexAttrs)

        let capRect = CGRect(x: lx + loupeW - 26, y: ly + 19, width: 17, height: 15)
        let capPath = CGPath(roundedRect: capRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(Self.keycapFillColor)
        ctx.addPath(capPath)
        ctx.fillPath()
        ctx.restoreGState()

        let capStr = (mode == .eyedropper) ? Self.keycapClickString : Self.keycapCString
        let capSize = capStr.size(withAttributes: Self.capAttrs)
        capStr.draw(
            at: CGPoint(x: capRect.midX - capSize.width / 2, y: capRect.midY - capSize.height / 2),
            withAttributes: Self.capAttrs
        )

        let coordText = "X: \(centerPxX)   Y: \(centerPxY)" as NSString
        let cSize = coordText.size(withAttributes: Self.coordAttrs)
        coordText.draw(
            at: CGPoint(x: lx + (loupeW - cSize.width) / 2, y: ly + 4),
            withAttributes: Self.coordAttrs
        )
    }
}

/// Compact frosted pill showing selection pixel dimensions & active annotation tool (only redraws on text/tool change).
@MainActor
private final class OverlayDimensionBadgeView: NSView {
    private static let shadowPad: CGFloat = 14
    private static let shadowColor = NSColor.black.withAlphaComponent(0.46).cgColor
    private static let bgColor = StudioTheme.hudSurface.cgColor
    private static let borderColor = StudioTheme.hairlineStrong.cgColor
    private static let swatchBorderColor = NSColor.white.withAlphaComponent(0.72).cgColor
    private static let ocrBadgeAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11, weight: .bold),
        .foregroundColor: StudioTheme.accent,
    ]
    private static let dimNumAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
        .foregroundColor: NSColor.white,
    ]
    private static let dimUnitAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
        .foregroundColor: NSColor.white.withAlphaComponent(0.64),
    ]
    private static let dimToolAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11, weight: .medium),
        .foregroundColor: NSColor.white.withAlphaComponent(0.88),
    ]
    private static let ocrPrefixString = NSAttributedString(string: "OCR  ", attributes: ocrBadgeAttrs)
    private static let pxSuffixString = NSAttributedString(string: " px", attributes: dimUnitAttrs)

    private struct Signature: Equatable {
        let w: Int
        let h: Int
        let mode: OverlayMode
        let tool: AnnotationTool
        let color: AnnotationColor
    }

    private var lastSignature: Signature?
    private var attributed: NSAttributedString?
    private var textSize: CGSize = .zero
    private var pillSize: CGSize = .zero
    private var swatchSpace: CGFloat = 0
    private var swatchColor: CGColor?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(
        selectionRect: CGRect,
        pixelWidth: Int,
        pixelHeight: Int,
        mode: OverlayMode,
        activeTool: AnnotationTool,
        activeColor: AnnotationColor,
        in containerBounds: CGRect
    ) {
        let sig = Signature(w: pixelWidth, h: pixelHeight, mode: mode, tool: activeTool, color: activeColor)
        var contentChanged = false
        if sig != lastSignature {
            lastSignature = sig
            contentChanged = true

            let attr = NSMutableAttributedString()
            if mode == .ocrOnly {
                attr.append(Self.ocrPrefixString)
            }
            attr.append(NSAttributedString(string: "\(pixelWidth) × \(pixelHeight)", attributes: Self.dimNumAttrs))
            attr.append(Self.pxSuffixString)

            let showToolChip = (mode.isInteractiveCapture && activeTool != .select)
            if showToolChip {
                attr.append(NSAttributedString(
                    string: "  ·  \(StyleSubBar.displayName(for: activeTool))",
                    attributes: Self.dimToolAttrs
                ))
            }

            let hidesColor = (activeTool == .mosaic || activeTool == .blur || activeTool == .spotlight)
            let sSpace: CGFloat = (showToolChip && !hidesColor) ? 14 : 0
            let tSize = attr.size()
            let pSize = CGSize(
                width: ceil(tSize.width) + 18 + sSpace,
                height: ceil(tSize.height) + 10
            )
            self.attributed = attr
            self.textSize = tSize
            self.pillSize = pSize
            self.swatchSpace = sSpace
            self.swatchColor = activeColor.cgColor
        }

        var x = selectionRect.minX
        var y = selectionRect.maxY + 10
        if y + pillSize.height > containerBounds.maxY - 8 {
            y = selectionRect.maxY - pillSize.height - 8
            x = selectionRect.minX + 8
        }
        x = max(containerBounds.minX + 8, min(containerBounds.maxX - pillSize.width - 8, x))
        y = max(containerBounds.minY + 8, min(containerBounds.maxY - pillSize.height - 8, y))

        let targetFrame = CGRect(
            x: floor(x) - Self.shadowPad,
            y: floor(y) - Self.shadowPad,
            width: pillSize.width + Self.shadowPad * 2,
            height: pillSize.height + Self.shadowPad * 2
        )
        if frame != targetFrame {
            frame = targetFrame
        }
        isHidden = false
        if contentChanged {
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let attributed else { return }
        let pillRect = CGRect(origin: CGPoint(x: Self.shadowPad, y: Self.shadowPad), size: pillSize)
        let cgPath = CGPath(roundedRect: pillRect, cornerWidth: 7.5, cornerHeight: 7.5, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: Self.shadowColor)
        ctx.addPath(cgPath)
        ctx.setFillColor(Self.bgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cgPath)
        ctx.setStrokeColor(Self.borderColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
        ctx.restoreGState()

        var textOriginX = pillRect.minX + 9
        if swatchSpace > 0, let swatchColor {
            let dot = CGRect(x: textOriginX, y: pillRect.midY - 4, width: 8, height: 8)
            ctx.saveGState()
            ctx.setFillColor(swatchColor)
            ctx.fillEllipse(in: dot)
            ctx.setStrokeColor(Self.swatchBorderColor)
            ctx.setLineWidth(0.75)
            ctx.strokeEllipse(in: dot)
            ctx.restoreGState()
            textOriginX += swatchSpace
        }

        attributed.draw(at: CGPoint(
            x: textOriginX,
            y: pillRect.minY + (pillRect.height - textSize.height) / 2
        ))
    }
}

/// Static bottom hint pill (renders once per mode change; zero per-frame redraws).
@MainActor
private final class OverlayHintPillView: NSView {
    private static let shadowPad: CGFloat = 18
    private static let shadowColor = NSColor.black.withAlphaComponent(0.46).cgColor
    private static let bgColor = StudioTheme.hudSurface.cgColor
    private static let borderColor = StudioTheme.hairlineStrong.cgColor
    private static let hintPillAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
        .foregroundColor: NSColor.white.withAlphaComponent(0.95),
    ]

    private var text: String = ""
    private var textSize: CGSize = .zero
    private var pillSize: CGSize = .zero

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(text: String, centerX: CGFloat, bottomY: CGFloat) {
        let changed = (self.text != text)
        if changed {
            self.text = text
            let tSize = (text as NSString).size(withAttributes: Self.hintPillAttrs)
            self.textSize = tSize
            self.pillSize = CGSize(width: ceil(tSize.width) + 32, height: ceil(tSize.height) + 16)
        }
        let targetFrame = CGRect(
            x: floor(centerX - pillSize.width / 2) - Self.shadowPad,
            y: floor(bottomY) - Self.shadowPad,
            width: pillSize.width + Self.shadowPad * 2,
            height: pillSize.height + Self.shadowPad * 2
        )
        if frame != targetFrame {
            frame = targetFrame
        }
        isHidden = false
        if changed {
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, !text.isEmpty else { return }
        let pillRect = CGRect(origin: CGPoint(x: Self.shadowPad, y: Self.shadowPad), size: pillSize)
        let cgPath = CGPath(
            roundedRect: pillRect,
            cornerWidth: pillSize.height / 2,
            cornerHeight: pillSize.height / 2,
            transform: nil
        )

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 14, color: Self.shadowColor)
        ctx.addPath(cgPath)
        ctx.setFillColor(Self.bgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cgPath)
        ctx.setStrokeColor(Self.borderColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
        ctx.restoreGState()

        (text as NSString).draw(
            at: CGPoint(x: pillRect.minX + 16, y: pillRect.minY + (pillRect.height - textSize.height) / 2),
            withAttributes: Self.hintPillAttrs
        )
    }
}

/// Floating frosted pill showing hovered application window name & Retina pixel dimensions in Smart Window Pick mode.
@MainActor
private final class OverlayWindowBadgeView: NSView {
    private static let shadowPad: CGFloat = 18
    private static let shadowColor = NSColor.black.withAlphaComponent(0.46).cgColor
    private static let bgColor = StudioTheme.hudSurface.cgColor
    private static let accentColor = StudioTheme.accent
    private static let accentBorderColor = StudioTheme.hairlineStrong.cgColor
    private static let windowLabelAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
        .foregroundColor: NSColor.white.withAlphaComponent(0.96),
    ]
    private static let dimUnitAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
        .foregroundColor: NSColor.white.withAlphaComponent(0.64),
    ]

    private var lastWindowID: CGWindowID?
    private var attributed: NSAttributedString?
    private var textSize: CGSize = .zero
    private var pillSize: CGSize = .zero

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(window win: DetectedWindow?, in containerBounds: CGRect) {
        guard let win else {
            lastWindowID = nil
            isHidden = true
            return
        }
        let changed = (lastWindowID != win.windowID)
        if changed {
            lastWindowID = win.windowID
            let attr = NSMutableAttributedString()
            attr.append(NSAttributedString(string: win.displayLabel, attributes: Self.windowLabelAttrs))
            attr.append(NSAttributedString(
                string: "   \(Int(win.pixelSize.width)) × \(Int(win.pixelSize.height)) px",
                attributes: Self.dimUnitAttrs
            ))
            let tSize = attr.size()
            self.attributed = attr
            self.textSize = tSize
            self.pillSize = CGSize(width: ceil(tSize.width) + 38, height: ceil(tSize.height) + 14)
        }

        var x = win.localRect.minX + 12
        var y = win.localRect.maxY + 10
        if y + pillSize.height > containerBounds.maxY - 10 {
            y = win.localRect.maxY - pillSize.height - 12
        }
        x = max(containerBounds.minX + 12, min(containerBounds.maxX - pillSize.width - 12, x))
        y = max(containerBounds.minY + 12, min(containerBounds.maxY - pillSize.height - 12, y))

        let targetFrame = CGRect(
            x: floor(x) - Self.shadowPad,
            y: floor(y) - Self.shadowPad,
            width: pillSize.width + Self.shadowPad * 2,
            height: pillSize.height + Self.shadowPad * 2
        )
        if frame != targetFrame {
            frame = targetFrame
        }
        isHidden = false
        if changed {
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let attributed else { return }
        let pillRect = CGRect(origin: CGPoint(x: Self.shadowPad, y: Self.shadowPad), size: pillSize)
        let cgPath = CGPath(roundedRect: pillRect, cornerWidth: pillSize.height / 2, cornerHeight: pillSize.height / 2, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 14, color: Self.shadowColor)
        ctx.addPath(cgPath)
        ctx.setFillColor(Self.bgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cgPath)
        ctx.setStrokeColor(Self.accentBorderColor)
        ctx.setLineWidth(1.0)
        ctx.strokePath()
        ctx.restoreGState()

        let dotRect = CGRect(x: pillRect.minX + 12, y: pillRect.midY - 3.5, width: 7, height: 7)
        ctx.saveGState()
        ctx.setFillColor(Self.accentColor.cgColor)
        ctx.fillEllipse(in: dotRect)
        ctx.restoreGState()

        attributed.draw(at: CGPoint(
            x: pillRect.minX + 26,
            y: pillRect.minY + (pillRect.height - textSize.height) / 2
        ))
    }
}

/// Compact Neutral Carbon HUD pill showing live Screen Ruler `W × H pt` & pixel dimensions.
@MainActor
private final class OverlayRulerBadgeView: NSView {
    private static let shadowPad: CGFloat = 14
    private static let shadowColor = NSColor.black.withAlphaComponent(0.48).cgColor
    private static let bgColor = StudioTheme.hudSurface.cgColor
    private static let borderColor = StudioTheme.hairlineStrong.cgColor
    private static let primaryAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
        .foregroundColor: StudioTheme.textPrimary,
    ]
    private static let secondaryAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium),
        .foregroundColor: StudioTheme.textSecondary,
    ]

    private var attributed: NSAttributedString?
    private var textSize: CGSize = .zero
    private var pillSize: CGSize = .zero
    private var lastKey: String = ""

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(measurement: RulerMeasurement, near cursor: CGPoint, in containerBounds: CGRect) {
        let key = "\(measurement.widthPt)x\(measurement.heightPt)-\(measurement.widthPx)x\(measurement.heightPx)"
        let changed = (key != lastKey)
        if changed {
            lastKey = key
            let attr = NSMutableAttributedString()
            attr.append(NSAttributedString(string: "\(measurement.widthPt) × \(measurement.heightPt) pt", attributes: Self.primaryAttrs))
            attr.append(NSAttributedString(string: "  ·  \(measurement.widthPx)×\(measurement.heightPx) px", attributes: Self.secondaryAttrs))
            let tSize = attr.size()
            self.attributed = attr
            self.textSize = tSize
            self.pillSize = CGSize(width: ceil(tSize.width) + 22, height: ceil(tSize.height) + 12)
        }

        let offset: CGFloat = 18
        var x = cursor.x + offset
        var y = cursor.y + offset
        if x + pillSize.width > containerBounds.maxX - 10 {
            x = cursor.x - pillSize.width - offset
        }
        if y + pillSize.height > containerBounds.maxY - 10 {
            y = cursor.y - pillSize.height - offset
        }
        x = max(containerBounds.minX + 10, min(containerBounds.maxX - pillSize.width - 10, floor(x)))
        y = max(containerBounds.minY + 10, min(containerBounds.maxY - pillSize.height - 10, floor(y)))

        let target = CGRect(
            x: x - Self.shadowPad,
            y: y - Self.shadowPad,
            width: pillSize.width + Self.shadowPad * 2,
            height: pillSize.height + Self.shadowPad * 2
        )
        if frame != target {
            frame = target
        }
        isHidden = false
        if changed { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let attributed else { return }
        let pillRect = CGRect(origin: CGPoint(x: Self.shadowPad, y: Self.shadowPad), size: pillSize)
        let cgPath = CGPath(roundedRect: pillRect, cornerWidth: 8, cornerHeight: 8, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: Self.shadowColor)
        ctx.addPath(cgPath)
        ctx.setFillColor(Self.bgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cgPath)
        ctx.setStrokeColor(Self.borderColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
        ctx.restoreGState()

        attributed.draw(at: CGPoint(
            x: pillRect.minX + 11,
            y: pillRect.minY + (pillRect.height - textSize.height) / 2
        ))
    }
}

/// Lightweight active-stroke / draft overlay sized strictly to `selectionRect`.
@MainActor
private final class OverlayAnnotationDraftView: NSView {
    struct LiveStrokeStyle {
        let isHighlighter: Bool
        let color: AnnotationColor
        let lineWidth: CGFloat
    }

    var selectionOrigin: CGPoint = .zero
    var selectionRect: CGRect = .zero
    var viewSize: CGSize = .zero
    weak var sourceImageRef: CGImage?

    var unifiedItems: [AnnotationItem]?
    var draftItem: AnnotationItem?
    var liveStrokeStyle: LiveStrokeStyle?
    private(set) var liveStrokePoints: [CGPoint] = []

    var mosaicProvider: ((CGRect, CGFloat) -> CGImage?)?
    var blurProvider: ((CGRect, CGFloat) -> CGImage?)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func beginLiveStroke(at point: CGPoint, style: LiveStrokeStyle) {
        liveStrokePoints.removeAll(keepingCapacity: true)
        liveStrokePoints.append(point)
        liveStrokeStyle = style
        draftItem = nil
        unifiedItems = nil
        isHidden = false
        needsDisplay = true
    }

    func appendLiveStrokePoint(_ point: CGPoint) -> Bool {
        if let last = liveStrokePoints.last, hypot(point.x - last.x, point.y - last.y) < 1.5 {
            return false
        }
        liveStrokePoints.append(point)
        needsDisplay = true
        return true
    }

    func finishLiveStroke() -> AnnotationItem? {
        defer {
            liveStrokePoints.removeAll(keepingCapacity: false)
            liveStrokeStyle = nil
            isHidden = true
        }
        guard let style = liveStrokeStyle, !liveStrokePoints.isEmpty else { return nil }
        if style.isHighlighter {
            return .highlighter(points: liveStrokePoints, color: style.color, lineWidth: style.lineWidth)
        }
        return .pen(points: liveStrokePoints, color: style.color, lineWidth: style.lineWidth)
    }

    func clearDraft() {
        liveStrokePoints.removeAll(keepingCapacity: false)
        liveStrokeStyle = nil
        draftItem = nil
        unifiedItems = nil
        isHidden = true
    }

    func teardown() {
        clearDraft()
        sourceImageRef = nil
        mosaicProvider = nil
        blurProvider = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: -selectionOrigin.x, y: -selectionOrigin.y)

        if let unifiedItems {
            AnnotationRenderer.drawAll(
                unifiedItems,
                draft: draftItem,
                within: selectionRect,
                in: ctx,
                sourceImage: sourceImageRef,
                viewSize: viewSize,
                mosaicTileProvider: mosaicProvider,
                blurTileProvider: blurProvider
            )
        } else if let style = liveStrokeStyle, !liveStrokePoints.isEmpty {
            AnnotationRenderer.drawLiveStroke(
                points: liveStrokePoints,
                isHighlighter: style.isHighlighter,
                color: style.color,
                lineWidth: style.lineWidth,
                in: ctx
            )
        } else if let draftItem {
            AnnotationRenderer.draw(
                draftItem,
                in: ctx,
                sourceImage: sourceImageRef,
                viewSize: viewSize,
                mosaicTileProvider: mosaicProvider,
                blurTileProvider: blurProvider
            )
        }

        ctx.restoreGState()
    }
}

/// Selection-sized annotation container: caches committed items in a GPU `CALayer` bitmap so dragging
/// shapes or strokes never re-rasterizes prior annotations or touches pixels outside `selectionRect`.
@MainActor
private final class OverlayAnnotationCanvasView: NSView {
    private static let sRGBSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private let committedLayer = CALayer()
    let draftView = OverlayAnnotationDraftView(frame: .zero)
    private var cachedRect: CGRect = .zero
    private var cachedItemCount: Int = -1
    private var hasCommittedContent = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.masksToBounds = true
        layer?.actions = ["bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]

        committedLayer.isOpaque = false
        committedLayer.contentsGravity = .resize
        committedLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "hidden": NSNull()]
        layer?.addSublayer(committedLayer)

        draftView.autoresizingMask = [.width, .height]
        addSubview(draftView)
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func updateGeometry(_ rect: CGRect, viewSize: CGSize, sourceImage: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if frame != rect {
            frame = rect
        }
        committedLayer.frame = bounds
        draftView.frame = bounds
        draftView.selectionOrigin = rect.origin
        draftView.selectionRect = rect
        draftView.viewSize = viewSize
        draftView.sourceImageRef = sourceImage
        CATransaction.commit()
    }

    func rebuildCommitted(
        items: [AnnotationItem],
        selectionRect: CGRect,
        scaleFactor: CGFloat,
        sourceImage: CGImage?,
        viewSize: CGSize,
        mosaicProvider: @escaping (CGRect, CGFloat) -> CGImage?,
        blurProvider: @escaping (CGRect, CGFloat) -> CGImage?
    ) {
        guard !items.isEmpty, selectionRect.width >= 1, selectionRect.height >= 1 else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            committedLayer.contents = nil
            committedLayer.isHidden = true
            CATransaction.commit()
            hasCommittedContent = false
            cachedItemCount = 0
            cachedRect = .zero
            isHidden = draftView.isHidden
            return
        }

        let pxW = max(1, Int((selectionRect.width * scaleFactor).rounded()))
        let pxH = max(1, Int((selectionRect.height * scaleFactor).rounded()))
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: pxW * 4,
            space: Self.sRGBSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return
        }

        ctx.scaleBy(x: scaleFactor, y: scaleFactor)
        ctx.translateBy(x: -selectionRect.minX, y: -selectionRect.minY)
        AnnotationRenderer.drawAll(
            items,
            draft: nil,
            within: selectionRect,
            in: ctx,
            sourceImage: sourceImage,
            viewSize: viewSize,
            mosaicTileProvider: mosaicProvider,
            blurTileProvider: blurProvider
        )

        let rendered = ctx.makeImage()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        committedLayer.contents = rendered
        committedLayer.contentsScale = scaleFactor
        committedLayer.frame = bounds
        committedLayer.isHidden = (draftView.unifiedItems != nil)
        CATransaction.commit()

        hasCommittedContent = (rendered != nil)
        cachedItemCount = items.count
        cachedRect = selectionRect
        isHidden = false
    }

    func setCommittedHidden(_ hidden: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        committedLayer.isHidden = hidden || !hasCommittedContent
        CATransaction.commit()
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        committedLayer.contents = nil
        committedLayer.isHidden = true
        CATransaction.commit()
        hasCommittedContent = false
        cachedItemCount = -1
        cachedRect = .zero
        draftView.clearDraft()
        isHidden = true
    }

    func teardown() {
        clear()
        draftView.teardown()
    }
}

// MARK: - Interactive Selection & Live Annotation Canvas

@MainActor
final class SelectionView: NSView, NSTextFieldDelegate {
    private enum DragMode {
        case none
        case creatingSelection(anchor: CGPoint)
        case movingSelection(startMouse: CGPoint, originalRect: CGRect)
        case resizingSelection(handle: ResizeHandle, originalRect: CGRect)
        case drawingShape(tool: AnnotationTool, anchor: CGPoint)
        case drawingPen
        case drawingHighlighter
    }

    private struct MosaicCacheKey: Hashable {
        let x: Int
        let y: Int
        let w: Int
        let h: Int
        let block: Int

        init(rect: CGRect, blockSize: CGFloat) {
            self.x = Int(rect.origin.x.rounded())
            self.y = Int(rect.origin.y.rounded())
            self.w = Int(rect.size.width.rounded())
            self.h = Int(rect.size.height.rounded())
            self.block = Int(blockSize.rounded())
        }
    }

    // Cached static colors for zero-churn 120 FPS GPU layer updates.
    @MainActor
    private enum DrawCache {
        static let scrimColor = NSColor.black.withAlphaComponent(0.40).cgColor
        static let crosshairColor = NSColor.white.withAlphaComponent(0.36).cgColor
        static let eyedropperCrosshairColor = NSColor(srgbRed: 1.0, green: 0.34, blue: 0.48, alpha: 0.55).cgColor
        static let darkHaloColor = NSColor.black.withAlphaComponent(0.48).cgColor
        static let selectionStrokeColor = NSColor.white.withAlphaComponent(0.96).cgColor
        static let selectionAccentColor = NSColor(srgbRed: 0.30, green: 0.84, blue: 1.0, alpha: 1.0).cgColor
        static let ocrStrokeColor = NSColor(srgbRed: 0.25, green: 0.86, blue: 1.0, alpha: 1.0).cgColor
        static let loupeReticleCoral = NSColor(srgbRed: 1.0, green: 0.30, blue: 0.45, alpha: 1.0).cgColor
        static let snapGuideColor = NSColor(srgbRed: 0.24, green: 0.88, blue: 1.0, alpha: 0.92).cgColor
        static let snapGuideGlow = NSColor(srgbRed: 0.16, green: 0.72, blue: 1.0, alpha: 0.65).cgColor
        static let handleShadowColor = NSColor.black.withAlphaComponent(0.48).cgColor
        static let handleHoverFill = NSColor(srgbRed: 0.14, green: 0.58, blue: 1.0, alpha: 1.0).cgColor
        static let handleIdleStroke = NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 0.96).cgColor
    }

    private let mode: OverlayMode
    private var frozenImage: CGImage?
    private var pixelSampler: FastPixelSampler?
    private weak var screenRef: NSScreen?

    // Smart Window Detection & Live Screen Ruler state
    private var detectedWindows: [DetectedWindow]
    private var hasLoadedWindows: Bool
    private var onRequestWindows: (() -> [DetectedWindow])?
    private var isWindowPickMode: Bool
    private var isRulerMode: Bool
    private var latestRulerMeasurement: RulerMeasurement?
    private var isAutoRedacting = false
    private var hoveredWindow: DetectedWindow?
    private var windowHighlightLayer: CAShapeLayer?

    private var selectionRect: CGRect?
    private var dragMode: DragMode = .none
    private var cursorPoint: CGPoint?
    private var hoveredHandle: ResizeHandle?
    private var latestSampledColor: SampledColor?
    private var trackingAreaRef: NSTrackingArea?
    private var launchRingLayer: CAShapeLayer?

    // Magnetic Figma alignment guides (active while dragging selection)
    private var activeSnapGuideX: CGFloat?
    private var activeSnapGuideY: CGFloat?

    // GPU Shape Layers (0 fullscreen CPU backing store!)
    private let scrimLayer = CAShapeLayer()
    private let crosshairLayer = CAShapeLayer()
    private let stampPreviewLayer = CAShapeLayer()
    private let rulerHaloLayer = CAShapeLayer()
    private let rulerLinesLayer = CAShapeLayer()
    private let snapGuideLayer = CAShapeLayer()
    private let selectionHaloLayer = CAShapeLayer()
    private let selectionFrameLayer = CAShapeLayer()
    private let selectionBracketsLayer = CAShapeLayer()
    private let handlesNormalLayer = CAShapeLayer()
    private let handleHoverLayer = CAShapeLayer()

    // Compact content-sized subviews
    private let annotationCanvas = OverlayAnnotationCanvasView(frame: .zero)
    private let loupeView = OverlayLoupeView()
    private let dimensionBadgeView = OverlayDimensionBadgeView()
    private let hintPillView = OverlayHintPillView()
    private let windowBadgeView = OverlayWindowBadgeView()
    private let rulerBadgeView = OverlayRulerBadgeView()

    // Annotation state (Red + Medium stroke by default)
    private var activeTool: AnnotationTool = .select
    private var activeColor: AnnotationColor = .red
    private var activeSize: StrokeSize = .medium
    private var history = AnnotationHistory()
    private var draftAnnotation: AnnotationItem?
    private var mosaicTileCache: [MosaicCacheKey: CGImage] = [:]
    private var blurTileCache: [MosaicCacheKey: CGImage] = [:]

    // 120Hz throttle/coalesce for expensive live blur/mosaic drags
    private var lastPrivacyTileTime: CFTimeInterval = 0
    private var lastDraftBlurTile: CGImage?
    private var lastDraftMosaicTile: CGImage?
    private var pendingPrivacyWorkItem: DispatchWorkItem?

    // On-demand inline text editor (nil unless actively placing text)
    private var activeTextField: NSTextField?
    private var activeTextOrigin: CGPoint?

    private var actionBar: FloatingActionBar?
    private var styleBar: StyleSubBar?

    var onSelectionStarted: (() -> Void)?
    var onAction: ((OverlayAction) -> Void)?

    init(
        frame: NSRect,
        image: CGImage,
        screen: NSScreen,
        mode: OverlayMode = .capture,
        detectedWindows: [DetectedWindow] = [],
        onRequestWindows: (() -> [DetectedWindow])? = nil
    ) {
        self.mode = mode
        self.frozenImage = image
        self.pixelSampler = FastPixelSampler(image: image)
        self.screenRef = screen
        self.detectedWindows = detectedWindows
        self.hasLoadedWindows = !detectedWindows.isEmpty || (mode == .windowCapture)
        self.onRequestWindows = onRequestWindows
        self.isWindowPickMode = (mode == .windowCapture)
        self.isRulerMode = (mode == .ruler)
        super.init(frame: frame)

        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor

        setupGPULayers()
        setupCompactSubviews()
        loupeView.configure(image: image, sampler: pixelSampler, mode: mode)
        updateScrimPath()
        updateHintPill()
    }

    private func setupGPULayers() {
        guard let root = layer else { return }
        let noActions: [String: CAAction] = [
            "path": NSNull(),
            "hidden": NSNull(),
            "bounds": NSNull(),
            "position": NSNull(),
            "strokeColor": NSNull(),
            "fillColor": NSNull(),
            "lineWidth": NSNull(),
        ]

        // 1. Scrim (even-odd cutout)
        scrimLayer.fillRule = .evenOdd
        scrimLayer.fillColor = DrawCache.scrimColor
        scrimLayer.actions = noActions
        root.addSublayer(scrimLayer)

        // 2. Crosshair (dashed pre-selection lines)
        crosshairLayer.fillColor = nil
        crosshairLayer.strokeColor = (mode == .eyedropper ? DrawCache.eyedropperCrosshairColor : DrawCache.crosshairColor)
        crosshairLayer.lineWidth = 0.9
        crosshairLayer.lineDashPattern = [4, 4]
        crosshairLayer.actions = noActions
        crosshairLayer.isHidden = true
        root.addSublayer(crosshairLayer)

        // 2a. Stamp viewfinder rectangle for 1-click Step 2 Before/After region matching
        stampPreviewLayer.fillColor = nil
        stampPreviewLayer.strokeColor = StudioTheme.accent.withAlphaComponent(0.92).cgColor
        stampPreviewLayer.lineWidth = 1.6
        stampPreviewLayer.lineDashPattern = [6, 4]
        stampPreviewLayer.actions = noActions
        stampPreviewLayer.isHidden = true
        root.addSublayer(stampPreviewLayer)

        // 2b. 120 FPS Screen Ruler measurement lines (dark contrast halo + crisp vermilion rays)
        rulerHaloLayer.fillColor = nil
        rulerHaloLayer.strokeColor = NSColor.black.withAlphaComponent(0.70).cgColor
        rulerHaloLayer.lineWidth = 3.2
        rulerHaloLayer.lineCap = .square
        rulerHaloLayer.actions = noActions
        rulerHaloLayer.isHidden = true
        root.addSublayer(rulerHaloLayer)

        rulerLinesLayer.fillColor = nil
        rulerLinesLayer.strokeColor = StudioTheme.vermilion.cgColor
        rulerLinesLayer.lineWidth = 1.4
        rulerLinesLayer.lineCap = .square
        rulerLinesLayer.actions = noActions
        rulerLinesLayer.isHidden = true
        root.addSublayer(rulerLinesLayer)

        // 3. Magnetic Figma alignment guides
        snapGuideLayer.fillColor = nil
        snapGuideLayer.strokeColor = DrawCache.snapGuideColor
        snapGuideLayer.lineWidth = 1.25
        snapGuideLayer.lineDashPattern = [5, 4]
        snapGuideLayer.shadowColor = DrawCache.snapGuideGlow
        snapGuideLayer.shadowOpacity = 1.0
        snapGuideLayer.shadowRadius = 6
        snapGuideLayer.shadowOffset = .zero
        snapGuideLayer.actions = noActions
        snapGuideLayer.isHidden = true
        root.addSublayer(snapGuideLayer)

        // 4. Selection dark halo
        selectionHaloLayer.fillColor = nil
        selectionHaloLayer.strokeColor = DrawCache.darkHaloColor
        selectionHaloLayer.lineWidth = 2.4
        selectionHaloLayer.actions = noActions
        selectionHaloLayer.isHidden = true
        root.addSublayer(selectionHaloLayer)

        // 5. Selection main crisp frame
        selectionFrameLayer.fillColor = nil
        selectionFrameLayer.strokeColor = (mode == .ocrOnly ? DrawCache.ocrStrokeColor : DrawCache.selectionStrokeColor)
        selectionFrameLayer.lineWidth = (mode == .ocrOnly ? 1.8 : 1.5)
        selectionFrameLayer.actions = noActions
        selectionFrameLayer.isHidden = true
        root.addSublayer(selectionFrameLayer)

        // 6. Luminous corner L-brackets
        selectionBracketsLayer.fillColor = nil
        selectionBracketsLayer.strokeColor = DrawCache.selectionAccentColor
        selectionBracketsLayer.lineWidth = 2.4
        selectionBracketsLayer.lineCap = .round
        selectionBracketsLayer.lineJoin = .round
        selectionBracketsLayer.actions = noActions
        selectionBracketsLayer.isHidden = true
        root.addSublayer(selectionBracketsLayer)

        // 7. Resize handles (idle)
        handlesNormalLayer.fillColor = NSColor.white.cgColor
        handlesNormalLayer.strokeColor = DrawCache.handleIdleStroke
        handlesNormalLayer.lineWidth = 1.4
        handlesNormalLayer.shadowColor = DrawCache.handleShadowColor
        handlesNormalLayer.shadowOpacity = 1.0
        handlesNormalLayer.shadowRadius = 3.5
        handlesNormalLayer.shadowOffset = CGSize(width: 0, height: -1)
        handlesNormalLayer.actions = noActions
        handlesNormalLayer.isHidden = true
        root.addSublayer(handlesNormalLayer)

        // 8. Hovered resize handle
        handleHoverLayer.fillColor = DrawCache.handleHoverFill
        handleHoverLayer.strokeColor = NSColor.white.cgColor
        handleHoverLayer.lineWidth = 1.5
        handleHoverLayer.shadowColor = DrawCache.handleShadowColor
        handleHoverLayer.shadowOpacity = 1.0
        handleHoverLayer.shadowRadius = 3.5
        handleHoverLayer.shadowOffset = CGSize(width: 0, height: -1)
        handleHoverLayer.actions = noActions
        handleHoverLayer.isHidden = true
        root.addSublayer(handleHoverLayer)
    }

    private func setupCompactSubviews() {
        annotationCanvas.draftView.mosaicProvider = { [weak self] rect, block in
            self?.draftMosaicTile(for: rect, blockSize: block)
        }
        annotationCanvas.draftView.blurProvider = { [weak self] rect, radius in
            self?.draftBlurTile(for: rect, radius: radius)
        }
        addSubview(annotationCanvas)
        addSubview(dimensionBadgeView)
        addSubview(windowBadgeView)
        addSubview(rulerBadgeView)
        addSubview(hintPillView)
        addSubview(loupeView)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrimLayer.frame = bounds
        crosshairLayer.frame = bounds
        stampPreviewLayer.frame = bounds
        rulerHaloLayer.frame = bounds
        rulerLinesLayer.frame = bounds
        snapGuideLayer.frame = bounds
        selectionHaloLayer.frame = bounds
        selectionFrameLayer.frame = bounds
        selectionBracketsLayer.frame = bounds
        handlesNormalLayer.frame = bounds
        handleHoverLayer.frame = bounds
        CATransaction.commit()
        updateScrimPath()
        updateHintPill()
    }

    private func ensureActionBar() -> FloatingActionBar {
        if let existing = actionBar { return existing }
        let bar = FloatingActionBar()
        bar.isHidden = true
        bar.onToolSelected = { [weak self] tool in self?.toggleTool(tool) }
        bar.onAutoRedact = { [weak self] in self?.performAutoRedact() }
        bar.onUndo = { [weak self] in self?.performUndo() }
        bar.onRedo = { [weak self] in self?.performRedo() }
        bar.onBeautify = { [weak self] in self?.emit(.beautify) }
        bar.onPin = { [weak self] in self?.emit(.pin) }
        bar.onOCR = { [weak self] in self?.emit(.ocr) }
        bar.onQuickSave = { [weak self] in self?.emit(.quickSave) }
        bar.onSaveAs = { [weak self] in self?.emit(.saveAs) }
        bar.onCopy = { [weak self] in self?.emit(.copy) }
        bar.onCancel = { [weak self] in self?.onAction?(.cancel) }
        addSubview(bar)
        actionBar = bar
        return bar
    }

    private func ensureStyleBar() -> StyleSubBar {
        if let existing = styleBar { return existing }
        let bar = StyleSubBar()
        bar.isHidden = true
        bar.onColorSelected = { [weak self] color in
            guard let self else { return }
            self.activeColor = color
            self.applyStyleToActiveTextField()
            self.updateDimensionBadge()
        }
        bar.onSizeSelected = { [weak self] size in
            guard let self else { return }
            self.activeSize = size
            self.applyStyleToActiveTextField()
        }
        addSubview(bar)
        styleBar = bar
        return bar
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    /// Smoothly fades in the dim overlay scrim and locks an animated precision target ring on the cursor.
    func animateEntrance(initialScreenCursor: NSPoint? = nil) {
        var cursorLocal: CGPoint?
        if let screenPt = initialScreenCursor, let win = window {
            let local = convert(win.convertPoint(fromScreen: screenPt), from: nil)
            if bounds.contains(local) {
                cursorPoint = local
                cursorLocal = local
                if isWindowPickMode {
                    updateHoveredWindow(at: local, animated: false)
                }
                updatePreSelectionVisuals()
            }
        }
        guard let layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = Float(0.0)
        fade.toValue = Float(1.0)
        fade.duration = 0.20
        fade.timingFunction = Motion.smoothOut
        layer.add(fade, forKey: "shotlite.scrimEntrance")

        if let pt = cursorLocal {
            animateLaunchTargetRing(at: pt)
        }
    }

    private func animateLaunchTargetRing(at point: CGPoint) {
        launchRingLayer?.removeFromSuperlayer()
        launchRingLayer = nil
        guard let hostLayer = layer else { return }

        let radius: CGFloat = 46
        let ring = CAShapeLayer()
        ring.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        ring.position = point
        ring.path = CGPath(ellipseIn: ring.bounds, transform: nil)
        ring.fillColor = NSColor.clear.cgColor
        ring.strokeColor = (mode == .eyedropper
            ? DrawCache.loupeReticleCoral
            : DrawCache.selectionAccentColor)
        ring.lineWidth = 2.6
        ring.shadowColor = ring.strokeColor
        ring.shadowOpacity = 0.85
        ring.shadowRadius = 8
        ring.shadowOffset = .zero
        hostLayer.addSublayer(ring)
        launchRingLayer = ring

        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1.0
        shrink.toValue = 0.22
        shrink.duration = 0.36
        shrink.timingFunction = Motion.snappyOut
        shrink.fillMode = .forwards
        shrink.isRemovedOnCompletion = false

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.95
        fade.toValue = 0.0
        fade.duration = 0.36
        fade.timingFunction = Motion.smoothOut
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false

        ring.add(shrink, forKey: "ringShrink")
        ring.add(fade, forKey: "ringFade")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) { [weak self, weak ring] in
            MainActor.assumeIsolated {
                ring?.removeFromSuperlayer()
                if self?.launchRingLayer === ring {
                    self?.launchRingLayer = nil
                }
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    func clearSelection() {
        discardTextField()
        pendingPrivacyWorkItem?.cancel()
        pendingPrivacyWorkItem = nil
        lastDraftBlurTile = nil
        lastDraftMosaicTile = nil
        selectionRect = nil
        hoveredHandle = nil
        hoveredWindow = nil
        hideWindowHighlightLayer()
        activeSnapGuideX = nil
        activeSnapGuideY = nil
        dragMode = .none
        activeTool = .select
        draftAnnotation = nil
        history.clear()
        mosaicTileCache.removeAll(keepingCapacity: false)
        blurTileCache.removeAll(keepingCapacity: false)
        annotationCanvas.clear()
        actionBar?.isHidden = true
        styleBar?.isHidden = true
        updateSelectionVisuals(annotationsChanged: false)
        updatePreSelectionVisuals()
    }

    /// Deterministically releases the fullscreen CGImage, mosaic/blur caches, window layers, tracking areas, and closures.
    func teardown() {
        discardTextField()
        pendingPrivacyWorkItem?.cancel()
        pendingPrivacyWorkItem = nil
        lastDraftBlurTile = nil
        lastDraftMosaicTile = nil
        frozenImage = nil
        pixelSampler = nil
        draftAnnotation = nil
        hoveredHandle = nil
        hoveredWindow = nil
        detectedWindows.removeAll(keepingCapacity: false)
        onRequestWindows = nil
        hideWindowHighlightLayer()
        activeSnapGuideX = nil
        activeSnapGuideY = nil
        latestSampledColor = nil
        history.clear()
        mosaicTileCache.removeAll(keepingCapacity: false)
        blurTileCache.removeAll(keepingCapacity: false)
        annotationCanvas.teardown()
        loupeView.teardown()
        onSelectionStarted = nil
        onAction = nil
        actionBar?.teardown()
        actionBar?.removeFromSuperview()
        actionBar = nil
        styleBar?.teardown()
        styleBar?.removeFromSuperview()
        styleBar = nil
        launchRingLayer?.removeAllAnimations()
        launchRingLayer?.removeFromSuperlayer()
        launchRingLayer = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }

    private func toggleWindowPickMode() {
        guard selectionRect == nil, mode.supportsWindowPickToggle else { return }
        if isRulerMode {
            isRulerMode = false
            hideRulerVisuals()
        }
        isWindowPickMode.toggle()
        if isWindowPickMode && !hasLoadedWindows {
            detectedWindows = onRequestWindows?() ?? []
            hasLoadedWindows = true
        }
        SoundFX.playTick()
        if isWindowPickMode, let pt = cursorPoint {
            updateHoveredWindow(at: pt, animated: true)
        } else {
            hoveredWindow = nil
            hideWindowHighlightLayer()
        }
        if let pt = cursorPoint {
            updateCursor(at: pt)
        }
        updateScrimPath()
        updatePreSelectionVisuals()
        updateHintPill()
        updateWindowBadge()
    }

    private func toggleRulerMode() {
        guard selectionRect == nil, mode.isInteractiveCapture || mode == .ruler else { return }
        isRulerMode.toggle()
        if isRulerMode {
            isWindowPickMode = false
            hoveredWindow = nil
            hideWindowHighlightLayer()
        } else {
            hideRulerVisuals()
        }
        SoundFX.playTick()
        updateScrimPath()
        updatePreSelectionVisuals()
        updateHintPill()
        updateWindowBadge()
    }

    private func hideRulerVisuals() {
        latestRulerMeasurement = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rulerHaloLayer.isHidden = true
        rulerLinesLayer.isHidden = true
        CATransaction.commit()
        rulerBadgeView.isHidden = true
    }

    private func updateRulerVisuals(at pt: CGPoint) {
        guard let image = frozenImage,
              let sampler = pixelSampler,
              let px = PixelSampler.pixelPoint(
                  for: pt,
                  viewSize: bounds.size,
                  imageWidth: image.width,
                  imageHeight: image.height
              ) else {
            hideRulerVisuals()
            return
        }

        let scale = max(1.0, screenRef?.backingScaleFactor ?? window?.backingScaleFactor ?? 2.0)
        guard let m = PixelRuler.measure(in: sampler, pixelX: px.x, pixelY: px.y, scaleFactor: scale) else {
            hideRulerVisuals()
            return
        }
        latestRulerMeasurement = m

        let scaleX = bounds.width / max(1, CGFloat(image.width))
        let scaleY = bounds.height / max(1, CGFloat(image.height))

        let cx = CGFloat(m.cursorX) * scaleX
        let cy = bounds.height - CGFloat(m.cursorY) * scaleY
        let leftX = CGFloat(m.leftX) * scaleX
        let rightX = CGFloat(m.rightX + 1) * scaleX
        let topY = bounds.height - CGFloat(m.topY) * scaleY
        let bottomY = bounds.height - CGFloat(m.bottomY + 1) * scaleY

        let tick: CGFloat = 5.0
        let path = CGMutablePath()
        // Horizontal span + end ticks
        path.move(to: CGPoint(x: leftX, y: cy))
        path.addLine(to: CGPoint(x: rightX, y: cy))
        path.move(to: CGPoint(x: leftX, y: cy - tick))
        path.addLine(to: CGPoint(x: leftX, y: cy + tick))
        path.move(to: CGPoint(x: rightX, y: cy - tick))
        path.addLine(to: CGPoint(x: rightX, y: cy + tick))

        // Vertical span + end ticks
        path.move(to: CGPoint(x: cx, y: bottomY))
        path.addLine(to: CGPoint(x: cx, y: topY))
        path.move(to: CGPoint(x: cx - tick, y: bottomY))
        path.addLine(to: CGPoint(x: cx + tick, y: bottomY))
        path.move(to: CGPoint(x: cx - tick, y: topY))
        path.addLine(to: CGPoint(x: cx + tick, y: topY))

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rulerHaloLayer.path = path
        rulerHaloLayer.isHidden = false
        rulerLinesLayer.path = path
        rulerLinesLayer.isHidden = false
        CATransaction.commit()

        rulerBadgeView.update(measurement: m, near: pt, in: bounds)
    }

    private func performAutoRedact() {
        guard !isAutoRedacting,
              let sel = selectionRect,
              sel.width >= 8,
              sel.height >= 8,
              let image = frozenImage,
              let screen = screenRef else { return }

        commitTextFieldIfNeeded()
        guard let crop = AnnotationRenderer.renderAnnotatedCrop(
            sourceImage: image,
            selectionRect: sel,
            viewSize: bounds.size,
            items: history.items
        ) else { return }

        isAutoRedacting = true
        actionBar?.setAutoRedacting(true)
        SoundFX.playTick()

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isAutoRedacting = false
                self.actionBar?.setAutoRedacting(false)
            }
            do {
                let lines = try await OCRRunner.recognizeBoxes(from: crop)
                guard self.frozenImage != nil, let currentSel = self.selectionRect else { return }
                let matches = PIIRedactor.detectSensitiveRegions(in: lines)
                if matches.isEmpty {
                    ToastHUD.shared.show(
                        message: L10n.text(en: "No sensitive data detected", tr: "Hassas veri bulunamadı"),
                        symbolName: "checkmark.shield",
                        accent: .info,
                        on: screen
                    )
                    return
                }
                let redactions = PIIRedactor.toOverlayAnnotations(
                    matches: matches,
                    selectionRect: currentSel,
                    tool: .blur
                )
                for item in redactions {
                    self.history.append(item)
                }
                self.refreshToolbars(animateActionBar: false, animateStyleBar: false)
                self.rebuildCommittedAnnotations()
                SoundFX.playShutter()
                ToastHUD.shared.show(
                    message: L10n.text(
                        en: "Redacted \(matches.count) sensitive item(s) · ⌘Z to undo",
                        tr: "\(matches.count) hassas veri sansürlendi · ⌘Z ile geri al"
                    ),
                    symbolName: "lock.shield.fill",
                    accent: .success,
                    on: screen
                )
            } catch {
                ToastHUD.shared.show(
                    message: error.localizedDescription,
                    symbolName: "xmark.circle.fill",
                    accent: .error,
                    on: screen
                )
            }
        }
    }

    private func updateHoveredWindow(at point: CGPoint, animated: Bool) {
        let next = WindowDetector.window(at: point, in: detectedWindows)
        guard next != hoveredWindow else { return }
        hoveredWindow = next
        if let win = next {
            showWindowHighlightLayer(for: win.localRect, animated: animated)
        } else {
            hideWindowHighlightLayer()
        }
        updateScrimPath()
        updateWindowBadge()
    }

    private func showWindowHighlightLayer(for rect: CGRect, animated: Bool) {
        guard let hostLayer = layer else { return }
        let path = CGPath(roundedRect: rect, cornerWidth: 11, cornerHeight: 11, transform: nil)
        if let existing = windowHighlightLayer {
            CATransaction.begin()
            CATransaction.setAnimationDuration(animated ? 0.16 : 0.0)
            CATransaction.setAnimationTimingFunction(Motion.snappyOut)
            existing.path = path
            existing.opacity = 1.0
            CATransaction.commit()
            return
        }
        let shape = CAShapeLayer()
        shape.path = path
        shape.fillColor = NSColor.white.withAlphaComponent(0.06).cgColor
        shape.strokeColor = NSColor.white.withAlphaComponent(0.88).cgColor
        shape.lineWidth = 2.0
        shape.shadowColor = NSColor.black.cgColor
        shape.shadowOpacity = 0.30
        shape.shadowRadius = 4
        shape.shadowOffset = .zero
        hostLayer.insertSublayer(shape, above: scrimLayer)
        windowHighlightLayer = shape
    }

    private func hideWindowHighlightLayer() {
        windowHighlightLayer?.removeAllAnimations()
        windowHighlightLayer?.removeFromSuperlayer()
        windowHighlightLayer = nil
    }

    // MARK: - Tool & History Controls

    private func toggleTool(_ tool: AnnotationTool) {
        commitTextFieldIfNeeded()
        let wasHidden = styleBar?.isHidden ?? true
        activeTool = (activeTool == tool) ? .select : tool
        // Smart default: switch to luminous yellow when activating Highlighter for the first time from red
        if activeTool == .highlighter && activeColor == .red {
            activeColor = .yellow
        }
        hoveredHandle = nil
        refreshToolbars(animateActionBar: false, animateStyleBar: wasHidden && activeTool != .select)
        if let pt = cursorPoint {
            updateCursor(at: pt)
        }
        updateHandlesVisuals()
        updateDimensionBadge()
    }

    private func performUndo() {
        commitTextFieldIfNeeded()
        if history.undo() != nil {
            refreshToolbars(animateActionBar: false, animateStyleBar: false)
            rebuildCommittedAnnotations()
        }
    }

    private func performRedo() {
        commitTextFieldIfNeeded()
        if history.redo() != nil {
            refreshToolbars(animateActionBar: false, animateStyleBar: false)
            rebuildCommittedAnnotations()
        }
    }

    private func refreshToolbars(animateActionBar: Bool = false, animateStyleBar: Bool = false) {
        guard let sel = selectionRect, mode.isInteractiveCapture else {
            actionBar?.isHidden = true
            styleBar?.isHidden = true
            return
        }
        let aBar = ensureActionBar()
        aBar.updateState(activeTool: activeTool, canUndo: history.canUndo, canRedo: history.canRedo)
        repositionToolbars(for: sel, animateActionBar: animateActionBar, animateStyleBar: animateStyleBar)
    }

    private func repositionToolbars(for rect: CGRect, animateActionBar: Bool, animateStyleBar: Bool) {
        let aBar = ensureActionBar()
        aBar.layoutSubtreeIfNeeded()
        let barSize = aBar.fittingSize
        let barFrame = SelectionGeometry.toolbarFrame(
            size: barSize,
            for: rect,
            within: bounds,
            gap: 12,
            margin: 14
        )
        aBar.frame = barFrame
        aBar.layoutSubtreeIfNeeded()

        if animateActionBar && !aBar.isHidden {
            let isBelow = barFrame.maxY <= rect.minY + 1
            Motion.animateSpringPopIn(
                aBar.layer,
                bounds: aBar.bounds,
                fromYOffset: isBelow ? 18 : -18,
                fromScale: 0.84,
                stiffness: 330,
                damping: 18
            )
        }

        if activeTool != .select {
            let sBar = ensureStyleBar()
            sBar.update(
                tool: activeTool,
                color: activeColor,
                size: activeSize,
                nextStepNumber: history.nextStepNumber
            )
            let subSize = sBar.fittingSize
            let subX = max(bounds.minX + 14, min(bounds.maxX - 14 - subSize.width, barFrame.minX))
            let belowSubY = barFrame.minY - 8 - subSize.height
            let aboveSubY = barFrame.maxY + 8
            let placeBelow = belowSubY >= bounds.minY + 10
            let subY = placeBelow ? belowSubY : min(bounds.maxY - 10 - subSize.height, aboveSubY)
            sBar.frame = CGRect(x: floor(subX), y: floor(subY), width: subSize.width, height: subSize.height)
            sBar.layoutSubtreeIfNeeded()
            sBar.isHidden = aBar.isHidden

            if animateStyleBar && !sBar.isHidden {
                Motion.animateSpringPopIn(
                    sBar.layer,
                    bounds: sBar.bounds,
                    fromYOffset: placeBelow ? 14 : -14,
                    fromScale: 0.86,
                    stiffness: 350,
                    damping: 19
                )
            }
        } else {
            styleBar?.isHidden = true
        }
    }

    // MARK: - Inline Text Input

    private func beginTextInput(at point: CGPoint) {
        commitTextFieldIfNeeded()
        guard let sel = selectionRect else { return }

        let fontSize = activeSize.fontSize
        let fieldHeight = ceil(fontSize * 1.45) + 8
        let maxW = max(130, sel.maxX - point.x - 6)
        let clampedX = max(sel.minX + 4, min(sel.maxX - 88, point.x))
        let clampedY = max(sel.minY + 4, min(sel.maxY - fieldHeight - 4, point.y - fieldHeight / 2))

        let tf = NSTextField(frame: NSRect(x: clampedX, y: clampedY, width: min(260, maxW), height: fieldHeight))
        tf.isBezeled = false
        tf.drawsBackground = true
        tf.backgroundColor = NSColor.black.withAlphaComponent(0.45)
        tf.focusRingType = .none
        tf.wantsLayer = true
        tf.layer?.cornerRadius = 6
        tf.layer?.borderWidth = 1.25
        tf.layer?.borderColor = NSColor.white.withAlphaComponent(0.78).cgColor
        tf.placeholderString = L10n.text(en: "Text…", tr: "Metin…")
        tf.delegate = self
        tf.target = self
        tf.action = #selector(textFieldSubmitted(_:))

        activeTextField = tf
        activeTextOrigin = CGPoint(x: clampedX + 4, y: clampedY + ceil(fontSize * 0.30) + 3)
        applyStyleToActiveTextField()

        addSubview(tf)
        window?.makeFirstResponder(tf)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let tf = activeTextField, let sel = selectionRect else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: tf.font ?? NSFont.systemFont(ofSize: activeSize.fontSize, weight: .bold)
        ]
        let textW = (tf.stringValue as NSString).size(withAttributes: attrs).width + 26
        let maxAvailable = max(130, sel.maxX - tf.frame.minX - 6)
        let newW = max(130, min(maxAvailable, ceil(textW)))
        if abs(newW - tf.frame.width) > 2 {
            tf.frame.size.width = newW
        }
    }

    private func applyStyleToActiveTextField() {
        guard let tf = activeTextField else { return }
        let font = NSFont.systemFont(ofSize: activeSize.fontSize, weight: .bold)
        tf.font = font
        tf.textColor = NSColor(cgColor: activeColor.cgColor) ?? .systemRed
    }

    @objc private func textFieldSubmitted(_ sender: NSTextField) {
        commitTextFieldIfNeeded()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            discardTextField()
            window?.makeFirstResponder(self)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitTextFieldIfNeeded()
            return true
        }
        return false
    }

    private func commitTextFieldIfNeeded() {
        guard let tf = activeTextField, let origin = activeTextOrigin else { return }
        let content = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        discardTextField()
        window?.makeFirstResponder(self)
        if !content.isEmpty {
            history.append(.text(origin: origin, content: content, color: activeColor, fontSize: activeSize.fontSize))
            refreshToolbars(animateActionBar: false, animateStyleBar: false)
            rebuildCommittedAnnotations()
        }
    }

    private func discardTextField() {
        activeTextField?.removeFromSuperview()
        activeTextField = nil
        activeTextOrigin = nil
    }

    // MARK: - 120 FPS GPU Layer Updates (Zero Fullscreen CPU Draw)

    private func stampRect(centeredAt pt: CGPoint, size: CGSize) -> CGRect {
        let w = max(16, min(bounds.width, round(size.width)))
        let h = max(16, min(bounds.height, round(size.height)))
        let x = max(bounds.minX, min(bounds.maxX - w, round(pt.x - w * 0.5)))
        let y = max(bounds.minY, min(bounds.maxY - h, round(pt.y - h * 0.5)))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func updateScrimPath() {
        if isRulerMode && selectionRect == nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            scrimLayer.isHidden = true
            CATransaction.commit()
            return
        }
        let path = CGMutablePath()
        path.addRect(bounds)
        if let sel = selectionRect, sel.width >= 1, sel.height >= 1 {
            path.addRect(sel)
        } else if isWindowPickMode, let win = hoveredWindow {
            path.addPath(CGPath(roundedRect: win.localRect, cornerWidth: 11, cornerHeight: 11, transform: nil))
        } else if case .beforeAfterSelectSecond(let refSize) = mode,
                  let pt = cursorPoint,
                  bounds.contains(pt) {
            path.addRect(stampRect(centeredAt: pt, size: refSize))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrimLayer.isHidden = false
        scrimLayer.path = path
        CATransaction.commit()
    }

    private func updatePreSelectionVisuals() {
        guard selectionRect == nil else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            crosshairLayer.isHidden = true
            stampPreviewLayer.isHidden = true
            CATransaction.commit()
            hideRulerVisuals()
            loupeView.isHidden = true
            windowBadgeView.isHidden = true
            return
        }

        if isRulerMode {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            crosshairLayer.isHidden = true
            stampPreviewLayer.isHidden = true
            CATransaction.commit()
            loupeView.isHidden = true
            windowBadgeView.isHidden = true
            if let pt = cursorPoint, bounds.contains(pt) {
                updateRulerVisuals(at: pt)
            } else {
                hideRulerVisuals()
            }
            return
        }
        hideRulerVisuals()

        if isWindowPickMode {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            crosshairLayer.isHidden = true
            stampPreviewLayer.isHidden = true
            CATransaction.commit()
            loupeView.isHidden = true
            updateWindowBadge()
            return
        }

        windowBadgeView.isHidden = true

        guard let pt = cursorPoint, bounds.contains(pt), let image = frozenImage else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            crosshairLayer.isHidden = true
            stampPreviewLayer.isHidden = true
            CATransaction.commit()
            updateScrimPath()
            loupeView.isHidden = true
            return
        }

        if case .beforeAfterSelectSecond(let refSize) = mode {
            let sr = stampRect(centeredAt: pt, size: refSize)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stampPreviewLayer.path = CGPath(roundedRect: sr, cornerWidth: 2, cornerHeight: 2, transform: nil)
            stampPreviewLayer.isHidden = false
            CATransaction.commit()
            updateScrimPath()
        } else if !stampPreviewLayer.isHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stampPreviewLayer.isHidden = true
            CATransaction.commit()
        }

        // 1. Update GPU crosshair CAShapeLayer
        let gap: CGFloat = 14
        let path = CGMutablePath()
        if pt.y - gap > bounds.minY {
            path.move(to: CGPoint(x: pt.x, y: bounds.minY))
            path.addLine(to: CGPoint(x: pt.x, y: pt.y - gap))
        }
        if pt.y + gap < bounds.maxY {
            path.move(to: CGPoint(x: pt.x, y: pt.y + gap))
            path.addLine(to: CGPoint(x: pt.x, y: bounds.maxY))
        }
        if pt.x - gap > bounds.minX {
            path.move(to: CGPoint(x: bounds.minX, y: pt.y))
            path.addLine(to: CGPoint(x: pt.x - gap, y: pt.y))
        }
        if pt.x + gap < bounds.maxX {
            path.move(to: CGPoint(x: pt.x + gap, y: pt.y))
            path.addLine(to: CGPoint(x: bounds.maxX, y: pt.y))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        crosshairLayer.path = path
        crosshairLayer.isHidden = false
        CATransaction.commit()

        // 2. Sample pixel via zero-copy FastPixelSampler and move compact loupe subview
        let pixelCoords = PixelSampler.pixelPoint(
            for: pt,
            viewSize: bounds.size,
            imageWidth: image.width,
            imageHeight: image.height
        ) ?? (x: 0, y: 0)
        let sampled = pixelSampler?.sampleColor(pixelX: pixelCoords.x, pixelY: pixelCoords.y)
            ?? PixelSampler.sampleColor(in: image, pixelX: pixelCoords.x, pixelY: pixelCoords.y)
        latestSampledColor = sampled

        let container = loupeFrame(for: pt)
        loupeView.update(
            pixelX: pixelCoords.x,
            pixelY: pixelCoords.y,
            sampled: sampled,
            contentOrigin: container.origin
        )
    }

    private func updateSelectionVisuals(annotationsChanged: Bool) {
        updateScrimPath()
        updateHintPill()

        guard let sel = selectionRect, sel.width >= 1, sel.height >= 1 else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            selectionHaloLayer.isHidden = true
            selectionFrameLayer.isHidden = true
            selectionBracketsLayer.isHidden = true
            handlesNormalLayer.isHidden = true
            handleHoverLayer.isHidden = true
            snapGuideLayer.isHidden = true
            CATransaction.commit()
            dimensionBadgeView.isHidden = true
            annotationCanvas.isHidden = true
            return
        }

        // Hide pre-selection guides
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        crosshairLayer.isHidden = true
        stampPreviewLayer.isHidden = true
        CATransaction.commit()
        loupeView.isHidden = true
        windowBadgeView.isHidden = true

        // Update GPU selection frame & viewfinder corner brackets
        let framePath = CGPath(rect: sel, transform: nil)
        let haloPath = (mode == .ocrOnly) ? nil : CGPath(rect: sel.insetBy(dx: -0.5, dy: -0.5), transform: nil)

        var bracketsPath: CGPath?
        if mode != .ocrOnly && sel.width >= 36 && sel.height >= 36 {
            let arm: CGFloat = min(14, min(sel.width, sel.height) * 0.28)
            let out = sel.insetBy(dx: -1.0, dy: -1.0)
            let bp = CGMutablePath()
            bp.move(to: CGPoint(x: out.minX, y: out.minY + arm))
            bp.addLine(to: CGPoint(x: out.minX, y: out.minY))
            bp.addLine(to: CGPoint(x: out.minX + arm, y: out.minY))
            bp.move(to: CGPoint(x: out.maxX - arm, y: out.minY))
            bp.addLine(to: CGPoint(x: out.maxX, y: out.minY))
            bp.addLine(to: CGPoint(x: out.maxX, y: out.minY + arm))
            bp.move(to: CGPoint(x: out.minX, y: out.maxY - arm))
            bp.addLine(to: CGPoint(x: out.minX, y: out.maxY))
            bp.addLine(to: CGPoint(x: out.minX + arm, y: out.maxY))
            bp.move(to: CGPoint(x: out.maxX - arm, y: out.maxY))
            bp.addLine(to: CGPoint(x: out.maxX, y: out.maxY))
            bp.addLine(to: CGPoint(x: out.maxX, y: out.maxY - arm))
            bracketsPath = bp
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        selectionHaloLayer.path = haloPath
        selectionHaloLayer.isHidden = (haloPath == nil)
        selectionFrameLayer.path = framePath
        selectionFrameLayer.isHidden = false
        selectionBracketsLayer.path = bracketsPath
        selectionBracketsLayer.isHidden = (bracketsPath == nil)
        CATransaction.commit()

        updateSnapGuidesVisuals()
        updateHandlesVisuals()
        updateDimensionBadge()

        annotationCanvas.updateGeometry(sel, viewSize: bounds.size, sourceImage: frozenImage)
        if annotationsChanged || !history.items.isEmpty {
            rebuildCommittedAnnotations()
        } else {
            annotationCanvas.isHidden = annotationCanvas.draftView.isHidden
        }
    }

    private func updateSnapGuidesVisuals() {
        guard activeSnapGuideX != nil || activeSnapGuideY != nil else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            snapGuideLayer.isHidden = true
            CATransaction.commit()
            return
        }
        let path = CGMutablePath()
        if let gx = activeSnapGuideX {
            path.move(to: CGPoint(x: gx, y: bounds.minY))
            path.addLine(to: CGPoint(x: gx, y: bounds.maxY))
        }
        if let gy = activeSnapGuideY {
            path.move(to: CGPoint(x: bounds.minX, y: gy))
            path.addLine(to: CGPoint(x: bounds.maxX, y: gy))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        snapGuideLayer.path = path
        snapGuideLayer.isHidden = false
        CATransaction.commit()
    }

    private func updateHandlesVisuals() {
        guard let sel = selectionRect,
              sel.width >= 1, sel.height >= 1,
              mode.isInteractiveCapture,
              activeTool == .select else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            handlesNormalLayer.isHidden = true
            handleHoverLayer.isHidden = true
            CATransaction.commit()
            return
        }
        if case .creatingSelection = dragMode {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            handlesNormalLayer.isHidden = true
            handleHoverLayer.isHidden = true
            CATransaction.commit()
            return
        }

        let showHorizontalEdges = sel.width >= 48
        let showVerticalEdges = sel.height >= 48
        let normalPath = CGMutablePath()
        let hoverPath = CGMutablePath()
        var hasHover = false

        for handle in ResizeHandle.allCases {
            let isHovered = (handle == hoveredHandle)
            let target = isHovered ? hoverPath : normalPath
            let center = SelectionGeometry.handlePoint(handle, for: sel)

            switch handle {
            case .top, .bottom:
                guard showHorizontalEdges else { continue }
                let w: CGFloat = isHovered ? 18 : 14
                let h: CGFloat = isHovered ? 5.5 : 4.5
                let pill = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
                target.addRoundedRect(in: pill, cornerWidth: h / 2, cornerHeight: h / 2)

            case .left, .right:
                guard showVerticalEdges else { continue }
                let w: CGFloat = isHovered ? 5.5 : 4.5
                let h: CGFloat = isHovered ? 18 : 14
                let pill = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
                target.addRoundedRect(in: pill, cornerWidth: w / 2, cornerHeight: w / 2)

            case .topLeft, .topRight, .bottomLeft, .bottomRight:
                let radius: CGFloat = isHovered ? 5.6 : 4.3
                let dot = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                target.addEllipse(in: dot)
            }
            if isHovered { hasHover = true }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        handlesNormalLayer.path = normalPath
        handlesNormalLayer.isHidden = false
        handleHoverLayer.path = hasHover ? hoverPath : nil
        handleHoverLayer.isHidden = !hasHover
        CATransaction.commit()
    }

    private func updateDimensionBadge() {
        guard let sel = selectionRect, sel.width >= 1, sel.height >= 1, let image = frozenImage else {
            dimensionBadgeView.isHidden = true
            return
        }
        let crop = SelectionGeometry.cgImageCropRect(
            appKitRect: sel,
            viewSize: bounds.size,
            imagePixelWidth: image.width,
            imagePixelHeight: image.height
        )
        let w = Int(crop?.width ?? sel.width)
        let h = Int(crop?.height ?? sel.height)
        dimensionBadgeView.update(
            selectionRect: sel,
            pixelWidth: w,
            pixelHeight: h,
            mode: mode,
            activeTool: activeTool,
            activeColor: activeColor,
            in: bounds
        )
    }

    private func updateHintPill() {
        guard selectionRect == nil else {
            hintPillView.isHidden = true
            return
        }
        let hint: String
        if isRulerMode {
            hint = L10n.text(
                en: "Screen Ruler: Hover between elements · Click: Copy pt · ⇧Click: Copy px · Esc: Cancel",
                tr: "Ekran Cetveli: Öğeler arasında gez · Tık: pt kopyala · ⇧Tık: px kopyala · Esc: İptal"
            )
        } else if isWindowPickMode {
            hint = L10n.text(
                en: "Window Capture: Click any window  ·  Space: Area Mode  ·  Esc: Cancel",
                tr: "Pencere Yakala: Tek tıkla pencereyi seçin  ·  Space: Alan Modu  ·  Esc: İptal"
            )
        } else {
            switch mode {
            case .ocrOnly:
                hint = L10n.text(
                    en: "OCR: Drag over text to copy  ·  Esc: Cancel",
                    tr: "OCR: Metnini kopyalamak istediğiniz alanı sürükleyin  ·  Esc: İptal"
                )
            case .eyedropper:
                hint = L10n.text(
                    en: "Color Picker: Click any pixel to copy HEX  ·  Esc: Cancel",
                    tr: "Renk Seçici: Rengi HEX olarak kopyalamak için tıklayın  ·  Esc: İptal"
                )
            case .scrollSelect:
                hint = L10n.text(
                    en: "Scrolling Capture: Drag over the scrollable area  ·  Esc: Cancel",
                    tr: "Uzun Sayfa: Kaydırılabilir alanı sürükleyip seçin  ·  Esc: İptal"
                )
            case .beforeAfterSelect:
                hint = L10n.text(
                    en: "Before / After (1/2): Drag the 1st area  ·  Space: Window  ·  Esc: Cancel",
                    tr: "Önce / Sonra (1/2): 1. alanı seçin  ·  Space: Pencere  ·  Esc: İptal"
                )
            case .beforeAfterSelectSecond:
                hint = L10n.text(
                    en: "Before / After (2/2): Click to stamp exact size  ·  Drag custom area  ·  Space: Window  ·  Esc: Back",
                    tr: "Önce / Sonra (2/2): Tek tıkla aynı boyutta çek  ·  Sürükleyerek özel alan seç  ·  Space: Pencere  ·  Esc: Geri"
                )
            case .clipSelect:
                hint = L10n.text(
                    en: "Record Clip (MP4 / GIF): Drag area to record  ·  Space: Window  ·  Esc: Cancel",
                    tr: "Klip Kaydet (MP4 / GIF): Kaydedilecek alanı sürükle  ·  Space: Pencere  ·  Esc: İptal"
                )
            case .ruler:
                hint = L10n.text(
                    en: "Screen Ruler: Hover between elements · Click: Copy pt · Esc: Cancel",
                    tr: "Ekran Cetveli: Öğeler arasında gez · Tık: pt kopyala · Esc: İptal"
                )
            case .capture, .windowCapture:
                hint = L10n.text(
                    en: "Drag to select  ·  Space: Window  ·  L: Ruler  ·  C: Color  ·  Esc: Cancel",
                    tr: "Alan seçmek için sürükle  ·  Space: Pencere  ·  L: Cetvel  ·  C: Renk  ·  Esc: İptal"
                )
            }
        }
        hintPillView.update(text: hint, centerX: bounds.midX, bottomY: bounds.minY + 34)
    }

    private func updateWindowBadge() {
        if selectionRect == nil && isWindowPickMode {
            windowBadgeView.update(window: hoveredWindow, in: bounds)
        } else {
            windowBadgeView.isHidden = true
        }
    }

    private func rebuildCommittedAnnotations() {
        guard let sel = selectionRect, sel.width >= 1, sel.height >= 1 else {
            annotationCanvas.clear()
            return
        }
        let scaleFactor = screenRef?.backingScaleFactor ?? window?.backingScaleFactor ?? 2.0
        annotationCanvas.updateGeometry(sel, viewSize: bounds.size, sourceImage: frozenImage)
        annotationCanvas.rebuildCommitted(
            items: history.items,
            selectionRect: sel,
            scaleFactor: scaleFactor,
            sourceImage: frozenImage,
            viewSize: bounds.size,
            mosaicProvider: { [weak self] rect, block in
                self?.cachedMosaicTile(for: rect, blockSize: block, allowStore: true)
            },
            blurProvider: { [weak self] rect, radius in
                self?.cachedBlurTile(for: rect, radius: radius, allowStore: true)
            }
        )
    }

    private func updateDraftAnnotationVisuals() {
        guard let sel = selectionRect, sel.width >= 1, sel.height >= 1 else {
            annotationCanvas.draftView.clearDraft()
            return
        }
        annotationCanvas.updateGeometry(sel, viewSize: bounds.size, sourceImage: frozenImage)
        let draftView = annotationCanvas.draftView

        guard let draft = draftAnnotation else {
            draftView.draftItem = nil
            draftView.unifiedItems = nil
            draftView.isHidden = (draftView.liveStrokeStyle == nil)
            annotationCanvas.setCommittedHidden(false)
            annotationCanvas.isHidden = history.items.isEmpty && draftView.isHidden
            return
        }

        // Unified cutout pass needed when drafting a spotlight, or when drafting blur/mosaic beneath an existing spotlight.
        let needsUnifiedPass: Bool
        switch draft {
        case .spotlight:
            needsUnifiedPass = true
        case .blur, .mosaic:
            needsUnifiedPass = history.items.contains {
                if case .spotlight = $0 { return true }
                return false
            }
        default:
            needsUnifiedPass = false
        }

        draftView.draftItem = draft
        draftView.unifiedItems = needsUnifiedPass ? history.items : nil
        draftView.isHidden = false
        annotationCanvas.setCommittedHidden(needsUnifiedPass)
        annotationCanvas.isHidden = false
        draftView.needsDisplay = true
    }

    private func draftBlurTile(for rect: CGRect, radius: CGFloat) -> CGImage? {
        let now = CACurrentMediaTime()
        let minInterval: CFTimeInterval = 1.0 / 60.0
        if now - lastPrivacyTileTime >= minInterval || lastDraftBlurTile == nil {
            pendingPrivacyWorkItem?.cancel()
            pendingPrivacyWorkItem = nil
            lastPrivacyTileTime = now
            let tile = cachedBlurTile(for: rect, radius: radius, allowStore: false)
            lastDraftBlurTile = tile
            return tile
        }
        scheduleTrailingPrivacyRefresh()
        return lastDraftBlurTile
    }

    private func draftMosaicTile(for rect: CGRect, blockSize: CGFloat) -> CGImage? {
        let now = CACurrentMediaTime()
        let minInterval: CFTimeInterval = 1.0 / 60.0
        if now - lastPrivacyTileTime >= minInterval || lastDraftMosaicTile == nil {
            pendingPrivacyWorkItem?.cancel()
            pendingPrivacyWorkItem = nil
            lastPrivacyTileTime = now
            let tile = cachedMosaicTile(for: rect, blockSize: blockSize, allowStore: false)
            lastDraftMosaicTile = tile
            return tile
        }
        scheduleTrailingPrivacyRefresh()
        return lastDraftMosaicTile
    }

    private func scheduleTrailingPrivacyRefresh() {
        pendingPrivacyWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.draftAnnotation != nil else { return }
                self.lastPrivacyTileTime = 0
                self.annotationCanvas.draftView.needsDisplay = true
            }
        }
        pendingPrivacyWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: item)
    }

    private func cachedMosaicTile(for rect: CGRect, blockSize: CGFloat, allowStore: Bool = true) -> CGImage? {
        let key = MosaicCacheKey(rect: rect, blockSize: blockSize)
        if let hit = mosaicTileCache[key] {
            return hit
        }
        guard let image = frozenImage,
              let generated = AnnotationRenderer.makeMosaicTile(
                  for: rect,
                  blockSize: blockSize,
                  sourceImage: image,
                  viewSize: bounds.size
              ) else {
            return nil
        }
        if allowStore {
            if mosaicTileCache.count >= 24 { mosaicTileCache.removeAll(keepingCapacity: true) }
            mosaicTileCache[key] = generated
        }
        return generated
    }

    private func cachedBlurTile(for rect: CGRect, radius: CGFloat, allowStore: Bool = true) -> CGImage? {
        let key = MosaicCacheKey(rect: rect, blockSize: radius)
        if let hit = blurTileCache[key] {
            return hit
        }
        guard let image = frozenImage,
              let generated = AnnotationRenderer.makeBlurTile(
                  for: rect,
                  radius: radius,
                  sourceImage: image,
                  viewSize: bounds.size
              ) else {
            return nil
        }
        if allowStore {
            if blurTileCache.count >= 24 { blurTileCache.removeAll(keepingCapacity: true) }
            blurTileCache[key] = generated
        }
        return generated
    }

    private func loupeFrame(for pt: CGPoint) -> CGRect {
        let containerW = OverlayLoupeView.contentWidth
        let totalH = OverlayLoupeView.contentHeight
        let offset: CGFloat = 22

        var lx = pt.x + offset
        var ly = pt.y - totalH - offset
        if lx + containerW > bounds.maxX - 12 { lx = pt.x - containerW - offset }
        if ly < bounds.minY + 12 { ly = pt.y + offset }
        lx = max(bounds.minX + 10, min(bounds.maxX - containerW - 10, floor(lx)))
        ly = max(bounds.minY + 10, min(bounds.maxY - totalH - 10, floor(ly)))
        return CGRect(x: lx, y: ly, width: containerW, height: totalH)
    }

    // MARK: - Mouse Interaction

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorPoint = pt

        if selectionRect == nil && isWindowPickMode {
            updateHoveredWindow(at: pt, animated: true)
            updateCursor(at: pt)
            return
        }

        let nextHovered: ResizeHandle?
        if let sel = selectionRect, mode.isInteractiveCapture, activeTool == .select,
           !(actionBar.map { !$0.isHidden && $0.frame.contains(pt) } ?? false),
           !(styleBar.map { !$0.isHidden && $0.frame.contains(pt) } ?? false) {
            nextHovered = SelectionGeometry.hitTestHandle(at: pt, for: sel, tolerance: 10)
        } else {
            nextHovered = nil
        }

        if nextHovered != hoveredHandle {
            hoveredHandle = nextHovered
            updateHandlesVisuals()
        }

        updateCursor(at: pt, precomputedHandle: .some(nextHovered))
        if selectionRect == nil {
            updatePreSelectionVisuals()
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard selectionRect == nil, case .none = dragMode else { return }
        cursorPoint = nil
        if hoveredWindow != nil {
            hoveredWindow = nil
            hideWindowHighlightLayer()
            updateWindowBadge()
        }
        updatePreSelectionVisuals()
        updateScrimPath()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        if activeTextField != nil {
            commitTextFieldIfNeeded()
        }
        window?.makeFirstResponder(self)

        let pt = convert(event.locationInWindow, from: nil)

        // Direct Screen Ruler mode: 1 click copies measured pt (or Shift+Click copies px)!
        if isRulerMode && selectionRect == nil {
            cursorPoint = pt
            updateRulerVisuals(at: pt)
            if let m = latestRulerMeasurement, let screen = screenRef {
                let text = event.modifierFlags.contains(.shift)
                    ? "\(m.widthPx) × \(m.heightPx) px"
                    : "\(m.widthPt) × \(m.heightPt) pt"
                onAction?(.copyRulerMeasurement(text, screen))
            }
            return
        }

        // Direct Eyedropper mode: 1 click copies the exact pixel's HEX color immediately!
        if mode == .eyedropper {
            cursorPoint = pt
            if let color = currentCursorColor(), let screen = screenRef {
                onAction?(.copyColor(color, screen))
            }
            return
        }

        // Smart Window Pick mode: 1 click selects the hovered app window
        if selectionRect == nil && isWindowPickMode {
            if let win = WindowDetector.window(at: pt, in: detectedWindows) {
                let winRect = win.localRect.intersection(bounds)
                if !mode.isInteractiveCapture, let screen = screenRef, winRect.width >= 12, winRect.height >= 12 {
                    let screenRect = window?.convertToScreen(convert(winRect, to: nil)) ?? screen.frame
                    SoundFX.playTick()
                    if mode == .clipSelect {
                        onAction?(.clipRegion(screenRect, screen))
                        return
                    }
                    if let image = frozenImage,
                       let rendered = AnnotationRenderer.renderAnnotatedCrop(
                           sourceImage: image,
                           selectionRect: winRect,
                           viewSize: bounds.size,
                           items: []
                       ) {
                        if mode == .beforeAfterSelect {
                            onAction?(.beforeAfterStart(rendered, screenRect, screen))
                            return
                        }
                        if case .beforeAfterSelectSecond = mode {
                            onAction?(.beforeAfterSecond(rendered, screenRect, screen))
                            return
                        }
                    }
                }

                onSelectionStarted?()
                selectionRect = win.localRect
                isWindowPickMode = false
                hoveredWindow = nil
                hideWindowHighlightLayer()
                SoundFX.playTick()
                ensureActionBar().isHidden = false
                refreshToolbars(animateActionBar: true, animateStyleBar: false)
                updateCursor(at: pt)
                updateSelectionVisuals(annotationsChanged: false)
                return
            }
            isWindowPickMode = false
            hoveredWindow = nil
            hideWindowHighlightLayer()
            updateHintPill()
            updateWindowBadge()
        }

        if let sel = selectionRect {
            // Active drawing mode inside selection
            if mode.isInteractiveCapture && activeTool != .select {
                guard sel.contains(pt) else { return }

                switch activeTool {
                case .text:
                    beginTextInput(at: pt)
                case .step:
                    let nextNum = history.nextStepNumber
                    history.append(.step(center: pt, number: nextNum, color: activeColor, radius: activeSize.stepRadius))
                    SoundFX.playTick()
                    refreshToolbars(animateActionBar: false, animateStyleBar: false)
                    rebuildCommittedAnnotations()
                case .pen:
                    dragMode = .drawingPen
                    annotationCanvas.updateGeometry(sel, viewSize: bounds.size, sourceImage: frozenImage)
                    annotationCanvas.isHidden = false
                    annotationCanvas.draftView.beginLiveStroke(
                        at: pt,
                        style: .init(isHighlighter: false, color: activeColor, lineWidth: activeSize.lineWidth)
                    )
                case .highlighter:
                    dragMode = .drawingHighlighter
                    annotationCanvas.updateGeometry(sel, viewSize: bounds.size, sourceImage: frozenImage)
                    annotationCanvas.isHidden = false
                    annotationCanvas.draftView.beginLiveStroke(
                        at: pt,
                        style: .init(isHighlighter: true, color: activeColor, lineWidth: activeSize.highlighterWidth)
                    )
                case .rectangle, .oval, .arrow, .curvedArrow, .line, .spotlight, .blur, .mosaic:
                    lastDraftBlurTile = nil
                    lastDraftMosaicTile = nil
                    lastPrivacyTileTime = 0
                    dragMode = .drawingShape(tool: activeTool, anchor: pt)
                case .select:
                    break
                }
                return
            }

            // Select / move / resize mode
            if event.clickCount == 2 && sel.contains(pt) {
                emit(.copy)
                return
            }

            if let handle = SelectionGeometry.hitTestHandle(at: pt, for: sel, tolerance: 10) {
                dragMode = .resizingSelection(handle: handle, originalRect: sel)
                hoveredHandle = handle
                actionBar?.isHidden = true
                styleBar?.isHidden = true
                updateHandlesVisuals()
                return
            }

            if sel.contains(pt) {
                dragMode = .movingSelection(startMouse: pt, originalRect: sel)
                NSCursor.closedHand.set()
                actionBar?.isHidden = true
                styleBar?.isHidden = true
                return
            }

            // Protect user's drawn annotations from accidental outer click!
            if !history.items.isEmpty {
                return
            }
        }

        // Start a brand-new selection
        onSelectionStarted?()
        dragMode = .creatingSelection(anchor: pt)
        selectionRect = CGRect(origin: pt, size: .zero)
        hoveredHandle = nil
        actionBar?.isHidden = true
        styleBar?.isHidden = true
        NSCursor.crosshair.set()
        updateSelectionVisuals(annotationsChanged: false)
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorPoint = pt
        let shiftHeld = event.modifierFlags.contains(.shift)
        let optionHeld = event.modifierFlags.contains(.option)

        switch dragMode {
        case .creatingSelection(let anchor):
            selectionRect = SelectionGeometry.normalizedRect(from: anchor, to: pt, clampedTo: bounds)
            updateSelectionVisuals(annotationsChanged: false)

        case .movingSelection(let startMouse, let originalRect):
            let dx = pt.x - startMouse.x
            let dy = pt.y - startMouse.y
            let moved = SelectionGeometry.movedRect(originalRect, dx: dx, dy: dy, within: bounds)
            if !optionHeld {
                let snapped = SelectionGeometry.snapMovedRect(moved, within: bounds, threshold: 7.0)
                selectionRect = snapped.rect
                activeSnapGuideX = snapped.verticalGuideX
                activeSnapGuideY = snapped.horizontalGuideY
            } else {
                selectionRect = moved
                activeSnapGuideX = nil
                activeSnapGuideY = nil
            }
            updateSelectionVisuals(annotationsChanged: false)

        case .resizingSelection(let handle, let originalRect):
            selectionRect = SelectionGeometry.resizedRect(
                original: originalRect,
                handle: handle,
                to: pt,
                within: bounds,
                minSize: 8
            )
            updateSelectionVisuals(annotationsChanged: false)

        case .drawingShape(let tool, let anchor):
            guard let sel = selectionRect else { return }
            let clampedPt = CGPoint(
                x: max(sel.minX, min(sel.maxX, pt.x)),
                y: max(sel.minY, min(sel.maxY, pt.y))
            )
            draftAnnotation = makeShapeAnnotation(
                tool: tool,
                from: anchor,
                to: clampedPt,
                shift: shiftHeld,
                option: optionHeld,
                bounds: sel
            )
            updateDraftAnnotationVisuals()

        case .drawingPen, .drawingHighlighter:
            guard let sel = selectionRect else { return }
            let clampedPt = CGPoint(
                x: max(sel.minX, min(sel.maxX, pt.x)),
                y: max(sel.minY, min(sel.maxY, pt.y))
            )
            _ = annotationCanvas.draftView.appendLiveStrokePoint(clampedPt)

        case .none:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        let finishedMode = dragMode
        dragMode = .none

        switch finishedMode {
        case .creatingSelection:
            if case .beforeAfterSelectSecond(let refSize) = mode {
                let releasePt = convert(event.locationInWindow, from: nil)
                let resolvedSel: CGRect
                if let sel = selectionRect, sel.width >= 6, sel.height >= 6 {
                    resolvedSel = sel
                } else {
                    resolvedSel = stampRect(centeredAt: releasePt, size: refSize)
                }
                if let image = frozenImage,
                   let screen = screenRef,
                   resolvedSel.width >= 8,
                   resolvedSel.height >= 8,
                   let rendered = AnnotationRenderer.renderAnnotatedCrop(
                       sourceImage: image,
                       selectionRect: resolvedSel,
                       viewSize: bounds.size,
                       items: []
                   ) {
                    let screenRect = window?.convertToScreen(convert(resolvedSel, to: nil)) ?? screen.frame
                    onAction?(.beforeAfterSecond(rendered, screenRect, screen))
                } else {
                    selectionRect = nil
                    updateSelectionVisuals(annotationsChanged: false)
                    updatePreSelectionVisuals()
                }
                return
            }

            if let sel = selectionRect, sel.width >= 4, sel.height >= 4 {
                if mode == .ocrOnly {
                    emit(.ocr)
                    return
                }
                if mode == .scrollSelect {
                    if let screen = screenRef {
                        let screenRect = window?.convertToScreen(convert(sel, to: nil)) ?? screen.frame
                        onAction?(.scrollRegion(screenRect, screen))
                    }
                    return
                }
                if mode == .clipSelect {
                    if sel.width >= 16, sel.height >= 16, let screen = screenRef {
                        let screenRect = window?.convertToScreen(convert(sel, to: nil)) ?? screen.frame
                        onAction?(.clipRegion(screenRect, screen))
                    } else {
                        selectionRect = nil
                        updateSelectionVisuals(annotationsChanged: false)
                        updatePreSelectionVisuals()
                    }
                    return
                }
                if mode == .beforeAfterSelect {
                    if let image = frozenImage,
                       let screen = screenRef,
                       let rendered = AnnotationRenderer.renderAnnotatedCrop(
                           sourceImage: image,
                           selectionRect: sel,
                           viewSize: bounds.size,
                           items: []
                       ) {
                        let screenRect = window?.convertToScreen(convert(sel, to: nil)) ?? screen.frame
                        onAction?(.beforeAfterStart(rendered, screenRect, screen))
                    }
                    return
                }
                ensureActionBar().isHidden = false
                refreshToolbars(animateActionBar: true, animateStyleBar: false)
                updateSelectionVisuals(annotationsChanged: false)
            } else {
                selectionRect = nil
                actionBar?.isHidden = true
                styleBar?.isHidden = true
                updateSelectionVisuals(annotationsChanged: false)
                updatePreSelectionVisuals()
            }

        case .movingSelection, .resizingSelection:
            activeSnapGuideX = nil
            activeSnapGuideY = nil
            if selectionRect != nil && mode.isInteractiveCapture {
                ensureActionBar().isHidden = false
                refreshToolbars(animateActionBar: true, animateStyleBar: activeTool != .select)
            }
            updateSelectionVisuals(annotationsChanged: false)

        case .drawingShape:
            pendingPrivacyWorkItem?.cancel()
            pendingPrivacyWorkItem = nil
            lastDraftBlurTile = nil
            lastDraftMosaicTile = nil
            if let draft = draftAnnotation {
                history.append(draft)
                draftAnnotation = nil
                annotationCanvas.draftView.clearDraft()
                annotationCanvas.setCommittedHidden(false)
                refreshToolbars(animateActionBar: false, animateStyleBar: false)
                rebuildCommittedAnnotations()
            } else {
                annotationCanvas.draftView.clearDraft()
                annotationCanvas.setCommittedHidden(false)
            }

        case .drawingPen, .drawingHighlighter:
            if let committed = annotationCanvas.draftView.finishLiveStroke() {
                history.append(committed)
                refreshToolbars(animateActionBar: false, animateStyleBar: false)
                rebuildCommittedAnnotations()
            } else {
                annotationCanvas.isHidden = history.items.isEmpty
            }

        case .none:
            break
        }

        let pt = convert(event.locationInWindow, from: nil)
        updateCursor(at: pt)
    }

    override func rightMouseDown(with event: NSEvent) {
        if activeTextField != nil {
            discardTextField()
            window?.makeFirstResponder(self)
            return
        }
        onAction?(.cancel)
    }

    private func makeShapeAnnotation(
        tool: AnnotationTool,
        from anchor: CGPoint,
        to current: CGPoint,
        shift: Bool,
        option: Bool,
        bounds: CGRect
    ) -> AnnotationItem? {
        let lw = activeSize.lineWidth
        switch tool {
        case .rectangle:
            let rect = shift
                ? AnnotationGeometry.constrainedSquare(from: anchor, to: current, clampedTo: bounds)
                : SelectionGeometry.normalizedRect(from: anchor, to: current, clampedTo: bounds)
            guard rect.width >= 2 || rect.height >= 2 else { return nil }
            return .rectangle(rect: rect, color: activeColor, lineWidth: lw)

        case .oval:
            let rect = shift
                ? AnnotationGeometry.constrainedSquare(from: anchor, to: current, clampedTo: bounds)
                : SelectionGeometry.normalizedRect(from: anchor, to: current, clampedTo: bounds)
            guard rect.width >= 2 || rect.height >= 2 else { return nil }
            return .oval(rect: rect, color: activeColor, lineWidth: lw)

        case .line:
            let end = shift ? AnnotationGeometry.snappedLineEnd(from: anchor, to: current) : current
            guard hypot(end.x - anchor.x, end.y - anchor.y) >= 2 else { return nil }
            return .line(start: anchor, end: end, color: activeColor, lineWidth: lw)

        case .arrow:
            let end = shift ? AnnotationGeometry.snappedLineEnd(from: anchor, to: current) : current
            guard hypot(end.x - anchor.x, end.y - anchor.y) >= 4 else { return nil }
            return .arrow(start: anchor, end: end, color: activeColor, lineWidth: lw)

        case .curvedArrow:
            let end = shift ? AnnotationGeometry.snappedLineEnd(from: anchor, to: current) : current
            guard hypot(end.x - anchor.x, end.y - anchor.y) >= 6 else { return nil }
            let control = AnnotationGeometry.curvedArrowControlPoint(
                start: anchor,
                end: end,
                curvature: option ? -0.26 : 0.26
            )
            return .curvedArrow(start: anchor, control: control, end: end, color: activeColor, lineWidth: lw)

        case .spotlight:
            let rect = SelectionGeometry.normalizedRect(from: anchor, to: current, clampedTo: bounds)
            guard rect.width >= 6 && rect.height >= 6 else { return nil }
            return .spotlight(rect: rect)

        case .blur:
            let rect = SelectionGeometry.normalizedRect(from: anchor, to: current, clampedTo: bounds)
            guard rect.width >= 6 && rect.height >= 6 else { return nil }
            return .blur(rect: rect, radius: activeSize.blurRadius)

        case .mosaic:
            let rect = SelectionGeometry.normalizedRect(from: anchor, to: current, clampedTo: bounds)
            guard rect.width >= 4 && rect.height >= 4 else { return nil }
            return .mosaic(rect: rect, blockSize: activeSize.mosaicBlockSize)

        case .select, .pen, .highlighter, .step, .text:
            return nil
        }
    }

    private func updateCursor(at point: CGPoint, precomputedHandle: ResizeHandle?? = nil) {
        guard let sel = selectionRect else {
            if isWindowPickMode {
                if hoveredWindow != nil {
                    NSCursor.pointingHand.set()
                } else {
                    NSCursor.arrow.set()
                }
            } else {
                NSCursor.crosshair.set()
            }
            return
        }
        if (actionBar.map { !$0.isHidden && $0.frame.contains(point) } ?? false) ||
           (styleBar.map { !$0.isHidden && $0.frame.contains(point) } ?? false) {
            NSCursor.arrow.set()
            return
        }
        if activeTool == .text && sel.contains(point) {
            NSCursor.iBeam.set()
            return
        }
        if activeTool == .step && sel.contains(point) {
            NSCursor.pointingHand.set()
            return
        }
        if activeTool != .select {
            NSCursor.crosshair.set()
            return
        }
        let resolvedHandle: ResizeHandle?
        if let precomputed = precomputedHandle {
            resolvedHandle = precomputed
        } else {
            resolvedHandle = SelectionGeometry.hitTestHandle(at: point, for: sel, tolerance: 10)
        }
        if let handle = resolvedHandle {
            switch handle {
            case .left, .right: NSCursor.resizeLeftRight.set()
            case .top, .bottom: NSCursor.resizeUpDown.set()
            case .topLeft, .topRight, .bottomLeft, .bottomRight: NSCursor.crosshair.set()
            }
            return
        }
        if sel.contains(point) {
            NSCursor.openHand.set()
            return
        }
        NSCursor.crosshair.set()
    }

    // MARK: - Keyboard Shortcuts

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if activeTextField != nil {
            if event.keyCode == 53 {
                discardTextField()
                window?.makeFirstResponder(self)
                return true
            }
            if flags == .command && key == "s" {
                emit(.quickSave)
                return true
            }
            return super.performKeyEquivalent(with: event)
        }

        if flags == .command && key == "c" {
            if selectionRect == nil, let color = currentCursorColor(), let screen = screenRef {
                onAction?(.copyColor(color, screen))
                return true
            }
            emit(.copy)
            return true
        }
        if flags == .command && key == "s" {
            emit(.quickSave)
            return true
        }
        if flags == [.command, .shift] && key == "s" {
            emit(.saveAs)
            return true
        }
        if flags == .command && key == "z" {
            performUndo()
            return true
        }
        if flags == [.command, .shift] && key == "z" {
            performRedo()
            return true
        }
        if event.keyCode == 53 { // Escape
            onAction?(.cancel)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if activeTextField != nil {
            super.keyDown(with: event)
            return
        }

        let noMods = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        let key = event.charactersIgnoringModifiers?.lowercased()

        // Space toggles Smart Window Detection mode before a selection is made
        if noMods && selectionRect == nil && event.keyCode == 49 && mode.supportsWindowPickToggle {
            toggleWindowPickMode()
            return
        }

        // L toggles live 120 FPS Screen Ruler before a selection is made
        if noMods && selectionRect == nil && key == "l" && (mode.isInteractiveCapture || mode == .ruler) {
            toggleRulerMode()
            return
        }

        // Press C before selecting an area to copy live HEX color directly under cursor!
        if noMods && selectionRect == nil && key == "c",
           let color = currentCursorColor(),
           let screen = screenRef {
            onAction?(.copyColor(color, screen))
            return
        }

        if noMods && selectionRect != nil && mode.isInteractiveCapture {
            switch key {
            case "1": toggleTool(.rectangle); return
            case "2": toggleTool(.oval); return
            case "3": toggleTool(.arrow); return
            case "4": toggleTool(.curvedArrow); return
            case "5": toggleTool(.line); return
            case "6": toggleTool(.pen); return
            case "7": toggleTool(.highlighter); return
            case "8": toggleTool(.step); return
            case "9": toggleTool(.spotlight); return
            case "b": toggleTool(.blur); return
            case "m": toggleTool(.mosaic); return
            case "t": toggleTool(.text); return
            case "r": performAutoRedact(); return
            case "0": activeTool = .select; refreshToolbars(); updateHandlesVisuals(); updateDimensionBadge(); return
            case "g": emit(.beautify); return
            case "p": emit(.pin); return
            case "o": emit(.ocr); return
            default: break
            }
        }

        switch event.keyCode {
        case 53: // Escape
            onAction?(.cancel)
        case 36, 76: // Return / Enter
            emit(.copy)
        case 123: // Left arrow
            nudgeSelection(dx: event.modifierFlags.contains(.shift) ? -10 : -1, dy: 0)
        case 124: // Right arrow
            nudgeSelection(dx: event.modifierFlags.contains(.shift) ? 10 : 1, dy: 0)
        case 125: // Down arrow
            nudgeSelection(dx: 0, dy: event.modifierFlags.contains(.shift) ? -10 : -1)
        case 126: // Up arrow
            nudgeSelection(dx: 0, dy: event.modifierFlags.contains(.shift) ? 10 : 1)
        default:
            super.keyDown(with: event)
        }
    }

    private func currentCursorColor() -> SampledColor? {
        if let cached = latestSampledColor {
            return cached
        }
        guard let image = frozenImage, let pt = cursorPoint,
              let px = PixelSampler.pixelPoint(
                  for: pt,
                  viewSize: bounds.size,
                  imageWidth: image.width,
                  imageHeight: image.height
              ) else {
            return nil
        }
        return pixelSampler?.sampleColor(pixelX: px.x, pixelY: px.y)
            ?? PixelSampler.sampleColor(in: image, pixelX: px.x, pixelY: px.y)
    }

    private func nudgeSelection(dx: CGFloat, dy: CGFloat) {
        guard let sel = selectionRect, activeTool == .select else { return }
        let moved = SelectionGeometry.movedRect(sel, dx: dx, dy: dy, within: bounds)
        selectionRect = moved
        refreshToolbars(animateActionBar: false, animateStyleBar: false)
        updateSelectionVisuals(annotationsChanged: false)
    }

    // MARK: - Emit Annotated Retina CGImage

    private enum EmitKind {
        case copy, quickSave, saveAs, pin, beautify, ocr
    }

    private func emit(_ kind: EmitKind) {
        commitTextFieldIfNeeded()

        guard let sel = selectionRect,
              sel.width >= 2,
              sel.height >= 2,
              let image = frozenImage,
              let screen = screenRef,
              let rendered = AnnotationRenderer.renderAnnotatedCrop(
                  sourceImage: image,
                  selectionRect: sel,
                  viewSize: bounds.size,
                  items: history.items
              ) else {
            return
        }

        let screenRect = window?.convertToScreen(convert(sel, to: nil)) ?? screen.frame

        switch kind {
        case .copy:
            onAction?(.copy(rendered, screenRect, screen))
        case .quickSave:
            onAction?(.quickSave(rendered, screenRect, screen))
        case .saveAs:
            onAction?(.saveAs(rendered, screen))
        case .pin:
            onAction?(.pin(rendered, sel.size, screenRect, screen))
        case .beautify:
            onAction?(.beautify(rendered, screenRect, screen))
        case .ocr:
            onAction?(.ocr(rendered, screen))
        }
    }
}
