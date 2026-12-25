import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore
import UniformTypeIdentifiers

/// Manages floating always-on-top pinned screenshots, Before/After Re-Shoot comparison,
/// Ghost Overlay click-through stencils, and deterministic memory teardown on close.
@MainActor
final class PinManager {
    static let shared = PinManager()

    private var controllers: [PinWindowController] = []

    var activeCount: Int { controllers.count }
    var hasGhostPins: Bool { controllers.contains(where: { $0.isGhostMode }) }

    private init() {}

    func pin(
        image: CGImage,
        initialSize: CGSize,
        captureRect: CGRect? = nil,
        on screen: NSScreen,
        onCopy: @escaping (CGImage, NSScreen) -> Void,
        onSave: @escaping (CGImage, NSScreen) -> Void,
        onReshoot: (@MainActor (CGRect, NSScreen) async -> CGImage?)? = nil
    ) {
        let controller = PinWindowController(
            image: image,
            initialSize: initialSize,
            captureRect: captureRect,
            screen: screen,
            onCopy: onCopy,
            onSave: onSave,
            onReshoot: onReshoot
        ) { [weak self] closed in
            self?.controllers.removeAll(where: { $0 === closed })
        }
        controllers.append(controller)
        controller.show()
    }

    func pinComparison(
        before: CGImage,
        after: CGImage,
        diffResult: PixelDiffResult?,
        initialSize: CGSize,
        captureRect: CGRect,
        on screen: NSScreen,
        onCopy: @escaping (CGImage, NSScreen) -> Void,
        onSave: @escaping (CGImage, NSScreen) -> Void,
        onReshoot: (@MainActor (CGRect, NSScreen) async -> CGImage?)? = nil
    ) {
        let controller = PinWindowController(
            image: before,
            initialSize: initialSize,
            captureRect: captureRect,
            screen: screen,
            onCopy: onCopy,
            onSave: onSave,
            onReshoot: onReshoot
        ) { [weak self] closed in
            self?.controllers.removeAll(where: { $0 === closed })
        }
        controllers.append(controller)
        controller.configureInitialComparison(afterImage: after, diffResult: diffResult)
        controller.show()
    }

    func unlockAllGhostPins() {
        for controller in controllers where controller.isGhostMode {
            controller.setGhostMode(false)
        }
    }

    func closeAll() {
        let current = controllers
        controllers.removeAll(keepingCapacity: false)
        for controller in current {
            controller.closeAndRelease()
        }
    }
}

@MainActor
private final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
private final class PinWindowController: NSObject, NSWindowDelegate {
    private var panel: PinPanel?
    private var unlockPillPanel: NSPanel?
    private var contentView: PinContentView?
    private var beforeVault: LosslessPinVault?
    private var afterVault: LosslessPinVault?
    private var diffResult: PixelDiffResult?
    private let captureRect: CGRect?
    private weak var originScreen: NSScreen?

    private var baseSize: CGSize
    private var zoomScale: CGFloat = 1.0
    private(set) var isGhostMode = false
    private var ghostOpacity: CGFloat = 0.45
    private var isReshooting = false

    private let onCopy: (CGImage, NSScreen) -> Void
    private let onSave: (CGImage, NSScreen) -> Void
    private let onReshoot: (@MainActor (CGRect, NSScreen) async -> CGImage?)?
    private var onClosed: ((PinWindowController) -> Void)?

    init(
        image: CGImage,
        initialSize: CGSize,
        captureRect: CGRect?,
        screen: NSScreen,
        onCopy: @escaping (CGImage, NSScreen) -> Void,
        onSave: @escaping (CGImage, NSScreen) -> Void,
        onReshoot: (@MainActor (CGRect, NSScreen) async -> CGImage?)?,
        onClosed: @escaping (PinWindowController) -> Void
    ) {
        self.captureRect = captureRect
        self.originScreen = screen
        let maxW = screen.visibleFrame.width * 0.72
        let maxH = screen.visibleFrame.height * 0.72
        let clampedScale = min(1.0, min(maxW / max(1, initialSize.width), maxH / max(1, initialSize.height)))
        let computedBase = CGSize(
            width: max(120, floor(initialSize.width * clampedScale)),
            height: max(84, floor(initialSize.height * clampedScale))
        )
        self.baseSize = computedBase
        let backingScale = max(1.0, screen.backingScaleFactor)
        let initialVault = LosslessPinVault(
            image: image,
            maxDisplayWidth: max(128, Int((computedBase.width * backingScale).rounded(.up))),
            maxDisplayHeight: max(96, Int((computedBase.height * backingScale).rounded(.up))),
            parkImmediately: true
        )
        self.beforeVault = initialVault
        self.onCopy = onCopy
        self.onSave = onSave
        self.onReshoot = onReshoot
        self.onClosed = onClosed
        super.init()

        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: floor(visible.midX - baseSize.width / 2),
            y: floor(visible.midY - baseSize.height / 2)
        )
        let frame = NSRect(origin: origin, size: baseSize)

