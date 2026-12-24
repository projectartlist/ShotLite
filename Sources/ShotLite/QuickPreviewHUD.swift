import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore
import UniformTypeIdentifiers

/// CleanShot X-inspired ephemeral floating Quick Preview card in the bottom-right corner.
/// Springs smoothly into view with a tiny downscaled thumbnail, supports direct drag-and-drop
/// (to Chrome, Slack, Finder), quick actions (Pin, OCR, Save/Finder, Copy), hover-to-pause,
/// and deterministic teardown so idle RAM drops straight back to 0 KB.
@MainActor
final class QuickPreviewHUD {
    static let shared = QuickPreviewHUD()

    struct Actions {
        let onPin: (URL, CGSize, NSScreen) -> Void
        let onBeautify: (URL, NSScreen) -> Void
        let onOCR: (URL, NSScreen) -> Void
        let onSave: (URL, NSScreen) -> Void
        let onCopy: (URL, NSScreen) -> Void
        let onRevealInFinder: (URL) -> Void
    }

    private var panel: NSPanel?
    private var cardView: QuickPreviewCardView?
    private var dismissWorkItem: DispatchWorkItem?

    private init() {}

    /// Computes the exact screen-space target rectangle for the card so flying thumbnail animations land precisely.
    static func targetFrame(forPixelSize pixelSize: CGSize, on screen: NSScreen) -> NSRect {
        let cardWidth: CGFloat = 278
        let thumbAspect = max(0.35, min(2.4, pixelSize.width / max(1, pixelSize.height)))
        let thumbContainerW: CGFloat = cardWidth - 20
        let thumbContainerH = max(86, min(148, floor(thumbContainerW / thumbAspect)))
        let cardHeight = 32 + thumbContainerH + 40 + 18
        let visible = screen.visibleFrame
        return NSRect(
            x: floor(visible.maxX - cardWidth - 18),
            y: floor(visible.minY + 18),
            width: cardWidth,
            height: cardHeight
        )
    }

    static func targetFrame(for sourceImage: CGImage, on screen: NSScreen) -> NSRect {
        targetFrame(forPixelSize: CGSize(width: sourceImage.width, height: sourceImage.height), on: screen)
    }

    func show(
        thumbnail: CGImage,
        pixelSize: CGSize,
        backingFileURL: URL,
        statusText: String,
        savedURL: URL?,
        on screen: NSScreen,
        arrivalBounce: Bool = false,
        actions: Actions
    ) {
        dismissImmediately()

        let targetFrame = Self.targetFrame(forPixelSize: pixelSize, on: screen)
        let thumbContainerH = targetFrame.height - 90

        let hud = NSPanel(
            contentRect: targetFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hud.level = .floating
        hud.backgroundColor = .clear
        hud.isOpaque = false
        hud.hasShadow = true
        hud.appearance = NSAppearance(named: .darkAqua)
        hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hud.isReleasedWhenClosed = false

        let card = QuickPreviewCardView(
            frame: NSRect(origin: .zero, size: targetFrame.size),
            thumbnail: thumbnail,
            backingFileURL: backingFileURL,
            pixelSize: pixelSize,
            thumbHeight: thumbContainerH,
            statusText: statusText,
            savedURL: savedURL,
            screen: screen,
            actions: actions
        )
        card.onHoverChanged = { [weak self] hovering in
            self?.handleHoverChange(hovering)
        }
        card.onDismissRequested = { [weak self] in
            self?.slideOutAndDestroy()
        }

        hud.contentView = card
        self.panel = hud
        self.cardView = card

        hud.orderFrontRegardless()
        card.layoutSubtreeIfNeeded()
        if arrivalBounce {
            Motion.animateSpringPopIn(
                card.layer,
                bounds: card.bounds,
                fromXOffset: 0,
                fromYOffset: -6,
                fromScale: 0.90,
                stiffness: 380,
                damping: 16
            )
        } else {
            Motion.animateSpringPopIn(
                card.layer,
                bounds: card.bounds,
                fromXOffset: 12,
                fromYOffset: -36,
                fromScale: 0.80,
                stiffness: 310,
                damping: 18
            )
        }

        scheduleDismiss(after: 3.6)
    }

    func dismissImmediately() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        cardView?.teardown()
        cardView = nil
        if let panel {
            panel.releaseBackingStoreAndClose()
            self.panel = nil
            CATransaction.flush()
            MemoryStats.reclaimUnusedMemory()
        }
    }

