import AppKit
import QuartzCore
import ShotLiteCore

// MARK: - Zero-RAM GPU Motion & Tactile Feedback Helpers

@MainActor
enum Motion {
    static let snappyOut = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
    static let smoothOut = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
    static let elasticOut = CAMediaTimingFunction(controlPoints: 0.22, 1.24, 0.36, 1.0)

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

    /// True Core Animation spring pop-in (visible, tactile, GPU-composited, 0 extra RAM).
    static func animateSpringPopIn(
        _ layer: CALayer?,
        bounds: CGRect,
        fromXOffset: CGFloat = 0,
        fromYOffset: CGFloat = 16,
        fromScale: CGFloat = 0.84,
        stiffness: CGFloat = 330,
        damping: CGFloat = 18
    ) {
        guard let layer, bounds.width > 0, bounds.height > 0 else { return }
        layer.removeAnimation(forKey: "shotlite.popInOpacity")
        layer.removeAnimation(forKey: "shotlite.popInTransform")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = Float(0.0)
        fade.toValue = Float(1.0)
        fade.duration = 0.16
        fade.timingFunction = smoothOut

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
        spring.mass = 0.85
        spring.stiffness = stiffness
        spring.damping = damping
        spring.initialVelocity = 2.0
        spring.duration = min(0.46, spring.settlingDuration)

        layer.add(fade, forKey: "shotlite.popInOpacity")
        layer.add(spring, forKey: "shotlite.popInTransform")
    }

    /// Lively spring pulse for button activation, tool selection, or shortcut confirmation.
    static func animateSpringBounce(
        _ layer: CALayer?,
        bounds: CGRect,
        peakScale: CGFloat = 1.16
    ) {
        guard let layer, bounds.width > 0, bounds.height > 0 else { return }
        layer.removeAnimation(forKey: "shotlite.springBounce")

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: centeredScaleTransform(peakScale, in: bounds))
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 0.72
        spring.stiffness = 440
        spring.damping = 14
        spring.duration = min(0.38, spring.settlingDuration)
        layer.add(spring, forKey: "shotlite.springBounce")
    }

    static func animatePopIn(
        _ layer: CALayer?,
        bounds: CGRect,
        fromYOffset: CGFloat = 14,
        fromScale: CGFloat = 0.86,
        duration: CFTimeInterval = 0.24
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
        guard let sound = NSSound(named: NSSound.Name("Pop")) ?? NSSound(named: NSSound.Name("Tink")) else {
            return
        }
        sound.volume = 0.35
        sound.play()
    }

    static func playTick() {
        guard Preferences.shared.playSound else { return }
        guard let sound = NSSound(named: NSSound.Name("Tink")) else { return }
        sound.volume = 0.22
        sound.play()
    }
}

// MARK: - High-Contrast Native Frosted Obsidian Container (Zero Artificial Light Beams)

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
        backingColor: NSColor = NSColor(srgbRed: 0.082, green: 0.088, blue: 0.106, alpha: 0.93),
        borderColor: NSColor = NSColor.white.withAlphaComponent(0.17),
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

    /// Official 9-slice rounded-corner mask for `NSVisualEffectView` (setting `layer.cornerRadius`
    /// directly on `NSVisualEffectView` breaks behind-window backdrop compositing on macOS).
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
            // In-canvas floating docks (OverlayWindow) cast their own Core Animation shadow.
            // Standalone borderless panels use native WindowServer `panel.hasShadow = true`.
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = 0.48
            layer?.shadowRadius = 22
            layer?.shadowOffset = CGSize(width: 0, height: -9)
        }

        contentContainer.appearance = NSAppearance(named: .darkAqua)
        contentContainer.wantsLayer = true
        contentContainer.layer?.cornerRadius = cornerRadius
        contentContainer.layer?.cornerCurve = .circular
        contentContainer.layer?.masksToBounds = true
        contentContainer.layer?.backgroundColor = backingColor.cgColor
        contentContainer.layer?.borderWidth = borderWidth
        contentContainer.layer?.borderColor = borderColor.cgColor
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        // Pure AppKit NSVisualEffectView with official maskImage + guaranteed high-contrast obsidian backing:
        // zero SwiftUI/AttributeGraph/Metal shader overhead (~15-20 MB lower RAM) and >13:1 contrast even over pure white.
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