        let panel = PinPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.colorSpace = originScreen?.colorSpace ?? NSScreen.main?.colorSpace ?? .displayP3
        panel.depthLimit = .twentyfourBitRGB
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let view = PinContentView(
            frame: NSRect(origin: .zero, size: baseSize),
            beforeVault: initialVault,
            canReshoot: (captureRect != nil && onReshoot != nil),
            initialGhostOpacity: ghostOpacity
        )
        view.onCopy = { [weak self] in self?.triggerCopy() }
        view.onSave = { [weak self] in self?.triggerSave() }
        view.onReshoot = { [weak self] in self?.triggerReshoot() }
        view.onCopyBeforeAfterCard = { [weak self] in self?.triggerCopyBeforeAfterCard() }
        view.onToggleGhost = { [weak self] in
            guard let self else { return }
            self.setGhostMode(!self.isGhostMode)
        }
        view.onGhostOpacityChanged = { [weak self] alpha in
            self?.setGhostOpacity(alpha)
        }
        view.onClose = { [weak self] in self?.closeAndRelease() }
        view.onZoom = { [weak self] delta, isPrecise in self?.adjustZoom(delta: delta, isPrecise: isPrecise) }
        view.onMagnify = { [weak self] magnification in self?.adjustMagnification(magnification) }
        view.onResetZoom = { [weak self] in self?.setZoom(1.0) }

