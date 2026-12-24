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

/// Minimal non-activating glass HUD pill with spring-physics entrance and glowing status badge.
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
        contentHost.layer?.cornerRadius = 19.5
        contentHost.layer?.cornerCurve = .circular
        contentHost.layer?.masksToBounds = true
        contentHost.layer?.backgroundColor = NSColor(srgbRed: 0.082, green: 0.088, blue: 0.106, alpha: 0.93).cgColor
        contentHost.layer?.borderWidth = 0.75
        contentHost.layer?.borderColor = borderColor(for: accent)
        contentHost.translatesAutoresizingMaskIntoConstraints = false

        let vev = NSVisualEffectView()
        vev.material = .hudWindow
        vev.blendingMode = .behindWindow
        vev.state = .active
        vev.appearance = NSAppearance(named: .darkAqua)
        vev.maskImage = GlassDockContainer.makeRoundedMaskImage(cornerRadius: 19.5)
        vev.addSubview(contentHost)
        NSLayoutConstraint.activate([
            contentHost.leadingAnchor.constraint(equalTo: vev.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: vev.trailingAnchor),
            contentHost.topAnchor.constraint(equalTo: vev.topAnchor),
            contentHost.bottomAnchor.constraint(equalTo: vev.bottomAnchor),
        ])
        let container: NSView = vev

        let leadingView: NSView
        switch accent {
        case .swatch(let color):
            let swatch = NSView()
            swatch.wantsLayer = true
            swatch.layer?.cornerRadius = 8
            swatch.layer?.backgroundColor = color
            swatch.layer?.borderWidth = 1.5
            swatch.layer?.borderColor = NSColor.white.withAlphaComponent(0.90).cgColor
            swatch.layer?.shadowColor = color
            swatch.layer?.shadowOpacity = 0.75
            swatch.layer?.shadowRadius = 6
            swatch.layer?.shadowOffset = .zero
            swatch.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                swatch.widthAnchor.constraint(equalToConstant: 16),
                swatch.heightAnchor.constraint(equalToConstant: 16),
            ])
            leadingView = swatch

        case .success, .info, .warning, .error:
            let tint = tintColor(for: accent)
            let iconView = NSImageView()
            if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                iconView.image = sym.withSymbolConfiguration(cfg)
            }
            iconView.imageAlignment = .alignCenter
            iconView.imageScaling = .scaleProportionallyDown
            iconView.contentTintColor = tint
            iconView.wantsLayer = true
            iconView.layer?.shadowColor = tint.cgColor
            iconView.layer?.shadowOpacity = 0.65
            iconView.layer?.shadowRadius = 6
            iconView.layer?.shadowOffset = .zero
            iconView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                iconView.widthAnchor.constraint(equalToConstant: 19),
                iconView.heightAnchor.constraint(equalToConstant: 19),
            ])
            leadingView = iconView
        }

        let label = NSTextField(labelWithString: message)
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [leadingView, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        contentHost.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: contentHost.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor, constant: -9),
        ])

        contentHost.layoutSubtreeIfNeeded()
        let fitting = contentHost.fittingSize
        let width = min(max(180, ceil(fitting.width)), 500)
        let height = max(39, ceil(fitting.height))

        let visible = targetScreen.visibleFrame
        let targetOrigin = NSPoint(
            x: floor(visible.midX - width / 2),
            y: floor(visible.maxY - height - 28)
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
        hud.contentView = container

        self.panel = hud
        hud.orderFrontRegardless()

        container.layoutSubtreeIfNeeded()
        Motion.animateSpringPopIn(
            container.layer,
            bounds: container.bounds,
            fromYOffset: 22,
            fromScale: 0.80,
            stiffness: 350,
            damping: 18
        )

        let workItem = DispatchWorkItem { [weak self] in
            self?.fadeOutAndDestroy()
        }
        dismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.80, execute: workItem)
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
            slide.toValue = 10.0
            slide.duration = 0.22
            slide.timingFunction = Motion.smoothOut
            slide.fillMode = .forwards
            slide.isRemovedOnCompletion = false
            layer.add(slide, forKey: "shotlite.toastExit")
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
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
        case .success: return NSColor(srgbRed: 0.20, green: 0.86, blue: 0.40, alpha: 1.0)
        case .info:    return NSColor(srgbRed: 0.22, green: 0.84, blue: 1.0, alpha: 1.0)
        case .warning: return NSColor(srgbRed: 1.0, green: 0.80, blue: 0.08, alpha: 1.0)
        case .error:   return NSColor(srgbRed: 1.0, green: 0.30, blue: 0.25, alpha: 1.0)
        case .swatch:  return .white
        }
    }

    private func borderColor(for accent: ToastAccent) -> CGColor {
        switch accent {
        case .success: return NSColor(srgbRed: 0.20, green: 0.86, blue: 0.40, alpha: 0.34).cgColor
        case .info:    return NSColor(srgbRed: 0.22, green: 0.84, blue: 1.0, alpha: 0.34).cgColor
        case .warning: return NSColor(srgbRed: 1.0, green: 0.80, blue: 0.08, alpha: 0.38).cgColor
        case .error:   return NSColor(srgbRed: 1.0, green: 0.30, blue: 0.25, alpha: 0.38).cgColor
        case .swatch:  return NSColor.white.withAlphaComponent(0.28).cgColor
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

        let size: CGFloat = 112
        let visible = targetScreen.visibleFrame
        let frame = NSRect(
            x: floor(visible.midX - size / 2),
            y: floor(visible.midY - size / 2 + 40),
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
        host.layer?.backgroundColor = NSColor(srgbRed: 0.082, green: 0.088, blue: 0.106, alpha: 0.93).cgColor
        host.layer?.borderWidth = 0.85
        host.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor

        let vev = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        vev.material = .hudWindow
        vev.blendingMode = .behindWindow
        vev.state = .active
        vev.appearance = NSAppearance(named: .darkAqua)
        vev.maskImage = GlassDockContainer.makeRoundedMaskImage(cornerRadius: size / 2)
        vev.addSubview(host)
        let glass: NSView = vev

        let ring = CAShapeLayer()
        let circlePath = CGMutablePath()
        circlePath.addArc(
            center: CGPoint(x: size / 2, y: size / 2),
            radius: size / 2 - 7,
            startAngle: .pi / 2,
            endAngle: .pi / 2 - .pi * 2,
            clockwise: true
        )
        ring.path = circlePath
        ring.fillColor = NSColor.clear.cgColor
        ring.strokeColor = NSColor(srgbRed: 0.14, green: 0.68, blue: 1.0, alpha: 0.96).cgColor
        ring.lineWidth = 4.0
        ring.lineCap = .round
        ring.shadowColor = NSColor(srgbRed: 0.14, green: 0.68, blue: 1.0, alpha: 1.0).cgColor
        ring.shadowOpacity = 0.75
        ring.shadowRadius = 8
        ring.shadowOffset = .zero
        host.layer?.addSublayer(ring)
        self.ringLayer = ring

        let digit = NSTextField(labelWithString: "\(seconds)")
        digit.font = NSFont.monospacedDigitSystemFont(ofSize: 44, weight: .bold)
        digit.textColor = .white
        digit.alignment = .center
        digit.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(digit)
        self.digitLabel = digit

        NSLayoutConstraint.activate([
            digit.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            digit.centerYAnchor.constraint(equalTo: host.centerYAnchor),
        ])

        hud.contentView = glass
        self.panel = hud
        hud.orderFrontRegardless()

        Motion.animateSpringPopIn(glass.layer, bounds: glass.bounds, fromYOffset: 0, fromScale: 0.65)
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
            Motion.animateSpringBounce(labelLayer, bounds: bounds, peakScale: 1.28)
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
