import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore
import UniformTypeIdentifiers

/// Manages floating always-on-top pinned screenshots and guarantees deterministic memory teardown on close.
@MainActor
final class PinManager {
    static let shared = PinManager()

    private var controllers: [PinWindowController] = []

    var activeCount: Int { controllers.count }

    private init() {}

    func pin(
        image: CGImage,
        initialSize: CGSize,
        on screen: NSScreen,
        onCopy: @escaping (CGImage, NSScreen) -> Void,
        onSave: @escaping (CGImage, NSScreen) -> Void
    ) {
        let controller = PinWindowController(
            image: image,
            initialSize: initialSize,
            screen: screen,
            onCopy: onCopy,
            onSave: onSave
        ) { [weak self] closed in
            self?.controllers.removeAll(where: { $0 === closed })
        }
        controllers.append(controller)
        controller.show()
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
    private var contentView: PinContentView?
    private var image: CGImage?
    private let baseSize: CGSize
    private var zoomScale: CGFloat = 1.0
    private let onCopy: (CGImage, NSScreen) -> Void
    private let onSave: (CGImage, NSScreen) -> Void
    private var onClosed: ((PinWindowController) -> Void)?

    init(
        image: CGImage,
        initialSize: CGSize,
        screen: NSScreen,
        onCopy: @escaping (CGImage, NSScreen) -> Void,
        onSave: @escaping (CGImage, NSScreen) -> Void,
        onClosed: @escaping (PinWindowController) -> Void
    ) {
        self.image = image
        let maxW = screen.visibleFrame.width * 0.72
        let maxH = screen.visibleFrame.height * 0.72
        let clampedScale = min(1.0, min(maxW / max(1, initialSize.width), maxH / max(1, initialSize.height)))
        self.baseSize = CGSize(
            width: max(80, floor(initialSize.width * clampedScale)),
            height: max(60, floor(initialSize.height * clampedScale))
        )
        self.onCopy = onCopy
        self.onSave = onSave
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
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let view = PinContentView(frame: NSRect(origin: .zero, size: baseSize), image: image)
        view.onCopy = { [weak self] in self?.triggerCopy() }
        view.onSave = { [weak self] in self?.triggerSave() }
        view.onClose = { [weak self] in self?.closeAndRelease() }
        view.onZoom = { [weak self] delta in self?.adjustZoom(delta: delta) }
        view.onResetZoom = { [weak self] in self?.setZoom(1.0) }

        panel.contentView = view
        panel.alphaValue = 0
        self.panel = panel
        self.contentView = view
    }

    func show() {
        guard let panel else { return }
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = Motion.snappyOut
            panel.animator().alphaValue = 1.0
        }
        if let contentView {
            Motion.animatePopIn(
                contentView.layer,
                bounds: contentView.bounds,
                fromYOffset: -4,
                fromScale: 0.95,
                duration: 0.16
            )
        }
    }

    private func triggerCopy() {
        guard let img = image, let screen = panel?.screen ?? NSScreen.main else { return }
        onCopy(img, screen)
    }

    private func triggerSave() {
        guard let img = image, let screen = panel?.screen ?? NSScreen.main else { return }
        onSave(img, screen)
    }

    private func adjustZoom(delta: CGFloat) {
        let factor: CGFloat = delta > 0 ? 1.08 : (1.0 / 1.08)
        setZoom(max(0.25, min(3.0, zoomScale * factor)))
    }

    private func setZoom(_ newZoom: CGFloat) {
        guard let panel else { return }
        zoomScale = newZoom
        let oldFrame = panel.frame
        let newW = max(72, floor(baseSize.width * zoomScale))
        let newH = max(54, floor(baseSize.height * zoomScale))
        let newOrigin = NSPoint(
            x: floor(oldFrame.midX - newW / 2),
            y: floor(oldFrame.midY - newH / 2)
        )
        panel.setFrame(NSRect(origin: newOrigin, size: NSSize(width: newW, height: newH)), display: true)
        contentView?.showZoomPercent(Int((zoomScale * 100).rounded()))
    }