        panel.contentView = view
        panel.alphaValue = 0
        self.panel = panel
        self.contentView = view
    }

    func configureInitialComparison(afterImage: CGImage, diffResult: PixelDiffResult?) {
        self.diffResult = diffResult
        resizePanelForComparisonImage(diffResult?.normalizedBeforeImage ?? afterImage)
        let screen = originScreen ?? panel?.screen ?? NSScreen.main
        let scale = max(1.0, screen?.backingScaleFactor ?? 2.0)
        let nextAfterVault = LosslessPinVault(
            image: afterImage,
            maxDisplayWidth: max(128, Int((baseSize.width * scale).rounded(.up))),
            maxDisplayHeight: max(96, Int((baseSize.height * scale).rounded(.up))),
            parkImmediately: zoomScale <= 1.05
        )
        self.afterVault = nextAfterVault
        contentView?.enterCompareMode(afterVault: nextAfterVault, diffResult: diffResult, initialSplit: 0.5)
        contentView?.setHoverBarVisibleForPreview(true)
    }

    private func resizePanelForComparisonImage(_ refImage: CGImage) {
        guard let panel else { return }
        let screen = originScreen ?? panel.screen ?? NSScreen.main
        let scale = max(1.0, screen?.backingScaleFactor ?? 2.0)
        let rawSize = CGSize(
            width: max(120, CGFloat(refImage.width) / scale),
            height: max(84, CGFloat(refImage.height) / scale)
        )
        let maxW = (screen?.visibleFrame.width ?? 1440) * 0.72
        let maxH = (screen?.visibleFrame.height ?? 900) * 0.72
        let clampedScale = min(1.0, min(maxW / max(1, rawSize.width), maxH / max(1, rawSize.height)))
        let nextBase = CGSize(
            width: max(120, floor(rawSize.width * clampedScale)),
            height: max(84, floor(rawSize.height * clampedScale))
        )
        baseSize = nextBase
        let targetW = floor(nextBase.width * zoomScale)
        let targetH = floor(nextBase.height * zoomScale)
        let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        var nextFrame = NSRect(
            x: floor(center.x - targetW * 0.5),
            y: floor(center.y - targetH * 0.5),
            width: targetW,
            height: targetH
        )
        if let vis = screen?.visibleFrame {
            nextFrame.origin.x = max(vis.minX + 8, min(vis.maxX - nextFrame.width - 8, nextFrame.origin.x))
            nextFrame.origin.y = max(vis.minY + 8, min(vis.maxY - nextFrame.height - 8, nextFrame.origin.y))
        }
        panel.setFrame(nextFrame, display: true)
    }

    func show() {
        guard let panel else { return }
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = Motion.snappyOut
            panel.animator().alphaValue = 1.0
        }
        if let contentView {
            Motion.animatePopIn(
                contentView.layer,
                bounds: contentView.bounds,
                fromYOffset: -4,
                fromScale: 0.96,
                duration: 0.14
            )
        }
    }

    // MARK: - Before / After Exact-Frame Re-Shoot

    private func triggerReshoot() {
        guard !isReshooting,
              let rect = captureRect,
              let onReshoot,
              let panel,
              let before = beforeVault?.fullResolutionImage() else { return }
        let targetScreen = originScreen ?? panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }

        isReshooting = true
        let wasGhost = isGhostMode
        panel.alphaValue = 0
        panel.orderOut(nil)
        unlockPillPanel?.orderOut(nil)

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(35))
            let fresh = await onReshoot(rect, screen)
            guard let self, let panel = self.panel else { return }
            self.isReshooting = false

            panel.orderFrontRegardless()
            panel.alphaValue = wasGhost ? self.ghostOpacity : 1.0
            if wasGhost {
                self.unlockPillPanel?.orderFrontRegardless()
            } else {
                panel.makeKeyAndOrderFront(nil)
            }

            guard let fresh else {
                ToastHUD.shared.show(
                    message: L10n.text(en: "Re-shoot failed", tr: "Tekrar çekilemedi"),
                    symbolName: "xmark.circle.fill",
                    accent: .error,
                    on: screen
                )
                return
            }

            SoundFX.playShutter()

            let computedDiff = await Task.detached(priority: .userInitiated) {
                ImageDiffEngine.computeDiff(before: before, after: fresh)
            }.value

            guard self.panel != nil else { return }
            self.diffResult = computedDiff
            self.resizePanelForComparisonImage(computedDiff?.normalizedBeforeImage ?? fresh)
            let scale = max(1.0, screen.backingScaleFactor)
            let nextAfterVault = LosslessPinVault(
                image: fresh,
                maxDisplayWidth: max(128, Int((self.baseSize.width * scale).rounded(.up))),
                maxDisplayHeight: max(96, Int((self.baseSize.height * scale).rounded(.up))),
                parkImmediately: self.zoomScale <= 1.05
            )
            self.afterVault = nextAfterVault
            self.contentView?.enterCompareMode(afterVault: nextAfterVault, diffResult: computedDiff)

            let pct = computedDiff.map { String(format: "%.1f%%", $0.changedPercent) } ?? ""
            let msg = pct.isEmpty
                ? L10n.text(en: "After captured · Drag divider to compare", tr: "Sonra yakalandı · Ayırıcıyı sürükle")
                : L10n.text(en: "After captured (\(pct) diff) · Drag divider", tr: "Sonra yakalandı (\(pct) fark) · Ayırıcıyı sürükle")
            ToastHUD.shared.show(message: msg, symbolName: "rectangle.split.2x1", accent: .success, on: screen)
        }
    }

    private func triggerCopyBeforeAfterCard() {
        guard let before = beforeVault?.fullResolutionImage(),
              let after = afterVault?.fullResolutionImage(),
              let screen = panel?.screen ?? NSScreen.main else { return }

        Task { @MainActor [weak self] in
            let card = await Task.detached(priority: .userInitiated) {
                ImageDiffEngine.renderBeforeAfterCard(before: before, after: after)
            }.value
            guard let self, let card else { return }
            self.onCopy(card, screen)
        }
    }

    // MARK: - Ghost Overlay Mode (Click-Through Stencil + Clickable Unlock Pill)

    func setGhostMode(_ enabled: Bool) {
        guard let panel, isGhostMode != enabled else { return }
        isGhostMode = enabled
        panel.ignoresMouseEvents = enabled
        contentView?.setGhostModeVisual(enabled)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = Motion.snappyOut
            panel.animator().alphaValue = enabled ? ghostOpacity : 1.0
        }

        if enabled {
            showUnlockPill()
            if let screen = panel.screen ?? NSScreen.main {
                ToastHUD.shared.show(
                    message: L10n.text(
                        en: "Ghost overlay active (click-through) · Click Unlock pill to restore",
                        tr: "Hayalet şablon aktif (tıklama geçirir) · Geri almak için Kilit Aç'a tıkla"
                    ),
                    symbolName: "eye.slash",
                    accent: .info,
                    on: screen
                )
            }
        } else {
            hideUnlockPill()
            panel.makeKeyAndOrderFront(nil)
            SoundFX.playTick()
        }
    }

    private func setGhostOpacity(_ value: CGFloat) {
        ghostOpacity = max(0.15, min(1.0, value))
        if isGhostMode, let panel {
            panel.alphaValue = ghostOpacity
        }
    }

    private func showUnlockPill() {
        hideUnlockPill()
        guard let panel else { return }

        let pillW: CGFloat = 116
        let pillH: CGFloat = 24
        let origin = NSPoint(
            x: floor(panel.frame.minX + 6),
            y: floor(panel.frame.maxY - pillH - 6)
        )

        let pill = NSPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: pillW, height: pillH)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        pill.level = .statusBar
        pill.appearance = NSAppearance(named: .darkAqua)
        pill.backgroundColor = .clear
        pill.isOpaque = false
        pill.hasShadow = true
        pill.colorSpace = .sRGB
        pill.depthLimit = .twentyfourBitRGB
        pill.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        pill.isReleasedWhenClosed = false

        let pillView = GhostUnlockPillView(frame: NSRect(x: 0, y: 0, width: pillW, height: pillH)) { [weak self] in
            self?.setGhostMode(false)
        }
        pill.contentView = pillView
        pill.orderFrontRegardless()
        unlockPillPanel = pill
    }

    private func hideUnlockPill() {
        if let pill = unlockPillPanel {
            (pill.contentView as? GhostUnlockPillView)?.teardown()
            pill.releaseBackingStoreAndClose()
            unlockPillPanel = nil
        }
    }

    // MARK: - Copy / Save / Zoom

    private func triggerCopy() {
        guard let screen = panel?.screen ?? NSScreen.main else { return }
        guard let img = activeExportImage() else { return }
        onCopy(img, screen)
    }

    private func triggerSave() {
        guard let screen = panel?.screen ?? NSScreen.main else { return }
        guard let img = activeExportImage() else { return }
        onSave(img, screen)
    }

    private func activeExportImage() -> CGImage? {
        guard let view = contentView else { return beforeVault?.fullResolutionImage() }
        switch view.compareMode {
        case .single:
            return beforeVault?.fullResolutionImage()
        case .split:
            return afterVault?.fullResolutionImage() ?? beforeVault?.fullResolutionImage()
        case .diff:
            return diffResult?.diffImage ?? afterVault?.fullResolutionImage() ?? beforeVault?.fullResolutionImage()
        }
    }

    private func adjustZoom(delta: CGFloat, isPrecise: Bool) {
        let factor: CGFloat
        if isPrecise {
            let clamped = max(-36.0, min(36.0, delta))
            factor = exp(clamped * 0.0085)
        } else {
            factor = delta > 0 ? 1.09 : (1.0 / 1.09)
        }
        setZoom(max(0.25, min(4.0, zoomScale * factor)))
    }

    private func adjustMagnification(_ magnification: CGFloat) {
        let factor = max(0.75, min(1.35, 1.0 + magnification))
        setZoom(max(0.25, min(4.0, zoomScale * factor)))
    }

    private func setZoom(_ newZoom: CGFloat) {
        guard let panel else { return }
        let previousZoom = zoomScale
        zoomScale = newZoom
        let oldFrame = panel.frame
        let newW = max(96, floor(baseSize.width * zoomScale))
        let newH = max(68, floor(baseSize.height * zoomScale))
        let newOrigin = NSPoint(
            x: floor(oldFrame.midX - newW / 2),
            y: floor(oldFrame.midY - newH / 2)
        )
        panel.setFrame(NSRect(origin: newOrigin, size: NSSize(width: newW, height: newH)), display: true)
        if zoomScale > 1.05, previousZoom <= 1.05 {
            _ = beforeVault?.fullResolutionImage(keepInflated: true)
            _ = afterVault?.fullResolutionImage(keepInflated: true)
            contentView?.refreshVaultLayerContents()
        } else if zoomScale <= 1.02, previousZoom > 1.02 {
            beforeVault?.parkFullResolution()
            afterVault?.parkFullResolution()
            contentView?.refreshVaultLayerContents()
            MemoryStats.reclaimUnusedMemory()
        }
        contentView?.updateZoomRendering(zoomScale: zoomScale)
        contentView?.showZoomPercent(Int((zoomScale * 100).rounded()))
    }

    func closeAndRelease() {
        guard panel != nil || beforeVault != nil else { return }
        hideUnlockPill()
        autoreleasepool {
            contentView?.teardown()
            panel?.delegate = nil
            panel?.releaseBackingStoreAndClose()
            panel = nil
            contentView = nil
            beforeVault?.releaseAll()
            afterVault?.releaseAll()
            beforeVault = nil
            afterVault = nil
            diffResult = nil
            CATransaction.flush()
        }
        MemoryStats.reclaimUnusedMemory()
        let callback = onClosed
        onClosed = nil
        callback?(self)
    }

    func windowWillClose(_ notification: Notification) {
        closeAndRelease()
    }
}

