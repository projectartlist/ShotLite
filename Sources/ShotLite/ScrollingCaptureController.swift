import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore

/// Ephemeral vertical Scrolling Capture controller.
/// Lets the user scroll any underlying window naturally while framing the capture zone
/// with a click-through Neutral Carbon border and stitching frames off the main thread.
@MainActor
final class ScrollingCaptureController {
    static let shared = ScrollingCaptureController()

    private final class StitchBox: @unchecked Sendable {
        let stitcher = ScrollStitcher(maxTotalHeightPx: 16000)
    }

    private let stitchQueue = DispatchQueue(label: "com.shotlite.scroll.stitch", qos: .userInitiated)

    private var framePanel: NSPanel?
    private var hudPanel: NSPanel?
    private var statusLabel: NSTextField?
    private var subtitleLabel: NSTextField?
    private var previewLayer: CALayer?
    private var finishButton: GlassPrimaryButton?
    private var cancelButton: GlassIconButton?

    private var targetRect: CGRect = .zero
    private weak var targetScreen: NSScreen?
    private var session: ScreenCapturer.DisplayCaptureSession?
    private var stitchBox: StitchBox?
    private var isGrabbing = false
    private var pendingGrab = false
    private var isFinishing = false
    private var isRunning = false
    private var consecutiveGrabFailures = 0
    private var sessionToken = UUID()

    private var scrollMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var grabWorkItem: DispatchWorkItem?
    private var heartbeatTimer: Timer?

    struct StreamedCaptureResult: Sendable {
        let pngFileURL: URL
        let pixelSize: CGSize
        let previewThumbnail: CGImage?
    }

    private var onComplete: ((StreamedCaptureResult, CGRect, NSScreen) -> Void)?
    private var onCancel: (() -> Void)?

    var isActive: Bool { isRunning }

    private init() {}

    func start(
        region screenRect: CGRect,
        on screen: NSScreen,
        onComplete: @escaping (StreamedCaptureResult, CGRect, NSScreen) -> Void,
        onCancel: @escaping () -> Void
    ) {
        if isFinishing {
            // Do not interrupt an in-flight PNG stitch finalization or let its completion tear down a new session.
            onCancel()
            return
        }
        cancel(notifyCallback: false)

        let clamped = screenRect.intersection(screen.frame)
        guard clamped.width >= 40, clamped.height >= 60 else {
            onCancel()
            return
        }

        let token = UUID()
        self.sessionToken = token
        self.targetRect = clamped
        self.targetScreen = screen
        self.onComplete = onComplete
        self.onCancel = onCancel
        self.stitchBox = StitchBox()
        self.isRunning = true
        self.isFinishing = false
        self.isGrabbing = false
        self.pendingGrab = false
        self.consecutiveGrabFailures = 0

        buildFrameOverlay(for: clamped)
        buildControlHUD(for: clamped, on: screen)
        installEventMonitors()
        installLifecycleObservers()

        Task { @MainActor [weak self] in
            guard let self, self.isRunning, self.sessionToken == token else { return }
            do {
                let s = try await ScreenCapturer.startSession(for: screen)
                guard self.isRunning, !self.isFinishing, self.sessionToken == token else { return }
                self.session = s
                self.triggerFrameGrab()
                self.startHeartbeatTimer()
            } catch {
                guard self.sessionToken == token else { return }
                self.cancel(notifyCallback: true)
                ToastHUD.shared.show(
                    message: error.localizedDescription,
                    symbolName: "xmark.circle.fill",
                    accent: .error,
                    on: screen
                )
            }
        }
    }

    func cancel() {
        cancel(notifyCallback: true)
    }

    private func cancel(notifyCallback: Bool) {
        let cb = notifyCallback ? onCancel : nil
        tearDown()
        cb?()
    }