    func closeAndRelease() {
        guard panel != nil || image != nil else { return }
        autoreleasepool {
            contentView?.teardown()
            panel?.delegate = nil
            panel?.releaseBackingStoreAndClose()
            panel = nil
            contentView = nil
            image = nil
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

@MainActor
private final class PinContentView: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
    private nonisolated static let dragQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.shotlite.pin.filepromise"
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 2
        return q
    }()

    private var image: CGImage?
    private let exportLock = NSLock()
    private nonisolated(unsafe) var exportImageRef: CGImage?
    private let imageLayer = CALayer()
    private var dragStartScreenPoint: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var trackingAreaRef: NSTrackingArea?
    private let hoverBar = NSVisualEffectView()
    private var hoverButtons: [GlassIconButton] = []

    private let zoomBadge = NSVisualEffectView()
    private let zoomLabel = NSTextField(labelWithString: L10n.percent(100))
    private var zoomHideWorkItem: DispatchWorkItem?

    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onClose: (() -> Void)?
    var onZoom: ((CGFloat) -> Void)?
    var onResetZoom: (() -> Void)?

    init(frame: NSRect, image: CGImage) {
        self.image = image
        self.exportImageRef = image
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.borderWidth = 1.0
        layer?.borderColor = NSColor.white.withAlphaComponent(0.36).cgColor

        // GPU-composited image layer: zero CPU draw(_:) and half the backing store RAM on 120 FPS zoom.
        imageLayer.contents = image
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        imageLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        imageLayer.frame = bounds
        layer?.addSublayer(imageLayer)

        setupHoverBar()
        setupZoomBadge()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        CATransaction.commit()
    }

    private func setupHoverBar() {
        hoverBar.material = .hudWindow
        hoverBar.blendingMode = .withinWindow
        hoverBar.state = .active
        hoverBar.appearance = NSAppearance(named: .darkAqua)
        hoverBar.maskImage = GlassDockContainer.makeRoundedMaskImage(cornerRadius: 8)
        hoverBar.alphaValue = 0
        hoverBar.translatesAutoresizingMaskIntoConstraints = false

        let backing = NSView()
        backing.wantsLayer = true
        backing.layer?.cornerRadius = 8
        backing.layer?.masksToBounds = true
        backing.layer?.backgroundColor = NSColor(srgbRed: 0.082, green: 0.088, blue: 0.106, alpha: 0.90).cgColor
        backing.layer?.borderWidth = 0.75
        backing.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        backing.translatesAutoresizingMaskIntoConstraints = false
        hoverBar.addSubview(backing)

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

        hoverButtons = [copyBtn, saveBtn, closeBtn]

        let stack = NSStackView(views: hoverButtons)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        backing.addSubview(stack)

        addSubview(hoverBar)
        NSLayoutConstraint.activate([
            backing.leadingAnchor.constraint(equalTo: hoverBar.leadingAnchor),
            backing.trailingAnchor.constraint(equalTo: hoverBar.trailingAnchor),
            backing.topAnchor.constraint(equalTo: hoverBar.topAnchor),
            backing.bottomAnchor.constraint(equalTo: hoverBar.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: backing.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: backing.trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: backing.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: backing.bottomAnchor, constant: -4),
            hoverBar.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            hoverBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        ])
    }

    private func setupZoomBadge() {
        zoomBadge.material = .hudWindow
        zoomBadge.blendingMode = .withinWindow
        zoomBadge.state = .active
        zoomBadge.appearance = NSAppearance(named: .darkAqua)
        zoomBadge.maskImage = GlassDockContainer.makeRoundedMaskImage(cornerRadius: 7)
        zoomBadge.alphaValue = 0
        zoomBadge.translatesAutoresizingMaskIntoConstraints = false

        let backing = NSView()
        backing.wantsLayer = true
        backing.layer?.cornerRadius = 7
        backing.layer?.masksToBounds = true
        backing.layer?.backgroundColor = NSColor(srgbRed: 0.082, green: 0.088, blue: 0.106, alpha: 0.90).cgColor
        backing.layer?.borderWidth = 0.75
        backing.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
        backing.translatesAutoresizingMaskIntoConstraints = false
        zoomBadge.addSubview(backing)

        zoomLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        zoomLabel.textColor = .white
        zoomLabel.translatesAutoresizingMaskIntoConstraints = false
        backing.addSubview(zoomLabel)

        addSubview(zoomBadge)
        NSLayoutConstraint.activate([
            backing.leadingAnchor.constraint(equalTo: zoomBadge.leadingAnchor),
            backing.trailingAnchor.constraint(equalTo: zoomBadge.trailingAnchor),
            backing.topAnchor.constraint(equalTo: zoomBadge.topAnchor),
            backing.bottomAnchor.constraint(equalTo: zoomBadge.bottomAnchor),
            zoomLabel.leadingAnchor.constraint(equalTo: backing.leadingAnchor, constant: 8),
            zoomLabel.trailingAnchor.constraint(equalTo: backing.trailingAnchor, constant: -8),
            zoomLabel.topAnchor.constraint(equalTo: backing.topAnchor, constant: 4),
            zoomLabel.bottomAnchor.constraint(equalTo: backing.bottomAnchor, constant: -4),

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
                ctx.duration = 0.22
                self.zoomBadge.animator().alphaValue = 0.0
            }
        }
        zoomHideWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: workItem)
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
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = Motion.snappyOut
            hoverBar.animator().alphaValue = 1.0
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = Motion.smoothOut
            hoverBar.animator().alphaValue = 0.0
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)

        if event.clickCount == 2 {
            onResetZoom?()
            return
        }

        // Hold Option while dragging to export PNG file straight to Finder / Chrome / Slack
        if event.modifierFlags.contains(.option), let image {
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
        guard let startMouse = dragStartScreenPoint, let startOrigin = dragStartWindowOrigin else { return }
        let now = NSEvent.mouseLocation
        let nx = startOrigin.x + (now.x - startMouse.x)
        let ny = startOrigin.y + (now.y - startMouse.y)
        window?.setFrameOrigin(NSPoint(x: nx, y: ny))
    }

    override func mouseUp(with event: NSEvent) {
        dragStartScreenPoint = nil
        dragStartWindowOrigin = nil
    }

    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) > 0.1 {
            onZoom?(event.scrollingDeltaY)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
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
        if flags == .command && key == "w" { onClose?(); return true }
        if event.keyCode == 53 { onClose?(); return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onClose?()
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
        let img = exportImageRef
        exportLock.unlock()

        guard let img, let data = ImageEncoder.encode(img, format: .png) else {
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

    @objc private func handleCopy() { onCopy?() }
    @objc private func handleSave() { onSave?() }
    @objc private func handleClose() { onClose?() }
    @objc private func handleResetZoom() { onResetZoom?() }

    func teardown() {
        zoomHideWorkItem?.cancel()
        zoomHideWorkItem = nil
        hoverButtons.forEach { $0.teardown() }
        hoverButtons.removeAll(keepingCapacity: false)
        imageLayer.contents = nil
        image = nil
        exportLock.lock()
        exportImageRef = nil
        exportLock.unlock()
        onCopy = nil
        onSave = nil
        onClose = nil
        onZoom = nil
        onResetZoom = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}