// MARK: - Pixel-Aligned Interactive Glass Icon Button (Zero NSButtonCell Drift)

@MainActor
final class GlassIconButton: NSView {
    var onClick: (() -> Void)?

    var isSelected: Bool = false {
        didSet {
            if oldValue != isSelected {
                updateVisuals(animated: true)
                if isSelected && bounds.width > 0 {
                    Motion.animateSpringBounce(layer, bounds: bounds, peakScale: 1.18)
                }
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
        cornerRadius: CGFloat = 8,
        isDestructive: Bool = false,
        showActiveIndicator: Bool = false,
        onClick: (() -> Void)? = nil
    ) {
        self.cornerRadius = cornerRadius
        self.isDestructive = isDestructive
        self.showActiveIndicator = showActiveIndicator
        self.onClick = onClick
        super.init(frame: .zero)

        self.toolTip = tooltip
        self.wantsLayer = true
        self.layer?.cornerRadius = cornerRadius
        self.layer?.masksToBounds = false
        self.layer?.shadowColor = NSColor(srgbRed: 0.08, green: 0.56, blue: 1.0, alpha: 1.0).cgColor
        self.layer?.shadowOffset = CGSize(width: 0, height: -1)
        self.layer?.shadowRadius = 8
        self.layer?.shadowOpacity = 0
        self.translatesAutoresizingMaskIntoConstraints = false

        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) {
            let cfg = NSImage.SymbolConfiguration(pointSize: iconPointSize, weight: .medium)
            imageView.image = sym.withSymbolConfiguration(cfg)
        }
        imageView.imageAlignment = .alignCenter
        imageView.imageScaling = .scaleProportionallyDown
        imageView.translatesAutoresizingMaskIntoConstraints = false

        indicatorBar.wantsLayer = true
        indicatorBar.layer?.cornerRadius = 1.25
        indicatorBar.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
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
            indicatorBar.widthAnchor.constraint(equalToConstant: 11),
            indicatorBar.heightAnchor.constraint(equalToConstant: 2.3),
        ])

        updateVisuals(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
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
        let glowOpacity: Float
        let targetAlpha: CGFloat = isEnabled ? 1.0 : 0.28

        if isSelected {
            bgColor = NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: isPressed ? 0.82 : 0.94).cgColor
            borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
            borderWidth = 0.5
            tint = .white
            glowOpacity = 0.0
        } else if isHovered && isEnabled {
            if isDestructive {
                bgColor = NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: isPressed ? 0.36 : 0.24).cgColor
                borderColor = NSColor.clear.cgColor
                borderWidth = 0.0
                tint = NSColor(srgbRed: 1.0, green: 0.52, blue: 0.48, alpha: 1.0)
                glowOpacity = 0.0
            } else {
                bgColor = NSColor.white.withAlphaComponent(isPressed ? 0.19 : 0.12).cgColor
                borderColor = NSColor.clear.cgColor
                borderWidth = 0.0
                tint = .white
                glowOpacity = 0.0
            }
        } else {
            bgColor = NSColor.clear.cgColor
            borderColor = NSColor.clear.cgColor
            borderWidth = 0.0
            tint = NSColor.white.withAlphaComponent(0.84)
            glowOpacity = 0.0
        }

        let scale: CGFloat = isPressed ? 0.93 : 1.0
        let transform = (scale == 1.0)
            ? CATransform3DIdentity
            : Motion.centeredScaleTransform(scale, in: bounds)

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? (isPressed ? 0.07 : 0.11) : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        layer?.backgroundColor = bgColor
        layer?.borderColor = borderColor
        layer?.borderWidth = borderWidth
        layer?.shadowOpacity = glowOpacity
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

// MARK: - Primary Pill Button ("Kopyala ↵")

@MainActor
final class GlassPrimaryButton: NSView {
    var onClick: (() -> Void)?