    private func finishCapture() {
        guard isRunning, !isFinishing else { return }
        isFinishing = true
        let token = sessionToken
        stopInputAndTimers()
        session = nil

        statusLabel?.stringValue = L10n.text(en: "Stitching final image…", tr: "Son görsel birleştiriliyor…")

        let liveScreen: NSScreen? = {
            if let preferred = targetScreen, NSScreen.screens.contains(preferred) {
                return preferred
            }
            return NSScreen.main ?? NSScreen.screens.first
        }()

        guard let box = stitchBox, let screen = liveScreen else {
            cancel(notifyCallback: true)
            return
        }
        let region = targetRect
        let done = onComplete
        let cancelCb = onCancel
        let queue = stitchQueue

        Task { @MainActor [weak self] in
            let streamed: StreamedCaptureResult? = await withCheckedContinuation { continuation in
                queue.async {
                    let tempURL = RecentCapturesStore.makeTempFileURL(fileExtension: "png")
                    if let (pxSize, thumb) = box.stitcher.streamStitchedPNG(
                        to: tempURL,
                        maxThumbWidth: 500,
                        maxThumbHeight: 300
                    ) {
                        box.stitcher.reset()
                        continuation.resume(returning: StreamedCaptureResult(
                            pngFileURL: tempURL,
                            pixelSize: pxSize,
                            previewThumbnail: thumb
                        ))
                    } else {
                        try? FileManager.default.removeItem(at: tempURL)
                        continuation.resume(returning: nil)
                    }
                }
            }
            guard let self, self.sessionToken == token else {
                if let streamed {
                    try? FileManager.default.removeItem(at: streamed.pngFileURL)
                }
                return
            }
            self.tearDown()
            if let streamed {
                done?(streamed, region, screen)
            } else {
                cancelCb?()
            }
        }
    }

    // MARK: - Click-Through Frame Border

    private func buildFrameOverlay(for rect: CGRect) {
        let outset: CGFloat = 4
        let panelRect = rect.insetBy(dx: -outset, dy: -outset)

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
        let innerRect = CGRect(x: outset, y: outset, width: rect.width, height: rect.height)

        let darkHalo = CAShapeLayer()
        darkHalo.contentsScale = 1.0
        darkHalo.fillColor = nil
        darkHalo.strokeColor = NSColor.black.withAlphaComponent(0.70).cgColor
        darkHalo.lineWidth = 3.5
        darkHalo.path = CGPath(roundedRect: innerRect, cornerWidth: 3, cornerHeight: 3, transform: nil)
        host.layer?.addSublayer(darkHalo)

        let accentStroke = CAShapeLayer()
        accentStroke.contentsScale = 1.0
        accentStroke.fillColor = nil
        accentStroke.strokeColor = StudioTheme.accent.cgColor
        accentStroke.lineWidth = 1.5
        accentStroke.lineDashPattern = [7, 4]
        accentStroke.path = CGPath(roundedRect: innerRect, cornerWidth: 3, cornerHeight: 3, transform: nil)
        let march = CABasicAnimation(keyPath: "lineDashPhase")
        march.fromValue = 0.0
        march.toValue = -22.0
        march.duration = 0.85
        march.repeatCount = .infinity
        accentStroke.add(march, forKey: "shotlite.marchingAnts")
        host.layer?.addSublayer(accentStroke)

        panel.contentView = host
        panel.orderFrontRegardless()
        framePanel = panel
    }

    // MARK: - Neutral Carbon Floating Control HUD

