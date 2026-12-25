import AppKit
import QuartzCore
import ShotLiteCore

// MARK: - Unified Neutral Carbon Studio Design Tokens (Zero Blue/Purple Cast)

@MainActor
enum StudioTheme {
    // True matte neutral carbon surfaces (Apple Control Center × Raycast × Dieter Rams)
    static let canvas       = NSColor(srgbRed: 0.078, green: 0.078, blue: 0.086, alpha: 1.0)  // #141416
    static let hudSurface   = NSColor(srgbRed: 0.086, green: 0.086, blue: 0.094, alpha: 0.95) // #161618 @ 95%
    static let elevated     = NSColor(srgbRed: 0.114, green: 0.114, blue: 0.125, alpha: 1.0)  // #1D1D20
    static let hover        = NSColor(srgbRed: 0.149, green: 0.149, blue: 0.165, alpha: 1.0)  // #26262A
    static let pressed      = NSColor(srgbRed: 0.094, green: 0.094, blue: 0.106, alpha: 1.0)  // #18181B
    static let recessed     = NSColor(srgbRed: 0.055, green: 0.055, blue: 0.063, alpha: 1.0)  // #0E0E10
    static let footer       = NSColor(srgbRed: 0.063, green: 0.063, blue: 0.071, alpha: 1.0)  // #101012

    // Crisp neutral hairlines
    static let hairline       = NSColor.white.withAlphaComponent(0.085)
    static let hairlineStrong = NSColor.white.withAlphaComponent(0.14)
    static let hairlineHover  = NSColor.white.withAlphaComponent(0.20)
    static let outerKeyline   = NSColor.black.withAlphaComponent(0.68)

    // Typography hierarchy
    static let textPrimary   = NSColor(srgbRed: 0.961, green: 0.961, blue: 0.969, alpha: 1.0) // #F5F5F7
    static let textSecondary = NSColor(srgbRed: 0.604, green: 0.604, blue: 0.639, alpha: 1.0) // #9A9AA3
    static let textTertiary  = NSColor(srgbRed: 0.408, green: 0.408, blue: 0.439, alpha: 1.0) // #686870

    // Disciplined functional accents (never decorative neon)
    static let accent      = NSColor(srgbRed: 0.039, green: 0.518, blue: 1.000, alpha: 1.0)   // #0A84FF
    static let accentHover = NSColor(srgbRed: 0.118, green: 0.569, blue: 1.000, alpha: 1.0)   // #1E91FF
    static let vermilion   = NSColor(srgbRed: 1.000, green: 0.271, blue: 0.227, alpha: 1.0)   // #FF453A
    static let emerald     = NSColor(srgbRed: 0.188, green: 0.820, blue: 0.345, alpha: 1.0)   // #30D158
    static let amber       = NSColor(srgbRed: 1.000, green: 0.839, blue: 0.039, alpha: 1.0)   // #FFD60A
}

// MARK: - Zero-RAM GPU Motion & Tactile Feedback Helpers

