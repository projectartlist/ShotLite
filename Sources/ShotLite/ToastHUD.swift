import AppKit
import QuartzCore
import ShotLiteCore

enum ToastAccent {
    case success
    case info
    case warning
    case error
    case swatch(CGColor)
}

/// Minimal matte Neutral Carbon HUD pill.
/// Destroys its panel completely after hiding so idle RAM remains 0 KB.
@MainActor
final class ToastHUD {
    static let shared = ToastHUD()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    private init() {}

    func show(
        message: String,
        symbolName: String = "checkmark.circle.fill",
        accent: ToastAccent = .success,
        on screen: NSScreen? = nil
    ) {
        dismissImmediately()

        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let targetScreen else { return }

        let contentHost = NSView()
        contentHost.wantsLayer = true
        contentHost.layer?.cornerRadius = 18.0
        contentHost.layer?.cornerCurve = .continuous
        contentHost.layer?.masksToBounds = true
        contentHost.layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        contentHost.layer?.borderWidth = 0.75
        contentHost.layer?.borderColor = StudioTheme.hairlineStrong.cgColor
        contentHost.translatesAutoresizingMaskIntoConstraints = false

        let vev = NSVisualEffectView()
        vev.material = .hudWindow
        vev.blendingMode = .behindWindow
        vev.state = .active
        vev.appearance = NSAppearance(named: .darkAqua)
        vev.maskImage = GlassDockContainer.makeRoundedMaskImage(cornerRadius: 18.0)
        vev.addSubview(contentHost)
        NSLayoutConstraint.activate([
            contentHost.leadingAnchor.constraint(equalTo: vev.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: vev.trailingAnchor),
            contentHost.topAnchor.constraint(equalTo: vev.topAnchor),
            contentHost.bottomAnchor.constraint(equalTo: vev.bottomAnchor),
        ])

        let leadingView: NSView
        switch accent {
        case .swatch(let color):
            let swatch = NSView()
            swatch.wantsLayer = true
            swatch.layer?.cornerRadius = 7
            swatch.layer?.backgroundColor = color
            swatch.layer?.borderWidth = 1.0
            swatch.layer?.borderColor = NSColor.white.withAlphaComponent(0.75).cgColor
            swatch.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                swatch.widthAnchor.constraint(equalToConstant: 14),
                swatch.heightAnchor.constraint(equalToConstant: 14),
            ])
            leadingView = swatch

        case .success, .info, .warning, .error:
            let tint = tintColor(for: accent)
            let iconView = NSImageView()
            if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
                iconView.image = sym.withSymbolConfiguration(cfg)
            }
            iconView.imageAlignment = .alignCenter
            iconView.imageScaling = .scaleProportionallyDown
            iconView.contentTintColor = tint
            iconView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                iconView.widthAnchor.constraint(equalToConstant: 17),
                iconView.heightAnchor.constraint(equalToConstant: 17),
            ])
            leadingView = iconView
        }

        let label = NSTextField(labelWithString: message)
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = StudioTheme.textPrimary
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [leadingView, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        contentHost.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor, constant: 13),
            stack.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor, constant: -15),
            stack.topAnchor.constraint(equalTo: contentHost.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor, constant: -8),
        ])

        contentHost.layoutSubtreeIfNeeded()
        let fitting = contentHost.fittingSize
        let width = min(max(168, ceil(fitting.width)), 480)
        let height = max(36, ceil(fitting.height))

        let visible = targetScreen.visibleFrame
        let targetOrigin = NSPoint(
            x: floor(visible.midX - width / 2),
            y: floor(visible.maxY - height - 26)
        )
        let targetFrame = NSRect(origin: targetOrigin, size: NSSize(width: width, height: height))

        let hud = NSPanel(
            contentRect: targetFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hud.level = .statusBar
        hud.backgroundColor = .clear
        hud.isOpaque = false
        hud.hasShadow = true
        hud.appearance = NSAppearance(named: .darkAqua)
        hud.ignoresMouseEvents = true
        hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hud.isReleasedWhenClosed = false
        hud.contentView = vev

        self.panel = hud
        hud.orderFrontRegardless()

        vev.layoutSubtreeIfNeeded()
        Motion.animateSpringPopIn(
            vev.layer,
            bounds: vev.bounds,
            fromYOffset: 10,
            fromScale: 0.94,
            stiffness: 440,
            damping: 32
        )

        let workItem = DispatchWorkItem { [weak self] in
            self?.fadeOutAndDestroy()
        }
        dismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.85, execute: workItem)
    }

    func dismissImmediately() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        if let panel {
            panel.releaseBackingStoreAndClose()
            self.panel = nil
            CATransaction.flush()
            MemoryStats.reclaimUnusedMemory()
        }
    }

    private func fadeOutAndDestroy() {
        guard let currentPanel = panel else { return }
        if let layer = currentPanel.contentView?.layer {
            let slide = CABasicAnimation(keyPath: "transform.translation.y")
            slide.fromValue = 0.0
            slide.toValue = 8.0
            slide.duration = 0.18
            slide.timingFunction = Motion.smoothOut
            slide.fillMode = .forwards
            slide.isRemovedOnCompletion = false
            layer.add(slide, forKey: "shotlite.toastExit")
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            ctx.timingFunction = Motion.smoothOut
            currentPanel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.panel === currentPanel else { return }
                currentPanel.releaseBackingStoreAndClose()
                self.panel = nil
                self.dismissWorkItem = nil
                CATransaction.flush()
                MemoryStats.reclaimUnusedMemory()
            }
        })
    }

    private func tintColor(for accent: ToastAccent) -> NSColor {
        switch accent {
        case .success: return StudioTheme.emerald
        case .info:    return StudioTheme.accent
        case .warning: return StudioTheme.amber
        case .error:   return StudioTheme.vermilion
        case .swatch:  return StudioTheme.textPrimary
        }
    }
}