    private func buildControlHUD(for rect: CGRect, on screen: NSScreen) {
        let hudW: CGFloat = 412
        let hudH: CGFloat = 56
        let vis = screen.visibleFrame

        var x = floor(rect.midX - hudW * 0.5)
        x = max(vis.minX + 12, min(vis.maxX - hudW - 12, x))

        let belowY = rect.minY - hudH - 12
        let aboveY = rect.maxY + 12
        let y: CGFloat
        if belowY >= vis.minY + 10 {
            y = floor(belowY)
        } else if aboveY + hudH <= vis.maxY - 10 {
            y = floor(aboveY)
        } else {
            y = floor(max(vis.minY + 12, rect.minY + 14))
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
        panel.colorSpace = .sRGB
        panel.depthLimit = .twentyfourBitRGB
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false

        let container = NSView(frame: NSRect(x: 0, y: 0, width: hudW, height: hudH))
        container.wantsLayer = true
        container.layer?.cornerRadius = 11
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        container.layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        container.layer?.borderWidth = 0.75
        container.layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        // Tiny vertical live-strip preview
        let thumbBox = NSView()
        thumbBox.wantsLayer = true
        thumbBox.translatesAutoresizingMaskIntoConstraints = false
        thumbBox.layer?.cornerRadius = 5
        thumbBox.layer?.masksToBounds = true
        thumbBox.layer?.backgroundColor = StudioTheme.recessed.cgColor
        thumbBox.layer?.borderWidth = 0.75
        thumbBox.layer?.borderColor = StudioTheme.hairline.cgColor

        let pLayer = CALayer()
        pLayer.contentsGravity = .resizeAspectFill
        pLayer.minificationFilter = .trilinear
        pLayer.frame = CGRect(x: 0, y: 0, width: 32, height: 40)
        thumbBox.layer?.addSublayer(pLayer)
        previewLayer = pLayer

        let recDot = NSView()
        recDot.wantsLayer = true
        recDot.translatesAutoresizingMaskIntoConstraints = false
        recDot.layer?.cornerRadius = 3.5
        recDot.layer?.backgroundColor = StudioTheme.vermilion.cgColor

        let status = NSTextField(labelWithString: L10n.text(en: "Scrolling · Ready", tr: "Uzun Sayfa · Hazır"))
        status.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        status.textColor = StudioTheme.textPrimary
        status.lineBreakMode = .byTruncatingTail
        status.translatesAutoresizingMaskIntoConstraints = false
        statusLabel = status

        let titleRow = NSStackView(views: [recDot, status])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 6
        titleRow.translatesAutoresizingMaskIntoConstraints = false

        let sub = NSTextField(labelWithString: L10n.text(
            en: "Scroll down slowly · Enter to finish",
            tr: "Yavaşça aşağı kaydırın · Bitirmek için Enter"
        ))
        sub.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        sub.textColor = StudioTheme.textSecondary
        sub.lineBreakMode = .byTruncatingTail
        sub.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel = sub

        let textStack = NSStackView(views: [titleRow, sub])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let cancelBtn = GlassIconButton(
            symbol: "xmark",
            tooltip: L10n.text(en: "Cancel (Esc)", tr: "İptal (Esc)"),
            size: 28,
            iconPointSize: 12,
            iconBox: 14,
            cornerRadius: 7,
            isDestructive: true
        ) { [weak self] in
            self?.cancel(notifyCallback: true)
        }
        cancelButton = cancelBtn

        let finishBtn = GlassPrimaryButton(
            title: L10n.text(en: "Finish", tr: "Bitir"),
            symbol: "checkmark",
            keycap: "↵",
            tooltip: L10n.text(en: "Finish & Copy Stitched Capture (Enter)", tr: "Birleştir ve Panoya Kopyala (Enter)")
        ) { [weak self] in
            self?.finishCapture()
        }
        finishButton = finishBtn

        container.addSubview(thumbBox)
        container.addSubview(textStack)
        container.addSubview(cancelBtn)
        container.addSubview(finishBtn)

        NSLayoutConstraint.activate([
            recDot.widthAnchor.constraint(equalToConstant: 7),
            recDot.heightAnchor.constraint(equalToConstant: 7),

            thumbBox.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 9),
            thumbBox.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            thumbBox.widthAnchor.constraint(equalToConstant: 32),
            thumbBox.heightAnchor.constraint(equalToConstant: 40),

            textStack.leadingAnchor.constraint(equalTo: thumbBox.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: cancelBtn.leadingAnchor, constant: -8),
            textStack.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            finishBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -9),
            finishBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            cancelBtn.trailingAnchor.constraint(equalTo: finishBtn.leadingAnchor, constant: -6),
            cancelBtn.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])

