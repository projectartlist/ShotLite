import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore

/// Interactive drag handle pill pinned to the top-left of the click-through Step 2 guide frame,
/// allowing the user to freely reposition the target frame anywhere on any display while keeping
/// the interior 100% click-through.
@MainActor
private final class GuideFrameDragPillView: NSView {
    var onDragDelta: ((CGFloat, CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?

    private var dragStartScreenPoint: NSPoint?
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = frameRect.height * 0.5
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.accent.withAlphaComponent(0.65).cgColor

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        let cfg = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
        icon.image = NSImage(systemSymbolName: "arrow.up.and.down.and.arrow.left.and.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        icon.contentTintColor = StudioTheme.accent

        let label = NSTextField(labelWithString: L10n.text(en: "Move Frame", tr: "Çerçeveyi Taşı"))
        label.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        label.textColor = StudioTheme.textPrimary
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(icon)
        addSubview(label)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 22),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 11),
            icon.heightAnchor.constraint(equalToConstant: 11),

            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 4.5),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8.5),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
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
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.openHand.set()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        layer?.backgroundColor = StudioTheme.hover.cgColor
        layer?.borderColor = StudioTheme.accent.cgColor
        NSCursor.openHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if dragStartScreenPoint == nil {
            layer?.backgroundColor = StudioTheme.hudSurface.cgColor
            layer?.borderColor = StudioTheme.accent.withAlphaComponent(0.65).cgColor
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        dragStartScreenPoint = NSEvent.mouseLocation
        NSCursor.closedHand.set()
        layer?.backgroundColor = StudioTheme.pressed.cgColor
    }

    override func mouseDragged(with event: NSEvent) {
        guard let prev = dragStartScreenPoint else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - prev.x
        let dy = now.y - prev.y
        dragStartScreenPoint = now
        if dx != 0 || dy != 0 {
            onDragDelta?(dx, dy)
        }
    }

    override func mouseUp(with event: NSEvent) {
        dragStartScreenPoint = nil
        NSCursor.openHand.set()
        layer?.backgroundColor = isHovered ? StudioTheme.hover.cgColor : StudioTheme.hudSurface.cgColor
        onDragEnded?()
    }

    func teardown() {
        onDragDelta = nil
        onDragEnded = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

/// Secondary neutral pill button on the floating HUD (e.g. "New Area / Alan Seç").
@MainActor
private final class HUDSecondaryPillButton: NSView {
    private var actionBlock: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false

    init(title: String, symbol: String, tooltip: String, action: @escaping () -> Void) {
        self.actionBlock = action
        super.init(frame: .zero)
        self.toolTip = tooltip
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = StudioTheme.elevated.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(cfg)
        icon.contentTintColor = StudioTheme.textPrimary

        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        label.textColor = StudioTheme.textPrimary
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(icon)
        addSubview(label)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8.5),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 12),
            icon.heightAnchor.constraint(equalToConstant: 12),

            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 4.5),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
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
        refreshSurface()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
        refreshSurface()
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        refreshSurface()
    }

    override func mouseUp(with event: NSEvent) {
        let fire = isPressed && bounds.insetBy(dx: -4, dy: -4).contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        refreshSurface()
        if fire { actionBlock?() }
    }

    private func refreshSurface() {
        if isPressed {
            layer?.backgroundColor = StudioTheme.pressed.cgColor
            layer?.borderColor = StudioTheme.hairlineHover.cgColor
        } else if isHovered {
            layer?.backgroundColor = StudioTheme.hover.cgColor
            layer?.borderColor = StudioTheme.hairlineHover.cgColor
        } else {
            layer?.backgroundColor = StudioTheme.elevated.cgColor
            layer?.borderColor = StudioTheme.hairlineStrong.cgColor
        }
    }

    func teardown() {
        actionBlock = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

/// Ephemeral 2-step guided Before / After capture controller.
/// Supports THREE ways to capture Step 2 ("After"):
/// 1. Same spot: Make changes in-place and click "Capture After".
/// 2. Repositioned frame: Drag the "Move Frame" pill attached to the guide border onto any other card/window, then click "Capture After".
/// 3. Freehand / Stamp / Window anywhere: Click "New Area" to stamp the exact 1st-shot dimensions with 1 click, drag a custom 2nd region, or press Space to pick any window.
@MainActor
final class BeforeAfterCaptureController {
    static let shared = BeforeAfterCaptureController()

    private let frameOutset: CGFloat = 4

    private var framePanel: NSPanel?
    private var dragPillPanel: NSPanel?
    private var dragPillView: GuideFrameDragPillView?
    private var hudPanel: NSPanel?
    private var titleLabel: NSTextField?
    private var subtitleLabel: NSTextField?
    private var newAreaButton: HUDSecondaryPillButton?
    private var captureAfterButton: GlassPrimaryButton?
    private var frameToggleButton: GlassIconButton?
    private var cancelButton: GlassIconButton?

    private var beforeImage: CGImage?
    private var targetRect: CGRect = .zero
    private weak var targetScreen: NSScreen?
    private var isFrameVisible = true
    private var isRunning = false
    private var isCapturingAfter = false
    private var isPickingCustomArea = false
    private var sessionToken = UUID()

    private var onRequestSecondSelection: ((
        CGSize,
        @escaping (CGImage, CGRect, NSScreen) -> Void,
        @escaping () -> Void
    ) -> Void)?
    private var onComplete: ((CGImage, CGImage, CGRect, NSScreen) -> Void)?
    private var onCancel: (() -> Void)?

    var isActive: Bool { isRunning }

    private init() {}

    func begin(
        beforeImage: CGImage,
        region screenRect: CGRect,
        on screen: NSScreen,
        onRequestSecondSelection: ((
            CGSize,
            @escaping (CGImage, CGRect, NSScreen) -> Void,
            @escaping () -> Void
        ) -> Void)? = nil,
        onComplete: @escaping (CGImage, CGImage, CGRect, NSScreen) -> Void,
        onCancel: @escaping () -> Void
    ) {
        cancel(notifyCallback: false)

        let clamped = screenRect.intersection(screen.frame)
        guard clamped.width >= 16, clamped.height >= 16 else {
            onCancel()
            return
        }

        self.beforeImage = beforeImage
        self.targetRect = clamped
        self.targetScreen = screen
        self.isFrameVisible = true
        self.isRunning = true
        self.isCapturingAfter = false
        self.isPickingCustomArea = false
        self.sessionToken = UUID()
        self.onRequestSecondSelection = onRequestSecondSelection
        self.onComplete = onComplete
        self.onCancel = onCancel

        buildGuideFrame(for: clamped)
        buildFloatingHUD(for: clamped, on: screen, beforeImage: beforeImage)
    }

    func cancel() {
        cancel(notifyCallback: true)
    }

    private func cancel(notifyCallback: Bool) {
        let cb = notifyCallback ? onCancel : nil
        tearDown()
        cb?()
    }

    // MARK: - Step 2 Execution (In-Frame or Repositioned Frame)

    private func triggerCaptureAfter() {
        guard isRunning,
              !isCapturingAfter,
              !isPickingCustomArea,
              let before = beforeImage else {
            return
        }

        let resolvedScreen = resolveScreen(for: targetRect) ?? targetScreen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = resolvedScreen else { return }
        let clampedRegion = targetRect.intersection(screen.frame)
        guard clampedRegion.width >= 8, clampedRegion.height >= 8 else { return }

        isCapturingAfter = true
        let token = sessionToken
        let done = onComplete
        let cancelCb = onCancel

        framePanel?.orderOut(nil)
        dragPillPanel?.orderOut(nil)
        hudPanel?.orderOut(nil)

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(45))
            guard let self, self.isRunning, self.sessionToken == token else { return }
            do {
                let after = try await ScreenCapturer.captureRect(clampedRegion, on: screen)
                guard self.isRunning, self.sessionToken == token else { return }
                self.tearDown()
                done?(before, after, clampedRegion, screen)
            } catch {
                guard self.isRunning, self.sessionToken == token else { return }
                self.tearDown()
                ToastHUD.shared.show(
                    message: error.localizedDescription,
                    symbolName: "xmark.circle.fill",
                    accent: .error,
                    on: screen
                )
                cancelCb?()
            }
        }
    }

    // MARK: - Step 2 Custom / Stamp / Window Picker Anywhere on Screen

    private func triggerPickCustomArea() {
        guard isRunning,
              !isCapturingAfter,
              !isPickingCustomArea,
              let before = beforeImage,
              let picker = onRequestSecondSelection else {
            return
        }

        isPickingCustomArea = true
        let token = sessionToken
        let refSize = targetRect.size
        let done = onComplete

        framePanel?.orderOut(nil)
        dragPillPanel?.orderOut(nil)
        hudPanel?.orderOut(nil)

        picker(
            refSize,
            { [weak self] afterImage, secondRect, secondScreen in
                guard let self, self.isRunning, self.sessionToken == token else { return }
                self.tearDown()
                done?(before, afterImage, secondRect, secondScreen)
            },
            { [weak self] in
                guard let self, self.isRunning, self.sessionToken == token else { return }
                self.isPickingCustomArea = false
                if self.isFrameVisible {
                    self.framePanel?.orderFrontRegardless()
                    self.dragPillPanel?.orderFrontRegardless()
                }
                self.hudPanel?.orderFrontRegardless()
            }
        )
    }

    private func toggleGuideFrameVisibility() {
        isFrameVisible.toggle()
        frameToggleButton?.isSelected = !isFrameVisible
        frameToggleButton?.setSymbol(isFrameVisible ? "eye" : "eye.slash")
        if isFrameVisible {
            framePanel?.orderFrontRegardless()
            dragPillPanel?.orderFrontRegardless()
        } else {
            framePanel?.orderOut(nil)
            dragPillPanel?.orderOut(nil)
        }
    }

    private func moveGuideFrame(dx: CGFloat, dy: CGFloat) {
        var next = targetRect.offsetBy(dx: dx, dy: dy)
        let allScreens = NSScreen.screens
        if !allScreens.isEmpty {
            let unionBounds = allScreens.reduce(allScreens[0].frame) { $0.union($1.frame) }
            next.origin.x = max(unionBounds.minX, min(unionBounds.maxX - next.width, next.origin.x))
            next.origin.y = max(unionBounds.minY, min(unionBounds.maxY - next.height, next.origin.y))
        }
        let mouseLoc = NSEvent.mouseLocation
        if let cursorScreen = allScreens.first(where: { $0.frame.contains(mouseLoc) }) ?? resolveScreen(for: next) {
            targetScreen = cursorScreen
        }
        targetRect = next

        let panelOrigin = CGPoint(x: next.minX - frameOutset, y: next.minY - frameOutset)
        framePanel?.setFrameOrigin(panelOrigin)
        if let pill = dragPillPanel {
            pill.setFrameOrigin(dragPillOrigin(for: next, pillSize: pill.frame.size))
        }
    }

    private func resolveScreen(for rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if let exact = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return exact
        }
        return NSScreen.screens.max(by: {
            $0.frame.intersection(rect).width * $0.frame.intersection(rect).height <
            $1.frame.intersection(rect).width * $1.frame.intersection(rect).height
        })
    }

    private func dragPillOrigin(for rect: CGRect, pillSize: CGSize) -> CGPoint {
        let screen = resolveScreen(for: rect) ?? targetScreen ?? NSScreen.main
        let vis = screen?.visibleFrame ?? rect.insetBy(dx: -40, dy: -40)
        let aboveY = rect.maxY + 6
        let rawY = (aboveY + pillSize.height <= vis.maxY - 4)
            ? aboveY
            : min(vis.maxY - pillSize.height - 4, max(rect.minY + 6, rect.maxY - pillSize.height - 6))
        let clampedX = max(vis.minX + 4, min(vis.maxX - pillSize.width - 4, rect.minX))
        let clampedY = max(vis.minY + 4, min(vis.maxY - pillSize.height - 4, rawY))
        return CGPoint(x: round(clampedX), y: round(clampedY))
    }

    // MARK: - Click-Through Region Frame + Draggable Handle Pill

    private func buildGuideFrame(for rect: CGRect) {
        let panelRect = rect.insetBy(dx: -frameOutset, dy: -frameOutset)

        let panel = NSPanel(
            contentRect: panelRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOneShot = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.colorSpace = .sRGB
        panel.depthLimit = .twentyfourBitRGB
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false

        let host = NSView(frame: NSRect(origin: .zero, size: panelRect.size))
        host.wantsLayer = true
        host.layer?.contentsScale = 1.0
        let innerRect = CGRect(x: frameOutset, y: frameOutset, width: rect.width, height: rect.height)

        let darkHalo = CAShapeLayer()
        darkHalo.contentsScale = 1.0
        darkHalo.fillColor = nil
        darkHalo.strokeColor = NSColor.black.withAlphaComponent(0.65).cgColor
        darkHalo.lineWidth = 3.0
        darkHalo.path = CGPath(roundedRect: innerRect, cornerWidth: 2, cornerHeight: 2, transform: nil)
        host.layer?.addSublayer(darkHalo)

        let dashedLine = CAShapeLayer()
        dashedLine.contentsScale = 1.0
        dashedLine.fillColor = nil
        dashedLine.strokeColor = StudioTheme.accent.withAlphaComponent(0.92).cgColor
        dashedLine.lineWidth = 1.5
        dashedLine.lineDashPattern = [6, 4]
        dashedLine.path = CGPath(roundedRect: innerRect, cornerWidth: 2, cornerHeight: 2, transform: nil)
        let march = CABasicAnimation(keyPath: "lineDashPhase")
        march.fromValue = 0.0
        march.toValue = -20.0
        march.duration = 0.85
        march.repeatCount = .infinity
        dashedLine.add(march, forKey: "shotlite.marchingAnts")
        host.layer?.addSublayer(dashedLine)

        panel.contentView = host
        panel.orderFrontRegardless()
        framePanel = panel

        // Interactive companion handle pill (sizes dynamically to fit EN/TR text without clipping!)
        let pillView = GuideFrameDragPillView(frame: NSRect(x: 0, y: 0, width: 124, height: 22))
        pillView.layoutSubtreeIfNeeded()
        let pillSize = CGSize(width: max(112, ceil(pillView.fittingSize.width)), height: 22)
        pillView.frame = NSRect(origin: .zero, size: pillSize)
        let pillOrig = dragPillOrigin(for: rect, pillSize: pillSize)
        let pillPanel = NSPanel(
            contentRect: NSRect(origin: pillOrig, size: pillSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        pillPanel.level = .statusBar
        pillPanel.appearance = NSAppearance(named: .darkAqua)
        pillPanel.backgroundColor = .clear
        pillPanel.isOpaque = false
        pillPanel.hasShadow = true
        pillPanel.colorSpace = .sRGB
        pillPanel.depthLimit = .twentyfourBitRGB
        pillPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        pillPanel.isReleasedWhenClosed = false

        pillView.onDragDelta = { [weak self] dx, dy in
            self?.moveGuideFrame(dx: dx, dy: dy)
        }
        pillView.onDragEnded = {
            SoundFX.playTick()
        }
        pillPanel.contentView = pillView
        pillPanel.orderFrontRegardless()
        dragPillPanel = pillPanel
        dragPillView = pillView
    }

    // MARK: - Compact Neutral Carbon Draggable Control HUD

    private func buildFloatingHUD(for rect: CGRect, on screen: NSScreen, beforeImage: CGImage) {
        let initialHudW: CGFloat = 552
        let hudH: CGFloat = 54
        let vis = screen.visibleFrame

        let container = NSView(frame: NSRect(x: 0, y: 0, width: initialHudW, height: hudH))
        container.wantsLayer = true
        container.layer?.cornerRadius = 11
        container.layer?.cornerCurve = .continuous
        container.layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        container.layer?.borderWidth = 0.75
        container.layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        let thumbHolder = NSView()
        thumbHolder.wantsLayer = true
        thumbHolder.translatesAutoresizingMaskIntoConstraints = false
        thumbHolder.layer?.cornerRadius = 5
        thumbHolder.layer?.cornerCurve = .continuous
        thumbHolder.layer?.masksToBounds = true
        thumbHolder.layer?.backgroundColor = StudioTheme.recessed.cgColor
        thumbHolder.layer?.borderWidth = 0.75
        thumbHolder.layer?.borderColor = StudioTheme.hairline.cgColor

        if let mini = ImageEncoder.makeThumbnail(from: beforeImage, maxPixelWidth: 120, maxPixelHeight: 80, interpolation: .medium) {
            let imgLayer = CALayer()
            imgLayer.contents = mini
            imgLayer.contentsGravity = .resizeAspectFill
            imgLayer.frame = CGRect(x: 0, y: 0, width: 46, height: 32)
            thumbHolder.layer?.addSublayer(imgLayer)
        }

        let stepDot = NSView()
        stepDot.wantsLayer = true
        stepDot.translatesAutoresizingMaskIntoConstraints = false
        stepDot.layer?.cornerRadius = 3.5
        stepDot.layer?.backgroundColor = StudioTheme.emerald.cgColor

        let title = NSTextField(labelWithString: L10n.text(
            en: "1/2 · Before ready",
            tr: "1/2 · Önce hazır"
        ))
        title.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        title.textColor = StudioTheme.textPrimary
        title.lineBreakMode = .byTruncatingTail
        title.translatesAutoresizingMaskIntoConstraints = false
        titleLabel = title

        let titleRow = NSStackView(views: [stepDot, title])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 5
        titleRow.translatesAutoresizingMaskIntoConstraints = false

        let sub = NSTextField(labelWithString: L10n.text(
            en: "Move frame or pick any 2nd area",
            tr: "Çerçeveyi taşı veya başka alan seç"
        ))
        sub.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        sub.textColor = StudioTheme.textTertiary
        sub.lineBreakMode = .byTruncatingTail
        sub.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel = sub

        let textStack = NSStackView(views: [titleRow, sub])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1.5
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let eyeBtn = GlassIconButton(
            symbol: "eye",
            tooltip: L10n.text(en: "Hide / Show Guide Frame", tr: "Rehber Çerçeveyi Gizle / Göster"),
            size: 28,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 7
        ) { [weak self] in
            self?.toggleGuideFrameVisibility()
        }
        frameToggleButton = eyeBtn

        let areaBtn = HUDSecondaryPillButton(
            title: L10n.text(en: "New Area", tr: "Alan Seç"),
            symbol: "viewfinder",
            tooltip: L10n.text(
                en: "Click or drag any 2nd region or window anywhere on screen",
                tr: "Ekranda istediğin herhangi bir 2. alanı veya pencereyi seç"
            )
        ) { [weak self] in
            self?.triggerPickCustomArea()
        }
        newAreaButton = areaBtn

        let captureBtn = GlassPrimaryButton(
            title: L10n.text(en: "Capture Frame", tr: "Çerçeveyi Çek"),
            symbol: "camera.fill",
            keycap: "",
            tooltip: L10n.text(en: "Capture Step 2 inside the blue guide frame", tr: "Mavi çerçeve içindeki alanı 2. kare olarak çek")
        ) { [weak self] in
            self?.triggerCaptureAfter()
        }
        captureAfterButton = captureBtn

        let cancelBtn = GlassIconButton(
            symbol: "xmark",
            tooltip: L10n.text(en: "Cancel", tr: "İptal"),
            size: 26,
            iconPointSize: 11,
            iconBox: 13,
            cornerRadius: 6.5,
            isDestructive: true
        ) { [weak self] in
            self?.cancel(notifyCallback: true)
        }
        cancelButton = cancelBtn

        container.addSubview(thumbHolder)
        container.addSubview(textStack)
        container.addSubview(eyeBtn)
        container.addSubview(areaBtn)
        container.addSubview(captureBtn)
        container.addSubview(cancelBtn)

        NSLayoutConstraint.activate([
            stepDot.widthAnchor.constraint(equalToConstant: 7),
            stepDot.heightAnchor.constraint(equalToConstant: 7),

            thumbHolder.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            thumbHolder.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            thumbHolder.widthAnchor.constraint(equalToConstant: 46),
            thumbHolder.heightAnchor.constraint(equalToConstant: 32),

            textStack.leadingAnchor.constraint(equalTo: thumbHolder.trailingAnchor, constant: 9),
            textStack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: eyeBtn.leadingAnchor, constant: -10),

            eyeBtn.trailingAnchor.constraint(equalTo: areaBtn.leadingAnchor, constant: -5),
            eyeBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            areaBtn.trailingAnchor.constraint(equalTo: captureBtn.leadingAnchor, constant: -5),
            areaBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            captureBtn.trailingAnchor.constraint(equalTo: cancelBtn.leadingAnchor, constant: -5),
            captureBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            cancelBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            cancelBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])

        container.layoutSubtreeIfNeeded()
        let naturalTextW = max(title.intrinsicContentSize.width + 14, sub.intrinsicContentSize.width)
        let controlsW = 10 + 46 + 9 + naturalTextW + 12 + 28 + 5 + areaBtn.fittingSize.width + 5 + captureBtn.fittingSize.width + 5 + 26 + 8
        let hudW = min(max(360, vis.width - 24), max(512, ceil(controlsW)))
        container.frame = NSRect(x: 0, y: 0, width: hudW, height: hudH)

        let x = floor(max(vis.minX + 12, min(vis.maxX - hudW - 12, rect.midX - hudW * 0.5)))
        let belowY = rect.minY - hudH - 12
        let aboveY = rect.maxY + 34
        let y: CGFloat
        if belowY >= vis.minY + 12 {
            y = floor(belowY)
        } else if aboveY + hudH <= vis.maxY - 12 {
            y = floor(aboveY)
        } else {
            y = floor(vis.minY + 18)
        }

        let panel = NSPanel(
            contentRect: NSRect(x: x, y: y, width: hudW, height: hudH),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.colorSpace = .sRGB
        panel.depthLimit = .twentyfourBitRGB
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false

        panel.contentView = container
        panel.orderFrontRegardless()
        hudPanel = panel

        Motion.animateSpringPopIn(
            container.layer,
            bounds: container.bounds,
            fromYOffset: -6,
            fromScale: 0.96,
            stiffness: 440,
            damping: 32
        )
    }

    // MARK: - Deterministic Teardown (0 KB idle RAM / 0 KB IOSurface)

    private func tearDown() {
        sessionToken = UUID()
        isRunning = false
        isCapturingAfter = false
        isPickingCustomArea = false
        beforeImage = nil
        targetScreen = nil
        onRequestSecondSelection = nil
        onComplete = nil
        onCancel = nil

        dragPillView?.teardown()
        dragPillView = nil
        newAreaButton?.teardown()
        newAreaButton = nil
        captureAfterButton?.teardown()
        captureAfterButton = nil
        frameToggleButton?.teardown()
        frameToggleButton = nil
        cancelButton?.teardown()
        cancelButton = nil
        titleLabel = nil
        subtitleLabel = nil

        autoreleasepool {
            framePanel?.releaseBackingStoreAndClose()
            framePanel = nil
            dragPillPanel?.releaseBackingStoreAndClose()
            dragPillPanel = nil
            hudPanel?.releaseBackingStoreAndClose()
            hudPanel = nil
            CATransaction.flush()
        }
        MemoryStats.reclaimUnusedMemory()
    }
}