// MARK: - Ephemeral Delayed-Capture Countdown HUD (3 → 2 → 1, 0 KB Idle RAM)

@MainActor
final class CountdownHUD {
    static let shared = CountdownHUD()

    private var panel: NSPanel?
    private var digitLabel: NSTextField?
    private var ringLayer: CAShapeLayer?
    private var stepWorkItem: DispatchWorkItem?
    private var onComplete: (() -> Void)?

    private init() {}

    var isActive: Bool { panel != nil }

    func start(seconds: Int = 3, on screen: NSScreen? = nil, completion: @escaping () -> Void) {
        cancel()
        guard let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first else {
            completion()
            return
        }
        self.onComplete = completion

        let size: CGFloat = 104
        let visible = targetScreen.visibleFrame
        let frame = NSRect(
            x: floor(visible.midX - size / 2),
            y: floor(visible.midY - size / 2 + 36),
            width: size,
            height: size
        )

        let hud = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hud.level = .screenSaver
        hud.backgroundColor = .clear
        hud.isOpaque = false
        hud.hasShadow = true
        hud.appearance = NSAppearance(named: .darkAqua)
        hud.ignoresMouseEvents = true
        hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hud.isReleasedWhenClosed = false

        let host = NSView(frame: NSRect(origin: .zero, size: frame.size))
        host.wantsLayer = true
        host.layer?.cornerRadius = size / 2
        host.layer?.cornerCurve = .circular
        host.layer?.masksToBounds = true
        host.layer?.backgroundColor = StudioTheme.hudSurface.cgColor
        host.layer?.borderWidth = 0.75
        host.layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        let vev = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        vev.material = .hudWindow
        vev.blendingMode = .behindWindow
        vev.state = .active
        vev.appearance = NSAppearance(named: .darkAqua)
        vev.maskImage = GlassDockContainer.makeRoundedMaskImage(cornerRadius: size / 2)
        vev.addSubview(host)

        let track = CAShapeLayer()
        let circlePath = CGMutablePath()
        circlePath.addArc(
            center: CGPoint(x: size / 2, y: size / 2),
            radius: size / 2 - 7,
            startAngle: .pi / 2,
            endAngle: .pi / 2 - .pi * 2,
            clockwise: true
        )
        track.path = circlePath
        track.fillColor = NSColor.clear.cgColor
        track.strokeColor = NSColor.white.withAlphaComponent(0.10).cgColor
        track.lineWidth = 3.0
        host.layer?.addSublayer(track)

        let ring = CAShapeLayer()
        ring.path = circlePath
        ring.fillColor = NSColor.clear.cgColor
        ring.strokeColor = StudioTheme.textPrimary.withAlphaComponent(0.92).cgColor
        ring.lineWidth = 3.0
        ring.lineCap = .round
        host.layer?.addSublayer(ring)
        self.ringLayer = ring

        let digit = NSTextField(labelWithString: "\(seconds)")
        digit.font = NSFont.monospacedDigitSystemFont(ofSize: 40, weight: .semibold)
        digit.textColor = StudioTheme.textPrimary
        digit.alignment = .center
        digit.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(digit)
        self.digitLabel = digit

        NSLayoutConstraint.activate([
            digit.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            digit.centerYAnchor.constraint(equalTo: host.centerYAnchor),
        ])

        hud.contentView = vev
        self.panel = hud
        hud.orderFrontRegardless()

        Motion.animateSpringPopIn(vev.layer, bounds: vev.bounds, fromYOffset: 0, fromScale: 0.90)
        tick(remaining: seconds)
    }

    private func tick(remaining: Int) {
        guard panel != nil else { return }
        if remaining <= 0 {
            let done = onComplete
            cancel()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                done?()
            }
            return
        }

        SoundFX.playTick()
        digitLabel?.stringValue = "\(remaining)"
        if let labelLayer = digitLabel?.layer, let bounds = digitLabel?.bounds {
            Motion.animateSpringBounce(labelLayer, bounds: bounds, peakScale: 1.04)
        }
        if let ring = ringLayer {
            ring.removeAllAnimations()
            let stroke = CABasicAnimation(keyPath: "strokeEnd")
            stroke.fromValue = 1.0
            stroke.toValue = 0.0
            stroke.duration = 0.96
            stroke.timingFunction = CAMediaTimingFunction(name: .linear)
            stroke.fillMode = .forwards
            stroke.isRemovedOnCompletion = false
            ring.add(stroke, forKey: "ringSweep")
        }

        let work = DispatchWorkItem { [weak self] in
            self?.tick(remaining: remaining - 1)
        }
        stepWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    func cancel() {
        stepWorkItem?.cancel()
        stepWorkItem = nil
        onComplete = nil
        ringLayer?.removeAllAnimations()
        ringLayer = nil
        digitLabel = nil
        if let panel {
            panel.releaseBackingStoreAndClose()
            self.panel = nil
            CATransaction.flush()
            MemoryStats.reclaimUnusedMemory()
        }
    }
}
