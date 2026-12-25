import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore
import UniformTypeIdentifiers

/// Clean Neutral Carbon floating Quick Preview card in the bottom-right corner.
/// Supports direct drag-and-drop, quick actions (Beautify, Pin, OCR, Save/Finder, Copy),
/// live Secret Shield PII detection banner with 1-click Redact & Copy, hover-to-pause,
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
    private var activeSessionID = UUID()

    private init() {}

    /// Computes the exact screen-space target rectangle for the card so flying thumbnail animations land precisely.
    static func targetFrame(forPixelSize pixelSize: CGSize, on screen: NSScreen) -> NSRect {
        let cardWidth: CGFloat = 282
        let thumbAspect = max(0.35, min(2.4, pixelSize.width / max(1, pixelSize.height)))
        let thumbContainerW: CGFloat = cardWidth - 20
        let thumbContainerH = max(86, min(148, floor(thumbContainerW / thumbAspect)))
        let cardHeight = 32 + thumbContainerH + 38 + 18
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

    /// Shows the Quick Preview card and returns a unique session token so asynchronous Secret Shield scans
    /// can safely attach a warning bar only if this exact card is still visible.
    @discardableResult
    func show(
        thumbnail: CGImage,
        pixelSize: CGSize,
        backingFileURL: URL,
        statusText: String,
        savedURL: URL?,
        mediaBadge: String? = nil,
        on screen: NSScreen,
        arrivalBounce: Bool = false,
        actions: Actions
    ) -> UUID {
        dismissImmediately()

        let sessionID = UUID()
        activeSessionID = sessionID

        let targetFrame = Self.targetFrame(forPixelSize: pixelSize, on: screen)
        let thumbContainerH = targetFrame.height - 88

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
            mediaBadge: mediaBadge,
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
                fromYOffset: -4,
                fromScale: 0.96,
                stiffness: 440,
                damping: 32
            )
        } else {
            Motion.animateSpringPopIn(
                card.layer,
                bounds: card.bounds,
                fromXOffset: 8,
                fromYOffset: -18,
                fromScale: 0.94,
                stiffness: 420,
                damping: 32
            )
        }

        scheduleDismiss(after: 3.8)
        return sessionID
    }

    /// Dynamically reveals the Secret Shield alert strip inside the currently visible card when sensitive
    /// data (API keys, JWTs, emails, IBANs, credit cards) is detected in the background.
    func attachSecretShieldWarning(
        sessionID: UUID,
        matchCount: Int,
        onRedactAndCopy: @escaping () -> Void
    ) {
        guard sessionID == activeSessionID,
              let hud = panel,
              let card = cardView,
              matchCount > 0 else {
            return
        }

        let extraHeight: CGFloat = card.showSecretShieldBanner(count: matchCount, onRedact: onRedactAndCopy)
        guard extraHeight > 0 else { return }

        var nextFrame = hud.frame
        nextFrame.size.height += extraHeight
        hud.setFrame(nextFrame, display: true, animate: false)
        card.frame = NSRect(origin: .zero, size: nextFrame.size)
        card.layoutSubtreeIfNeeded()
        hud.invalidateShadow()

        // Extend auto-dismiss so user has comfortable time to inspect and click Redact & Copy
        scheduleDismiss(after: 6.5)
    }

    /// Updates thumbnail and marks the card as redacted in place after 1-click Secret Shield redaction.
    func markRedacted(sessionID: UUID, updatedThumbnail: CGImage?, updatedBackingURL: URL?) {
        guard sessionID == activeSessionID, let card = cardView else { return }
        card.markRedacted(updatedThumbnail: updatedThumbnail, updatedBackingURL: updatedBackingURL)
        scheduleDismiss(after: 2.8)
    }

    func dismissImmediately() {
        activeSessionID = UUID()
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
            scheduleDismiss(after: 2.0)
        }
    }

    private func slideOutAndDestroy() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        guard let currentPanel = panel else { return }
        if let layer = cardView?.layer {
            let slide = CABasicAnimation(keyPath: "transform")
            slide.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            slide.toValue = NSValue(caTransform3D: CATransform3DMakeTranslation(16, -6, 0))
            slide.duration = 0.18
            slide.timingFunction = Motion.smoothOut
            slide.fillMode = .forwards
            slide.isRemovedOnCompletion = false
            layer.add(slide, forKey: "shotlite.quickPreviewExit")
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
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
    private let urlLock = NSLock()
    private nonisolated(unsafe) var backingFileURL: URL
    private let savedFileURL: URL?
    private let imageLayer = CALayer()
    private var dragOrigin: NSPoint?

    init(thumbnail: CGImage, backingFileURL: URL, savedFileURL: URL? = nil, mediaBadge: String? = nil) {
        self.thumbnail = thumbnail
        self.backingFileURL = backingFileURL
        self.savedFileURL = savedFileURL
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = StudioTheme.recessed.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.hairline.cgColor

        imageLayer.contents = thumbnail
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        layer?.addSublayer(imageLayer)

        if let badge = mediaBadge, !badge.isEmpty {
            let pill = NSView()
            pill.wantsLayer = true
            pill.layer?.cornerRadius = 4.5
            pill.layer?.cornerCurve = .continuous
            pill.layer?.backgroundColor = NSColor(calibratedWhite: 0.06, alpha: 0.84).cgColor
            pill.layer?.borderWidth = 0.5
            pill.layer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.16).cgColor
            pill.translatesAutoresizingMaskIntoConstraints = false

            let lbl = NSTextField(labelWithString: badge)
            lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
            lbl.textColor = StudioTheme.textPrimary
            lbl.translatesAutoresizingMaskIntoConstraints = false
            pill.addSubview(lbl)
            addSubview(pill)

            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 5),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -5),
                lbl.topAnchor.constraint(equalTo: pill.topAnchor, constant: 2),
                lbl.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -2),

                pill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
                pill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            ])
        }

        translatesAutoresizingMaskIntoConstraints = false
        toolTip = L10n.text(en: "Drag and drop into another app", tr: "Başka bir uygulamaya sürükleyip bırakabilirsiniz")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(thumbnail: CGImage?, backingFileURL: URL?) {
        if let thumbnail {
            self.thumbnail = thumbnail
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            imageLayer.contents = thumbnail
            CATransaction.commit()
        }
        if let backingFileURL {
            urlLock.lock()
            self.backingFileURL = backingFileURL
            urlLock.unlock()
        }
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

        urlLock.lock()
        let currentURL = backingFileURL
        urlLock.unlock()

        let ext = currentURL.pathExtension.lowercased()
        let item: NSDraggingItem
        if ext == "mp4" || ext == "gif" {
            let dragURL = savedFileURL ?? currentURL
            item = NSDraggingItem(pasteboardWriter: dragURL as NSURL)
        } else {
            let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: self)
            item = NSDraggingItem(pasteboardWriter: provider)
        }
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
        urlLock.lock()
        let fileURL = backingFileURL
        urlLock.unlock()

        guard let data = RecentCapturesStore.loadPNGData(from: fileURL) else {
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

// MARK: - Compact Secret Shield Action Button

@MainActor
private final class SecretShieldPillButton: NSView {
    var onClick: (() -> Void)?

    private let titleLabel: NSTextField
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingDown = false

    init(title: String, onClick: @escaping () -> Void) {
        self.titleLabel = NSTextField(labelWithString: title)
        self.onClick = onClick
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = StudioTheme.amber.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        titleLabel.textColor = NSColor(srgbRed: 0.08, green: 0.08, blue: 0.09, alpha: 1.0)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 22),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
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
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if !trackingDown { isPressed = false }
        updateAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        trackingDown = true
        isPressed = true
        updateAppearance()
    }

    override func mouseUp(with event: NSEvent) {
        guard trackingDown else { return }
        trackingDown = false
        let pt = convert(event.locationInWindow, from: nil)
        let shouldFire = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        isPressed = false
        isHovered = bounds.contains(pt)
        updateAppearance()
        if shouldFire { onClick?() }
    }

    private func updateAppearance() {
        layer?.backgroundColor = StudioTheme.amber.withAlphaComponent(isPressed ? 0.78 : (isHovered ? 0.92 : 1.0)).cgColor
    }

    func teardown() {
        onClick = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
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
    private let mediaBadge: String?
    private var actions: QuickPreviewHUD.Actions?

    private var statusIconView: NSImageView?
    private var statusTextField: NSTextField?
    private var thumbView: DraggableThumbnailView?
    private var footerRowView: NSStackView?
    private var footerBottomConstraint: NSLayoutConstraint?
    private var secretBannerView: NSView?
    private var secretBannerIcon: NSImageView?
    private var secretBannerLabel: NSTextField?
    private var secretBannerButton: SecretShieldPillButton?
    private var actionButtons: [GlassIconButton] = []
    private var trackingAreaRef: NSTrackingArea?
    private let progressBarLayer = CALayer()

    init(
        frame: NSRect,
        thumbnail: CGImage,
        backingFileURL: URL,
        pixelSize: CGSize,
        thumbHeight: CGFloat,
        statusText: String,
        savedURL: URL?,
        mediaBadge: String?,
        screen: NSScreen,
        actions: QuickPreviewHUD.Actions
    ) {
        self.backingFileURL = backingFileURL
        self.pixelSize = pixelSize
        self.savedURL = savedURL
        self.mediaBadge = mediaBadge
        self.screenRef = screen
        self.actions = actions
        super.init(cornerRadius: 13, useBehindWindowBlending: true)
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
        let checkIcon = NSImageView()
        if let sym = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            checkIcon.image = sym.withSymbolConfiguration(cfg)
        }
        checkIcon.contentTintColor = StudioTheme.emerald
        checkIcon.translatesAutoresizingMaskIntoConstraints = false
        self.statusIconView = checkIcon

        let statusLabel = NSTextField(labelWithString: statusText)
        statusLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        statusLabel.textColor = StudioTheme.textPrimary
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        self.statusTextField = statusLabel

        let dimLabel = NSTextField(labelWithString: "\(Int(pixelSize.width))×\(Int(pixelSize.height))")
        dimLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        dimLabel.textColor = StudioTheme.textTertiary
        dimLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        dimLabel.translatesAutoresizingMaskIntoConstraints = false

        let closeBtn = GlassIconButton(
            symbol: "xmark",
            tooltip: L10n.text(en: "Close", tr: "Kapat"),
            size: 22,
            iconPointSize: 10,
            iconBox: 12,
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

        let thumb = DraggableThumbnailView(
            thumbnail: thumbnail,
            backingFileURL: backingFileURL,
            savedFileURL: savedURL,
            mediaBadge: mediaBadge
        )
        self.thumbView = thumb

        let pinBtn = GlassIconButton(
            symbol: "pin",
            tooltip: L10n.text(en: "Pin to Screen", tr: "Ekrana Sabitle"),
            size: 27,
            iconPointSize: 12,
            iconBox: 15,
            cornerRadius: 6.5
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
            size: 27,
            iconPointSize: 12,
            iconBox: 15,
            cornerRadius: 6.5
        ) { [weak self] in
            guard let self, let fileURL = self.backingFileURL, let scr = self.screenRef else { return }
            let acts = self.actions
            self.onDismissRequested?()
            acts?.onBeautify(fileURL, scr)
        }

        let ocrBtn = GlassIconButton(
            symbol: "text.viewfinder",
            tooltip: L10n.text(en: "Copy Text (OCR)", tr: "Metni Oku (OCR)"),
            size: 27,
            iconPointSize: 12,
            iconBox: 15,
            cornerRadius: 6.5
        ) { [weak self] in
            guard let self, let fileURL = self.backingFileURL, let scr = self.screenRef else { return }
            let acts = self.actions
            self.onDismissRequested?()
            acts?.onOCR(fileURL, scr)
        }

        let saveOrFinderBtn: GlassIconButton
        if let url = savedURL {
            saveOrFinderBtn = GlassIconButton(
                symbol: "folder",
                tooltip: L10n.text(en: "Reveal in Finder", tr: "Finder'da Göster"),
                size: 27,
                iconPointSize: 12,
                iconBox: 15,
                cornerRadius: 6.5
            ) { [weak self] in
                let acts = self?.actions
                self?.onDismissRequested?()
                acts?.onRevealInFinder(url)
            }
        } else {
            saveOrFinderBtn = GlassIconButton(
                symbol: "square.and.arrow.down",
                tooltip: L10n.text(en: "Save to File", tr: "Dosya Olarak Kaydet"),
                size: 27,
                iconPointSize: 12,
                iconBox: 15,
                cornerRadius: 6.5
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
            size: 27,
            iconPointSize: 12,
            iconBox: 15,
            cornerRadius: 6.5
        ) { [weak self] in
            guard let self, let fileURL = self.backingFileURL, let scr = self.screenRef else { return }
            self.actions?.onCopy(fileURL, scr)
            Motion.animateSpringBounce(self.layer, bounds: self.bounds, peakScale: 1.02)
        }

        let dragHint = NSTextField(labelWithString: L10n.text(en: "Drag ↗", tr: "Sürükle ↗"))
        dragHint.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        dragHint.textColor = StudioTheme.textTertiary
        dragHint.translatesAutoresizingMaskIntoConstraints = false

        let footerSpacer = NSView()
        footerSpacer.translatesAutoresizingMaskIntoConstraints = false

        let ext = backingFileURL.pathExtension.lowercased()
        let isMediaClip = (ext == "mp4" || ext == "gif")
        if isMediaClip {
            actionButtons = [closeBtn, saveOrFinderBtn, copyBtn]
        } else {
            actionButtons = [closeBtn, pinBtn, beautifyBtn, ocrBtn, saveOrFinderBtn, copyBtn]
        }

        let footerViews: [NSView] = isMediaClip
            ? [saveOrFinderBtn, copyBtn, footerSpacer, dragHint]
            : [beautifyBtn, pinBtn, ocrBtn, saveOrFinderBtn, copyBtn, footerSpacer, dragHint]
        let footerRow = NSStackView(views: footerViews)
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 4
        footerRow.translatesAutoresizingMaskIntoConstraints = false
        self.footerRowView = footerRow

        // Restrained 1.5px inset accent countdown bar (cleanly inside rounded corners)
        progressBarLayer.backgroundColor = StudioTheme.accent.withAlphaComponent(0.60).cgColor
        progressBarLayer.cornerRadius = 0.75
        progressBarLayer.anchorPoint = CGPoint(x: 0.0, y: 0.0)
        effectView.layer?.addSublayer(progressBarLayer)

        effectView.addSubview(headerRow)
        effectView.addSubview(thumb)
        effectView.addSubview(footerRow)

        let fBottom = footerRow.bottomAnchor.constraint(equalTo: effectView.bottomAnchor, constant: -9)
        self.footerBottomConstraint = fBottom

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
            fBottom,
        ])
    }

    /// Attaches a crisp Secret Shield warning banner below the action strip and returns added height.
    func showSecretShieldBanner(count: Int, onRedact: @escaping () -> Void) -> CGFloat {
        guard secretBannerView == nil, let footerRow = footerRowView else { return 0 }

        let banner = NSView()
        banner.wantsLayer = true
        banner.layer?.cornerRadius = 8
        banner.layer?.cornerCurve = .continuous
        banner.layer?.backgroundColor = StudioTheme.amber.withAlphaComponent(0.11).cgColor
        banner.layer?.borderWidth = 0.75
        banner.layer?.borderColor = StudioTheme.amber.withAlphaComponent(0.32).cgColor
        banner.translatesAutoresizingMaskIntoConstraints = false

        let shieldIcon = NSImageView()
        if let sym = NSImage(systemSymbolName: "lock.shield.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            shieldIcon.image = sym.withSymbolConfiguration(cfg)
        }
        shieldIcon.contentTintColor = StudioTheme.amber
        shieldIcon.translatesAutoresizingMaskIntoConstraints = false

        let text = count == 1
            ? L10n.text(en: "1 secret detected", tr: "1 gizli veri bulundu")
            : L10n.text(en: "\(count) secrets detected", tr: "\(count) gizli veri bulundu")
        let msgLabel = NSTextField(labelWithString: text)
        msgLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        msgLabel.textColor = StudioTheme.textPrimary
        msgLabel.lineBreakMode = .byTruncatingTail
        msgLabel.translatesAutoresizingMaskIntoConstraints = false

        let redactBtn = SecretShieldPillButton(
            title: L10n.text(en: "Redact & Copy", tr: "Sansürle"),
            onClick: onRedact
        )
        self.secretBannerIcon = shieldIcon
        self.secretBannerLabel = msgLabel
        self.secretBannerButton = redactBtn

        banner.addSubview(shieldIcon)
        banner.addSubview(msgLabel)
        banner.addSubview(redactBtn)

        footerBottomConstraint?.isActive = false
        effectView.addSubview(banner)
        self.secretBannerView = banner

        let bannerHeight: CGFloat = 34
        let topGap: CGFloat = 7
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: footerRow.bottomAnchor, constant: topGap),
            banner.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 10),
            banner.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -10),
            banner.heightAnchor.constraint(equalToConstant: bannerHeight),
            banner.bottomAnchor.constraint(equalTo: effectView.bottomAnchor, constant: -10),

            shieldIcon.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 8),
            shieldIcon.centerYAnchor.constraint(equalTo: banner.centerYAnchor),
            shieldIcon.widthAnchor.constraint(equalToConstant: 14),
            shieldIcon.heightAnchor.constraint(equalToConstant: 14),

            msgLabel.leadingAnchor.constraint(equalTo: shieldIcon.trailingAnchor, constant: 6),
            msgLabel.trailingAnchor.constraint(lessThanOrEqualTo: redactBtn.leadingAnchor, constant: -6),
            msgLabel.centerYAnchor.constraint(equalTo: banner.centerYAnchor),

            redactBtn.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -6),
            redactBtn.centerYAnchor.constraint(equalTo: banner.centerYAnchor),
        ])

        return bannerHeight + topGap + 1
    }

    func markRedacted(updatedThumbnail: CGImage?, updatedBackingURL: URL?) {
        if let updatedBackingURL {
            backingFileURL = updatedBackingURL
        }
        thumbView?.update(thumbnail: updatedThumbnail, backingFileURL: updatedBackingURL)
        statusTextField?.stringValue = L10n.text(en: "Redacted & Copied", tr: "Sansürlendi & Kopyalandı")
        if let sym = NSImage(systemSymbolName: "checkmark.shield.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            statusIconView?.image = sym.withSymbolConfiguration(cfg)
            statusIconView?.contentTintColor = StudioTheme.emerald
        }
        secretBannerButton?.isHidden = true
        secretBannerLabel?.stringValue = L10n.text(en: "Sensitive data redacted", tr: "Hassas veriler sansürlendi")
        if let sym = NSImage(systemSymbolName: "checkmark.shield.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            secretBannerIcon?.image = sym.withSymbolConfiguration(cfg)
            secretBannerIcon?.contentTintColor = StudioTheme.emerald
        }
        secretBannerView?.layer?.backgroundColor = StudioTheme.emerald.withAlphaComponent(0.11).cgColor
        secretBannerView?.layer?.borderColor = StudioTheme.emerald.withAlphaComponent(0.30).cgColor
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressBarLayer.bounds = CGRect(x: 0, y: 0, width: max(0, bounds.width - 20), height: 1.5)
        progressBarLayer.position = CGPoint(x: 10, y: 2.5)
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
        progressBarLayer.opacity = 0.30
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
        secretBannerIcon = nil
        secretBannerLabel = nil
        secretBannerButton?.teardown()
        secretBannerButton = nil
        secretBannerView = nil
        actionButtons.forEach { $0.teardown() }
        actionButtons.removeAll(keepingCapacity: false)
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
        teardownGlass()
    }
}