        panel.contentView = container
        panel.orderFrontRegardless()
        hudPanel = panel
        Motion.animateSpringPopIn(container.layer, bounds: container.bounds, fromYOffset: -6, fromScale: 0.96)
    }

    // MARK: - Input Monitoring & Coalesced Frame Stitching

    private func installEventMonitors() {
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleGrab(delay: 0.14)
            }
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            let code = event.keyCode
            Task { @MainActor [weak self] in
                self?.handleKeyCode(code)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 {
                self?.cancel(notifyCallback: true)
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 {
                self?.finishCapture()
                return nil
            }
            return event
        }
    }

    private func handleKeyCode(_ code: UInt16) {
        guard isRunning, !isFinishing else { return }
        switch code {
        case 53: // Esc
            cancel(notifyCallback: true)
        case 36, 76: // Return / Enter
            finishCapture()
        case 125, 121, 49: // Down Arrow, Page Down, Space
            scheduleGrab(delay: 0.18)
        default:
            break
        }
    }

    private func startHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        let timer = Timer(timeInterval: 0.42, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.triggerFrameGrab()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }

    private func scheduleGrab(delay: TimeInterval) {
        guard isRunning, !isFinishing else { return }
        grabWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.triggerFrameGrab()
            }
        }
        grabWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func triggerFrameGrab() {
        guard isRunning, !isFinishing, let session, let box = stitchBox else { return }
        if isGrabbing {
            pendingGrab = true
            return
        }
        isGrabbing = true
        pendingGrab = false
        let rect = targetRect
        let token = sessionToken

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let frame = try await session.captureCropped(screenRect: rect)
                guard self.sessionToken == token else { return }
                self.consecutiveGrabFailures = 0
                guard self.isRunning, !self.isFinishing else {
                    self.isGrabbing = false
                    return
                }

                let thumb = ImageEncoder.makeThumbnail(from: frame, maxPixelWidth: 80, maxPixelHeight: 100, interpolation: .low)
                self.stitchQueue.async { [weak self] in
                    let status = box.stitcher.append(frame: frame)
                    let width = box.stitcher.widthPx
                    let totalH = box.stitcher.totalHeightPx
                    let count = box.stitcher.frameCount

                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard let self, self.sessionToken == token else { return }
                            self.isGrabbing = false
                            guard self.isRunning, !self.isFinishing else { return }

                            switch status {
                            case .firstFrame, .stitched:
                                self.statusLabel?.stringValue = "\(width) × \(totalH) px  ·  \(count)"
                                if let thumb {
                                    CATransaction.begin()
                                    CATransaction.setDisableActions(true)
                                    self.previewLayer?.contents = thumb
                                    CATransaction.commit()
                                }
                            case .maxHeightReached:
                                self.statusLabel?.stringValue = "\(width) × \(totalH) px (Max)"
                                self.finishCapture()
                                return
                            case .unchanged, .noMatch:
                                break
                            }

                            if self.pendingGrab {
                                self.pendingGrab = false
                                self.scheduleGrab(delay: 0.12)
                            }
                        }
                    }
                }
            } catch {
                guard self.sessionToken == token else { return }
                self.isGrabbing = false
                self.consecutiveGrabFailures += 1
                if self.consecutiveGrabFailures >= 2 && self.isRunning && !self.isFinishing {
                    ScreenCapturer.invalidateDisplayCache()
                    self.session = nil
                    self.finishCapture()
                }
            }
        }
    }

    private func installLifecycleObservers() {
        removeLifecycleObservers()

        let handleInterruption: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, !self.isFinishing else { return }
                ScreenCapturer.invalidateDisplayCache()
                self.session = nil
                self.finishCapture()
            }
        }

        let appObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main,
            using: handleInterruption
        )
        lifecycleObservers.append(appObserver)

        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.didWakeNotification,
        ] {
            let obs = wsCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main,
                using: handleInterruption
            )
            workspaceObservers.append(obs)
        }
    }

    private func removeLifecycleObservers() {
        for obs in lifecycleObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        lifecycleObservers.removeAll(keepingCapacity: false)

        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            wsCenter.removeObserver(obs)
        }
        workspaceObservers.removeAll(keepingCapacity: false)
    }

    private func stopInputAndTimers() {
        removeLifecycleObservers()
        grabWorkItem?.cancel()
        grabWorkItem = nil
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        if let m = scrollMonitor {
            NSEvent.removeMonitor(m)
            scrollMonitor = nil
        }
        if let m = globalKeyMonitor {
            NSEvent.removeMonitor(m)
            globalKeyMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
    }

    private func tearDown() {
        sessionToken = UUID()
        isRunning = false
        isFinishing = false
        isGrabbing = false
        pendingGrab = false
        consecutiveGrabFailures = 0
        stopInputAndTimers()

        let oldBox = stitchBox
        stitchBox = nil
        if let oldBox {
            stitchQueue.async {
                oldBox.stitcher.reset()
            }
        }

        autoreleasepool {
            finishButton?.teardown()
            finishButton = nil
            cancelButton?.teardown()
            cancelButton = nil
            previewLayer?.contents = nil
            previewLayer = nil
            statusLabel = nil
            subtitleLabel = nil
            framePanel?.releaseBackingStoreAndClose()
            framePanel = nil
            hudPanel?.releaseBackingStoreAndClose()
            hudPanel = nil
            session = nil
            onComplete = nil
            onCancel = nil
            CATransaction.flush()
        }
        MemoryStats.reclaimUnusedMemory()
    }
}