    private func scheduleDismiss(after delay: TimeInterval) {
        dismissWorkItem?.cancel()
        cardView?.startCountdownBar(duration: delay)
        let work = DispatchWorkItem { [weak self] in
            self?.slideOutAndDestroy()
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func handleHoverChange(_ hovering: Bool) {
        if hovering {
            dismissWorkItem?.cancel()
            dismissWorkItem = nil
            cardView?.pauseCountdownBar()
        } else if panel != nil {
            scheduleDismiss(after: 1.8)
        }
    }

    private func slideOutAndDestroy() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        guard let currentPanel = panel else { return }
        if let layer = cardView?.layer {
            let slide = CABasicAnimation(keyPath: "transform")
            slide.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            slide.toValue = NSValue(caTransform3D: CATransform3DMakeTranslation(24, -10, 0))
            slide.duration = 0.22
            slide.timingFunction = Motion.smoothOut
            slide.fillMode = .forwards
            slide.isRemovedOnCompletion = false
            layer.add(slide, forKey: "shotlite.quickPreviewExit")
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            ctx.timingFunction = Motion.smoothOut
            currentPanel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.panel === currentPanel else { return }
                self.cardView?.teardown()
                self.cardView = nil
                currentPanel.releaseBackingStoreAndClose()
                self.panel = nil
                CATransaction.flush()
                MemoryStats.reclaimUnusedMemory()
            }
        })
    }
}

// MARK: - Draggable Thumbnail Preview View

@MainActor
private final class DraggableThumbnailView: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
    private nonisolated static let dragQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.shotlite.quickpreview-drag"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()

    private var thumbnail: CGImage?
    private let backingFileURL: URL
    private let imageLayer = CALayer()
    private var dragOrigin: NSPoint?

    init(thumbnail: CGImage, backingFileURL: URL) {
        self.thumbnail = thumbnail
        self.backingFileURL = backingFileURL
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.32).cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor

        imageLayer.contents = thumbnail
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        layer?.addSublayer(imageLayer)

        translatesAutoresizingMaskIntoConstraints = false
        toolTip = L10n.text(en: "Drag and drop into another app", tr: "Başka bir uygulamaya sürükleyip bırakabilirsiniz")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        CATransaction.commit()
    }

    override func mouseDown(with event: NSEvent) {
        dragOrigin = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragOrigin, let image = thumbnail else { return }
        let pt = convert(event.locationInWindow, from: nil)
        guard hypot(pt.x - start.x, pt.y - start.y) >= 4 else { return }
        dragOrigin = nil

        let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: self)
        let item = NSDraggingItem(pasteboardWriter: provider)
        let preview = NSImage(cgImage: image, size: bounds.size)
        item.setDraggingFrame(bounds, contents: preview)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        dragOrigin = nil
    }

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
        guard let data = RecentCapturesStore.loadPNGData(from: backingFileURL) else {
            completionHandler(NSError(domain: "ShotLite", code: 2))
            return
        }
        do {
            try data.write(to: url, options: .atomic)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }

    func teardown() {
        imageLayer.contents = nil
        thumbnail = nil
    }
}

// MARK: - Quick Preview Card Container View

@MainActor
private final class QuickPreviewCardView: GlassDockContainer {
    var onHoverChanged: ((Bool) -> Void)?
    var onDismissRequested: (() -> Void)?

    private var backingFileURL: URL?
    private let pixelSize: CGSize
    private weak var screenRef: NSScreen?
    private var savedURL: URL?
    private var actions: QuickPreviewHUD.Actions?

    private var thumbView: DraggableThumbnailView?
    private var actionButtons: [GlassIconButton] = []
    private var trackingAreaRef: NSTrackingArea?
    private let progressBarLayer = CAGradientLayer()