    private let gradientLayer = CAGradientLayer()
    private let iconView = NSImageView()
    private let titleLabel: NSTextField
    private let keycapView = NSView()
    private let keycapLabel: NSTextField
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingMouseDown = false

    private let cornerRadius: CGFloat = 8.5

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
        self.layer?.masksToBounds = false
        self.layer?.shadowColor = NSColor.black.cgColor
        self.layer?.shadowOpacity = 0.22
        self.layer?.shadowRadius = 6
        self.layer?.shadowOffset = CGSize(width: 0, height: -2)
        self.translatesAutoresizingMaskIntoConstraints = false

        gradientLayer.cornerRadius = cornerRadius
        gradientLayer.masksToBounds = true
        gradientLayer.borderWidth = 0.5
        gradientLayer.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.addSublayer(gradientLayer)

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
        keycapView.layer?.cornerRadius = 4.5
        keycapView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.20).cgColor
        keycapView.translatesAutoresizingMaskIntoConstraints = false

        keycapLabel.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        keycapLabel.textColor = NSColor.white.withAlphaComponent(0.94)
        keycapLabel.alignment = .center
        keycapLabel.translatesAutoresizingMaskIntoConstraints = false
        keycapView.addSubview(keycapLabel)

        let stack = NSStackView(views: [iconView, titleLabel, keycapView])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),

            iconView.widthAnchor.constraint(equalToConstant: 15),
            iconView.heightAnchor.constraint(equalToConstant: 15),

            keycapView.widthAnchor.constraint(equalToConstant: 18),
            keycapView.heightAnchor.constraint(equalToConstant: 17),
            keycapLabel.centerXAnchor.constraint(equalTo: keycapView.centerXAnchor),
            keycapLabel.centerYAnchor.constraint(equalTo: keycapView.centerYAnchor),

            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        updateVisuals(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.frame = bounds
        layer?.shadowPath = CGPath(
            roundedRect: bounds,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
        CATransaction.commit()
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
        let topColor: CGColor
        let bottomColor: CGColor
        if isPressed {
            topColor = NSColor(srgbRed: 0.04, green: 0.44, blue: 0.90, alpha: 1.0).cgColor
            bottomColor = NSColor(srgbRed: 0.01, green: 0.36, blue: 0.78, alpha: 1.0).cgColor
        } else if isHovered {
            topColor = NSColor(srgbRed: 0.16, green: 0.58, blue: 1.0, alpha: 1.0).cgColor
            bottomColor = NSColor(srgbRed: 0.04, green: 0.48, blue: 0.96, alpha: 1.0).cgColor
        } else {
            topColor = NSColor(srgbRed: 0.10, green: 0.53, blue: 0.98, alpha: 1.0).cgColor
            bottomColor = NSColor(srgbRed: 0.02, green: 0.44, blue: 0.92, alpha: 1.0).cgColor
        }

        let scale: CGFloat = isPressed ? 0.96 : 1.0
        let transform = (scale == 1.0)
            ? CATransform3DIdentity
            : Motion.centeredScaleTransform(scale, in: bounds)

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? (isPressed ? 0.07 : 0.12) : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        gradientLayer.colors = [topColor, bottomColor]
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
    init(height: CGFloat = 18) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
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

// MARK: - Unmistakable 2-Layer GPU Capture Shutter Burst + Shockwave Ring (0 KB Idle RAM)

@MainActor
final class CaptureFlashEffect {
    private static var activePanels: [NSPanel] = []

    /// Fires an unmistakable electric-blue shockwave ring + translucent cyan-white shutter pulse
    /// visible on BOTH dark AND bright white backgrounds, then self-destructs completely.
    static func flash(rect screenRect: CGRect, isFullScreen: Bool = false) {
        guard screenRect.width >= 4, screenRect.height >= 4 else { return }

        let pad: CGFloat = isFullScreen ? 0 : 28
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
            // 1× backing scale for fullscreen flash = 4× less transient IOSurface RAM!
            canvas.layer?.contentsScale = 1.0
        }

        let targetBounds = canvas.bounds.insetBy(dx: pad, dy: pad)

        // Layer 1: High-visibility cyan-white shutter tint
        let shutter = CALayer()
        shutter.frame = targetBounds
        if isFullScreen { shutter.contentsScale = 1.0 }
        shutter.cornerRadius = isFullScreen ? 0 : 6
        shutter.backgroundColor = NSColor(srgbRed: 0.42, green: 0.80, blue: 1.0, alpha: isFullScreen ? 0.30 : 0.44).cgColor
        shutter.borderColor = NSColor.white.withAlphaComponent(0.95).cgColor
        shutter.borderWidth = isFullScreen ? 3.5 : 2.0
        canvas.layer?.addSublayer(shutter)

        // Layer 2: Expanding electric-blue neon shockwave ring (pops even on bright white screens!)
        let ring = CALayer()
        ring.frame = targetBounds
        if isFullScreen { ring.contentsScale = 1.0 }
        ring.cornerRadius = isFullScreen ? 0 : 8
        ring.backgroundColor = NSColor.clear.cgColor
        ring.borderColor = NSColor(srgbRed: 0.06, green: 0.58, blue: 1.0, alpha: 1.0).cgColor
        ring.borderWidth = isFullScreen ? 6.0 : 4.0
        ring.shadowColor = NSColor(srgbRed: 0.06, green: 0.62, blue: 1.0, alpha: 1.0).cgColor
        ring.shadowOpacity = 0.85
        ring.shadowRadius = 10
        ring.shadowOffset = .zero
        canvas.layer?.addSublayer(ring)

        panel.contentView = canvas
        activePanels.append(panel)
        panel.orderFrontRegardless()

        let shutterFade = CABasicAnimation(keyPath: "opacity")
        shutterFade.fromValue = Float(1.0)
        shutterFade.toValue = Float(0.0)
        shutterFade.duration = 0.24
        shutterFade.timingFunction = Motion.smoothOut
        shutterFade.fillMode = .forwards
        shutterFade.isRemovedOnCompletion = false
        shutter.add(shutterFade, forKey: "shutterFade")

        let ringFade = CABasicAnimation(keyPath: "opacity")
        ringFade.fromValue = Float(1.0)
        ringFade.toValue = Float(0.0)
        ringFade.duration = 0.36
        ringFade.timingFunction = Motion.smoothOut
        ringFade.fillMode = .forwards
        ringFade.isRemovedOnCompletion = false
        ring.add(ringFade, forKey: "ringFade")

        let ringBorder = CABasicAnimation(keyPath: "borderWidth")
        ringBorder.fromValue = CGFloat(isFullScreen ? 6.0 : 4.2)
        ringBorder.toValue = CGFloat(0.8)
        ringBorder.duration = 0.36
        ringBorder.timingFunction = Motion.snappyOut
        ringBorder.fillMode = .forwards
        ringBorder.isRemovedOnCompletion = false
        ring.add(ringBorder, forKey: "ringBorder")

        if !isFullScreen {
            let expand = CABasicAnimation(keyPath: "transform")
            expand.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            expand.toValue = NSValue(
                caTransform3D: Motion.centeredScaleTransform(1.06, in: ring.bounds)
            )
            expand.duration = 0.36
            expand.timingFunction = Motion.snappyOut
            expand.fillMode = .forwards
            expand.isRemovedOnCompletion = false
            ring.add(expand, forKey: "ringExpand")
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) { [weak panel] in
            MainActor.assumeIsolated {
                guard let panel else { return }
                panel.releaseBackingStoreAndClose()
                activePanels.removeAll(where: { $0 === panel })
                CATransaction.flush()
                MemoryStats.reclaimUnusedMemory()
            }
        }
    }

    /// Launches a sleek curved-arc flying miniature thumbnail from the captured screen region
    /// straight into the bottom-right QuickPreviewHUD landing zone, then self-destructs (0 KB RAM).
    static func flyThumbnail(
        image: CGImage,
        from sourceScreenRect: CGRect,
        to targetScreenRect: CGRect,
        on screen: NSScreen,
        completion: @escaping () -> Void
    ) {
        guard sourceScreenRect.width >= 16, sourceScreenRect.height >= 16,
              targetScreenRect.width >= 20, targetScreenRect.height >= 20,
              let tiny = (max(image.width, image.height) <= 500 ? image : ImageEncoder.makeThumbnail(from: image, maxPixelWidth: 360, maxPixelHeight: 360, interpolation: .medium)) else {
            completion()
            return
        }

        // Keep the temporary animation panel tightly bounded and 1× scale (4× smaller transient IOSurface, 0 KB after close)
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

        let panel = NSPanel(
            contentRect: flightBounds,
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

        let canvas = NSView(frame: NSRect(origin: .zero, size: flightBounds.size))
        canvas.wantsLayer = true
        canvas.layer?.masksToBounds = false
        canvas.layer?.contentsScale = 1.0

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

        // Cap initial flying card size so fullscreen captures still look nimble and silky
        let maxFlightW: CGFloat = min(localStart.width, 460)
        let aspect = localStart.width / max(1, localStart.height)
        let startW = maxFlightW
        let startH = max(48, min(localStart.height, startW / max(0.3, aspect)))

        let flyLayer = CALayer()
        flyLayer.contentsScale = 1.0
        flyLayer.bounds = CGRect(x: 0, y: 0, width: startW, height: startH)
        flyLayer.position = CGPoint(x: localStart.midX, y: localStart.midY)
        flyLayer.contents = tiny
        flyLayer.contentsGravity = .resizeAspectFill
        flyLayer.masksToBounds = true
        flyLayer.cornerRadius = 10
        flyLayer.borderWidth = 1.6
        flyLayer.borderColor = NSColor.white.withAlphaComponent(0.75).cgColor
        flyLayer.shadowColor = NSColor.black.cgColor
        flyLayer.shadowOpacity = 0.45
        flyLayer.shadowRadius = 16
        flyLayer.shadowOffset = CGSize(width: 0, height: -6)
        canvas.layer?.addSublayer(flyLayer)

        panel.contentView = canvas
        activePanels.append(panel)
        panel.orderFrontRegardless()

        let duration: CFTimeInterval = 0.27
        let startCenter = CGPoint(x: localStart.midX, y: localStart.midY)
        let endCenter = CGPoint(x: localEnd.midX, y: localEnd.midY)
        let arcPeakY = min(flightBounds.height - 20, max(startCenter.y, endCenter.y) + 52)
        let control = CGPoint(x: (startCenter.x + endCenter.x) * 0.5, y: arcPeakY)

        let path = CGMutablePath()
        path.move(to: startCenter)
        path.addQuadCurve(to: endCenter, control: control)

        let posAnim = CAKeyframeAnimation(keyPath: "position")
        posAnim.path = path
        posAnim.duration = duration
        posAnim.timingFunction = CAMediaTimingFunction(controlPoints: 0.20, 0.90, 0.28, 1.0)
        posAnim.fillMode = .forwards
        posAnim.isRemovedOnCompletion = false

        let scaleX = max(0.22, localEnd.width / max(1, startW))
        let scaleY = max(0.22, localEnd.height / max(1, startH))
        let targetScale = min(scaleX, scaleY)
        let scaleAnim = CABasicAnimation(keyPath: "transform")
        scaleAnim.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
        scaleAnim.toValue = NSValue(caTransform3D: CATransform3DMakeScale(targetScale, targetScale, 1.0))
        scaleAnim.duration = duration
        scaleAnim.timingFunction = Motion.snappyOut
        scaleAnim.fillMode = .forwards
        scaleAnim.isRemovedOnCompletion = false

        let fadeAnim = CAKeyframeAnimation(keyPath: "opacity")
        fadeAnim.values = [0.98, 0.95, 0.0]
        fadeAnim.keyTimes = [0.0, 0.78, 1.0]
        fadeAnim.duration = duration
        fadeAnim.fillMode = .forwards
        fadeAnim.isRemovedOnCompletion = false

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