// MARK: - Clickable Floating Unlock Pill for Click-Through Ghost Pins

@MainActor
private final class GhostUnlockPillView: NSView {
    private var onUnlock: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?

    init(frame: NSRect, onUnlock: @escaping () -> Void) {
        self.onUnlock = onUnlock
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = frame.height * 0.5
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.amber.withAlphaComponent(0.55).cgColor

        let dot = NSView()
        dot.wantsLayer = true
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = StudioTheme.amber.cgColor

        let label = NSTextField(labelWithString: L10n.text(en: "Ghost · Unlock", tr: "Hayalet · Aç"))
        label.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        label.textColor = StudioTheme.textPrimary
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(dot)
        addSubview(label)
        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),
            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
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
        layer?.backgroundColor = StudioTheme.hover.cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = StudioTheme.hudSurface.cgColor
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if bounds.contains(pt) {
            onUnlock?()
        }
    }

    func teardown() {
        onUnlock = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - GPU-Composited Pin Content View (120 FPS Split Curtain, Pixel Diff X-Ray, Ghost Opacity)

@MainActor
final class PinContentView: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
    enum CompareMode {
        case single
        case split
        case diff
    }

    private nonisolated static let dragQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.shotlite.pin.filepromise"
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 2
        return q
    }()

    private var beforeVault: LosslessPinVault?
    private var afterVault: LosslessPinVault?
    private var diffResult: PixelDiffResult?
    private(set) var compareMode: CompareMode = .single
    private var splitRatio: CGFloat = 0.5
    private var isDraggingDivider = false
    private let canReshoot: Bool

    private let exportLock = NSLock()
    private nonisolated(unsafe) var exportVaultRef: LosslessPinVault?
    private nonisolated(unsafe) var exportFallbackImageRef: CGImage?

    // GPU Layers
    private let beforeLayer = CALayer()
    private let afterLayer = CALayer()
    private let afterMaskLayer = CALayer()
    private let dividerLineLayer = CALayer()
    private let dividerKnobLayer = CALayer()

    private var dragStartScreenPoint: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var trackingAreaRef: NSTrackingArea?

    private let hoverBar = NSView()
    private var hoverButtons: [GlassIconButton] = []
    private var compareToggleBtn: GlassIconButton?
    private var prCardBtn: GlassIconButton?
    private var compareDivider: GlassDivider?
    private var ghostBtn: GlassIconButton?
    private var opacitySlider: NSSlider?

    private let beforeTag = NSView()
    private let afterTag = NSView()
    private let afterTagLabel = NSTextField(labelWithString: "")

    private let zoomBadge = NSView()
    private let zoomLabel = NSTextField(labelWithString: L10n.percent(100))
    private var zoomHideWorkItem: DispatchWorkItem?

    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onReshoot: (() -> Void)?
    var onCopyBeforeAfterCard: (() -> Void)?
    var onToggleGhost: (() -> Void)?
    var onGhostOpacityChanged: ((CGFloat) -> Void)?
    var onClose: (() -> Void)?
    var onZoom: ((CGFloat, Bool) -> Void)?
    var onMagnify: ((CGFloat) -> Void)?
    var onResetZoom: (() -> Void)?

    init(frame: NSRect, beforeVault: LosslessPinVault, canReshoot: Bool = false, initialGhostOpacity: CGFloat = 0.45) {
        self.beforeVault = beforeVault
        self.exportVaultRef = beforeVault
        self.canReshoot = canReshoot
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1.0
        layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        let noActions: [String: CAAction] = [
            "bounds": NSNull(),
            "position": NSNull(),
            "contents": NSNull(),
            "hidden": NSNull(),
            "frame": NSNull(),
        ]

        beforeLayer.contents = beforeVault.displayImage
        beforeLayer.contentsGravity = .resizeAspect
        beforeLayer.minificationFilter = .trilinear
        beforeLayer.magnificationFilter = .linear
        beforeLayer.actions = noActions
        beforeLayer.frame = bounds
        layer?.addSublayer(beforeLayer)

        afterMaskLayer.backgroundColor = NSColor.white.cgColor
        afterMaskLayer.actions = noActions

        afterLayer.contentsGravity = .resizeAspect
        afterLayer.minificationFilter = .trilinear
        afterLayer.magnificationFilter = .linear
        afterLayer.mask = afterMaskLayer
        afterLayer.actions = noActions
        afterLayer.isHidden = true
        afterLayer.frame = bounds
        layer?.addSublayer(afterLayer)

        dividerLineLayer.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
        dividerLineLayer.shadowColor = NSColor.black.cgColor
        dividerLineLayer.shadowOpacity = 0.75
        dividerLineLayer.shadowRadius = 4
        dividerLineLayer.shadowOffset = .zero
        dividerLineLayer.actions = noActions
        dividerLineLayer.isHidden = true
        layer?.addSublayer(dividerLineLayer)

        dividerKnobLayer.cornerRadius = 11
        dividerKnobLayer.backgroundColor = StudioTheme.hudSurface.cgColor
        dividerKnobLayer.borderWidth = 1.25
        dividerKnobLayer.borderColor = NSColor.white.withAlphaComponent(0.90).cgColor
        dividerKnobLayer.shadowColor = NSColor.black.cgColor
        dividerKnobLayer.shadowOpacity = 0.55
        dividerKnobLayer.shadowRadius = 6
        dividerKnobLayer.shadowOffset = CGSize(width: 0, height: -2)
        dividerKnobLayer.actions = noActions
        dividerKnobLayer.isHidden = true
        layer?.addSublayer(dividerKnobLayer)

        setupCompareTags()
        setupHoverBar(initialGhostOpacity: initialGhostOpacity)
        setupZoomBadge()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        updateCompareLayers()
    }

    func enterCompareMode(afterVault: LosslessPinVault, diffResult: PixelDiffResult?, initialSplit: CGFloat = 0.5) {
        self.afterVault = afterVault
        self.diffResult = diffResult
        self.splitRatio = max(0.05, min(0.95, initialSplit))
        self.compareMode = .split

        exportLock.lock()
        exportVaultRef = afterVault
        exportFallbackImageRef = nil
        exportLock.unlock()

        compareToggleBtn?.isHidden = false
        prCardBtn?.isHidden = false
        compareDivider?.isHidden = false
        layer?.backgroundColor = StudioTheme.recessed.cgColor
        applyCompareVisualState()
    }

    func toggleDiffMode() {
        guard afterVault != nil else { return }
        if compareMode == .split {
            compareMode = .diff
        } else {
            compareMode = .split
        }
        applyCompareVisualState()
    }

    func refreshVaultLayerContents() {
        applyCompareVisualState()
        CATransaction.flush()
    }

    func setGhostModeVisual(_ active: Bool) {
        ghostBtn?.isSelected = active
        if active {
            hoverBar.alphaValue = 0
        }
    }

    private func applyCompareVisualState() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch compareMode {
        case .single:
            beforeLayer.contents = beforeVault?.displayImage
            exportLock.lock()
            exportVaultRef = beforeVault
            exportFallbackImageRef = nil
            exportLock.unlock()
            afterLayer.isHidden = true
            dividerLineLayer.isHidden = true
            dividerKnobLayer.isHidden = true
            beforeTag.isHidden = true
            afterTag.isHidden = true

        case .split:
            beforeLayer.contents = diffResult?.normalizedBeforeImage ?? beforeVault?.displayImage
            afterLayer.contents = diffResult?.alignedAfterImage ?? afterVault?.displayImage
            exportLock.lock()
            exportVaultRef = afterVault ?? beforeVault
            exportFallbackImageRef = nil
            exportLock.unlock()
            afterLayer.isHidden = false
            dividerLineLayer.isHidden = false
            dividerKnobLayer.isHidden = false
            beforeTag.isHidden = false
            afterTag.isHidden = false
            afterTagLabel.stringValue = L10n.text(en: "AFTER", tr: "SONRA")
            compareToggleBtn?.isSelected = false
            compareToggleBtn?.setSymbol("waveform.path.ecg", pointSize: 11.5)

        case .diff:
            let activeDiff = diffResult?.diffImage ?? afterVault?.displayImage ?? beforeVault?.displayImage
            beforeLayer.contents = activeDiff
            exportLock.lock()
            if let diffImg = diffResult?.diffImage {
                exportVaultRef = nil
                exportFallbackImageRef = diffImg
            } else {
                exportVaultRef = afterVault ?? beforeVault
                exportFallbackImageRef = nil
            }
            exportLock.unlock()
            afterLayer.isHidden = true
            dividerLineLayer.isHidden = true
            dividerKnobLayer.isHidden = true
            beforeTag.isHidden = true
            afterTag.isHidden = false
            let pct = diffResult.map { String(format: "%.1f%%", $0.changedPercent) } ?? "0%"
            afterTagLabel.stringValue = L10n.text(en: "DIFF · \(pct)", tr: "FARK · \(pct)")
            compareToggleBtn?.isSelected = true
            compareToggleBtn?.setSymbol("rectangle.split.2x1", pointSize: 11.5)
        }
        CATransaction.commit()
        updateCompareLayers()
    }

    private func updateCompareLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        beforeLayer.frame = bounds
        afterLayer.frame = bounds

        if compareMode == .split {
            let divX = floor(bounds.width * splitRatio)
            afterMaskLayer.frame = CGRect(x: divX, y: 0, width: max(0, bounds.width - divX), height: bounds.height)
            dividerLineLayer.frame = CGRect(x: divX - 0.75, y: 0, width: 1.5, height: bounds.height)
            dividerKnobLayer.frame = CGRect(x: divX - 11, y: floor(bounds.midY - 11), width: 22, height: 22)
        }
        CATransaction.commit()
    }

    private func setupCompareTags() {
        func styleTag(_ box: NSView, label: NSTextField, text: String) {
            box.wantsLayer = true
            box.translatesAutoresizingMaskIntoConstraints = false
            box.layer?.cornerRadius = 5
            box.layer?.backgroundColor = StudioTheme.hudSurface.cgColor
            box.layer?.borderWidth = 0.75
            box.layer?.borderColor = StudioTheme.hairlineStrong.cgColor
            box.isHidden = true

            label.stringValue = text
            label.font = NSFont.monospacedSystemFont(ofSize: 9.5, weight: .semibold)
            label.textColor = StudioTheme.textPrimary
            label.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 6),
                label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6),
                label.topAnchor.constraint(equalTo: box.topAnchor, constant: 3),
                label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -3),
            ])
        }

        let bLabel = NSTextField(labelWithString: "")
        styleTag(beforeTag, label: bLabel, text: L10n.text(en: "BEFORE", tr: "ÖNCE"))
        styleTag(afterTag, label: afterTagLabel, text: L10n.text(en: "AFTER", tr: "SONRA"))

        addSubview(beforeTag)
        addSubview(afterTag)
        NSLayoutConstraint.activate([
            beforeTag.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            beforeTag.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            afterTag.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            afterTag.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    private func setupHoverBar(initialGhostOpacity: CGFloat) {
        hoverBar.wantsLayer = true
        hoverBar.layer?.cornerRadius = 8
        hoverBar.layer?.cornerCurve = .continuous
        hoverBar.layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        hoverBar.layer?.borderWidth = 0.75
        hoverBar.layer?.borderColor = StudioTheme.hairlineStrong.cgColor
        hoverBar.alphaValue = 0
        hoverBar.translatesAutoresizingMaskIntoConstraints = false

        var views: [NSView] = []

        if canReshoot {
            let reshootBtn = GlassIconButton(
                symbol: "arrow.clockwise",
                tooltip: L10n.text(en: "Re-Shoot Exact Frame (⌘R)", tr: "Aynı Kareyi Tekrar Çek (⌘R)"),
                size: 24,
                iconPointSize: 11.5,
                iconBox: 14,
                cornerRadius: 6
            ) { [weak self] in self?.onReshoot?() }
            hoverButtons.append(reshootBtn)
            views.append(reshootBtn)
        }

        let diffBtn = GlassIconButton(
            symbol: "waveform.path.ecg",
            tooltip: L10n.text(en: "Toggle Swipe / Pixel-Diff X-Ray (D)", tr: "Perde / Piksel Farkı X-Ray (D)"),
            size: 24,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 6
        ) { [weak self] in self?.toggleDiffMode() }
        diffBtn.isHidden = true
        compareToggleBtn = diffBtn
        hoverButtons.append(diffBtn)
        views.append(diffBtn)

        let cardBtn = GlassIconButton(
            symbol: "square.and.arrow.up",
            tooltip: L10n.text(en: "Copy Before/After PR Card (⌘E)", tr: "Önce/Sonra Kartını Kopyala (⌘E)"),
            size: 24,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 6
        ) { [weak self] in self?.onCopyBeforeAfterCard?() }
        cardBtn.isHidden = true
        prCardBtn = cardBtn
        hoverButtons.append(cardBtn)
        views.append(cardBtn)

        let cDiv = GlassDivider(height: 14)
        cDiv.isHidden = true
        compareDivider = cDiv
        views.append(cDiv)

        let ghostButton = GlassIconButton(
            symbol: "eye.slash",
            tooltip: L10n.text(en: "Ghost Overlay Click-Through (G)", tr: "Hayalet Şablon — Tıklama Geçir (G)"),
            size: 24,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 6
        ) { [weak self] in self?.onToggleGhost?() }
        ghostBtn = ghostButton
        hoverButtons.append(ghostButton)
        views.append(ghostButton)

        let slider = NSSlider(
            value: Double(initialGhostOpacity),
            minValue: 0.15,
            maxValue: 0.90,
            target: self,
            action: #selector(opacitySliderChanged(_:))
        )
        slider.controlSize = .mini
        slider.isContinuous = true
        slider.toolTip = L10n.text(en: "Ghost overlay opacity", tr: "Hayalet şablon opaklığı")
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 46).isActive = true
        opacitySlider = slider
        views.append(slider)

        views.append(GlassDivider(height: 14))

        let copyBtn = GlassIconButton(
            symbol: "doc.on.doc",
            tooltip: L10n.text(en: "Copy (⌘C)", tr: "Kopyala (⌘C)"),
            size: 24,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 6
        ) { [weak self] in self?.onCopy?() }

        let saveBtn = GlassIconButton(
            symbol: "square.and.arrow.down",
            tooltip: L10n.text(en: "Save (⌘S)", tr: "Kaydet (⌘S)"),
            size: 24,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 6
        ) { [weak self] in self?.onSave?() }

        let closeBtn = GlassIconButton(
            symbol: "xmark",
            tooltip: L10n.text(en: "Close (Esc)", tr: "Kapat (Esc)"),
            size: 24,
            iconPointSize: 11.5,
            iconBox: 14,
            cornerRadius: 6,
            isDestructive: true
        ) { [weak self] in self?.onClose?() }

        hoverButtons.append(contentsOf: [copyBtn, saveBtn, closeBtn])
        views.append(contentsOf: [copyBtn, saveBtn, closeBtn])

        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        hoverBar.addSubview(stack)

        addSubview(hoverBar)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: hoverBar.leadingAnchor, constant: 5),
            stack.trailingAnchor.constraint(equalTo: hoverBar.trailingAnchor, constant: -5),
            stack.topAnchor.constraint(equalTo: hoverBar.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: hoverBar.bottomAnchor, constant: -4),
            hoverBar.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            hoverBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        ])
    }

    private func setupZoomBadge() {
        zoomBadge.wantsLayer = true
        zoomBadge.layer?.cornerRadius = 6
        zoomBadge.layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        zoomBadge.layer?.borderWidth = 0.75
        zoomBadge.layer?.borderColor = StudioTheme.hairlineStrong.cgColor
        zoomBadge.alphaValue = 0
        zoomBadge.translatesAutoresizingMaskIntoConstraints = false

        zoomLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        zoomLabel.textColor = StudioTheme.textPrimary
        zoomLabel.translatesAutoresizingMaskIntoConstraints = false
        zoomBadge.addSubview(zoomLabel)

        addSubview(zoomBadge)
        NSLayoutConstraint.activate([
            zoomLabel.leadingAnchor.constraint(equalTo: zoomBadge.leadingAnchor, constant: 7),
            zoomLabel.trailingAnchor.constraint(equalTo: zoomBadge.trailingAnchor, constant: -7),
            zoomLabel.topAnchor.constraint(equalTo: zoomBadge.topAnchor, constant: 3),
            zoomLabel.bottomAnchor.constraint(equalTo: zoomBadge.bottomAnchor, constant: -3),

            zoomBadge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            zoomBadge.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    func showZoomPercent(_ percent: Int) {
        zoomLabel.stringValue = L10n.percent(percent)
        zoomHideWorkItem?.cancel()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.10
            zoomBadge.animator().alphaValue = 1.0
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                self.zoomBadge.animator().alphaValue = 0.0
            }
        }
        zoomHideWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: workItem)
    }

    /// Programmatic hover bar reveal (for visual verification snapshots).
    func setHoverBarVisibleForPreview(_ visible: Bool) {
        hoverBar.alphaValue = visible ? 1.0 : 0.0
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = Motion.snappyOut
            hoverBar.animator().alphaValue = 1.0
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard compareMode == .split else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let divX = bounds.width * splitRatio
        if abs(pt.x - divX) <= 14 && !hoverBar.frame.contains(pt) {
            NSCursor.resizeLeftRight.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = Motion.smoothOut
            hoverBar.animator().alphaValue = 0.0
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)

        let pt = convert(event.locationInWindow, from: nil)

        // Dragging near the vertical split curtain moves the Before/After divider at 120 FPS
        if compareMode == .split, !(hoverBar.alphaValue > 0.1 && hoverBar.frame.contains(pt)) {
            let divX = bounds.width * splitRatio
            if abs(pt.x - divX) <= 16 {
                isDraggingDivider = true
                return
            }
        }

        if event.clickCount == 2 {
            onResetZoom?()
            return
        }

        // Hold Option while dragging to export PNG file straight to Finder / Chrome / Slack
        if event.modifierFlags.contains(.option), let image = (exportFallbackImageRef ?? afterVault?.displayImage ?? beforeVault?.displayImage) {
            let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: self)
            let item = NSDraggingItem(pasteboardWriter: provider)
            let preview = NSImage(cgImage: image, size: bounds.size)
            item.setDraggingFrame(bounds, contents: preview)
            beginDraggingSession(with: [item], event: event, source: self)
            return
        }

        dragStartScreenPoint = NSEvent.mouseLocation
        dragStartWindowOrigin = window?.frame.origin
    }

    override func mouseDragged(with event: NSEvent) {
        if isDraggingDivider {
            let pt = convert(event.locationInWindow, from: nil)
            splitRatio = max(0.04, min(0.96, pt.x / max(1, bounds.width)))
            updateCompareLayers()
            return
        }
        guard let startMouse = dragStartScreenPoint, let startOrigin = dragStartWindowOrigin else { return }
        let now = NSEvent.mouseLocation
        let nx = startOrigin.x + (now.x - startMouse.x)
        let ny = startOrigin.y + (now.y - startMouse.y)
        window?.setFrameOrigin(NSPoint(x: nx, y: ny))
    }

    override func mouseUp(with event: NSEvent) {
        isDraggingDivider = false
        dragStartScreenPoint = nil
        dragStartWindowOrigin = nil
    }

    /// Switches automatically to razor-sharp pixel-grid rendering (`nearest`) at >= 175% zoom for UI inspection.
    func updateZoomRendering(zoomScale: CGFloat) {
        let filter: CALayerContentsFilter = zoomScale >= 1.75 ? .nearest : .linear
        if beforeLayer.magnificationFilter != filter {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            beforeLayer.magnificationFilter = filter
            afterLayer.magnificationFilter = filter
            CATransaction.commit()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 0.25 : 0.05
        if abs(event.scrollingDeltaY) > threshold {
            onZoom?(event.scrollingDeltaY, event.hasPreciseScrollingDeltas)
        }
    }

    override func magnify(with event: NSEvent) {
        if abs(event.magnification) > 0.002 {
            onMagnify?(event.magnification)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        if canReshoot {
            menu.addItem(withTitle: L10n.text(en: "Re-Shoot Exact Frame (⌘R)", tr: "Aynı Kareyi Tekrar Çek (⌘R)"), action: #selector(handleReshoot), keyEquivalent: "").target = self
        }
        if afterVault != nil {
            menu.addItem(withTitle: L10n.text(en: "Toggle Split / Pixel-Diff X-Ray (D)", tr: "Perde / Piksel Farkı X-Ray (D)"), action: #selector(handleToggleDiff), keyEquivalent: "").target = self
            menu.addItem(withTitle: L10n.text(en: "Copy Before/After PR Card (⌘E)", tr: "Önce/Sonra Kartını Kopyala (⌘E)"), action: #selector(handleCopyCard), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: L10n.text(en: "Ghost Overlay Click-Through (G)", tr: "Hayalet Şablon — Tıklama Geçir (G)"), action: #selector(handleToggleGhost), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.text(en: "Copy to Clipboard (⌘C)", tr: "Panoya Kopyala (⌘C)"), action: #selector(handleCopy), keyEquivalent: "").target = self
        menu.addItem(withTitle: L10n.text(en: "Save… (⌘S)", tr: "Kaydet… (⌘S)"), action: #selector(handleSave), keyEquivalent: "").target = self
        menu.addItem(withTitle: L10n.text(en: "Actual Size (100%)", tr: "Orijinal Boyut (%100)"), action: #selector(handleResetZoom), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.text(en: "Close (Esc)", tr: "Kapat (Esc)"), action: #selector(handleClose), keyEquivalent: "").target = self
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags == .command && key == "c" { onCopy?(); return true }
        if flags == .command && key == "s" { onSave?(); return true }
        if flags == .command && key == "r" && canReshoot { onReshoot?(); return true }
        if flags == .command && key == "e" && afterVault != nil { onCopyBeforeAfterCard?(); return true }
        if flags == .command && key == "w" { onClose?(); return true }
        if event.keyCode == 53 { onClose?(); return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        let noMods = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        let key = event.charactersIgnoringModifiers?.lowercased()
        if event.keyCode == 53 {
            onClose?()
        } else if noMods && key == "g" {
            onToggleGhost?()
        } else if noMods && key == "d" && afterVault != nil {
            toggleDiffMode()
        } else {
            super.keyDown(with: event)
        }
    }

    // MARK: - Option+Drag PNG File Promise

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    nonisolated func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        Self.dragQueue
    }

    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        ImageEncoder.defaultFilename(format: .png)
    }

    nonisolated func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider,
        writePromiseTo url: URL,
        completionHandler: @escaping (Error?) -> Void
    ) {
        exportLock.lock()
        let vault = exportVaultRef
        let fallbackImg = exportFallbackImageRef
        exportLock.unlock()

        let encoded: Data?
        if let vault {
            encoded = vault.losslessPNGData()
        } else if let fallbackImg {
            encoded = ImageEncoder.encode(fallbackImg, format: .png)
        } else {
            encoded = nil
        }

        guard let data = encoded else {
            completionHandler(NSError(domain: "ShotLite", code: 1))
            return
        }
        do {
            try data.write(to: url, options: .atomic)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }

    @objc private func opacitySliderChanged(_ sender: NSSlider) {
        onGhostOpacityChanged?(CGFloat(sender.doubleValue))
    }

    @objc private func handleReshoot() { onReshoot?() }
    @objc private func handleToggleDiff() { toggleDiffMode() }
    @objc private func handleCopyCard() { onCopyBeforeAfterCard?() }
    @objc private func handleToggleGhost() { onToggleGhost?() }
    @objc private func handleCopy() { onCopy?() }
    @objc private func handleSave() { onSave?() }
    @objc private func handleClose() { onClose?() }
    @objc private func handleResetZoom() { onResetZoom?() }

    func teardown() {
        zoomHideWorkItem?.cancel()
        zoomHideWorkItem = nil
        hoverButtons.forEach { $0.teardown() }
        hoverButtons.removeAll(keepingCapacity: false)
        compareToggleBtn = nil
        prCardBtn = nil
        compareDivider = nil
        ghostBtn = nil
        opacitySlider = nil
        beforeLayer.contents = nil
        afterLayer.contents = nil
        beforeVault = nil
        afterVault = nil
        diffResult = nil
        exportLock.lock()
        exportVaultRef = nil
        exportFallbackImageRef = nil
        exportLock.unlock()
        onCopy = nil
        onSave = nil
        onReshoot = nil
        onCopyBeforeAfterCard = nil
        onToggleGhost = nil
        onGhostOpacityChanged = nil
        onClose = nil
        onZoom = nil
        onMagnify = nil
        onResetZoom = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}