    init(
        frame: NSRect,
        thumbnail: CGImage,
        backingFileURL: URL,
        pixelSize: CGSize,
        thumbHeight: CGFloat,
        statusText: String,
        savedURL: URL?,
        screen: NSScreen,
        actions: QuickPreviewHUD.Actions
    ) {
        self.backingFileURL = backingFileURL
        self.pixelSize = pixelSize
        self.savedURL = savedURL
        self.screenRef = screen
        self.actions = actions
        super.init(cornerRadius: 15, useBehindWindowBlending: true)
        self.frame = frame

        setupCardContent(
            thumbnail: thumbnail,
            backingFileURL: backingFileURL,
            thumbHeight: thumbHeight,
            statusText: statusText
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupCardContent(
        thumbnail: CGImage,
        backingFileURL: URL,
        thumbHeight: CGFloat,
        statusText: String
    ) {
        // Header row: Green badge + Pixel dims + Close button
        let checkIcon = NSImageView()
        if let sym = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
            checkIcon.image = sym.withSymbolConfiguration(cfg)
        }
        checkIcon.contentTintColor = NSColor(srgbRed: 0.22, green: 0.88, blue: 0.44, alpha: 1.0)
        checkIcon.translatesAutoresizingMaskIntoConstraints = false

        let statusLabel = NSTextField(labelWithString: statusText)
        statusLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        statusLabel.textColor = .white
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let dimLabel = NSTextField(labelWithString: "\(Int(pixelSize.width))×\(Int(pixelSize.height))")
        dimLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        dimLabel.textColor = NSColor.white.withAlphaComponent(0.55)
        dimLabel.translatesAutoresizingMaskIntoConstraints = false

        let closeBtn = GlassIconButton(
            symbol: "xmark",
            tooltip: L10n.text(en: "Close", tr: "Kapat"),
            size: 22,
            iconPointSize: 10.5,
            iconBox: 13,
            cornerRadius: 6,
            isDestructive: true
        ) { [weak self] in
            self?.onDismissRequested?()
        }

        let headerSpacer = NSView()
        headerSpacer.translatesAutoresizingMaskIntoConstraints = false
        let headerRow = NSStackView(views: [checkIcon, statusLabel, dimLabel, headerSpacer, closeBtn])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 6
        headerRow.translatesAutoresizingMaskIntoConstraints = false

        // Center draggable thumbnail
        let thumb = DraggableThumbnailView(thumbnail: thumbnail, backingFileURL: backingFileURL)
        self.thumbView = thumb

        // Bottom quick-action strip
        let pinBtn = GlassIconButton(
            symbol: "pin.fill",
            tooltip: L10n.text(en: "Pin to Screen", tr: "Ekrana Sabitle"),
            size: 28,
            iconPointSize: 12.5,
            iconBox: 16,
            cornerRadius: 7
        ) { [weak self] in
            guard let self, let fileURL = self.backingFileURL, let scr = self.screenRef else { return }
            let acts = self.actions
            let sz = CGSize(
                width: max(80, self.pixelSize.width / max(1, scr.backingScaleFactor)),
                height: max(60, self.pixelSize.height / max(1, scr.backingScaleFactor))
            )
            self.onDismissRequested?()
            acts?.onPin(fileURL, sz, scr)
        }

        let beautifyBtn = GlassIconButton(
            symbol: "sparkles",
            tooltip: L10n.text(en: "Beautify Studio", tr: "Güzelleştir (Stüdyo)"),
            size: 28,
            iconPointSize: 12.5,
            iconBox: 16,
            cornerRadius: 7
        ) { [weak self] in
            guard let self, let fileURL = self.backingFileURL, let scr = self.screenRef else { return }
            let acts = self.actions
            self.onDismissRequested?()
            acts?.onBeautify(fileURL, scr)
        }

        let ocrBtn = GlassIconButton(
            symbol: "text.viewfinder",
            tooltip: L10n.text(en: "Copy Text (OCR)", tr: "Metni Oku (OCR)"),
            size: 28,
            iconPointSize: 12.5,
            iconBox: 16,
            cornerRadius: 7
        ) { [weak self] in
            guard let self, let fileURL = self.backingFileURL, let scr = self.screenRef else { return }
            let acts = self.actions
            self.onDismissRequested?()
            acts?.onOCR(fileURL, scr)
        }

        let saveOrFinderBtn: GlassIconButton
        if let url = savedURL {
            saveOrFinderBtn = GlassIconButton(
                symbol: "folder.fill",
                tooltip: L10n.text(en: "Reveal in Finder", tr: "Finder'da Göster"),
                size: 28,
                iconPointSize: 12.5,
                iconBox: 16,
                cornerRadius: 7
            ) { [weak self] in
                let acts = self?.actions
                self?.onDismissRequested?()
                acts?.onRevealInFinder(url)
            }
        } else {
            saveOrFinderBtn = GlassIconButton(
                symbol: "square.and.arrow.down",
                tooltip: L10n.text(en: "Save to File", tr: "Dosya Olarak Kaydet"),
                size: 28,
                iconPointSize: 12.5,
                iconBox: 16,
                cornerRadius: 7
            ) { [weak self] in
                guard let self, let fileURL = self.backingFileURL, let scr = self.screenRef else { return }
                let acts = self.actions
                self.onDismissRequested?()
                acts?.onSave(fileURL, scr)
            }
        }

        let copyBtn = GlassIconButton(
            symbol: "doc.on.doc",
            tooltip: L10n.text(en: "Copy Again", tr: "Tekrar Kopyala"),
            size: 28,
            iconPointSize: 12.5,
            iconBox: 16,
            cornerRadius: 7
        ) { [weak self] in
            guard let self, let fileURL = self.backingFileURL, let scr = self.screenRef else { return }
            self.actions?.onCopy(fileURL, scr)
            Motion.animateSpringBounce(self.layer, bounds: self.bounds, peakScale: 1.04)
        }

        let dragHint = NSTextField(labelWithString: L10n.text(en: "Drag ↗", tr: "Sürükle ↗"))
        dragHint.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        dragHint.textColor = NSColor.white.withAlphaComponent(0.45)
        dragHint.translatesAutoresizingMaskIntoConstraints = false

        let footerSpacer = NSView()
        footerSpacer.translatesAutoresizingMaskIntoConstraints = false

        actionButtons = [closeBtn, pinBtn, beautifyBtn, ocrBtn, saveOrFinderBtn, copyBtn]

        let footerRow = NSStackView(views: [beautifyBtn, pinBtn, ocrBtn, saveOrFinderBtn, copyBtn, footerSpacer, dragHint])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 4
        footerRow.translatesAutoresizingMaskIntoConstraints = false

        // Bottom edge animated countdown progress bar
        progressBarLayer.colors = [
            NSColor(srgbRed: 0.14, green: 0.62, blue: 1.0, alpha: 0.95).cgColor,
            NSColor(srgbRed: 0.25, green: 0.88, blue: 0.96, alpha: 0.95).cgColor,
        ]
        progressBarLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        progressBarLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        progressBarLayer.anchorPoint = CGPoint(x: 0.0, y: 0.0)
        effectView.layer?.addSublayer(progressBarLayer)

        effectView.addSubview(headerRow)
        effectView.addSubview(thumb)
        effectView.addSubview(footerRow)

        NSLayoutConstraint.activate([
            checkIcon.widthAnchor.constraint(equalToConstant: 14),
            checkIcon.heightAnchor.constraint(equalToConstant: 14),

            headerRow.topAnchor.constraint(equalTo: effectView.topAnchor, constant: 8),
            headerRow.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 10),
            headerRow.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -8),

            thumb.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 7),
            thumb.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 10),
            thumb.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -10),
            thumb.heightAnchor.constraint(equalToConstant: thumbHeight),

            footerRow.topAnchor.constraint(equalTo: thumb.bottomAnchor, constant: 7),
            footerRow.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 10),
            footerRow.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -10),
            footerRow.bottomAnchor.constraint(equalTo: effectView.bottomAnchor, constant: -9),
        ])
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressBarLayer.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: 2.5)
        progressBarLayer.position = CGPoint(x: 0, y: 0)
        CATransaction.commit()
    }

    func startCountdownBar(duration: TimeInterval) {
        progressBarLayer.removeAllAnimations()
        progressBarLayer.opacity = 1.0
        let shrink = CABasicAnimation(keyPath: "transform.scale.x")
        shrink.fromValue = 1.0
        shrink.toValue = 0.0
        shrink.duration = duration
        shrink.timingFunction = CAMediaTimingFunction(name: .linear)
        shrink.fillMode = .forwards
        shrink.isRemovedOnCompletion = false
        progressBarLayer.add(shrink, forKey: "countdownShrink")
    }

    func pauseCountdownBar() {
        progressBarLayer.removeAllAnimations()
        progressBarLayer.opacity = 0.35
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
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    func teardown() {
        onHoverChanged = nil
        onDismissRequested = nil
        actions = nil
        backingFileURL = nil
        savedURL = nil
        progressBarLayer.removeAllAnimations()
        layer?.removeAllAnimations()
        thumbView?.teardown()
        thumbView = nil
        actionButtons.forEach { $0.teardown() }
        actionButtons.removeAll(keepingCapacity: false)
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
        teardownGlass()
    }
}