@MainActor
enum Motion {
    static let snappyOut = CAMediaTimingFunction(controlPoints: 0.20, 1.0, 0.32, 1.0)
    static let smoothOut = CAMediaTimingFunction(controlPoints: 0.25, 1.0, 0.40, 1.0)
    /// Explicit 120Hz ProMotion frame-rate pacing for silky high-refresh Apple Silicon displays.
    static let proMotionRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)

    /// Computes a center-pivoted 3D scale + optional X/Y translation without changing `layer.anchorPoint`.
    /// Safe to use on Auto Layout managed AppKit views with zero frame jumping.
    static func centeredScaleTransform(
        _ scale: CGFloat,
        in bounds: CGRect,
        translateX: CGFloat = 0,
        translateY: CGFloat = 0
    ) -> CATransform3D {
        let cx = bounds.midX
        let cy = bounds.midY
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx + translateX, cy + translateY, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
    }

    /// Restrained, crisp native entrance (critically damped, zero cartoon overshoot).
    static func animateSpringPopIn(
        _ layer: CALayer?,
        bounds: CGRect,
        fromXOffset: CGFloat = 0,
        fromYOffset: CGFloat = 8,
        fromScale: CGFloat = 0.95,
        stiffness: CGFloat = 440,
        damping: CGFloat = 32
    ) {
        guard let layer, bounds.width > 0, bounds.height > 0 else { return }
        layer.removeAnimation(forKey: "shotlite.popInOpacity")
        layer.removeAnimation(forKey: "shotlite.popInTransform")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = Float(0.0)
        fade.toValue = Float(1.0)
        fade.duration = 0.13
        fade.timingFunction = smoothOut
        fade.preferredFrameRateRange = proMotionRange

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(
            caTransform3D: centeredScaleTransform(
                fromScale,
                in: bounds,
                translateX: fromXOffset,
                translateY: fromYOffset
            )
        )
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 0.8
        spring.stiffness = stiffness
        spring.damping = damping
        spring.initialVelocity = 0.5
        spring.duration = min(0.24, spring.settlingDuration)
        spring.preferredFrameRateRange = proMotionRange

        layer.add(fade, forKey: "shotlite.popInOpacity")
        layer.add(spring, forKey: "shotlite.popInTransform")
    }

    /// Subtle micro-feedback confirmation pulse (restrained 2–4%, never cartoonish).
    static func animateSpringBounce(
        _ layer: CALayer?,
        bounds: CGRect,
        peakScale: CGFloat = 1.04
    ) {
        guard let layer, bounds.width > 0, bounds.height > 0 else { return }
        layer.removeAnimation(forKey: "shotlite.springBounce")

        let clampedScale = min(1.05, max(0.96, peakScale))
        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: centeredScaleTransform(clampedScale, in: bounds))
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 0.75
        spring.stiffness = 460
        spring.damping = 28
        spring.duration = min(0.20, spring.settlingDuration)
        spring.preferredFrameRateRange = proMotionRange
        layer.add(spring, forKey: "shotlite.springBounce")
    }

    static func animatePopIn(
        _ layer: CALayer?,
        bounds: CGRect,
        fromYOffset: CGFloat = 6,
        fromScale: CGFloat = 0.96,
        duration: CFTimeInterval = 0.16
    ) {
        animateSpringPopIn(
            layer,
            bounds: bounds,
            fromYOffset: fromYOffset,
            fromScale: fromScale
        )
    }
}

@MainActor
enum SoundFX {
    static func playShutter() {
        guard Preferences.shared.playSound else { return }
        guard let base = NSSound(named: NSSound.Name("Pop")) ?? NSSound(named: NSSound.Name("Tink")) else {
            return
        }
        let instance = (base.copy() as? NSSound) ?? base
        instance.volume = 0.35
        instance.play()
    }

    static func playTick() {
        guard Preferences.shared.playSound else { return }
        guard let base = NSSound(named: NSSound.Name("Tink")) else { return }
        let instance = (base.copy() as? NSSound) ?? base
        instance.volume = 0.22
        instance.play()
    }
}

// MARK: - High-Contrast Matte Neutral Carbon Container (Zero Blue Tint / Zero Artificial Glow)

@MainActor
class GlassDockContainer: NSView {
    /// Place all subviews & constraints inside `contentContainer`.
    let contentContainer = NSView()
    /// Alias preserved for clarity when placing subviews inside the frosted surface.
    var effectView: NSView { contentContainer }

    private let cornerRadius: CGFloat
    private let useBehindWindowBlending: Bool
    private let backingColor: NSColor
    private let borderColor: NSColor
    private let borderWidth: CGFloat

    init(
        cornerRadius: CGFloat = 12,
        useBehindWindowBlending: Bool = false,
        backingColor: NSColor = StudioTheme.hudSurface,
        borderColor: NSColor = StudioTheme.hairlineStrong,
        borderWidth: CGFloat = 0.75
    ) {
        self.cornerRadius = cornerRadius
        self.useBehindWindowBlending = useBehindWindowBlending
        self.backingColor = backingColor
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        super.init(frame: .zero)
        setupGlass()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        // Absorb clicks on dock padding so they never leak to the selection canvas behind.
    }

    /// Official 9-slice rounded-corner mask for `NSVisualEffectView`.
    static func makeRoundedMaskImage(cornerRadius: CGFloat) -> NSImage {
        let r = max(1, cornerRadius)
        let edgeLength = r * 2 + 2
        let size = NSSize(width: edgeLength, height: edgeLength)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }

    private func setupGlass() {
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.masksToBounds = false
        if !useBehindWindowBlending {
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = 0.42
            layer?.shadowRadius = 18
            layer?.shadowOffset = CGSize(width: 0, height: -7)
        }

        contentContainer.appearance = NSAppearance(named: .darkAqua)
        contentContainer.wantsLayer = true
        contentContainer.layer?.cornerRadius = cornerRadius
        contentContainer.layer?.cornerCurve = .continuous
        contentContainer.layer?.masksToBounds = true
        contentContainer.layer?.backgroundColor = backingColor.cgColor
        contentContainer.layer?.borderWidth = borderWidth
        contentContainer.layer?.borderColor = borderColor.cgColor
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        let vev = NSVisualEffectView()
        vev.material = .hudWindow
        vev.blendingMode = useBehindWindowBlending ? .behindWindow : .withinWindow
        vev.state = .active
        vev.appearance = NSAppearance(named: .darkAqua)
        vev.maskImage = Self.makeRoundedMaskImage(cornerRadius: cornerRadius)
        vev.translatesAutoresizingMaskIntoConstraints = false
        vev.addSubview(contentContainer)
        NSLayoutConstraint.activate([
            contentContainer.leadingAnchor.constraint(equalTo: vev.leadingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: vev.trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: vev.topAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: vev.bottomAnchor),
        ])

        addSubview(vev)
        NSLayoutConstraint.activate([
            vev.leadingAnchor.constraint(equalTo: leadingAnchor),
            vev.trailingAnchor.constraint(equalTo: trailingAnchor),
            vev.topAnchor.constraint(equalTo: topAnchor),
            vev.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    override func layout() {
        super.layout()
        guard !useBehindWindowBlending else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.shadowPath = CGPath(
            roundedRect: bounds,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
        CATransaction.commit()
    }

    func teardownGlass() {
        layer?.removeAllAnimations()
    }
}

// MARK: - Pixel-Aligned Interactive Neutral Icon Button

@MainActor
final class GlassIconButton: NSView {
    var onClick: (() -> Void)?

    var isSelected: Bool = false {
        didSet {
            if oldValue != isSelected {
                updateVisuals(animated: true)
            }
        }
    }

    var isEnabled: Bool = true {
        didSet {
            if oldValue != isEnabled {
                if !isEnabled {
                    isHovered = false
                    isPressed = false
                }
                updateVisuals(animated: true)
            }
        }
    }

    private let imageView = NSImageView()
    private let indicatorBar = NSView()
    private let cornerRadius: CGFloat
    private let isDestructive: Bool
    private let showActiveIndicator: Bool
    private let customAccentTint: NSColor?
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingMouseDown = false

    init(
        symbol: String,
        tooltip: String,
        size: CGFloat = 30,
        iconPointSize: CGFloat = 13.5,
        iconBox: CGFloat = 18,
        cornerRadius: CGFloat = 7.5,
        isDestructive: Bool = false,
        showActiveIndicator: Bool = false,
        accentTint: NSColor? = nil,
        onClick: (() -> Void)? = nil
    ) {
        self.cornerRadius = cornerRadius
        self.isDestructive = isDestructive
        self.showActiveIndicator = showActiveIndicator
        self.customAccentTint = accentTint
        self.onClick = onClick
        super.init(frame: .zero)

        self.toolTip = tooltip
        self.wantsLayer = true
        self.layer?.cornerRadius = cornerRadius
        self.layer?.cornerCurve = .continuous
        self.layer?.masksToBounds = true
        self.translatesAutoresizingMaskIntoConstraints = false

        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) {
            let cfg = NSImage.SymbolConfiguration(pointSize: iconPointSize, weight: .medium)
            imageView.image = sym.withSymbolConfiguration(cfg)
        }
        imageView.imageAlignment = .alignCenter
        imageView.imageScaling = .scaleProportionallyDown
        imageView.translatesAutoresizingMaskIntoConstraints = false

        indicatorBar.wantsLayer = true
        indicatorBar.layer?.cornerRadius = 1.0
        indicatorBar.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.92).cgColor
        indicatorBar.isHidden = true
        indicatorBar.translatesAutoresizingMaskIntoConstraints = false

        addSubview(imageView)
        addSubview(indicatorBar)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size),

            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: iconBox),
            imageView.heightAnchor.constraint(equalToConstant: iconBox),

            indicatorBar.centerXAnchor.constraint(equalTo: centerXAnchor),
            indicatorBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            indicatorBar.widthAnchor.constraint(equalToConstant: 10),
            indicatorBar.heightAnchor.constraint(equalToConstant: 2.0),
        ])

        updateVisuals(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setSymbol(_ symbol: String, pointSize: CGFloat = 13) {
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip) {
            let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            imageView.image = sym.withSymbolConfiguration(cfg)
        }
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
        guard isEnabled else { return }
        isHovered = true
        updateVisuals(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if !trackingMouseDown {
            isPressed = false
        }
        updateVisuals(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        trackingMouseDown = true
        isPressed = true
        updateVisuals(animated: true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard trackingMouseDown else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        if inside != isPressed {
            isPressed = inside
            updateVisuals(animated: true)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard trackingMouseDown else { return }
        trackingMouseDown = false
        let pt = convert(event.locationInWindow, from: nil)
        let shouldFire = isEnabled && bounds.insetBy(dx: -4, dy: -4).contains(pt)
        isPressed = false
        isHovered = bounds.contains(pt)
        updateVisuals(animated: true)
        if shouldFire {
            onClick?()
        }
    }

    private func updateVisuals(animated: Bool) {
        let bgColor: CGColor
        let borderColor: CGColor
        let borderWidth: CGFloat
        let tint: NSColor
        let targetAlpha: CGFloat = isEnabled ? 1.0 : 0.28

        if isSelected {
            bgColor = StudioTheme.accent.withAlphaComponent(isPressed ? 0.80 : 0.94).cgColor
            borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
            borderWidth = 0.5
            tint = .white
        } else if isHovered && isEnabled {
            if isDestructive {
                bgColor = StudioTheme.vermilion.withAlphaComponent(isPressed ? 0.30 : 0.20).cgColor
                borderColor = NSColor.clear.cgColor
                borderWidth = 0.0
                tint = NSColor(srgbRed: 1.0, green: 0.48, blue: 0.44, alpha: 1.0)
            } else {
                bgColor = NSColor.white.withAlphaComponent(isPressed ? 0.16 : 0.10).cgColor
                borderColor = NSColor.clear.cgColor
                borderWidth = 0.0
                tint = customAccentTint ?? StudioTheme.textPrimary
            }
        } else {
            bgColor = NSColor.clear.cgColor
            borderColor = NSColor.clear.cgColor
            borderWidth = 0.0
            tint = customAccentTint ?? StudioTheme.textPrimary.withAlphaComponent(0.84)
        }

        let scale: CGFloat = isPressed ? 0.95 : 1.0
        let transform = (scale == 1.0)
            ? CATransform3DIdentity
            : Motion.centeredScaleTransform(scale, in: bounds)

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? (isPressed ? 0.06 : 0.10) : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        layer?.backgroundColor = bgColor
        layer?.borderColor = borderColor
        layer?.borderWidth = borderWidth
        layer?.transform = transform
        CATransaction.commit()

        alphaValue = targetAlpha
        imageView.contentTintColor = tint
        indicatorBar.isHidden = !(showActiveIndicator && isSelected)
    }

    func teardown() {
        onClick = nil
        layer?.removeAllAnimations()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Primary Action Pill Button ("Copy ↵")

@MainActor
final class GlassPrimaryButton: NSView {
    var onClick: (() -> Void)?

    private let iconView = NSImageView()
    private let titleLabel: NSTextField
    private let keycapView = NSView()
    private let keycapLabel: NSTextField
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingMouseDown = false

    private let cornerRadius: CGFloat = 8.0

    init(
        title: String,
        symbol: String,
        keycap: String = "↵",
        tooltip: String,
        onClick: (() -> Void)? = nil
    ) {
        self.titleLabel = NSTextField(labelWithString: title)
        self.keycapLabel = NSTextField(labelWithString: keycap)
        self.onClick = onClick
        super.init(frame: .zero)

        self.toolTip = tooltip
        self.wantsLayer = true
        self.layer?.cornerRadius = cornerRadius
        self.layer?.cornerCurve = .continuous
        self.layer?.masksToBounds = true
        self.layer?.borderWidth = 0.5
        self.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        self.translatesAutoresizingMaskIntoConstraints = false

        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }
        iconView.contentTintColor = .white
        iconView.imageAlignment = .alignCenter
        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        keycapView.wantsLayer = true
        keycapView.layer?.cornerRadius = 4.0
        keycapView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
        keycapView.translatesAutoresizingMaskIntoConstraints = false

        keycapLabel.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        keycapLabel.textColor = NSColor.white.withAlphaComponent(0.92)
        keycapLabel.alignment = .center
        keycapLabel.translatesAutoresizingMaskIntoConstraints = false
        keycapView.addSubview(keycapLabel)

        let hasKeycap = !keycap.isEmpty
        keycapView.isHidden = !hasKeycap
        let stack = NSStackView(views: hasKeycap ? [iconView, titleLabel, keycapView] : [iconView, titleLabel])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),

            iconView.widthAnchor.constraint(equalToConstant: 14),
            iconView.heightAnchor.constraint(equalToConstant: 14),

            keycapView.widthAnchor.constraint(equalToConstant: 17),
            keycapView.heightAnchor.constraint(equalToConstant: 16),
            keycapLabel.centerXAnchor.constraint(equalTo: keycapView.centerXAnchor),
            keycapLabel.centerYAnchor.constraint(equalTo: keycapView.centerYAnchor),

            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: hasKeycap ? -7 : -10),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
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
        if !trackingMouseDown { isPressed = false }
        updateVisuals(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        trackingMouseDown = true
        isPressed = true
        updateVisuals(animated: true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard trackingMouseDown else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        if inside != isPressed {
            isPressed = inside
            updateVisuals(animated: true)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard trackingMouseDown else { return }
        trackingMouseDown = false
        let pt = convert(event.locationInWindow, from: nil)
        let shouldFire = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        isPressed = false
        isHovered = bounds.contains(pt)
        updateVisuals(animated: true)
        if shouldFire {
            onClick?()
        }
    }

    private func updateVisuals(animated: Bool) {
        let fill: CGColor
        if isPressed {
            fill = NSColor(srgbRed: 0.025, green: 0.43, blue: 0.88, alpha: 1.0).cgColor
        } else if isHovered {
            fill = StudioTheme.accentHover.cgColor
        } else {
            fill = StudioTheme.accent.cgColor
        }

        let scale: CGFloat = isPressed ? 0.97 : 1.0
        let transform = (scale == 1.0)
            ? CATransform3DIdentity
            : Motion.centeredScaleTransform(scale, in: bounds)

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? (isPressed ? 0.06 : 0.10) : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        layer?.backgroundColor = fill
        layer?.transform = transform
        CATransaction.commit()
    }

    func teardown() {
        onClick = nil
        layer?.removeAllAnimations()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Subtle Hairline Toolbar Divider

@MainActor
final class GlassDivider: NSView {
    init(height: CGFloat = 16) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = StudioTheme.hairlineStrong.cgColor
        layer?.cornerRadius = 0.5
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 1),
            heightAnchor.constraint(equalToConstant: height),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Minimal Native Menu Header (Right-Click NSMenu)

@MainActor
final class MenuBrandHeaderView: NSView {
    private let subtitleLabel = NSTextField(labelWithString: L10n.text(en: "Ready", tr: "Hazır"))
    private let ramLabel = NSTextField(labelWithString: "— MB")

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 268, height: 42))
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        let titleLabel = NSTextField(labelWithString: "ShotLite")
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        ramLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        ramLabel.textColor = .tertiaryLabelColor
        ramLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(ramLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),

            ramLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            ramLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    func refresh(ramText: String, activeHotKeys: Int, totalHotKeys: Int) {
        ramLabel.stringValue = ramText
        if activeHotKeys == totalHotKeys {
            subtitleLabel.stringValue = L10n.text(en: "\(activeHotKeys) shortcuts active", tr: "\(activeHotKeys) kısayol aktif")
            subtitleLabel.textColor = .secondaryLabelColor
        } else {
            subtitleLabel.stringValue = L10n.text(en: "\(activeHotKeys)/\(totalHotKeys) shortcuts active", tr: "\(activeHotKeys)/\(totalHotKeys) kısayol aktif")
            subtitleLabel.textColor = .systemOrange
        }
    }
}

// MARK: - Crisp GPU Shutter Feedback & Thumbnail Flight (0 KB Idle RAM)

@MainActor
final class CaptureFlashEffect {
    private static var activePanels: [NSPanel] = []

    /// Fires a crisp optical aperture flash visible on dark and light backgrounds, then self-destructs.
    static func flash(rect screenRect: CGRect, isFullScreen: Bool = false) {
        guard screenRect.width >= 4, screenRect.height >= 4 else { return }

        let pad: CGFloat = isFullScreen ? 0 : 18
        let frame = screenRect.insetBy(dx: -pad, dy: -pad)

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.colorSpace = .sRGB
        panel.depthLimit = .twentyfourBitRGB
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false

        let canvas = NSView(frame: NSRect(origin: .zero, size: frame.size))
        canvas.wantsLayer = true
        canvas.layer?.masksToBounds = false
        if isFullScreen {
            canvas.layer?.contentsScale = 1.0
        }

        let targetBounds = canvas.bounds.insetBy(dx: pad, dy: pad)

        // Crisp neutral optical flash (no neon cyan glow)
        let shutter = CALayer()
        shutter.frame = targetBounds
        if isFullScreen { shutter.contentsScale = 1.0 }
        shutter.cornerRadius = isFullScreen ? 0 : 4
        shutter.backgroundColor = NSColor.white.withAlphaComponent(isFullScreen ? 0.22 : 0.30).cgColor
        shutter.borderColor = NSColor.white.withAlphaComponent(0.92).cgColor
        shutter.borderWidth = isFullScreen ? 2.5 : 1.5
        canvas.layer?.addSublayer(shutter)

        let ring = CALayer()
        ring.frame = targetBounds
        if isFullScreen { ring.contentsScale = 1.0 }
        ring.cornerRadius = isFullScreen ? 0 : 5
        ring.backgroundColor = NSColor.clear.cgColor
        ring.borderColor = NSColor.white.withAlphaComponent(0.82).cgColor
        ring.borderWidth = isFullScreen ? 3.0 : 2.0
        canvas.layer?.addSublayer(ring)

        panel.contentView = canvas
        activePanels.append(panel)
        panel.orderFrontRegardless()

        let shutterFade = CABasicAnimation(keyPath: "opacity")
        shutterFade.fromValue = Float(1.0)
        shutterFade.toValue = Float(0.0)
        shutterFade.duration = 0.19
        shutterFade.timingFunction = Motion.smoothOut
        shutterFade.fillMode = .forwards
        shutterFade.isRemovedOnCompletion = false
        shutterFade.preferredFrameRateRange = Motion.proMotionRange
        shutter.add(shutterFade, forKey: "shutterFade")

        let ringFade = CABasicAnimation(keyPath: "opacity")
        ringFade.fromValue = Float(1.0)
        ringFade.toValue = Float(0.0)
        ringFade.duration = 0.26
        ringFade.timingFunction = Motion.smoothOut
        ringFade.fillMode = .forwards
        ringFade.isRemovedOnCompletion = false
        ringFade.preferredFrameRateRange = Motion.proMotionRange
        ring.add(ringFade, forKey: "ringFade")

        if !isFullScreen {
            let expand = CABasicAnimation(keyPath: "transform")
            expand.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            expand.toValue = NSValue(
                caTransform3D: Motion.centeredScaleTransform(1.035, in: ring.bounds)
            )
            expand.duration = 0.26
            expand.timingFunction = Motion.snappyOut
            expand.fillMode = .forwards
            expand.isRemovedOnCompletion = false
            expand.preferredFrameRateRange = Motion.proMotionRange
            ring.add(expand, forKey: "ringExpand")
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak panel] in
            MainActor.assumeIsolated {
                guard let panel else { return }
                panel.releaseBackingStoreAndClose()
                activePanels.removeAll(where: { $0 === panel })
                CATransaction.flush()
                MemoryStats.reclaimUnusedMemory()
            }
        }
    }

    /// Smoothly flies a crisp Retina Lanczos-5 thumbnail with a GPU-cached 3D shadow and subtle perspective pitch
    /// at 120Hz ProMotion into the bottom-right QuickPreviewHUD landing zone.
    static func flyThumbnail(
        image: CGImage,
        from sourceScreenRect: CGRect,
        to targetScreenRect: CGRect,
        on screen: NSScreen,
        completion: @escaping () -> Void
    ) {
        guard sourceScreenRect.width >= 16, sourceScreenRect.height >= 16,
              targetScreenRect.width >= 20, targetScreenRect.height >= 20,
              let tiny = (max(image.width, image.height) <= 560 ? image : ImageEncoder.makeThumbnail(from: image, maxPixelWidth: 520, maxPixelHeight: 520, interpolation: .high)) else {
            completion()
            return
        }

        let screenBounds = screen.frame
        let clampedSrc = sourceScreenRect.intersection(screenBounds)
        guard clampedSrc.width >= 16, clampedSrc.height >= 16 else {
            completion()
            return
        }

        let flightBounds = clampedSrc
            .union(targetScreenRect)
            .insetBy(dx: -36, dy: -72)
            .intersection(screenBounds)
        guard flightBounds.width >= 20, flightBounds.height >= 20 else {
            completion()
            return
        }

        let scale = max(1.0, min(2.0, screen.backingScaleFactor))
        let panel = NSPanel(
            contentRect: flightBounds,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOneShot = true
        panel.level = .screenSaver
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.colorSpace = screen.colorSpace ?? .displayP3
        panel.depthLimit = .twentyfourBitRGB
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false

        let canvas = NSView(frame: NSRect(origin: .zero, size: flightBounds.size))
        canvas.wantsLayer = true
        canvas.layer?.masksToBounds = false
        canvas.layer?.contentsScale = scale

        let localStart = CGRect(
            x: clampedSrc.minX - flightBounds.minX,
            y: clampedSrc.minY - flightBounds.minY,
            width: clampedSrc.width,
            height: clampedSrc.height
        )
        let localEnd = CGRect(
            x: targetScreenRect.minX - flightBounds.minX,
            y: targetScreenRect.minY - flightBounds.minY,
            width: targetScreenRect.width,
            height: targetScreenRect.height
        )

        let maxFlightW: CGFloat = min(localStart.width, 440)
        let aspect = localStart.width / max(1, localStart.height)
        let startW = maxFlightW
        let startH = max(48, min(localStart.height, startW / max(0.3, aspect)))
        let cardBounds = CGRect(x: 0, y: 0, width: startW, height: startH)

        // Separate outer shadow rig (`masksToBounds = false` + explicit `shadowPath` for GPU-cached 120Hz shadow)
        // from inner clipped Retina image layer (`masksToBounds = true`).
        let flyLayer = CALayer()
        flyLayer.contentsScale = scale
        flyLayer.bounds = cardBounds
        flyLayer.position = CGPoint(x: localStart.midX, y: localStart.midY)
        flyLayer.masksToBounds = false
        flyLayer.shadowColor = NSColor.black.cgColor
        flyLayer.shadowOpacity = 0.46
        flyLayer.shadowRadius = 16
        flyLayer.shadowOffset = CGSize(width: 0, height: -7)
        flyLayer.shadowPath = CGPath(roundedRect: cardBounds, cornerWidth: 9, cornerHeight: 9, transform: nil)

        let imageLayer = CALayer()
        imageLayer.contentsScale = scale
        imageLayer.frame = cardBounds
        imageLayer.contents = tiny
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        imageLayer.masksToBounds = true
        imageLayer.cornerRadius = 9
        imageLayer.cornerCurve = .continuous
        imageLayer.borderWidth = 1.0
        imageLayer.borderColor = NSColor.white.withAlphaComponent(0.50).cgColor
        flyLayer.addSublayer(imageLayer)
        canvas.layer?.addSublayer(flyLayer)

        panel.contentView = canvas
        activePanels.append(panel)
        panel.orderFrontRegardless()

        let duration: CFTimeInterval = 0.25
        let startCenter = CGPoint(x: localStart.midX, y: localStart.midY)
        let endCenter = CGPoint(x: localEnd.midX, y: localEnd.midY)
        let arcPeakY = min(flightBounds.height - 20, max(startCenter.y, endCenter.y) + 40)
        let control = CGPoint(x: (startCenter.x + endCenter.x) * 0.5, y: arcPeakY)

        let path = CGMutablePath()
        path.move(to: startCenter)
        path.addQuadCurve(to: endCenter, control: control)

        let posAnim = CAKeyframeAnimation(keyPath: "position")
        posAnim.path = path
        posAnim.duration = duration
        posAnim.timingFunction = CAMediaTimingFunction(controlPoints: 0.18, 0.92, 0.26, 1.0)
        posAnim.fillMode = .forwards
        posAnim.isRemovedOnCompletion = false
        posAnim.preferredFrameRateRange = Motion.proMotionRange

        let scaleX = max(0.22, localEnd.width / max(1, startW))
        let scaleY = max(0.22, localEnd.height / max(1, startH))
        let targetScale = min(scaleX, scaleY)
        let midScale = 1.0 + (targetScale - 1.0) * 0.52

        var midTransform = CATransform3DIdentity
        midTransform.m34 = -1.0 / 900.0
        midTransform = CATransform3DRotate(midTransform, 0.055, 1.0, -0.35, 0.0)
        midTransform = CATransform3DScale(midTransform, midScale, midScale, 1.0)

        let scaleAnim = CAKeyframeAnimation(keyPath: "transform")
        scaleAnim.values = [
            NSValue(caTransform3D: CATransform3DIdentity),
            NSValue(caTransform3D: midTransform),
            NSValue(caTransform3D: CATransform3DMakeScale(targetScale, targetScale, 1.0)),
        ]
        scaleAnim.keyTimes = [0.0, 0.46, 1.0]
        scaleAnim.timingFunctions = [Motion.smoothOut, Motion.snappyOut]
        scaleAnim.duration = duration
        scaleAnim.fillMode = .forwards
        scaleAnim.isRemovedOnCompletion = false
        scaleAnim.preferredFrameRateRange = Motion.proMotionRange

        let fadeAnim = CAKeyframeAnimation(keyPath: "opacity")
        fadeAnim.values = [1.0, 0.97, 0.0]
        fadeAnim.keyTimes = [0.0, 0.80, 1.0]
        fadeAnim.duration = duration
        fadeAnim.fillMode = .forwards
        fadeAnim.isRemovedOnCompletion = false
        fadeAnim.preferredFrameRateRange = Motion.proMotionRange

        flyLayer.add(posAnim, forKey: "flyArc")
        flyLayer.add(scaleAnim, forKey: "flyScale")
        flyLayer.add(fadeAnim, forKey: "flyFade")

        DispatchQueue.main.asyncAfter(deadline: .now() + duration * 0.80) {
            MainActor.assumeIsolated {
                completion()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.04) { [weak panel] in
            MainActor.assumeIsolated {
                guard let panel else { return }
                panel.releaseBackingStoreAndClose()
                activePanels.removeAll(where: { $0 === panel })
                CATransaction.flush()
                MemoryStats.reclaimUnusedMemory()
            }
        }
    }

    static func cancelAll() {
        for panel in activePanels {
            panel.releaseBackingStoreAndClose()
        }
        activePanels.removeAll(keepingCapacity: false)
        CATransaction.flush()
        MemoryStats.reclaimUnusedMemory()
    }
}

extension NSWindow {
    /// Deterministically shrinks the window backing store to 1×1 before closing so macOS WindowManagement
    /// immediately releases multi-megabyte Retina IOSurface buffers even if KVO proxies linger briefly.
    @MainActor
    func releaseBackingStoreAndClose() {
        contentView = nil
        orderOut(nil)
        setFrame(NSRect(x: -16000, y: -16000, width: 1, height: 1), display: false)
        close()
    }
}
