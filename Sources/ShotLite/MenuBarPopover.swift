import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore
import UniformTypeIdentifiers

/// Pro Dark Studio Menu Bar Popover (Linear / Raycast / Screen Studio craft).
/// Ephemeral by design: allocates on click, tears down completely on close (0 KB idle RAM).
@MainActor
final class MenuBarPopoverController: NSObject, NSWindowDelegate {
    struct Callbacks {
        let onAreaCapture: () -> Void
        let onWindowCapture: () -> Void
        let onOCRCapture: () -> Void
        let onEyedropper: () -> Void
        let onFullScreen: () -> Void
        let onDelayedCapture: () -> Void
        let onCopyRecent: (RecentCapturesStore.Item) -> Void
        let onBeautifyRecent: (RecentCapturesStore.Item) -> Void
        let onChooseFolder: () -> Void
        let onOpenFolder: () -> Void
        let onOpenShortcuts: () -> Void
        let onCloseAllPins: () -> Void
        let onToggleLaunchAtLogin: () -> Void
        let onLanguageChanged: (AppLanguage) -> Void
        let onQuit: () -> Void
    }

    private var panel: StudioSheetPanel?
    private var rootView: StudioSheetView?
    private var globalClickMonitor: Any?
    private var localEventMonitor: Any?
    private var lastActiveHotKeys: Int = 0
    private var lastTotalHotKeys: Int = 0
    private var lastCallbacks: Callbacks?

    var isOpen: Bool { panel != nil }

    func toggle(
        relativeTo button: NSStatusBarButton,
        activeHotKeys: Int,
        totalHotKeys: Int,
        callbacks: Callbacks
    ) {
        if isOpen {
            close()
        } else {
            show(
                relativeTo: button,
                activeHotKeys: activeHotKeys,
                totalHotKeys: totalHotKeys,
                callbacks: callbacks
            )
        }
    }

    func show(
        relativeTo button: NSStatusBarButton,
        activeHotKeys: Int,
        totalHotKeys: Int,
        callbacks: Callbacks
    ) {
        close()

        lastActiveHotKeys = activeHotKeys
        lastTotalHotKeys = totalHotKeys
        lastCallbacks = callbacks

        let sheetWidth: CGFloat = 384
        let sheet = StudioSheetView(
            width: sheetWidth,
            ramText: MemoryStats.formattedFootprint(),
            activeHotKeys: activeHotKeys,
            totalHotKeys: totalHotKeys,
            initialTab: .capture,
            callbacks: callbacks,
            onRequestClose: { [weak self] in self?.close() },
            onLanguageReload: { [weak self] in self?.reloadInPlace(preservingTab: .settings) }
        )
        sheet.layoutSubtreeIfNeeded()
        let size = NSSize(width: sheetWidth, height: max(240, ceil(sheet.fittingSize.height)))
        sheet.frame = NSRect(origin: .zero, size: size)

        let screen = button.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let buttonScreenRect: NSRect
        if let btnWin = button.window {
            let rectInWin = button.convert(button.bounds, to: nil)
            buttonScreenRect = btnWin.convertToScreen(rectInWin)
        } else {
            let vis = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            buttonScreenRect = NSRect(x: vis.maxX - 80, y: vis.maxY, width: 24, height: 24)
        }

        let visFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = buttonScreenRect.midX - size.width * 0.5
        x = max(visFrame.minX + 10, min(visFrame.maxX - size.width - 10, floor(x)))
        let topY = floor(min(visFrame.maxY - 6, buttonScreenRect.minY - 6))
        let y = topY - size.height

        let host = StudioSheetPanel(
            contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        host.level = .popUpMenu
        host.appearance = NSAppearance(named: .darkAqua)
        host.backgroundColor = .clear
        host.isOpaque = false
        host.hasShadow = true
        host.colorSpace = .sRGB
        host.depthLimit = .twentyfourBitRGB
        host.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        host.isReleasedWhenClosed = false
        host.delegate = self
        host.onEscape = { [weak self] in self?.close() }
        host.onKeyEvent = { [weak sheet] event in
            sheet?.handleKeyDown(event) ?? false
        }
        host.contentView = sheet

        self.panel = host
        self.rootView = sheet

        installDismissMonitors(statusButtonWindow: button.window)
        host.orderFrontRegardless()
        host.makeKey()
        sheet.layoutSubtreeIfNeeded()
        host.invalidateShadow()

        animateCrispEntrance(sheet.layer)
    }

    private func animateCrispEntrance(_ layer: CALayer?) {
        guard let layer else { return }
        layer.removeAnimation(forKey: "shotlite.sheetFade")

        // Pure in-place crisp fade: zero vertical drift or layout shift on open
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = Float(0.0)
        fade.toValue = Float(1.0)
        fade.duration = 0.10
        fade.timingFunction = Motion.snappyOut
        layer.add(fade, forKey: "shotlite.sheetFade")
    }

    private func reloadInPlace(preservingTab tab: StudioSheetView.Tab) {
        guard let host = panel, let callbacks = lastCallbacks else { return }
        let sheetWidth = host.frame.width
        let oldTopY = host.frame.maxY
        let oldX = host.frame.minX

        rootView?.teardown()
        let newSheet = StudioSheetView(
            width: sheetWidth,
            ramText: MemoryStats.formattedFootprint(),
            activeHotKeys: lastActiveHotKeys,
            totalHotKeys: lastTotalHotKeys,
            initialTab: tab,
            callbacks: callbacks,
            onRequestClose: { [weak self] in self?.close() },
            onLanguageReload: { [weak self] in self?.reloadInPlace(preservingTab: .settings) }
        )
        newSheet.layoutSubtreeIfNeeded()
        let newHeight = max(240, ceil(newSheet.fittingSize.height))
        let newSize = NSSize(width: sheetWidth, height: newHeight)
        newSheet.frame = NSRect(origin: .zero, size: newSize)

        host.onKeyEvent = { [weak newSheet] event in
            newSheet?.handleKeyDown(event) ?? false
        }
        host.contentView = newSheet
        if abs(host.frame.height - newHeight) > 0.5 {
            host.setFrame(NSRect(x: oldX, y: oldTopY - newHeight, width: sheetWidth, height: newHeight), display: true)
        }
        rootView = newSheet
        newSheet.layoutSubtreeIfNeeded()
        host.invalidateShadow()
    }

    func close() {
        removeDismissMonitors()
        rootView?.teardown()
        rootView = nil
        lastCallbacks = nil
        if let p = panel {
            p.delegate = nil
            p.onEscape = nil
            p.onKeyEvent = nil
            p.releaseBackingStoreAndClose()
            panel = nil
            CATransaction.flush()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MemoryStats.reclaimUnusedMemory()
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let p = self.panel, !p.isKeyWindow else { return }
            self.close()
        }
    }

    private func installDismissMonitors(statusButtonWindow: NSWindow?) {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.close()
            }
        }

        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .keyDown]
        ) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 {
                    self.close()
                    return nil
                }
                if let sheet = self.rootView, sheet.handleKeyDown(event) {
                    return nil
                }
                return event
            }
            if let panel = self.panel {
                if event.window === panel || event.window === statusButtonWindow {
                    return event
                }
                self.close()
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localEventMonitor {
            NSEvent.removeMonitor(m)
            localEventMonitor = nil
        }
    }
}

// MARK: - Pro Dark Studio Design Tokens (Layered Graphite + Directional Specular Rim + Single Vermilion Anchor)

private enum StudioPalette {
    // Solid deep obsidian chassis (zero NSVisualEffectView grey seam or resize bleed)
    static let chassisTop = NSColor(srgbRed: 0.072, green: 0.078, blue: 0.104, alpha: 1.0)
    static let chassisBottom = NSColor(srgbRed: 0.045, green: 0.049, blue: 0.066, alpha: 1.0)
    static let chassisOuterKeyline = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.72)
    static let footerWellBg = NSColor(srgbRed: 0.036, green: 0.040, blue: 0.055, alpha: 1.0)

    // Aesthetic full-bleed top studio header faceplate (rich optical sapphire-indigo -> twilight slate -> deep obsidian)
    static let headerGradStart = NSColor(srgbRed: 0.165, green: 0.245, blue: 0.495, alpha: 1.0)
    static let headerGradMid = NSColor(srgbRed: 0.125, green: 0.158, blue: 0.340, alpha: 1.0)
    static let headerGradEnd = NSColor(srgbRed: 0.078, green: 0.095, blue: 0.185, alpha: 1.0)

    // Recessed cavities (segmented track, illustration stages, light-table tray)
    static let recessFill = NSColor(srgbRed: 0.041, green: 0.045, blue: 0.060, alpha: 1.0)
    static let recessStageFill = NSColor(srgbRed: 0.046, green: 0.052, blue: 0.072, alpha: 1.0)
    static let recessBorderTop = NSColor.black.withAlphaComponent(0.68)
    static let recessBorderBottom = NSColor.white.withAlphaComponent(0.09)

    // Elevated graphite plates (cards & interactive tiles)
    static let cardTop = NSColor(srgbRed: 0.124, green: 0.134, blue: 0.172, alpha: 1.0)
    static let cardBottom = NSColor(srgbRed: 0.090, green: 0.098, blue: 0.127, alpha: 1.0)
    static let cardHoverTop = NSColor(srgbRed: 0.158, green: 0.172, blue: 0.222, alpha: 1.0)
    static let cardHoverBottom = NSColor(srgbRed: 0.114, green: 0.125, blue: 0.164, alpha: 1.0)
    static let cardPressedTop = NSColor(srgbRed: 0.084, green: 0.090, blue: 0.116, alpha: 1.0)
    static let cardPressedBottom = NSColor(srgbRed: 0.072, green: 0.078, blue: 0.100, alpha: 1.0)

    // Hero card slightly higher elevation so primary action leads naturally
    static let heroTop = NSColor(srgbRed: 0.140, green: 0.153, blue: 0.198, alpha: 1.0)
    static let heroBottom = NSColor(srgbRed: 0.096, green: 0.105, blue: 0.138, alpha: 1.0)
    static let heroHoverTop = NSColor(srgbRed: 0.176, green: 0.192, blue: 0.248, alpha: 1.0)
    static let heroHoverBottom = NSColor(srgbRed: 0.118, green: 0.130, blue: 0.172, alpha: 1.0)

    // Directional 1px specular rims (top catches overhead light, bottom recedes)
    static let rimTopSubtle = NSColor.white.withAlphaComponent(0.15)
    static let rimMidSubtle = NSColor.white.withAlphaComponent(0.065)
    static let rimBottomSubtle = NSColor.white.withAlphaComponent(0.03)

    static let rimTopStrong = NSColor.white.withAlphaComponent(0.25)
    static let rimMidStrong = NSColor.white.withAlphaComponent(0.10)
    static let rimBottomStrong = NSColor.white.withAlphaComponent(0.04)

    static let rimTopHover = NSColor.white.withAlphaComponent(0.36)
    static let rimMidHover = NSColor.white.withAlphaComponent(0.16)
    static let rimBottomHover = NSColor.white.withAlphaComponent(0.06)

    // Typography
    static let textPrimary = NSColor(srgbRed: 0.975, green: 0.980, blue: 0.995, alpha: 1.0)
    static let textSecondary = NSColor(srgbRed: 0.640, green: 0.675, blue: 0.755, alpha: 1.0)
    static let textTertiary = NSColor(srgbRed: 0.475, green: 0.505, blue: 0.585, alpha: 1.0)

    // Hairlines & controls
    static let hairline = NSColor.white.withAlphaComponent(0.08)
    static let hairlineStrong = NSColor.white.withAlphaComponent(0.15)

    // Sculpted physical keycaps
    static let keycapTop = NSColor(srgbRed: 0.160, green: 0.172, blue: 0.218, alpha: 1.0)
    static let keycapBottom = NSColor(srgbRed: 0.102, green: 0.110, blue: 0.142, alpha: 1.0)
    static let keycapBorder = NSColor.white.withAlphaComponent(0.18)
    static let keycapText = NSColor(srgbRed: 0.88, green: 0.905, blue: 0.955, alpha: 1.0)

    // Precision optical accents: Leica shutter vermilion + cool optical sapphire
    static let shutterVermilion = NSColor(srgbRed: 1.0, green: 0.32, blue: 0.25, alpha: 1.0)
    static let opticalSapphire = NSColor(srgbRed: 0.44, green: 0.68, blue: 1.0, alpha: 1.0)
    static let toggleOnTrack = NSColor(srgbRed: 0.18, green: 0.56, blue: 1.0, alpha: 1.0)
    static let toggleOffTrack = NSColor(srgbRed: 0.19, green: 0.20, blue: 0.25, alpha: 1.0)

    static let destructiveHoverBg = NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 0.18)
    static let destructiveText = NSColor(srgbRed: 1.0, green: 0.48, blue: 0.44, alpha: 1.0)
}

// MARK: - Key-Capable Borderless Panel

@MainActor
private final class StudioSheetPanel: NSPanel {
    var onEscape: (() -> Void)?
    var onKeyEvent: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
            return
        }
        if onKeyEvent?(event) == true {
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - Directional 1px Specular Rim Layer Helper

@MainActor
private final class SpecularRimLayer: CAGradientLayer {
    private let strokeMask = CAShapeLayer()
    private let cornerRadiusValue: CGFloat
    private let strokeWidthValue: CGFloat

    init(cornerRadius: CGFloat, lineWidth: CGFloat = 1.0) {
        self.cornerRadiusValue = cornerRadius
        self.strokeWidthValue = lineWidth
        super.init()
        // AppKit non-flipped Y-up coordinates: y=1 is TOP, y=0 is BOTTOM
        startPoint = CGPoint(x: 0.5, y: 1.0)
        endPoint = CGPoint(x: 0.5, y: 0.0)
        locations = [0.0, 0.38, 1.0]
        strokeMask.fillColor = nil
        strokeMask.strokeColor = NSColor.white.cgColor
        strokeMask.lineWidth = lineWidth
        mask = strokeMask
        setIntensity(top: StudioPalette.rimTopSubtle, mid: StudioPalette.rimMidSubtle, bottom: StudioPalette.rimBottomSubtle)
    }

    override init(layer: Any) {
        self.cornerRadiusValue = 12
        self.strokeWidthValue = 1.0
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setIntensity(top: NSColor, mid: NSColor, bottom: NSColor) {
        colors = [top.cgColor, mid.cgColor, bottom.cgColor]
    }

    func updateGeometry(for bounds: CGRect) {
        frame = bounds
        strokeMask.frame = bounds
        let inset = strokeWidthValue * 0.5
        let rect = bounds.insetBy(dx: inset, dy: inset)
        guard rect.width > 1, rect.height > 1 else { return }
        let r = min(cornerRadiusValue, min(rect.width, rect.height) * 0.5)
        strokeMask.path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }
}

// MARK: - Machined Studio Interactive Surface (Layered Graphite + Top Catchlight + Cursor Sheen)

@MainActor
private class StudioInteractiveCard: NSView {
    private let cardRadius: CGFloat
    private let isHeroElevation: Bool
    private var onClick: (() -> Void)?

    private let surfaceGradient = CAGradientLayer()
    private let cursorSheen = CAGradientLayer()
    private let specularRim: SpecularRimLayer

    private var trackingAreaRef: NSTrackingArea?
    private(set) var isHovered = false
    private(set) var isPressed = false
    private var trackingDown = false

    init(cornerRadius: CGFloat = 12, isHero: Bool = false, onClick: @escaping () -> Void) {
        self.cardRadius = cornerRadius
        self.isHeroElevation = isHero
        self.onClick = onClick
        self.specularRim = SpecularRimLayer(cornerRadius: cornerRadius, lineWidth: 1.0)
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        guard let rootLayer = layer else { return }
        rootLayer.cornerRadius = cornerRadius
        rootLayer.cornerCurve = .continuous
        rootLayer.masksToBounds = true

        // Top-to-bottom subtle graphite lighting gradient (AppKit non-flipped: y=1 top -> y=0 bottom)
        surfaceGradient.startPoint = CGPoint(x: 0.5, y: 1.0)
        surfaceGradient.endPoint = CGPoint(x: 0.5, y: 0.0)
        rootLayer.addSublayer(surfaceGradient)

        // Monochrome ambient cursor catchlight (pure white low-alpha, Linear/Raycast style, zero neon)
        cursorSheen.type = .radial
        cursorSheen.colors = [
            NSColor.white.withAlphaComponent(0.085).cgColor,
            NSColor.white.withAlphaComponent(0.025).cgColor,
            NSColor.clear.cgColor,
        ]
        cursorSheen.locations = [0.0, 0.45, 1.0]
        cursorSheen.startPoint = CGPoint(x: 0.5, y: 0.5)
        cursorSheen.endPoint = CGPoint(x: 1.0, y: 1.0)
        cursorSheen.opacity = 0.0
        rootLayer.addSublayer(cursorSheen)

        // 1px directional specular top rim
        rootLayer.addSublayer(specularRim)

        applySurfaceColors(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surfaceGradient.frame = bounds
        specularRim.updateGeometry(for: bounds)
        if !isHovered {
            cursorSheen.frame = CGRect(x: bounds.midX - 90, y: bounds.midY - 90, width: 180, height: 180)
        }
        CATransaction.commit()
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
        isHovered = true
        updateCursorSheen(with: event)
        applySurfaceColors(animated: true)
        onHoverChanged(true)
    }

    override func mouseMoved(with event: NSEvent) {
        guard isHovered else { return }
        updateCursorSheen(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if !trackingDown { isPressed = false }
        applySurfaceColors(animated: true)
        onHoverChanged(false)
    }

    override func mouseDown(with event: NSEvent) {
        trackingDown = true
        isPressed = true
        applySurfaceColors(animated: true)
        animatePress(down: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard trackingDown else { return }
        trackingDown = false
        let pt = convert(event.locationInWindow, from: nil)
        let shouldFire = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        isPressed = false
        isHovered = bounds.contains(pt)
        applySurfaceColors(animated: true)
        animatePress(down: false)
        if !isHovered { onHoverChanged(false) }
        if shouldFire { onClick?() }
    }

    /// Subclasses override for clean physical micro-choreography on hover.
    func onHoverChanged(_ hovered: Bool) {}

    /// Programmatic hover trigger used for visual snapshot verification.
    func setPreviewHovered(_ hovered: Bool) {
        isHovered = hovered
        isPressed = false
        applySurfaceColors(animated: false)
        onHoverChanged(hovered)
    }

    private func updateCursorSheen(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let radius = max(110, max(bounds.width, bounds.height) * 0.85)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorSheen.frame = CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)
        CATransaction.commit()
    }

    private func applySurfaceColors(animated: Bool) {
        let topCol: NSColor
        let botCol: NSColor
        if isPressed {
            topCol = StudioPalette.cardPressedTop
            botCol = StudioPalette.cardPressedBottom
        } else if isHovered {
            topCol = isHeroElevation ? StudioPalette.heroHoverTop : StudioPalette.cardHoverTop
            botCol = isHeroElevation ? StudioPalette.heroHoverBottom : StudioPalette.cardHoverBottom
        } else {
            topCol = isHeroElevation ? StudioPalette.heroTop : StudioPalette.cardTop
            botCol = isHeroElevation ? StudioPalette.heroBottom : StudioPalette.cardBottom
        }

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.14 : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        surfaceGradient.colors = [topCol.cgColor, botCol.cgColor]
        cursorSheen.opacity = (isHovered && !isPressed) ? 1.0 : 0.0
        if isPressed {
            specularRim.setIntensity(
                top: NSColor.white.withAlphaComponent(0.08),
                mid: NSColor.white.withAlphaComponent(0.04),
                bottom: NSColor.white.withAlphaComponent(0.02)
            )
        } else if isHovered {
            specularRim.setIntensity(
                top: StudioPalette.rimTopHover,
                mid: StudioPalette.rimMidHover,
                bottom: StudioPalette.rimBottomHover
            )
        } else if isHeroElevation {
            specularRim.setIntensity(
                top: StudioPalette.rimTopStrong,
                mid: StudioPalette.rimMidStrong,
                bottom: StudioPalette.rimBottomStrong
            )
        } else {
            specularRim.setIntensity(
                top: StudioPalette.rimTopSubtle,
                mid: StudioPalette.rimMidSubtle,
                bottom: StudioPalette.rimBottomSubtle
            )
        }
        CATransaction.commit()
    }

    private func animatePress(down: Bool) {
        guard let layer, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(down ? 0.06 : 0.14)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        layer.transform = down
            ? Motion.centeredScaleTransform(0.986, in: bounds, translateY: -0.75)
            : CATransform3DIdentity
        CATransaction.commit()
    }

    func teardown() {
        onClick = nil
        if isHovered {
            isHovered = false
            onHoverChanged(false)
        }
        layer?.removeAllAnimations()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Brand Precision Aperture Emblem (26×26 Machined Optical Lens Mark)

@MainActor
private final class ShotLiteEmblemView: NSView {
    private let bgGrad = CAGradientLayer()
    private let lensGlow = CAGradientLayer()
    private let rim = SpecularRimLayer(cornerRadius: 7.5, lineWidth: 0.85)
    private let innerRing = CAShapeLayer()
    private let bracketsLayer = CAShapeLayer()
    private let coreHaloLayer = CAShapeLayer()
    private let coreDotLayer = CAShapeLayer()
    private let glintDotLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        guard let root = layer else { return }
        root.cornerRadius = 7.5
        root.cornerCurve = .continuous
        root.masksToBounds = true
        root.shadowColor = NSColor.black.cgColor
        root.shadowOpacity = 0.55
        root.shadowRadius = 4
        root.shadowOffset = CGSize(width: 0, height: -1.5)

        // Deep anodized sapphire-obsidian housing
        bgGrad.startPoint = CGPoint(x: 0.15, y: 1.0)
        bgGrad.endPoint = CGPoint(x: 0.85, y: 0.0)
        bgGrad.colors = [
            NSColor(srgbRed: 0.215, green: 0.258, blue: 0.395, alpha: 1.0).cgColor,
            NSColor(srgbRed: 0.115, green: 0.132, blue: 0.205, alpha: 1.0).cgColor,
            NSColor(srgbRed: 0.072, green: 0.080, blue: 0.118, alpha: 1.0).cgColor,
        ]
        bgGrad.locations = [0.0, 0.55, 1.0]
        root.addSublayer(bgGrad)

        // Subtle warm optical sensor glow behind the shutter dot
        lensGlow.type = .radial
        lensGlow.colors = [
            StudioPalette.shutterVermilion.withAlphaComponent(0.32).cgColor,
            StudioPalette.shutterVermilion.withAlphaComponent(0.0).cgColor,
        ]
        lensGlow.startPoint = CGPoint(x: 0.5, y: 0.5)
        lensGlow.endPoint = CGPoint(x: 1.0, y: 1.0)
        root.addSublayer(lensGlow)

        rim.setIntensity(
            top: NSColor.white.withAlphaComponent(0.42),
            mid: NSColor.white.withAlphaComponent(0.16),
            bottom: NSColor.white.withAlphaComponent(0.05)
        )
        root.addSublayer(rim)

        // Subtle recessed inner optical barrel ring
        innerRing.fillColor = NSColor.black.withAlphaComponent(0.24).cgColor
        innerRing.strokeColor = NSColor.white.withAlphaComponent(0.15).cgColor
        innerRing.lineWidth = 0.65
        root.addSublayer(innerRing)

        bracketsLayer.fillColor = nil
        bracketsLayer.strokeColor = NSColor.white.withAlphaComponent(0.96).cgColor
        bracketsLayer.lineWidth = 1.45
        bracketsLayer.lineCap = .round
        bracketsLayer.lineJoin = .round
        root.addSublayer(bracketsLayer)

        coreHaloLayer.fillColor = StudioPalette.shutterVermilion.withAlphaComponent(0.28).cgColor
        root.addSublayer(coreHaloLayer)

        coreDotLayer.fillColor = StudioPalette.shutterVermilion.cgColor
        root.addSublayer(coreDotLayer)

        glintDotLayer.fillColor = NSColor.white.withAlphaComponent(0.82).cgColor
        root.addSublayer(glintDotLayer)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 26),
            heightAnchor.constraint(equalToConstant: 26),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bgGrad.frame = bounds
        lensGlow.frame = bounds.insetBy(dx: 2, dy: 2)
        rim.updateGeometry(for: bounds)

        let ringR: CGFloat = 6.2
        innerRing.frame = bounds
        innerRing.path = CGPath(
            ellipseIn: CGRect(x: bounds.midX - ringR, y: bounds.midY - ringR, width: ringR * 2, height: ringR * 2),
            transform: nil
        )

        let p = CGMutablePath()
        let m: CGFloat = 5.4
        let arm: CGFloat = 3.8
        let w = bounds.width
        let h = bounds.height
        // Bottom-left
        p.move(to: CGPoint(x: m, y: m + arm))
        p.addLine(to: CGPoint(x: m, y: m))
        p.addLine(to: CGPoint(x: m + arm, y: m))
        // Bottom-right
        p.move(to: CGPoint(x: w - m - arm, y: m))
        p.addLine(to: CGPoint(x: w - m, y: m))
        p.addLine(to: CGPoint(x: w - m, y: m + arm))
        // Top-left
        p.move(to: CGPoint(x: m, y: h - m - arm))
        p.addLine(to: CGPoint(x: m, y: h - m))
        p.addLine(to: CGPoint(x: m + arm, y: h - m))
        // Top-right
        p.move(to: CGPoint(x: w - m - arm, y: h - m))
        p.addLine(to: CGPoint(x: w - m, y: h - m))
        p.addLine(to: CGPoint(x: w - m, y: h - m - arm))

        bracketsLayer.frame = bounds
        bracketsLayer.path = p

        let haloR: CGFloat = 3.6
        coreHaloLayer.frame = bounds
        coreHaloLayer.path = CGPath(
            ellipseIn: CGRect(x: bounds.midX - haloR, y: bounds.midY - haloR, width: haloR * 2, height: haloR * 2),
            transform: nil
        )

        let dotR: CGFloat = 2.15
        coreDotLayer.frame = bounds
        coreDotLayer.path = CGPath(
            ellipseIn: CGRect(x: bounds.midX - dotR, y: bounds.midY - dotR, width: dotR * 2, height: dotR * 2),
            transform: nil
        )

        // Tiny upper-left optical glass specular catchlight on the lens dot
        let glintR: CGFloat = 0.65
        glintDotLayer.frame = bounds
        glintDotLayer.path = CGPath(
            ellipseIn: CGRect(x: bounds.midX - 1.1, y: bounds.midY + 0.35, width: glintR * 2, height: glintR * 2),
            transform: nil
        )
        CATransaction.commit()
    }
}

// MARK: - Full-Bleed Aesthetic Gradient Studio Header Faceplate

@MainActor
private final class StudioHeaderFaceplate: NSView {
    private let baseGradient = CAGradientLayer()
    private let topOpticalSheen = CAGradientLayer()
    private let rightSapphireAura = CAGradientLayer()
    private let emblemBloom = CAGradientLayer()
    private let bottomHighlight = CAGradientLayer()
    private let bottomGroove = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.masksToBounds = true

        guard let root = layer else { return }

        // Diagonal optical studio gradient: deep royal sapphire-indigo -> twilight indigo -> dark midnight obsidian
        baseGradient.startPoint = CGPoint(x: 0.0, y: 1.0)
        baseGradient.endPoint = CGPoint(x: 1.0, y: 0.0)
        baseGradient.colors = [
            StudioPalette.headerGradStart.cgColor,
            StudioPalette.headerGradMid.cgColor,
            StudioPalette.headerGradEnd.cgColor,
        ]
        baseGradient.locations = [0.0, 0.48, 1.0]
        root.addSublayer(baseGradient)

        // Restrained diagonal overhead light wash across the faceplate (anodized metallic catchlight)
        topOpticalSheen.startPoint = CGPoint(x: 0.10, y: 1.0)
        topOpticalSheen.endPoint = CGPoint(x: 0.65, y: 0.0)
        topOpticalSheen.colors = [
            NSColor(srgbRed: 0.72, green: 0.84, blue: 1.0, alpha: 0.16).cgColor,
            NSColor(srgbRed: 0.56, green: 0.70, blue: 1.0, alpha: 0.04).cgColor,
            NSColor.clear.cgColor,
        ]
        topOpticalSheen.locations = [0.0, 0.46, 1.0]
        root.addSublayer(topOpticalSheen)

        // Subtle cool sapphire-cyan optical coating sheen on upper-right corner
        rightSapphireAura.type = .radial
        rightSapphireAura.colors = [
            NSColor(srgbRed: 0.36, green: 0.62, blue: 1.0, alpha: 0.22).cgColor,
            NSColor(srgbRed: 0.32, green: 0.48, blue: 0.95, alpha: 0.06).cgColor,
            NSColor.clear.cgColor,
        ]
        rightSapphireAura.locations = [0.0, 0.52, 1.0]
        rightSapphireAura.startPoint = CGPoint(x: 0.5, y: 0.5)
        rightSapphireAura.endPoint = CGPoint(x: 1.0, y: 1.0)
        root.addSublayer(rightSapphireAura)

        // Localized warm coral-vermilion micro-bloom softly illuminating behind the ShotLite aperture emblem
        emblemBloom.type = .radial
        emblemBloom.colors = [
            StudioPalette.shutterVermilion.withAlphaComponent(0.24).cgColor,
            StudioPalette.shutterVermilion.withAlphaComponent(0.07).cgColor,
            NSColor.clear.cgColor,
        ]
        emblemBloom.locations = [0.0, 0.48, 1.0]
        emblemBloom.startPoint = CGPoint(x: 0.5, y: 0.5)
        emblemBloom.endPoint = CGPoint(x: 1.0, y: 1.0)
        root.addSublayer(emblemBloom)

        // Machined faceplate seam at the bottom edge (tapered luminous sapphire highlight + deep groove)
        bottomHighlight.startPoint = CGPoint(x: 0.0, y: 0.5)
        bottomHighlight.endPoint = CGPoint(x: 1.0, y: 0.5)
        bottomHighlight.colors = [
            NSColor(srgbRed: 0.58, green: 0.74, blue: 1.0, alpha: 0.08).cgColor,
            NSColor(srgbRed: 0.68, green: 0.82, blue: 1.0, alpha: 0.32).cgColor,
            NSColor(srgbRed: 0.58, green: 0.74, blue: 1.0, alpha: 0.14).cgColor,
        ]
        bottomHighlight.locations = [0.0, 0.35, 1.0]
        root.addSublayer(bottomHighlight)

        bottomGroove.backgroundColor = NSColor.black.withAlphaComponent(0.58).cgColor
        root.addSublayer(bottomGroove)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseGradient.frame = bounds
        topOpticalSheen.frame = bounds
        let auraW: CGFloat = 210
        let auraH: CGFloat = 120
        rightSapphireAura.frame = CGRect(x: bounds.width - auraW * 0.65, y: bounds.height - auraH * 0.45, width: auraW, height: auraH)
        // Centered right behind the 26×26 emblem at x≈27, y=midY
        let bloomD: CGFloat = 124
        emblemBloom.frame = CGRect(x: 27 - bloomD * 0.5, y: bounds.midY - bloomD * 0.5, width: bloomD, height: bloomD)
        bottomHighlight.frame = CGRect(x: 0, y: 0.75, width: bounds.width, height: 0.75)
        bottomGroove.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 0.75)
        CATransaction.commit()
    }
}

// MARK: - Tactile Machined Keycap Cluster ([⌥] [⇧] [A])

@MainActor
private final class KeycapClusterView: NSView {
    private var capViews: [KeycapCellView] = []

    init(tokens: [String]) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false

        for token in tokens {
            let cap = KeycapCellView(token: token)
            capViews.append(cap)
            stack.addArrangedSubview(cap)
        }

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

@MainActor
private final class KeycapCellView: NSView {
    private let bgGrad = CAGradientLayer()
    private let rim = SpecularRimLayer(cornerRadius: 5, lineWidth: 0.75)

    init(token: String) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        layer?.cornerRadius = 5
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        bgGrad.startPoint = CGPoint(x: 0.5, y: 1.0)
        bgGrad.endPoint = CGPoint(x: 0.5, y: 0.0)
        bgGrad.colors = [StudioPalette.keycapTop.cgColor, StudioPalette.keycapBottom.cgColor]
        layer?.addSublayer(bgGrad)

        rim.setIntensity(
            top: NSColor.white.withAlphaComponent(0.24),
            mid: NSColor.white.withAlphaComponent(0.10),
            bottom: NSColor.black.withAlphaComponent(0.35)
        )
        layer?.addSublayer(rim)

        let lbl = NSTextField(labelWithString: token)
        // SF Pro renders macOS modifier glyphs (⌥ ⇧ ⌘ ⌃) at true optical cap height (unlike SF Mono).
        lbl.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        lbl.textColor = StudioPalette.keycapText
        lbl.alignment = .center
        lbl.translatesAutoresizingMaskIntoConstraints = false
        addSubview(lbl)

        let hPad: CGFloat = token.count > 1 ? 6 : 4.5
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 20),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 20),
            lbl.leadingAnchor.constraint(equalTo: leadingAnchor, constant: hPad),
            lbl.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -hPad),
            lbl.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -0.5),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bgGrad.frame = bounds
        rim.updateGeometry(for: bounds)
        CATransaction.commit()
    }
}

// MARK: - Recessed Anodized Segmented Control (Header & Format Switcher)

@MainActor
private final class StudioSegmentedControl: NSView {
    private let segments: [String]
    private var onChange: ((Int) -> Void)?
    private let thumbContainer = CALayer()
    private let thumbGrad = CAGradientLayer()
    private let thumbRim = SpecularRimLayer(cornerRadius: 6.5, lineWidth: 0.75)
    private let trackRim = SpecularRimLayer(cornerRadius: 8.5, lineWidth: 0.75)
    private var buttons: [SegmentLabelView] = []

    var selectedIndex: Int = 0 {
        didSet { updateSelection(animated: true) }
    }

    init(
        segments: [String],
        initialIndex: Int = 0,
        height: CGFloat = 28,
        fontSize: CGFloat = 11.5,
        isHeaderFaceplate: Bool = false,
        onChange: @escaping (Int) -> Void
    ) {
        self.segments = segments
        self.selectedIndex = max(0, min(segments.count - 1, initialIndex))
        self.onChange = onChange
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 8.5
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = (
            isHeaderFaceplate
                ? NSColor(srgbRed: 0.030, green: 0.038, blue: 0.064, alpha: 0.78)
                : StudioPalette.recessFill
        ).cgColor
        translatesAutoresizingMaskIntoConstraints = false

        // Recessed track border: dark top groove, subtle bright bottom lip (concave depth!)
        trackRim.setIntensity(
            top: StudioPalette.recessBorderTop,
            mid: NSColor.white.withAlphaComponent(isHeaderFaceplate ? 0.05 : 0.03),
            bottom: NSColor.white.withAlphaComponent(isHeaderFaceplate ? 0.14 : 0.09)
        )
        layer?.addSublayer(trackRim)

        // Elevated sliding thumb
        thumbContainer.cornerRadius = 6.5
        thumbContainer.cornerCurve = .continuous
        thumbContainer.masksToBounds = false
        thumbContainer.shadowColor = NSColor.black.cgColor
        thumbContainer.shadowOpacity = 0.50
        thumbContainer.shadowRadius = 4
        thumbContainer.shadowOffset = CGSize(width: 0, height: -1.5)

        thumbGrad.cornerRadius = 6.5
        thumbGrad.cornerCurve = .continuous
        thumbGrad.masksToBounds = true
        thumbGrad.startPoint = CGPoint(x: 0.5, y: 1.0)
        thumbGrad.endPoint = CGPoint(x: 0.5, y: 0.0)
        if isHeaderFaceplate {
            thumbGrad.colors = [
                NSColor(srgbRed: 0.210, green: 0.258, blue: 0.415, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.138, green: 0.172, blue: 0.285, alpha: 1.0).cgColor,
            ]
            thumbRim.setIntensity(
                top: NSColor.white.withAlphaComponent(0.36),
                mid: NSColor.white.withAlphaComponent(0.14),
                bottom: NSColor.white.withAlphaComponent(0.04)
            )
        } else {
            thumbGrad.colors = [
                NSColor(srgbRed: 0.195, green: 0.208, blue: 0.258, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.135, green: 0.145, blue: 0.184, alpha: 1.0).cgColor,
            ]
            thumbRim.setIntensity(
                top: NSColor.white.withAlphaComponent(0.26),
                mid: NSColor.white.withAlphaComponent(0.10),
                bottom: NSColor.white.withAlphaComponent(0.03)
            )
        }
        thumbContainer.addSublayer(thumbGrad)
        thumbContainer.addSublayer(thumbRim)
        layer?.addSublayer(thumbContainer)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false

        for (idx, title) in segments.enumerated() {
            let btn = SegmentLabelView(title: title, fontSize: fontSize) { [weak self] in
                guard let self, self.selectedIndex != idx else { return }
                self.selectedIndex = idx
                self.onChange?(idx)
            }
            btn.setSelected(idx == selectedIndex)
            buttons.append(btn)
            stack.addArrangedSubview(btn)
        }

        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2.5),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2.5),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2.5),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2.5),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackRim.updateGeometry(for: bounds)
        CATransaction.commit()
        updateThumbFrame(animated: false)
    }

    private func updateSelection(animated: Bool) {
        for (idx, btn) in buttons.enumerated() {
            btn.setSelected(idx == selectedIndex)
        }
        updateThumbFrame(animated: animated)
    }

    private func updateThumbFrame(animated: Bool) {
        guard !segments.isEmpty, bounds.width > 5 else { return }
        let inset: CGFloat = 2.5
        let segmentWidth = (bounds.width - inset * 2) / CGFloat(segments.count)
        let target = CGRect(
            x: inset + segmentWidth * CGFloat(selectedIndex),
            y: inset,
            width: segmentWidth,
            height: max(0, bounds.height - inset * 2)
        )
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated {
            CATransaction.setAnimationDuration(0.18)
            CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        }
        thumbContainer.frame = target
        let localBounds = CGRect(origin: .zero, size: target.size)
        thumbGrad.frame = localBounds
        thumbRim.updateGeometry(for: localBounds)
        CATransaction.commit()
    }

    func teardown() {
        onChange = nil
        thumbContainer.removeAllAnimations()
        buttons.forEach { $0.teardown() }
        buttons.removeAll(keepingCapacity: false)
    }
}

@MainActor
private final class SegmentLabelView: NSView {
    private let label: NSTextField
    private let fontSize: CGFloat
    private var onClick: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?
    private var isSelected = false
    private var isHovered = false

    init(title: String, fontSize: CGFloat, onClick: @escaping () -> Void) {
        self.label = NSTextField(labelWithString: title)
        self.fontSize = fontSize
        self.onClick = onClick
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        label.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
        ])
        refreshColors()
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
        refreshColors()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshColors()
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    func setSelected(_ selected: Bool) {
        isSelected = selected
        refreshColors()
    }

    private func refreshColors() {
        if isSelected {
            label.font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            label.textColor = NSColor.white
        } else if isHovered {
            label.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
            label.textColor = NSColor.white.withAlphaComponent(0.92)
        } else {
            label.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
            label.textColor = NSColor(srgbRed: 0.72, green: 0.76, blue: 0.85, alpha: 1.0)
        }
    }

    func teardown() {
        onClick = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Bespoke Architectural Vector Illustrations (Screen Studio / Linear Craft — Zero Slop)

/// Recessed dark miniature stage shared by all visual mode illustrations.
@MainActor
private class RecessedIllustrationStage: NSView {
    private let innerRim = SpecularRimLayer(cornerRadius: 8.5, lineWidth: 0.75)

    init(cornerRadius: CGFloat = 8.5) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = StudioPalette.recessStageFill.cgColor

        innerRim.setIntensity(
            top: NSColor.black.withAlphaComponent(0.65),
            mid: NSColor.white.withAlphaComponent(0.03),
            bottom: NSColor.white.withAlphaComponent(0.10)
        )
        layer?.addSublayer(innerRim)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        innerRim.updateGeometry(for: bounds)
        layoutArtwork()
        CATransaction.commit()
    }

    func layoutArtwork() {}
    func setHighlighted(_ highlighted: Bool) {}

    /// Safely positions a transformed layer around its exact geometric center without corrupting layout via `.frame`.
    final func setCenteredGeometry(_ targetLayer: CALayer, rect: CGRect) {
        targetLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        targetLayer.bounds = CGRect(origin: .zero, size: rect.size)
        targetLayer.position = CGPoint(x: rect.midX, y: rect.midY)
    }

    func teardown() {
        setHighlighted(false)
        layer?.removeAllAnimations()
    }
}

/// 1. Hero Area Capture Illustration: miniature macOS window + real .evenOdd cutout scrim + marching-ants viewfinder.
@MainActor
private final class AreaCaptureStageView: RecessedIllustrationStage {
    private let bgWindowLayer = CALayer()
    private let bgTitleBar = CAGradientLayer()
    private let bgTitleSep = CALayer()
    private let bgSidebarLayer = CALayer()
    private let sidebarLines: [CALayer] = [CALayer(), CALayer()]
    private let dotLayers: [CALayer] = [CALayer(), CALayer(), CALayer()]
    private let skeletonBars: [CALayer] = [CALayer(), CALayer(), CALayer()]
    private let scrimLayer = CAShapeLayer()

    private let marqueeGroup = CALayer()
    private let marqueeFill = CALayer()
    private let marqueeDash = CAShapeLayer()
    private let marqueeBrackets = CAShapeLayer()
    private let crosshairLayer = CAShapeLayer()
    private let anchorRing = CAShapeLayer()
    private let anchorDot = CAShapeLayer()
    private let dimBadge = CALayer()
    private let dimText = CATextLayer()

    override init(cornerRadius: CGFloat = 9) {
        super.init(cornerRadius: cornerRadius)
        guard let root = layer else { return }

        // Miniature architectural macOS window underneath
        bgWindowLayer.cornerRadius = 5.5
        bgWindowLayer.cornerCurve = .continuous
        bgWindowLayer.backgroundColor = NSColor(srgbRed: 0.100, green: 0.112, blue: 0.150, alpha: 1.0).cgColor
        bgWindowLayer.borderWidth = 0.75
        bgWindowLayer.borderColor = NSColor.white.withAlphaComponent(0.11).cgColor
        bgWindowLayer.masksToBounds = true
        root.addSublayer(bgWindowLayer)

        bgTitleBar.startPoint = CGPoint(x: 0.5, y: 1.0)
        bgTitleBar.endPoint = CGPoint(x: 0.5, y: 0.0)
        bgTitleBar.colors = [
            NSColor.white.withAlphaComponent(0.065).cgColor,
            NSColor.white.withAlphaComponent(0.02).cgColor,
        ]
        bgWindowLayer.addSublayer(bgTitleBar)

        bgTitleSep.backgroundColor = NSColor.white.withAlphaComponent(0.075).cgColor
        bgWindowLayer.addSublayer(bgTitleSep)

        bgSidebarLayer.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
        bgWindowLayer.addSublayer(bgSidebarLayer)

        for (i, line) in sidebarLines.enumerated() {
            line.cornerRadius = 1.0
            line.backgroundColor = NSColor.white.withAlphaComponent(i == 0 ? 0.18 : 0.10).cgColor
            bgWindowLayer.addSublayer(line)
        }

        let trafficColors: [NSColor] = [
            NSColor(srgbRed: 1.0, green: 0.37, blue: 0.34, alpha: 0.72),
            NSColor(srgbRed: 1.0, green: 0.74, blue: 0.20, alpha: 0.68),
            NSColor(srgbRed: 0.20, green: 0.80, blue: 0.34, alpha: 0.68),
        ]
        for (i, dot) in dotLayers.enumerated() {
            dot.cornerRadius = 1.6
            dot.backgroundColor = trafficColors[i].cgColor
            bgWindowLayer.addSublayer(dot)
        }
        for (i, bar) in skeletonBars.enumerated() {
            bar.cornerRadius = 1.5
            bar.backgroundColor = NSColor.white.withAlphaComponent(i == 0 ? 0.18 : 0.10).cgColor
            bgWindowLayer.addSublayer(bar)
        }

        // Authentic .evenOdd dimming scrim outside the selection viewfinder
        scrimLayer.fillRule = .evenOdd
        scrimLayer.fillColor = NSColor(srgbRed: 0.015, green: 0.020, blue: 0.040, alpha: 0.38).cgColor
        root.addSublayer(scrimLayer)

        // Illuminated precision selection marquee
        root.addSublayer(marqueeGroup)

        marqueeFill.cornerRadius = 2
        marqueeFill.backgroundColor = NSColor(srgbRed: 0.72, green: 0.84, blue: 1.0, alpha: 0.065).cgColor
        marqueeGroup.addSublayer(marqueeFill)

        marqueeDash.fillColor = nil
        marqueeDash.strokeColor = NSColor.white.withAlphaComponent(0.58).cgColor
        marqueeDash.lineWidth = 0.9
        marqueeDash.lineDashPattern = [3.5, 2.5]
        marqueeGroup.addSublayer(marqueeDash)

        marqueeBrackets.fillColor = nil
        marqueeBrackets.strokeColor = NSColor.white.withAlphaComponent(0.96).cgColor
        marqueeBrackets.lineWidth = 1.75
        marqueeBrackets.lineCap = .round
        marqueeBrackets.lineJoin = .round
        marqueeGroup.addSublayer(marqueeBrackets)

        // Center optical crosshair reticle (+)
        crosshairLayer.fillColor = nil
        crosshairLayer.strokeColor = NSColor.white.withAlphaComponent(0.52).cgColor
        crosshairLayer.lineWidth = 0.95
        crosshairLayer.lineCap = .round
        marqueeGroup.addSublayer(crosshairLayer)

        // Precision vermilion active drag handle at bottom-right corner
        anchorRing.fillColor = NSColor.white.withAlphaComponent(0.92).cgColor
        marqueeGroup.addSublayer(anchorRing)
        anchorDot.fillColor = StudioPalette.shutterVermilion.cgColor
        marqueeGroup.addSublayer(anchorDot)

        // Micro dimension badge (bottom-left of selection)
        dimBadge.cornerRadius = 3.5
        dimBadge.backgroundColor = NSColor(srgbRed: 0.045, green: 0.052, blue: 0.075, alpha: 0.94).cgColor
        dimBadge.borderWidth = 0.65
        dimBadge.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
        marqueeGroup.addSublayer(dimBadge)

        dimText.string = "1440×900"
        dimText.font = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .semibold)
        dimText.fontSize = 7.5
        dimText.foregroundColor = NSColor.white.withAlphaComponent(0.92).cgColor
        dimText.alignmentMode = .center
        dimText.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        dimBadge.addSublayer(dimText)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutArtwork() {
        let w = bounds.width
        let h = bounds.height
        guard w > 40, h > 40 else { return }

        // Background window inset nicely inside stage
        let winRect = CGRect(x: 8, y: 7, width: w - 16, height: h - 14)
        bgWindowLayer.frame = winRect
        let titleH: CGFloat = 12
        bgTitleBar.frame = CGRect(x: 0, y: winRect.height - titleH, width: winRect.width, height: titleH)
        bgTitleSep.frame = CGRect(x: 0, y: winRect.height - titleH, width: winRect.width, height: 0.5)
        bgSidebarLayer.frame = CGRect(x: 0, y: 0, width: 26, height: winRect.height - titleH)

        sidebarLines[0].frame = CGRect(x: 5, y: winRect.height - titleH - 11, width: 15, height: 3)
        sidebarLines[1].frame = CGRect(x: 5, y: winRect.height - titleH - 19, width: 11, height: 3)

        for (i, dot) in dotLayers.enumerated() {
            dot.frame = CGRect(x: 6 + CGFloat(i) * 5.2, y: winRect.height - 7.6, width: 3.2, height: 3.2)
        }
        let barWidths: [CGFloat] = [54, 72, 42]
        for (i, bar) in skeletonBars.enumerated() {
            let by = winRect.height - titleH - 12 - CGFloat(i) * 11
            bar.frame = CGRect(x: 34, y: by, width: barWidths[i], height: 4.5)
        }

        // Precision selection marquee cleanly positioned below titlebar traffic dots
        let selRect = CGRect(
            x: floor((w - 86) * 0.5) + 7,
            y: floor((h - 49) * 0.5) - 3,
            width: 86,
            height: 49
        )

        // .evenOdd scrim cutout path
        let scrimPath = CGMutablePath()
        scrimPath.addRect(bounds)
        scrimPath.addRect(selRect)
        scrimLayer.frame = bounds
        scrimLayer.path = scrimPath

        setCenteredGeometry(marqueeGroup, rect: selRect)
        let local = CGRect(origin: .zero, size: selRect.size)
        marqueeFill.frame = local
        marqueeDash.frame = local
        marqueeDash.path = CGPath(rect: local.insetBy(dx: 0.5, dy: 0.5), transform: nil)

        let arm: CGFloat = 8.0
        let bp = CGMutablePath()
        // Bottom-left
        bp.move(to: CGPoint(x: 0, y: arm)); bp.addLine(to: CGPoint(x: 0, y: 0)); bp.addLine(to: CGPoint(x: arm, y: 0))
        // Bottom-right
        bp.move(to: CGPoint(x: local.width - arm, y: 0)); bp.addLine(to: CGPoint(x: local.width, y: 0)); bp.addLine(to: CGPoint(x: local.width, y: arm))
        // Top-left
        bp.move(to: CGPoint(x: 0, y: local.height - arm)); bp.addLine(to: CGPoint(x: 0, y: local.height)); bp.addLine(to: CGPoint(x: arm, y: local.height))
        // Top-right
        bp.move(to: CGPoint(x: local.width - arm, y: local.height)); bp.addLine(to: CGPoint(x: local.width, y: local.height)); bp.addLine(to: CGPoint(x: local.width, y: local.height - arm))
        marqueeBrackets.frame = local
        marqueeBrackets.path = bp

        // Center optical crosshair (+)
        let cx = local.midX
        let cy = local.midY + 2
        let ch: CGFloat = 4.0
        let cp = CGMutablePath()
        cp.move(to: CGPoint(x: cx - ch, y: cy)); cp.addLine(to: CGPoint(x: cx + ch, y: cy))
        cp.move(to: CGPoint(x: cx, y: cy - ch)); cp.addLine(to: CGPoint(x: cx, y: cy + ch))
        crosshairLayer.frame = local
        crosshairLayer.path = cp

        // Active bottom-right drag anchor (white machined ring + vermilion core)
        let ringR: CGFloat = 3.2
        anchorRing.frame = local
        anchorRing.path = CGPath(
            ellipseIn: CGRect(x: local.width - ringR, y: -ringR, width: ringR * 2, height: ringR * 2),
            transform: nil
        )
        let ar: CGFloat = 2.1
        anchorDot.frame = local
        anchorDot.path = CGPath(
            ellipseIn: CGRect(x: local.width - ar, y: -ar, width: ar * 2, height: ar * 2),
            transform: nil
        )

        dimBadge.frame = CGRect(x: 6, y: 5, width: 46, height: 13.5)
        dimText.frame = CGRect(x: 0, y: 2.2, width: 46, height: 9.5)
    }

    override func setHighlighted(_ highlighted: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.20)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        marqueeGroup.transform = highlighted
            ? CATransform3DMakeScale(1.045, 1.045, 1.0)
            : CATransform3DIdentity
        scrimLayer.fillColor = NSColor(
            srgbRed: 0.012,
            green: 0.016,
            blue: 0.036,
            alpha: highlighted ? 0.56 : 0.38
        ).cgColor
        marqueeFill.backgroundColor = NSColor(
            srgbRed: 0.72,
            green: 0.84,
            blue: 1.0,
            alpha: highlighted ? 0.12 : 0.065
        ).cgColor
        marqueeDash.strokeColor = NSColor.white.withAlphaComponent(highlighted ? 0.90 : 0.58).cgColor
        crosshairLayer.strokeColor = NSColor.white.withAlphaComponent(highlighted ? 0.95 : 0.52).cgColor
        CATransaction.commit()

        if highlighted {
            if marqueeDash.animation(forKey: "shotlite.marchingAnts") == nil {
                let march = CABasicAnimation(keyPath: "lineDashPhase")
                march.fromValue = CGFloat(0.0)
                march.toValue = CGFloat(-12.0) // Exact 2x dash cycle (3.5 + 2.5 = 6.0) for seamless loop
                march.duration = 0.75
                march.repeatCount = .infinity
                marqueeDash.add(march, forKey: "shotlite.marchingAnts")
            }
        } else {
            marqueeDash.removeAnimation(forKey: "shotlite.marchingAnts")
        }
    }

    override func teardown() {
        marqueeDash.removeAnimation(forKey: "shotlite.marchingAnts")
        super.teardown()
    }
}

/// 2. Window Capture Illustration: recessed background window + elevated active window with optical sapphire selection halo.
@MainActor
private final class WindowModeStageView: RecessedIllustrationStage {
    private let backWin = CALayer()
    private let backSep = CALayer()
    private let backDots: [CALayer] = [CALayer(), CALayer(), CALayer()]

    private let frontGroup = CALayer()
    private let frontHalo = CALayer()
    private let frontWin = CALayer()
    private let frontTitleGrad = CAGradientLayer()
    private let frontHeaderSep = CALayer()
    private let frontSidebar = CALayer()
    private let frontDots: [CALayer] = [CALayer(), CALayer(), CALayer()]
    private let frontLines: [CALayer] = [CALayer(), CALayer()]

    override init(cornerRadius: CGFloat = 8) {
        super.init(cornerRadius: cornerRadius)
        guard let root = layer else { return }

        backWin.cornerRadius = 4.5
        backWin.cornerCurve = .continuous
        backWin.backgroundColor = NSColor.white.withAlphaComponent(0.055).cgColor
        backWin.borderWidth = 0.65
        backWin.borderColor = NSColor.white.withAlphaComponent(0.11).cgColor
        backWin.masksToBounds = true
        root.addSublayer(backWin)

        backSep.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
        backWin.addSublayer(backSep)
        for dot in backDots {
            dot.cornerRadius = 1.1
            dot.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
            backWin.addSublayer(dot)
        }

        // Front elevated window + optical macOS selection halo move together as one group
        root.addSublayer(frontGroup)

        frontHalo.cornerRadius = 6.5
        frontHalo.cornerCurve = .continuous
        frontHalo.backgroundColor = StudioPalette.opticalSapphire.withAlphaComponent(0.14).cgColor
        frontHalo.borderWidth = 1.0
        frontHalo.borderColor = StudioPalette.opticalSapphire.withAlphaComponent(0.75).cgColor
        frontHalo.opacity = 0.25
        frontGroup.addSublayer(frontHalo)

        frontWin.cornerRadius = 5
        frontWin.cornerCurve = .continuous
        frontWin.backgroundColor = NSColor(srgbRed: 0.140, green: 0.156, blue: 0.205, alpha: 1.0).cgColor
        frontWin.borderWidth = 1.0
        frontWin.borderColor = NSColor.white.withAlphaComponent(0.55).cgColor
        frontWin.shadowColor = NSColor.black.cgColor
        frontWin.shadowOpacity = 0.68
        frontWin.shadowRadius = 5
        frontWin.shadowOffset = CGSize(width: 0, height: -2)
        frontWin.masksToBounds = false
        frontGroup.addSublayer(frontWin)

        let frontClip = CALayer()
        frontClip.cornerRadius = 4.5
        frontClip.cornerCurve = .continuous
        frontClip.masksToBounds = true
        frontClip.name = "frontClip"
        frontWin.addSublayer(frontClip)

        frontTitleGrad.startPoint = CGPoint(x: 0.5, y: 1.0)
        frontTitleGrad.endPoint = CGPoint(x: 0.5, y: 0.0)
        frontTitleGrad.colors = [
            NSColor.white.withAlphaComponent(0.11).cgColor,
            NSColor.white.withAlphaComponent(0.03).cgColor,
        ]
        frontClip.addSublayer(frontTitleGrad)

        frontHeaderSep.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        frontClip.addSublayer(frontHeaderSep)

        frontSidebar.backgroundColor = NSColor.black.withAlphaComponent(0.20).cgColor
        frontClip.addSublayer(frontSidebar)

        let dotColors: [NSColor] = [
            NSColor(srgbRed: 1.0, green: 0.37, blue: 0.34, alpha: 0.92),
            NSColor(srgbRed: 1.0, green: 0.74, blue: 0.20, alpha: 0.88),
            NSColor(srgbRed: 0.20, green: 0.80, blue: 0.34, alpha: 0.88),
        ]
        for (i, dot) in frontDots.enumerated() {
            dot.cornerRadius = 1.4
            dot.backgroundColor = dotColors[i].cgColor
            frontClip.addSublayer(dot)
        }
        for (i, line) in frontLines.enumerated() {
            line.cornerRadius = 1.2
            line.backgroundColor = NSColor.white.withAlphaComponent(i == 0 ? 0.26 : 0.14).cgColor
            frontClip.addSublayer(line)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutArtwork() {
        let w = bounds.width
        let h = bounds.height
        guard w > 30, h > 24 else { return }

        let bw: CGFloat = 39
        let bh: CGFloat = 25
        let bwRect = CGRect(x: floor(w * 0.5) - 29, y: floor(h * 0.5) - 8, width: bw, height: bh)
        setCenteredGeometry(backWin, rect: bwRect)
        backSep.frame = CGRect(x: 0, y: bh - 7.5, width: bw, height: 0.5)
        for (i, dot) in backDots.enumerated() {
            dot.frame = CGRect(x: 4 + CGFloat(i) * 3.8, y: bh - 5.0, width: 2.2, height: 2.2)
        }

        let fw: CGFloat = 48
        let fh: CGFloat = 30
        let fgRect = CGRect(x: floor(w * 0.5) - 18, y: floor(h * 0.5) - 16, width: fw, height: fh)
        setCenteredGeometry(frontGroup, rect: fgRect)
        let local = CGRect(origin: .zero, size: fgRect.size)
        frontHalo.frame = local.insetBy(dx: -2.2, dy: -2.2)
        frontWin.frame = local

        if let clip = frontWin.sublayers?.first(where: { $0.name == "frontClip" }) {
            clip.frame = local
        }
        frontTitleGrad.frame = CGRect(x: 0, y: fh - 8.5, width: fw, height: 8.5)
        frontHeaderSep.frame = CGRect(x: 0, y: fh - 8.5, width: fw, height: 0.5)
        frontSidebar.frame = CGRect(x: 0, y: 0, width: 12, height: fh - 8.5)
        for (i, dot) in frontDots.enumerated() {
            dot.frame = CGRect(x: 4.5 + CGFloat(i) * 4.4, y: fh - 5.7, width: 2.8, height: 2.8)
        }
        frontLines[0].frame = CGRect(x: 16, y: 12, width: 24, height: 3)
        frontLines[1].frame = CGRect(x: 16, y: 6.5, width: 16, height: 3)
    }

    override func setHighlighted(_ highlighted: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.20)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        if highlighted {
            var ft = CATransform3DMakeTranslation(0.5, 2.5, 0)
            ft = CATransform3DScale(ft, 1.045, 1.045, 1.0)
            frontGroup.transform = ft
            var bt = CATransform3DMakeTranslation(-2.5, -1.2, 0)
            bt = CATransform3DScale(bt, 0.95, 0.95, 1.0)
            backWin.transform = bt
            backWin.opacity = 0.45
            frontHalo.opacity = 1.0
            frontWin.borderColor = NSColor.white.withAlphaComponent(0.92).cgColor
            frontWin.shadowRadius = 8.5
            frontWin.shadowOffset = CGSize(width: 0, height: -4)
        } else {
            frontGroup.transform = CATransform3DIdentity
            backWin.transform = CATransform3DIdentity
            backWin.opacity = 1.0
            frontHalo.opacity = 0.25
            frontWin.borderColor = NSColor.white.withAlphaComponent(0.55).cgColor
            frontWin.shadowRadius = 5
            frontWin.shadowOffset = CGSize(width: 0, height: -2)
        }
        CATransaction.commit()
    }
}

/// 3. Full Screen Capture Illustration: Studio Display with midnight wallpaper, micro menu bar/dock & glass glint sweep.
@MainActor
private final class FullScreenModeStageView: RecessedIllustrationStage {
    private let screenFrame = CALayer()
    private let wallpaperGrad = CAGradientLayer()
    private let menuBarStrip = CALayer()
    private let dockPill = CALayer()
    private let dockDots: [CALayer] = (0..<4).map { _ in CALayer() }
    private let glintSweep = CAGradientLayer()
    private let standStem = CAGradientLayer()
    private let standBase = CAGradientLayer()
    private let brackets = CAShapeLayer()

    override init(cornerRadius: CGFloat = 8) {
        super.init(cornerRadius: cornerRadius)
        guard let root = layer else { return }

        screenFrame.cornerRadius = 4.2
        screenFrame.cornerCurve = .continuous
        screenFrame.backgroundColor = NSColor(srgbRed: 0.09, green: 0.11, blue: 0.17, alpha: 1.0).cgColor
        screenFrame.borderWidth = 0.9
        screenFrame.borderColor = NSColor.white.withAlphaComponent(0.30).cgColor
        screenFrame.masksToBounds = true
        root.addSublayer(screenFrame)

        // Deep Studio Display sapphire-twilight desktop wallpaper
        wallpaperGrad.startPoint = CGPoint(x: 0.1, y: 1.0)
        wallpaperGrad.endPoint = CGPoint(x: 0.9, y: 0.0)
        wallpaperGrad.colors = [
            NSColor(srgbRed: 0.175, green: 0.245, blue: 0.435, alpha: 1.0).cgColor,
            NSColor(srgbRed: 0.105, green: 0.135, blue: 0.245, alpha: 1.0).cgColor,
            NSColor(srgbRed: 0.068, green: 0.080, blue: 0.132, alpha: 1.0).cgColor,
        ]
        wallpaperGrad.locations = [0.0, 0.52, 1.0]
        screenFrame.addSublayer(wallpaperGrad)

        // Micro macOS menu bar & dock inside display
        menuBarStrip.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
        screenFrame.addSublayer(menuBarStrip)

        dockPill.cornerRadius = 1.6
        dockPill.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
        screenFrame.addSublayer(dockPill)
        for dot in dockDots {
            dot.cornerRadius = 0.9
            dot.backgroundColor = NSColor.white.withAlphaComponent(0.70).cgColor
            dockPill.addSublayer(dot)
        }

        // Specular diagonal glass sweep (slides cleanly across screen on hover)
        glintSweep.startPoint = CGPoint(x: 0.0, y: 0.5)
        glintSweep.endPoint = CGPoint(x: 1.0, y: 0.5)
        glintSweep.colors = [
            NSColor.clear.cgColor,
            NSColor.white.withAlphaComponent(0.28).cgColor,
            NSColor.clear.cgColor,
        ]
        glintSweep.locations = [0.0, 0.5, 1.0]
        glintSweep.opacity = 0.0
        screenFrame.addSublayer(glintSweep)

        // Anodized aluminum display stand
        standStem.startPoint = CGPoint(x: 0.5, y: 1.0)
        standStem.endPoint = CGPoint(x: 0.5, y: 0.0)
        standStem.colors = [
            NSColor.white.withAlphaComponent(0.18).cgColor,
            NSColor.white.withAlphaComponent(0.36).cgColor,
        ]
        root.addSublayer(standStem)

        standBase.cornerRadius = 1
        standBase.startPoint = CGPoint(x: 0.0, y: 0.5)
        standBase.endPoint = CGPoint(x: 1.0, y: 0.5)
        standBase.colors = [
            NSColor.white.withAlphaComponent(0.18).cgColor,
            NSColor.white.withAlphaComponent(0.45).cgColor,
            NSColor.white.withAlphaComponent(0.18).cgColor,
        ]
        root.addSublayer(standBase)

        brackets.fillColor = nil
        brackets.strokeColor = NSColor.white.withAlphaComponent(0.90).cgColor
        brackets.lineWidth = 1.45
        brackets.lineCap = .round
        brackets.lineJoin = .round
        root.addSublayer(brackets)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutArtwork() {
        let w = bounds.width
        let h = bounds.height
        guard w > 30, h > 24 else { return }

        let sw: CGFloat = 50
        let sh: CGFloat = 31
        let sx = floor((w - sw) * 0.5)
        let sy = floor((h - sh) * 0.5) + 3
        screenFrame.frame = CGRect(x: sx, y: sy, width: sw, height: sh)
        wallpaperGrad.frame = CGRect(origin: .zero, size: CGSize(width: sw, height: sh))
        menuBarStrip.frame = CGRect(x: 0, y: sh - 3.2, width: sw, height: 3.2)

        let dw: CGFloat = 20
        dockPill.frame = CGRect(x: floor((sw - dw) * 0.5), y: 2.2, width: dw, height: 3.4)
        for (i, dot) in dockDots.enumerated() {
            dot.frame = CGRect(x: 2.4 + CGFloat(i) * 4.4, y: 0.8, width: 1.8, height: 1.8)
        }

        // Angled specular glass beam parked off the left edge
        setCenteredGeometry(glintSweep, rect: CGRect(x: -24, y: -10, width: 22, height: sh + 20))
        glintSweep.transform = CATransform3DMakeRotation(-.pi / 10.0, 0, 0, 1)

        standStem.frame = CGRect(x: floor(w * 0.5) - 3, y: sy - 4, width: 6, height: 4)
        standBase.frame = CGRect(x: floor(w * 0.5) - 10.5, y: sy - 5.5, width: 21, height: 2)

        let pad: CGFloat = 3.5
        let bRect = CGRect(x: sx - pad, y: sy - pad, width: sw + pad * 2, height: sh + pad * 2)
        let arm: CGFloat = 6.2
        let p = CGMutablePath()
        p.move(to: CGPoint(x: bRect.minX, y: bRect.minY + arm)); p.addLine(to: CGPoint(x: bRect.minX, y: bRect.minY)); p.addLine(to: CGPoint(x: bRect.minX + arm, y: bRect.minY))
        p.move(to: CGPoint(x: bRect.maxX - arm, y: bRect.minY)); p.addLine(to: CGPoint(x: bRect.maxX, y: bRect.minY)); p.addLine(to: CGPoint(x: bRect.maxX, y: bRect.minY + arm))
        p.move(to: CGPoint(x: bRect.minX, y: bRect.maxY - arm)); p.addLine(to: CGPoint(x: bRect.minX, y: bRect.maxY)); p.addLine(to: CGPoint(x: bRect.minX + arm, y: bRect.maxY))
        p.move(to: CGPoint(x: bRect.maxX - arm, y: bRect.maxY)); p.addLine(to: CGPoint(x: bRect.maxX, y: bRect.maxY)); p.addLine(to: CGPoint(x: bRect.maxX, y: bRect.maxY - arm))
        setCenteredGeometry(brackets, rect: bounds)
        brackets.path = p
    }

    override func setHighlighted(_ highlighted: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.20)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        brackets.transform = highlighted
            ? CATransform3DMakeScale(1.068, 1.068, 1.0)
            : CATransform3DIdentity
        brackets.strokeColor = NSColor.white.withAlphaComponent(highlighted ? 1.0 : 0.90).cgColor
        screenFrame.borderColor = NSColor.white.withAlphaComponent(highlighted ? 0.68 : 0.30).cgColor
        CATransaction.commit()

        if highlighted {
            glintSweep.removeAnimation(forKey: "shotlite.glint")
            let sweep = CAAnimationGroup()
            let move = CABasicAnimation(keyPath: "position.x")
            move.fromValue = CGFloat(-14)
            move.toValue = screenFrame.bounds.width + 20
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [Float(0.0), Float(1.0), Float(0.85), Float(0.0)]
            fade.keyTimes = [0.0, 0.25, 0.72, 1.0]
            sweep.animations = [move, fade]
            sweep.duration = 0.44
            sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            glintSweep.add(sweep, forKey: "shotlite.glint")
        } else {
            glintSweep.removeAnimation(forKey: "shotlite.glint")
        }
    }

    override func teardown() {
        glintSweep.removeAnimation(forKey: "shotlite.glint")
        super.teardown()
    }
}

/// 4. Delayed Timer Illustration: precision anodized chronometer bezel, 12 radial ticks, smooth rotating sweep & 3s readout.
@MainActor
private final class TimerModeStageView: RecessedIllustrationStage {
    private let bezelRing = CAShapeLayer()
    private let dialFace = CAShapeLayer()
    private let minorTicksLayer = CAShapeLayer()
    private let cardinalTicksLayer = CAShapeLayer()
    private let sweepGroup = CALayer()
    private let arcLayer = CAShapeLayer()
    private let tipHalo = CAShapeLayer()
    private let tipDot = CAShapeLayer()
    private let centerLabel = NSTextField(labelWithString: "3s")

    override init(cornerRadius: CGFloat = 8) {
        super.init(cornerRadius: cornerRadius)
        guard let root = layer else { return }

        // Brushed outer chronometer bezel ring
        bezelRing.fillColor = nil
        bezelRing.strokeColor = NSColor.white.withAlphaComponent(0.16).cgColor
        bezelRing.lineWidth = 0.85
        root.addSublayer(bezelRing)

        // Recessed inner dial well
        dialFace.fillColor = NSColor.black.withAlphaComponent(0.32).cgColor
        dialFace.strokeColor = NSColor.white.withAlphaComponent(0.06).cgColor
        dialFace.lineWidth = 0.5
        root.addSublayer(dialFace)

        minorTicksLayer.fillColor = nil
        minorTicksLayer.strokeColor = NSColor.white.withAlphaComponent(0.20).cgColor
        minorTicksLayer.lineWidth = 0.9
        minorTicksLayer.lineCap = .round
        root.addSublayer(minorTicksLayer)

        cardinalTicksLayer.fillColor = nil
        cardinalTicksLayer.strokeColor = NSColor.white.withAlphaComponent(0.46).cgColor
        cardinalTicksLayer.lineWidth = 1.15
        cardinalTicksLayer.lineCap = .round
        root.addSublayer(cardinalTicksLayer)

        root.addSublayer(sweepGroup)

        arcLayer.fillColor = nil
        arcLayer.strokeColor = NSColor.white.withAlphaComponent(0.88).cgColor
        arcLayer.lineWidth = 1.75
        arcLayer.lineCap = .round
        sweepGroup.addSublayer(arcLayer)

        tipHalo.fillColor = StudioPalette.shutterVermilion.withAlphaComponent(0.30).cgColor
        sweepGroup.addSublayer(tipHalo)

        tipDot.fillColor = StudioPalette.shutterVermilion.cgColor
        tipDot.strokeColor = NSColor.white.withAlphaComponent(0.85).cgColor
        tipDot.lineWidth = 0.6
        sweepGroup.addSublayer(tipDot)

        centerLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
        centerLabel.textColor = StudioPalette.textPrimary
        centerLabel.alignment = .center
        centerLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(centerLabel)

        NSLayoutConstraint.activate([
            centerLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            centerLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutArtwork() {
        let cx = bounds.midX
        let cy = bounds.midY

        let bezelR: CGFloat = 20.5
        bezelRing.frame = bounds
        bezelRing.path = CGPath(
            ellipseIn: CGRect(x: cx - bezelR, y: cy - bezelR, width: bezelR * 2, height: bezelR * 2),
            transform: nil
        )

        let faceR: CGFloat = 15.5
        dialFace.frame = bounds
        dialFace.path = CGPath(
            ellipseIn: CGRect(x: cx - faceR, y: cy - faceR, width: faceR * 2, height: faceR * 2),
            transform: nil
        )

        let outerR: CGFloat = 19.2
        let minorInnerR: CGFloat = 17.2
        let cardinalInnerR: CGFloat = 16.0
        let minorPath = CGMutablePath()
        let cardinalPath = CGMutablePath()
        for i in 0..<12 {
            let a = CGFloat(i) * (.pi / 6.0)
            if i % 3 == 0 {
                cardinalPath.move(to: CGPoint(x: cx + cos(a) * cardinalInnerR, y: cy + sin(a) * cardinalInnerR))
                cardinalPath.addLine(to: CGPoint(x: cx + cos(a) * outerR, y: cy + sin(a) * outerR))
            } else {
                minorPath.move(to: CGPoint(x: cx + cos(a) * minorInnerR, y: cy + sin(a) * minorInnerR))
                minorPath.addLine(to: CGPoint(x: cx + cos(a) * outerR, y: cy + sin(a) * outerR))
            }
        }
        minorTicksLayer.frame = bounds
        minorTicksLayer.path = minorPath
        cardinalTicksLayer.frame = bounds
        cardinalTicksLayer.path = cardinalPath

        let dialSize: CGFloat = 34
        setCenteredGeometry(
            sweepGroup,
            rect: CGRect(x: cx - dialSize * 0.5, y: cy - dialSize * 0.5, width: dialSize, height: dialSize)
        )
        let localC = CGPoint(x: dialSize * 0.5, y: dialSize * 0.5)
        let arcR: CGFloat = 13.0
        let tipAngle: CGFloat = -.pi * 0.82
        let ap = CGMutablePath()
        // AppKit non-flipped Y-up: 12 o'clock is +pi/2, clockwise progresses toward 0 -> -pi/2 -> -pi
        ap.addArc(center: localC, radius: arcR, startAngle: .pi * 0.5, endAngle: tipAngle, clockwise: true)
        arcLayer.frame = CGRect(origin: .zero, size: CGSize(width: dialSize, height: dialSize))
        arcLayer.path = ap

        let tx = localC.x + cos(tipAngle) * arcR
        let ty = localC.y + sin(tipAngle) * arcR
        tipHalo.frame = arcLayer.frame
        tipHalo.path = CGPath(ellipseIn: CGRect(x: tx - 3.6, y: ty - 3.6, width: 7.2, height: 7.2), transform: nil)
        tipDot.frame = arcLayer.frame
        tipDot.path = CGPath(ellipseIn: CGRect(x: tx - 2.1, y: ty - 2.1, width: 4.2, height: 4.2), transform: nil)
    }

    override func setHighlighted(_ highlighted: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.28)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        sweepGroup.transform = highlighted
            ? CATransform3DMakeRotation(-.pi * 0.28, 0, 0, 1)
            : CATransform3DIdentity
        bezelRing.strokeColor = NSColor.white.withAlphaComponent(highlighted ? 0.42 : 0.16).cgColor
        cardinalTicksLayer.strokeColor = NSColor.white.withAlphaComponent(highlighted ? 0.78 : 0.46).cgColor
        arcLayer.strokeColor = NSColor.white.withAlphaComponent(highlighted ? 1.0 : 0.88).cgColor
        CATransaction.commit()
    }
}

/// 5. OCR Utility Illustration: framed micro-document word blocks + optical blue-ice laser scanner sweep.
@MainActor
private final class OCRGlyphStageView: RecessedIllustrationStage {
    private let frameBrackets = CAShapeLayer()
    private let bars: [CALayer] = (0..<5).map { _ in CALayer() }
    private let scanGroup = CALayer()
    private let scanBeam = CALayer()
    private let scanTrail = CAGradientLayer()

    override init(cornerRadius: CGFloat = 8.5) {
        super.init(cornerRadius: cornerRadius)
        guard let root = layer else { return }

        frameBrackets.fillColor = nil
        frameBrackets.strokeColor = NSColor.white.withAlphaComponent(0.36).cgColor
        frameBrackets.lineWidth = 1.25
        frameBrackets.lineCap = .round
        frameBrackets.lineJoin = .round
        root.addSublayer(frameBrackets)

        for (i, bar) in bars.enumerated() {
            bar.cornerRadius = 1.15
            bar.backgroundColor = NSColor.white.withAlphaComponent((i == 2 || i == 3) ? 0.44 : 0.25).cgColor
            root.addSublayer(bar)
        }

        root.addSublayer(scanGroup)

        scanTrail.startPoint = CGPoint(x: 0.5, y: 1.0)
        scanTrail.endPoint = CGPoint(x: 0.5, y: 0.0)
        scanTrail.colors = [
            StudioPalette.opticalSapphire.withAlphaComponent(0.36).cgColor,
            StudioPalette.opticalSapphire.withAlphaComponent(0.08).cgColor,
            NSColor.clear.cgColor,
        ]
        scanTrail.locations = [0.0, 0.5, 1.0]
        scanGroup.addSublayer(scanTrail)

        scanBeam.cornerRadius = 0.75
        scanBeam.backgroundColor = NSColor(srgbRed: 0.88, green: 0.94, blue: 1.0, alpha: 0.98).cgColor
        scanBeam.shadowColor = StudioPalette.opticalSapphire.cgColor
        scanBeam.shadowOpacity = 0.85
        scanBeam.shadowRadius = 2.5
        scanBeam.shadowOffset = .zero
        scanGroup.addSublayer(scanBeam)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 38),
            heightAnchor.constraint(equalToConstant: 38),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutArtwork() {
        let w = bounds.width
        let h = bounds.height
        let m: CGFloat = 6.0
        let arm: CGFloat = 4.2
        let bp = CGMutablePath()
        bp.move(to: CGPoint(x: m, y: m + arm)); bp.addLine(to: CGPoint(x: m, y: m)); bp.addLine(to: CGPoint(x: m + arm, y: m))
        bp.move(to: CGPoint(x: w - m - arm, y: m)); bp.addLine(to: CGPoint(x: w - m, y: m)); bp.addLine(to: CGPoint(x: w - m, y: m + arm))
        bp.move(to: CGPoint(x: m, y: h - m - arm)); bp.addLine(to: CGPoint(x: m, y: h - m)); bp.addLine(to: CGPoint(x: m + arm, y: h - m))
        bp.move(to: CGPoint(x: w - m - arm, y: h - m)); bp.addLine(to: CGPoint(x: w - m, y: h - m)); bp.addLine(to: CGPoint(x: w - m, y: h - m - arm))
        frameBrackets.frame = bounds
        frameBrackets.path = bp

        // Segmented document word bars (3 lines, natural word rhythm)
        // Top row (y=25.5)
        bars[0].frame = CGRect(x: 9.5, y: 25.0, width: 10.0, height: 2.3)
        bars[1].frame = CGRect(x: 21.5, y: 25.0, width: 7.0, height: 2.3)
        // Middle row (y=18.5)
        bars[2].frame = CGRect(x: 9.5, y: 18.2, width: 6.5, height: 2.3)
        bars[3].frame = CGRect(x: 18.0, y: 18.2, width: 10.5, height: 2.3)
        // Bottom row (y=11.5)
        bars[4].frame = CGRect(x: 9.5, y: 11.4, width: 14.0, height: 2.3)

        setCenteredGeometry(scanGroup, rect: bounds)
        scanBeam.frame = CGRect(x: 6.5, y: 22.0, width: w - 13.0, height: 1.35)
        scanTrail.frame = CGRect(x: 6.5, y: 12.0, width: w - 13.0, height: 10.0)
    }

    override func setHighlighted(_ highlighted: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        frameBrackets.strokeColor = NSColor.white.withAlphaComponent(highlighted ? 0.85 : 0.36).cgColor
        for (i, bar) in bars.enumerated() {
            bar.backgroundColor = NSColor.white.withAlphaComponent(
                highlighted ? ((i == 2 || i == 3) ? 0.72 : 0.46) : ((i == 2 || i == 3) ? 0.44 : 0.25)
            ).cgColor
        }
        CATransaction.commit()

        if highlighted {
            if scanGroup.animation(forKey: "shotlite.ocrScan") == nil {
                let scan = CABasicAnimation(keyPath: "transform.translation.y")
                scan.fromValue = CGFloat(4.5)
                scan.toValue = CGFloat(-12.5)
                scan.duration = 0.95
                scan.autoreverses = true
                scan.repeatCount = .infinity
                scan.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                scanGroup.add(scan, forKey: "shotlite.ocrScan")
            }
        } else {
            scanGroup.removeAnimation(forKey: "shotlite.ocrScan")
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.18)
            scanGroup.transform = CATransform3DIdentity
            CATransaction.commit()
        }
    }

    override func teardown() {
        scanGroup.removeAnimation(forKey: "shotlite.ocrScan")
        super.teardown()
    }
}

/// 6. Eyedropper Utility Illustration: 26×26 optical loupe with crisp 5×5 pixel mosaic & true optical magnification on hover.
@MainActor
private final class EyedropperGlyphStageView: RecessedIllustrationStage {
    private let lensMaskContainer = CALayer()
    private let mosaicGroup = CALayer()
    private let pixelLayers: [CALayer] = (0..<25).map { _ in CALayer() }
    private let subpixelGrid = CAShapeLayer()
    private let centerReticle = CALayer()
    private let glassCurvatureGlint = CAGradientLayer()
    private let lensOuterRing = CAShapeLayer()
    private let lensRing = CAShapeLayer()

    override init(cornerRadius: CGFloat = 8.5) {
        super.init(cornerRadius: cornerRadius)
        guard let root = layer else { return }

        lensMaskContainer.cornerRadius = 13
        lensMaskContainer.masksToBounds = true
        root.addSublayer(lensMaskContainer)

        lensMaskContainer.addSublayer(mosaicGroup)

        // Curated 5×5 optical swatch matrix (deep twilight indigo/sapphire/slate gradient + center vermilion focus)
        let swatchColors: [NSColor] = [
            NSColor(srgbRed: 0.13, green: 0.16, blue: 0.25, alpha: 1.0),
            NSColor(srgbRed: 0.17, green: 0.22, blue: 0.35, alpha: 1.0),
            NSColor(srgbRed: 0.22, green: 0.29, blue: 0.46, alpha: 1.0),
            NSColor(srgbRed: 0.18, green: 0.23, blue: 0.37, alpha: 1.0),
            NSColor(srgbRed: 0.12, green: 0.15, blue: 0.23, alpha: 1.0),

            NSColor(srgbRed: 0.17, green: 0.21, blue: 0.33, alpha: 1.0),
            NSColor(srgbRed: 0.25, green: 0.34, blue: 0.54, alpha: 1.0),
            NSColor(srgbRed: 0.34, green: 0.47, blue: 0.72, alpha: 1.0),
            NSColor(srgbRed: 0.26, green: 0.34, blue: 0.53, alpha: 1.0),
            NSColor(srgbRed: 0.15, green: 0.19, blue: 0.29, alpha: 1.0),

            NSColor(srgbRed: 0.20, green: 0.26, blue: 0.40, alpha: 1.0),
            NSColor(srgbRed: 0.35, green: 0.45, blue: 0.68, alpha: 1.0),
            StudioPalette.shutterVermilion,
            NSColor(srgbRed: 0.31, green: 0.40, blue: 0.62, alpha: 1.0),
            NSColor(srgbRed: 0.16, green: 0.20, blue: 0.31, alpha: 1.0),

            NSColor(srgbRed: 0.15, green: 0.19, blue: 0.30, alpha: 1.0),
            NSColor(srgbRed: 0.24, green: 0.31, blue: 0.49, alpha: 1.0),
            NSColor(srgbRed: 0.30, green: 0.39, blue: 0.60, alpha: 1.0),
            NSColor(srgbRed: 0.22, green: 0.28, blue: 0.43, alpha: 1.0),
            NSColor(srgbRed: 0.13, green: 0.16, blue: 0.25, alpha: 1.0),

            NSColor(srgbRed: 0.11, green: 0.14, blue: 0.21, alpha: 1.0),
            NSColor(srgbRed: 0.15, green: 0.19, blue: 0.30, alpha: 1.0),
            NSColor(srgbRed: 0.19, green: 0.24, blue: 0.37, alpha: 1.0),
            NSColor(srgbRed: 0.14, green: 0.18, blue: 0.28, alpha: 1.0),
            NSColor(srgbRed: 0.10, green: 0.12, blue: 0.19, alpha: 1.0),
        ]
        for (i, px) in pixelLayers.enumerated() {
            px.backgroundColor = swatchColors[i].cgColor
            mosaicGroup.addSublayer(px)
        }

        subpixelGrid.fillColor = nil
        subpixelGrid.strokeColor = NSColor.black.withAlphaComponent(0.32).cgColor
        subpixelGrid.lineWidth = 0.5
        mosaicGroup.addSublayer(subpixelGrid)

        centerReticle.borderWidth = 1.2
        centerReticle.borderColor = NSColor.white.withAlphaComponent(0.96).cgColor
        centerReticle.cornerRadius = 0.8
        mosaicGroup.addSublayer(centerReticle)

        // Subtle curved glass highlight on upper-left quadrant of lens
        glassCurvatureGlint.startPoint = CGPoint(x: 0.0, y: 1.0)
        glassCurvatureGlint.endPoint = CGPoint(x: 0.8, y: 0.2)
        glassCurvatureGlint.colors = [
            NSColor.white.withAlphaComponent(0.22).cgColor,
            NSColor.white.withAlphaComponent(0.04).cgColor,
            NSColor.clear.cgColor,
        ]
        glassCurvatureGlint.locations = [0.0, 0.38, 1.0]
        lensMaskContainer.addSublayer(glassCurvatureGlint)

        // Machined double-ring metallic lens bezel
        lensOuterRing.fillColor = nil
        lensOuterRing.strokeColor = NSColor.black.withAlphaComponent(0.55).cgColor
        lensOuterRing.lineWidth = 1.5
        root.addSublayer(lensOuterRing)

        lensRing.fillColor = nil
        lensRing.strokeColor = NSColor.white.withAlphaComponent(0.55).cgColor
        lensRing.lineWidth = 1.15
        root.addSublayer(lensRing)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 38),
            heightAnchor.constraint(equalToConstant: 38),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutArtwork() {
        let lensRect = CGRect(x: 6, y: 6, width: 26, height: 26)
        lensMaskContainer.frame = lensRect
        let local = CGRect(origin: .zero, size: lensRect.size)
        setCenteredGeometry(mosaicGroup, rect: local)
        glassCurvatureGlint.frame = local

        let cell: CGFloat = 26.0 / 5.0
        for row in 0..<5 {
            for col in 0..<5 {
                let idx = row * 5 + col
                pixelLayers[idx].frame = CGRect(
                    x: CGFloat(col) * cell,
                    y: CGFloat(row) * cell,
                    width: cell + 0.15,
                    height: cell + 0.15
                )
            }
        }

        let gp = CGMutablePath()
        for i in 1..<5 {
            let offset = CGFloat(i) * cell
            gp.move(to: CGPoint(x: offset, y: 0)); gp.addLine(to: CGPoint(x: offset, y: 26))
            gp.move(to: CGPoint(x: 0, y: offset)); gp.addLine(to: CGPoint(x: 26, y: offset))
        }
        subpixelGrid.frame = local
        subpixelGrid.path = gp

        centerReticle.frame = CGRect(x: cell * 2, y: cell * 2, width: cell, height: cell)
        lensOuterRing.frame = bounds
        lensOuterRing.path = CGPath(ellipseIn: lensRect.insetBy(dx: -0.75, dy: -0.75), transform: nil)
        lensRing.frame = bounds
        lensRing.path = CGPath(ellipseIn: lensRect.insetBy(dx: 0.25, dy: 0.25), transform: nil)
    }

    override func setHighlighted(_ highlighted: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.22)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        // True optical zoom: outer circular aperture stays fixed while inner pixel mosaic magnifies cleanly
        mosaicGroup.transform = highlighted
            ? CATransform3DMakeScale(1.24, 1.24, 1.0)
            : CATransform3DIdentity
        lensRing.strokeColor = NSColor.white.withAlphaComponent(highlighted ? 0.95 : 0.55).cgColor
        CATransaction.commit()
    }
}

// MARK: - Hero Featured Capture Card ("Alan Yakala")

@MainActor
private final class HeroCaptureCard: StudioInteractiveCard {
    private let stageView = AreaCaptureStageView(cornerRadius: 9)

    init(
        title: String,
        subtitle: String,
        keycapTokens: [String],
        onClick: @escaping () -> Void
    ) {
        super.init(cornerRadius: 13, isHero: true, onClick: onClick)

        // Left column: Eyebrow + Title + Subtitle + Machined Keycaps
        let eyebrowRow = NSStackView()
        eyebrowRow.orientation = .horizontal
        eyebrowRow.alignment = .centerY
        eyebrowRow.spacing = 5
        eyebrowRow.translatesAutoresizingMaskIntoConstraints = false

        let liveDot = NSView()
        liveDot.wantsLayer = true
        liveDot.layer?.cornerRadius = 2.5
        liveDot.layer?.backgroundColor = StudioPalette.shutterVermilion.cgColor
        liveDot.translatesAutoresizingMaskIntoConstraints = false

        let eyebrow = NSTextField(labelWithString: "")
        eyebrow.attributedStringValue = NSAttributedString(
            string: L10n.text(en: "QUICK CAPTURE", tr: "HIZLI YAKALA"),
            attributes: [
                .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
                .foregroundColor: StudioPalette.textTertiary,
                .kern: 0.9,
            ]
        )
        eyebrow.translatesAutoresizingMaskIntoConstraints = false
        eyebrowRow.addArrangedSubview(liveDot)
        eyebrowRow.addArrangedSubview(eyebrow)

        let titleLabel = NSTextField(labelWithString: "")
        titleLabel.attributedStringValue = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 16.5, weight: .semibold),
                .foregroundColor: StudioPalette.textPrimary,
                .kern: -0.25,
            ]
        )
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let subLabel = NSTextField(labelWithString: subtitle)
        subLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        subLabel.textColor = StudioPalette.textSecondary
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        let keycaps = KeycapClusterView(tokens: keycapTokens)

        addSubview(eyebrowRow)
        addSubview(titleLabel)
        addSubview(subLabel)
        addSubview(keycaps)
        addSubview(stageView)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 106),

            liveDot.widthAnchor.constraint(equalToConstant: 5),
            liveDot.heightAnchor.constraint(equalToConstant: 5),

            eyebrowRow.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            eyebrowRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),

            titleLabel.topAnchor.constraint(equalTo: eyebrowRow.bottomAnchor, constant: 4),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: stageView.leadingAnchor, constant: -10),

            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            subLabel.trailingAnchor.constraint(lessThanOrEqualTo: stageView.leadingAnchor, constant: -10),

            keycaps.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            keycaps.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),

            stageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            stageView.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            stageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11),
            stageView.widthAnchor.constraint(equalToConstant: 142),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func onHoverChanged(_ hovered: Bool) {
        stageView.setHighlighted(hovered)
    }

    override func teardown() {
        stageView.teardown()
        super.teardown()
    }
}

// MARK: - Sculpted Visual Mode Tile (Pencere · Tam Ekran · Zamanla)

@MainActor
private final class VisualModeTileCard: StudioInteractiveCard {
    private let stage: RecessedIllustrationStage

    init(
        title: String,
        meta: String,
        stage: RecessedIllustrationStage,
        onClick: @escaping () -> Void
    ) {
        self.stage = stage
        super.init(cornerRadius: 12, isHero: false, onClick: onClick)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = StudioPalette.textPrimary
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let metaLabel = NSTextField(labelWithString: meta)
        metaLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        metaLabel.textColor = StudioPalette.textTertiary
        metaLabel.alignment = .center
        metaLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stage)
        addSubview(titleLabel)
        addSubview(metaLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 102),

            stage.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            stage.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stage.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stage.heightAnchor.constraint(equalToConstant: 50),

            titleLabel.topAnchor.constraint(equalTo: stage.bottomAnchor, constant: 7),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),

            metaLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1.5),
            metaLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            metaLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func onHoverChanged(_ hovered: Bool) {
        stage.setHighlighted(hovered)
    }

    override func teardown() {
        stage.teardown()
        super.teardown()
    }
}

// MARK: - Split Precision Utility Tile (OCR · Renk Seçici)

@MainActor
private final class UtilityTileCard: StudioInteractiveCard {
    private let stage: RecessedIllustrationStage

    init(
        title: String,
        meta: String,
        stage: RecessedIllustrationStage,
        onClick: @escaping () -> Void
    ) {
        self.stage = stage
        super.init(cornerRadius: 11.5, isHero: false, onClick: onClick)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = StudioPalette.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let metaLabel = NSTextField(labelWithString: meta)
        metaLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        metaLabel.textColor = StudioPalette.textSecondary
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel, metaLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stage)
        addSubview(textStack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 58),

            stage.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stage.centerYAnchor.constraint(equalTo: centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: stage.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func onHoverChanged(_ hovered: Bool) {
        stage.setHighlighted(hovered)
    }

    override func teardown() {
        stage.teardown()
        super.teardown()
    }
}

// MARK: - Command Action Row (Settings Shortcuts & Optional Active Pins Row)

@MainActor
private final class CommandActionRow: NSView {
    private var onClick: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingDown = false

    private let iconWell = NSView()
    private let iconView = NSImageView()
    private let titleLabel: NSTextField
    private var chevronView: NSImageView?

    init(
        title: String,
        subtitle: String? = nil,
        symbol: String,
        showChevron: Bool = false,
        height: CGFloat = 44,
        onClick: @escaping () -> Void
    ) {
        self.onClick = onClick
        self.titleLabel = NSTextField(labelWithString: title)
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        iconWell.wantsLayer = true
        iconWell.layer?.cornerRadius = 7.5
        iconWell.layer?.cornerCurve = .continuous
        iconWell.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        iconWell.layer?.borderWidth = 0.75
        iconWell.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        iconWell.translatesAutoresizingMaskIntoConstraints = false

        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }
        iconView.contentTintColor = StudioPalette.textPrimary
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWell.addSubview(iconView)

        titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        titleLabel.textColor = StudioPalette.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1.5
        textStack.translatesAutoresizingMaskIntoConstraints = false

        if let subtitle, !subtitle.isEmpty {
            let sub = NSTextField(labelWithString: subtitle)
            sub.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            sub.textColor = StudioPalette.textSecondary
            sub.lineBreakMode = .byTruncatingTail
            sub.translatesAutoresizingMaskIntoConstraints = false
            textStack.addArrangedSubview(sub)
        }

        addSubview(iconWell)
        addSubview(textStack)

        var constraints: [NSLayoutConstraint] = [
            heightAnchor.constraint(equalToConstant: height),

            iconWell.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            iconWell.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWell.widthAnchor.constraint(equalToConstant: 26),
            iconWell.heightAnchor.constraint(equalToConstant: 26),

            iconView.centerXAnchor.constraint(equalTo: iconWell.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWell.centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: iconWell.trailingAnchor, constant: 10),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ]

        if showChevron {
            let chev = NSImageView()
            if let sym = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
                chev.image = sym.withSymbolConfiguration(cfg)
            }
            chev.contentTintColor = StudioPalette.textTertiary
            chev.translatesAutoresizingMaskIntoConstraints = false
            addSubview(chev)
            self.chevronView = chev

            constraints.append(contentsOf: [
                chev.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
                chev.centerYAnchor.constraint(equalTo: centerYAnchor),
                textStack.trailingAnchor.constraint(lessThanOrEqualTo: chev.leadingAnchor, constant: -8),
            ])
        } else {
            constraints.append(textStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12))
        }

        NSLayoutConstraint.activate(constraints)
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
        updateState(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if !trackingDown { isPressed = false }
        updateState(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        trackingDown = true
        isPressed = true
        updateState(animated: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard trackingDown else { return }
        trackingDown = false
        let pt = convert(event.locationInWindow, from: nil)
        let shouldFire = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        isPressed = false
        isHovered = bounds.contains(pt)
        updateState(animated: true)
        if shouldFire { onClick?() }
    }

    private func updateState(animated: Bool) {
        let bg: CGColor = isPressed
            ? NSColor.white.withAlphaComponent(0.03).cgColor
            : (isHovered ? NSColor.white.withAlphaComponent(0.065).cgColor : NSColor.clear.cgColor)
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.11 : 0.0)
        layer?.backgroundColor = bg
        CATransaction.commit()
        chevronView?.contentTintColor = isHovered ? StudioPalette.textPrimary : StudioPalette.textTertiary
    }

    func teardown() {
        onClick = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Precision Toggle Switch & Settings Row

@MainActor
private final class StudioToggleSwitch: NSView {
    private let trackLayer = CALayer()
    private let knobLayer = CALayer()

    var isOn: Bool {
        didSet { updateVisuals(animated: true) }
    }

    init(isOn: Bool) {
        self.isOn = isOn
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        trackLayer.cornerRadius = 10
        trackLayer.borderWidth = 0.75
        layer?.addSublayer(trackLayer)

        knobLayer.cornerRadius = 8
        knobLayer.backgroundColor = NSColor.white.cgColor
        knobLayer.shadowColor = NSColor.black.cgColor
        knobLayer.shadowOpacity = 0.40
        knobLayer.shadowRadius = 2.5
        knobLayer.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(knobLayer)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 36),
            heightAnchor.constraint(equalToConstant: 20),
        ])
        updateVisuals(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.frame = bounds
        CATransaction.commit()
        updateVisuals(animated: false)
    }

    private func updateVisuals(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated {
            CATransaction.setAnimationDuration(0.16)
            CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        }
        trackLayer.backgroundColor = isOn
            ? StudioPalette.toggleOnTrack.cgColor
            : StudioPalette.toggleOffTrack.cgColor
        trackLayer.borderColor = isOn
            ? NSColor.white.withAlphaComponent(0.16).cgColor
            : NSColor.white.withAlphaComponent(0.10).cgColor
        let knobX: CGFloat = isOn ? (bounds.width - 18) : 2
        knobLayer.frame = CGRect(x: max(2, knobX), y: 2, width: 16, height: 16)
        CATransaction.commit()
    }
}

@MainActor
private final class SettingsToggleRow: NSView {
    private let toggleSwitch: StudioToggleSwitch
    private var onToggle: ((Bool) -> Void)?
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false

    var isOn: Bool {
        get { toggleSwitch.isOn }
        set { toggleSwitch.isOn = newValue }
    }

    init(title: String, isOn: Bool, onToggle: @escaping (Bool) -> Void) {
        self.toggleSwitch = StudioToggleSwitch(isOn: isOn)
        self.onToggle = onToggle
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        label.textColor = StudioPalette.textPrimary
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(label)
        addSubview(toggleSwitch)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 33),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            label.trailingAnchor.constraint(lessThanOrEqualTo: toggleSwitch.leadingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            toggleSwitch.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            toggleSwitch.centerYAnchor.constraint(equalTo: centerYAnchor),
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
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.055).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func mouseDown(with event: NSEvent) {
        toggleSwitch.isOn.toggle()
        onToggle?(toggleSwitch.isOn)
    }

    func teardown() {
        onToggle = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Minimal Utility & Footer Button

@MainActor
private final class GhostInlineButton: NSView {
    private let titleLabel: NSTextField
    private var iconView: NSImageView?
    private let isDestructive: Bool
    private let isBordered: Bool
    private var onClick: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false
    private var trackingDown = false

    init(
        title: String,
        symbol: String? = nil,
        fontSize: CGFloat = 11.5,
        isDestructive: Bool = false,
        isBordered: Bool = false,
        onClick: @escaping () -> Void
    ) {
        self.titleLabel = NSTextField(labelWithString: title)
        self.isDestructive = isDestructive
        self.isBordered = isBordered
        self.onClick = onClick
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = isBordered ? 6.5 : 6
        layer?.cornerCurve = .continuous
        if isBordered {
            layer?.borderWidth = 0.75
        }
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4.5
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let symbol, let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            let iv = NSImageView()
            let cfg = NSImage.SymbolConfiguration(pointSize: fontSize - 0.5, weight: .medium)
            iv.image = sym.withSymbolConfiguration(cfg)
            iv.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(iv)
            self.iconView = iv
        }

        stack.addArrangedSubview(titleLabel)
        addSubview(stack)

        let hPad: CGFloat = isBordered ? 9 : 6
        let vPad: CGFloat = isBordered ? 4.5 : 3.5
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: hPad),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -hPad),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: vPad),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -vPad),
        ])

        updateVisuals(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setTitle(_ text: String) {
        titleLabel.stringValue = text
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
        if !trackingDown { isPressed = false }
        updateVisuals(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        trackingDown = true
        isPressed = true
        updateVisuals(animated: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard trackingDown else { return }
        trackingDown = false
        let pt = convert(event.locationInWindow, from: nil)
        let shouldFire = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        isPressed = false
        isHovered = bounds.contains(pt)
        updateVisuals(animated: true)
        if shouldFire { onClick?() }
    }

    private func updateVisuals(animated: Bool) {
        let bg: CGColor
        let border: CGColor
        let fg: NSColor
        if isDestructive {
            bg = isHovered ? StudioPalette.destructiveHoverBg.cgColor : NSColor.clear.cgColor
            border = NSColor.clear.cgColor
            fg = isHovered ? StudioPalette.destructiveText : StudioPalette.textSecondary
        } else if isBordered {
            bg = isHovered
                ? NSColor.white.withAlphaComponent(isPressed ? 0.06 : 0.13).cgColor
                : NSColor.white.withAlphaComponent(0.075).cgColor
            border = isHovered ? NSColor.white.withAlphaComponent(0.22).cgColor : NSColor.white.withAlphaComponent(0.13).cgColor
            fg = isHovered ? StudioPalette.textPrimary : NSColor.white.withAlphaComponent(0.88)
        } else {
            bg = isHovered
                ? NSColor.white.withAlphaComponent(isPressed ? 0.05 : 0.09).cgColor
                : NSColor.clear.cgColor
            border = NSColor.clear.cgColor
            fg = isHovered ? StudioPalette.textPrimary : StudioPalette.textSecondary
        }

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.10 : 0.0)
        layer?.backgroundColor = bg
        if isBordered {
            layer?.borderColor = border
        }
        CATransaction.commit()

        titleLabel.textColor = fg
        iconView?.contentTintColor = fg
    }

    func teardown() {
        onClick = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - GPU-Composited Draggable Recent Capture Card (Background Drag Promise)

@MainActor
private final class RecentThumbPreview: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
    private nonisolated static let dragQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.mert.ShotLite.recentDrag"
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 1
        return q
    }()

    private var thumbnail: CGImage?
    private let backingURL: URL
    private let imageLayer = CALayer()
    private var dragOrigin: NSPoint?

    init(item: RecentCapturesStore.Item) {
        self.thumbnail = item.thumbnail
        self.backingURL = item.tempPNGURL
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7.5
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = StudioPalette.recessFill.cgColor
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = L10n.text(
            en: "Drag and drop into another app (\(item.dimensionText))",
            tr: "Başka bir uygulamaya sürükleyip bırakın (\(item.dimensionText))"
        )

        imageLayer.contents = item.thumbnail
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        imageLayer.masksToBounds = true
        layer?.addSublayer(imageLayer)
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
        guard let start = dragOrigin, let thumb = thumbnail else { return }
        let pt = convert(event.locationInWindow, from: nil)
        guard hypot(pt.x - start.x, pt.y - start.y) >= 4 else { return }
        dragOrigin = nil

        let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: self)
        let dragItem = NSDraggingItem(pasteboardWriter: provider)
        let preview = NSImage(cgImage: thumb, size: bounds.size)
        dragItem.setDraggingFrame(bounds, contents: preview)
        beginDraggingSession(with: [dragItem], event: event, source: self)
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
        guard let data = RecentCapturesStore.loadPNGData(from: backingURL) else {
            completionHandler(NSError(domain: "ShotLite", code: 3))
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

@MainActor
private final class RecentFilmstripCard: NSView {
    private let thumbView: RecentThumbPreview
    private var buttons: [GlassIconButton] = []
    private var trackingAreaRef: NSTrackingArea?

    init(
        item: RecentCapturesStore.Item,
        height: CGFloat,
        showDimensions: Bool,
        onCopy: @escaping () -> Void,
        onBeautify: @escaping () -> Void
    ) {
        self.thumbView = RecentThumbPreview(item: item)
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 8.5
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.75
        layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        translatesAutoresizingMaskIntoConstraints = false

        addSubview(thumbView)

        let actionsPill = NSView()
        actionsPill.wantsLayer = true
        actionsPill.layer?.cornerRadius = 6.5
        actionsPill.layer?.backgroundColor = NSColor(srgbRed: 0.055, green: 0.060, blue: 0.078, alpha: 0.90).cgColor
        actionsPill.layer?.borderWidth = 0.75
        actionsPill.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        actionsPill.translatesAutoresizingMaskIntoConstraints = false

        let copyBtn = GlassIconButton(
            symbol: "doc.on.doc",
            tooltip: L10n.text(en: "Copy to Clipboard", tr: "Panoya Kopyala"),
            size: 21,
            iconPointSize: 9.5,
            iconBox: 11,
            cornerRadius: 4.5
        ) {
            onCopy()
        }

        let studioBtn = GlassIconButton(
            symbol: "wand.and.stars",
            tooltip: L10n.text(en: "Beautify Studio", tr: "Stüdyo Güzelleştir"),
            size: 21,
            iconPointSize: 9.5,
            iconBox: 11,
            cornerRadius: 4.5
        ) {
            onBeautify()
        }
        buttons = [copyBtn, studioBtn]

        let btnStack = NSStackView(views: [copyBtn, studioBtn])
        btnStack.orientation = .horizontal
        btnStack.spacing = 2
        btnStack.translatesAutoresizingMaskIntoConstraints = false
        actionsPill.addSubview(btnStack)
        addSubview(actionsPill)

        var constraints: [NSLayoutConstraint] = [
            heightAnchor.constraint(equalToConstant: height),

            thumbView.leadingAnchor.constraint(equalTo: leadingAnchor),
            thumbView.trailingAnchor.constraint(equalTo: trailingAnchor),
            thumbView.topAnchor.constraint(equalTo: topAnchor),
            thumbView.bottomAnchor.constraint(equalTo: bottomAnchor),

            actionsPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            actionsPill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),

            btnStack.leadingAnchor.constraint(equalTo: actionsPill.leadingAnchor, constant: 2),
            btnStack.trailingAnchor.constraint(equalTo: actionsPill.trailingAnchor, constant: -2),
            btnStack.topAnchor.constraint(equalTo: actionsPill.topAnchor, constant: 2),
            btnStack.bottomAnchor.constraint(equalTo: actionsPill.bottomAnchor, constant: -2),
        ]

        if showDimensions {
            let dimPill = NSView()
            dimPill.wantsLayer = true
            dimPill.layer?.cornerRadius = 5
            dimPill.layer?.backgroundColor = NSColor(srgbRed: 0.055, green: 0.060, blue: 0.078, alpha: 0.88).cgColor
            dimPill.layer?.borderWidth = 0.6
            dimPill.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
            dimPill.translatesAutoresizingMaskIntoConstraints = false

            let dimLabel = NSTextField(labelWithString: item.dimensionText)
            dimLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .medium)
            dimLabel.textColor = StudioPalette.textPrimary
            dimLabel.translatesAutoresizingMaskIntoConstraints = false
            dimPill.addSubview(dimLabel)
            addSubview(dimPill)

            constraints.append(contentsOf: [
                dimPill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
                dimPill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
                dimLabel.leadingAnchor.constraint(equalTo: dimPill.leadingAnchor, constant: 5.5),
                dimLabel.trailingAnchor.constraint(equalTo: dimPill.trailingAnchor, constant: -5.5),
                dimLabel.topAnchor.constraint(equalTo: dimPill.topAnchor, constant: 2),
                dimLabel.bottomAnchor.constraint(equalTo: dimPill.bottomAnchor, constant: -2),
            ])
        }

        NSLayoutConstraint.activate(constraints)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.10)
        layer?.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
        CATransaction.commit()
    }

    override func mouseExited(with event: NSEvent) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        CATransaction.commit()
    }

    func teardown() {
        thumbView.teardown()
        buttons.forEach { $0.teardown() }
        buttons.removeAll(keepingCapacity: false)
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Grouped Graphite Card (Settings & Recessed Trays)

@MainActor
private final class GraphiteGroupCard: NSView {
    private let bgGrad = CAGradientLayer()
    private let rim = SpecularRimLayer(cornerRadius: 11.5, lineWidth: 0.75)

    init(rows: [NSView], width: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 11.5
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        bgGrad.startPoint = CGPoint(x: 0.5, y: 1.0)
        bgGrad.endPoint = CGPoint(x: 0.5, y: 0.0)
        bgGrad.colors = [StudioPalette.cardTop.cgColor, StudioPalette.cardBottom.cgColor]
        layer?.addSublayer(bgGrad)

        rim.setIntensity(
            top: StudioPalette.rimTopSubtle,
            mid: StudioPalette.rimMidSubtle,
            bottom: StudioPalette.rimBottomSubtle
        )
        layer?.addSublayer(rim)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false

        for (idx, row) in rows.enumerated() {
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: width).isActive = true
            if idx < rows.count - 1 {
                let sepHolder = NSView()
                sepHolder.translatesAutoresizingMaskIntoConstraints = false
                let sep = NSView()
                sep.wantsLayer = true
                sep.layer?.backgroundColor = StudioPalette.hairline.cgColor
                sep.translatesAutoresizingMaskIntoConstraints = false
                sepHolder.addSubview(sep)
                NSLayoutConstraint.activate([
                    sepHolder.widthAnchor.constraint(equalToConstant: width),
                    sepHolder.heightAnchor.constraint(equalToConstant: 0.5),
                    sep.leadingAnchor.constraint(equalTo: sepHolder.leadingAnchor, constant: 13),
                    sep.trailingAnchor.constraint(equalTo: sepHolder.trailingAnchor),
                    sep.topAnchor.constraint(equalTo: sepHolder.topAnchor),
                    sep.bottomAnchor.constraint(equalTo: sepHolder.bottomAnchor),
                ])
                stack.addArrangedSubview(sepHolder)
            }
        }

        addSubview(stack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bgGrad.frame = bounds
        rim.updateGeometry(for: bounds)
        CATransaction.commit()
    }
}

// MARK: - Main Studio Sheet View (Dual-Page: Yakala | Ayarlar)

@MainActor
final class StudioSheetView: NSView {
    enum Tab: Int {
        case capture = 0
        case settings = 1
    }

    private let sheetWidth: CGFloat
    private let callbacks: MenuBarPopoverController.Callbacks
    private let onRequestClose: () -> Void
    private let onLanguageReload: (() -> Void)?

    private let chassisCornerRadius: CGFloat = 16
    private let backdropHost = NSView()
    private let chassisGradient = CAGradientLayer()
    private let chassisSpecularRim = SpecularRimLayer(cornerRadius: 16, lineWidth: 1.0)
    private let outerKeylineLayer = CAShapeLayer()

    private var activeTab: Tab = .capture
    private var tabControl: StudioSegmentedControl?
    private var formatControl: StudioSegmentedControl?
    private var languageControl: StudioSegmentedControl?

    private let contentViewport = NSView()
    private let capturePage = NSStackView()
    private let settingsPage = NSStackView()

    private var interactiveCards: [StudioInteractiveCard] = []
    private var commandRows: [CommandActionRow] = []
    private var toggleRows: [SettingsToggleRow] = []
    private var ghostButtons: [GhostInlineButton] = []
    private var recentCards: [RecentFilmstripCard] = []

    private var footerFolderButton: GhostInlineButton?
    private var copyOnSaveRow: SettingsToggleRow?
    private var previewRow: SettingsToggleRow?
    private var soundRow: SettingsToggleRow?
    private var loginRow: SettingsToggleRow?

    init(
        width: CGFloat = 384,
        ramText: String,
        activeHotKeys: Int,
        totalHotKeys: Int,
        initialTab: Tab = .capture,
        callbacks: MenuBarPopoverController.Callbacks,
        onRequestClose: @escaping () -> Void,
        onLanguageReload: (() -> Void)? = nil
    ) {
        self.sheetWidth = width
        self.activeTab = initialTab
        self.callbacks = callbacks
        self.onRequestClose = onRequestClose
        self.onLanguageReload = onLanguageReload
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        setupChassisSurface()
        buildLayout(ramText: ramText, activeHotKeys: activeHotKeys, totalHotKeys: totalHotKeys)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupChassisSurface() {
        // Pure GPU-composited opaque studio chassis — eliminates macOS .hudWindow grey seam / resize artifacts
        backdropHost.wantsLayer = true
        backdropHost.layer?.cornerRadius = chassisCornerRadius
        backdropHost.layer?.cornerCurve = .continuous
        backdropHost.layer?.masksToBounds = true
        backdropHost.translatesAutoresizingMaskIntoConstraints = false

        chassisGradient.startPoint = CGPoint(x: 0.5, y: 1.0)
        chassisGradient.endPoint = CGPoint(x: 0.5, y: 0.0)
        chassisGradient.colors = [StudioPalette.chassisTop.cgColor, StudioPalette.chassisBottom.cgColor]
        backdropHost.layer?.addSublayer(chassisGradient)

        addSubview(backdropHost)

        // Specular 1px top-lit perimeter rim + dark outer keyline so sheet pops crisply over any wallpaper
        chassisSpecularRim.setIntensity(
            top: NSColor.white.withAlphaComponent(0.24),
            mid: NSColor.white.withAlphaComponent(0.09),
            bottom: NSColor.white.withAlphaComponent(0.04)
        )
        layer?.addSublayer(chassisSpecularRim)

        outerKeylineLayer.fillColor = nil
        outerKeylineLayer.strokeColor = StudioPalette.chassisOuterKeyline.cgColor
        outerKeylineLayer.lineWidth = 0.75
        layer?.addSublayer(outerKeylineLayer)

        NSLayoutConstraint.activate([
            backdropHost.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdropHost.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdropHost.topAnchor.constraint(equalTo: topAnchor),
            backdropHost.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        chassisGradient.frame = backdropHost.bounds
        chassisSpecularRim.updateGeometry(for: bounds.insetBy(dx: 0.5, dy: 0.5))
        outerKeylineLayer.frame = bounds
        let rect = bounds.insetBy(dx: 0.375, dy: 0.375)
        if rect.width > 2, rect.height > 2 {
            outerKeylineLayer.path = CGPath(
                roundedRect: rect,
                cornerWidth: chassisCornerRadius,
                cornerHeight: chassisCornerRadius,
                transform: nil
            )
        }
        CATransaction.commit()
    }

    func selectTab(_ tab: Tab) {
        tabControl?.selectedIndex = tab.rawValue
        switchTab(to: tab)
    }

    /// Programmatic hover state setter for deterministic Retina visual verification.
    func previewSetCardHovered(index: Int, hovered: Bool) {
        guard interactiveCards.indices.contains(index) else { return }
        interactiveCards[index].setPreviewHovered(hovered)
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods == .command, event.charactersIgnoringModifiers == "," {
            let next: Tab = (activeTab == .capture) ? .settings : .capture
            selectTab(next)
            return true
        }
        guard mods.isEmpty, activeTab == .capture else { return false }
        switch event.charactersIgnoringModifiers {
        case "1":
            onRequestClose()
            callbacks.onAreaCapture()
            return true
        case "2":
            onRequestClose()
            callbacks.onWindowCapture()
            return true
        case "3":
            onRequestClose()
            callbacks.onFullScreen()
            return true
        case "4":
            onRequestClose()
            callbacks.onDelayedCapture()
            return true
        case "5":
            onRequestClose()
            callbacks.onOCRCapture()
            return true
        case "6":
            onRequestClose()
            callbacks.onEyedropper()
            return true
        default:
            return false
        }
    }

    private func buildLayout(ramText: String, activeHotKeys: Int, totalHotKeys: Int) {
        let innerW = sheetWidth - 28

        // 1. Full-Bleed Aesthetic Gradient Studio Header Faceplate
        let headerFaceplate = buildHeader(activeHotKeys: activeHotKeys, totalHotKeys: totalHotKeys)

        // 2. Unified Fixed-Height Content Viewport (both tabs share identical outer frame: zero jump/resize on switch)
        contentViewport.wantsLayer = true
        contentViewport.translatesAutoresizingMaskIntoConstraints = false

        capturePage.wantsLayer = true
        capturePage.orientation = .vertical
        capturePage.alignment = .leading
        capturePage.spacing = 10
        capturePage.translatesAutoresizingMaskIntoConstraints = false
        populateCapturePage(innerW: innerW)

        settingsPage.wantsLayer = true
        settingsPage.orientation = .vertical
        settingsPage.alignment = .leading
        settingsPage.spacing = 10
        settingsPage.translatesAutoresizingMaskIntoConstraints = false
        populateSettingsPage(innerW: innerW)

        contentViewport.addSubview(capturePage)
        contentViewport.addSubview(settingsPage)

        // Activate width constraints while both pages are visible so fittingSize is exact, then hide Settings
        NSLayoutConstraint.activate([
            capturePage.widthAnchor.constraint(equalToConstant: innerW),
            settingsPage.widthAnchor.constraint(equalToConstant: innerW),
        ])
        capturePage.layoutSubtreeIfNeeded()
        settingsPage.layoutSubtreeIfNeeded()
        let unifiedContentHeight = ceil(max(capturePage.fittingSize.height, settingsPage.fittingSize.height))
        capturePage.isHidden = (activeTab != .capture)
        settingsPage.isHidden = (activeTab != .settings)

        // 3. Full-bleed Raycast-grade recessed bottom utility rail
        let footerRail = buildFooterRail(ramText: ramText)

        backdropHost.addSubview(headerFaceplate)
        backdropHost.addSubview(contentViewport)
        backdropHost.addSubview(footerRail)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: sheetWidth),

            headerFaceplate.topAnchor.constraint(equalTo: backdropHost.topAnchor),
            headerFaceplate.leadingAnchor.constraint(equalTo: backdropHost.leadingAnchor),
            headerFaceplate.trailingAnchor.constraint(equalTo: backdropHost.trailingAnchor),
            headerFaceplate.heightAnchor.constraint(equalToConstant: 54),

            contentViewport.topAnchor.constraint(equalTo: headerFaceplate.bottomAnchor, constant: 12),
            contentViewport.leadingAnchor.constraint(equalTo: backdropHost.leadingAnchor, constant: 14),
            contentViewport.trailingAnchor.constraint(equalTo: backdropHost.trailingAnchor, constant: -14),
            contentViewport.heightAnchor.constraint(equalToConstant: unifiedContentHeight),

            capturePage.topAnchor.constraint(equalTo: contentViewport.topAnchor),
            capturePage.leadingAnchor.constraint(equalTo: contentViewport.leadingAnchor),

            settingsPage.topAnchor.constraint(equalTo: contentViewport.topAnchor),
            settingsPage.leadingAnchor.constraint(equalTo: contentViewport.leadingAnchor),

            footerRail.topAnchor.constraint(equalTo: contentViewport.bottomAnchor, constant: 13),
            footerRail.leadingAnchor.constraint(equalTo: backdropHost.leadingAnchor),
            footerRail.trailingAnchor.constraint(equalTo: backdropHost.trailingAnchor),
            footerRail.bottomAnchor.constraint(equalTo: backdropHost.bottomAnchor),
            footerRail.heightAnchor.constraint(equalToConstant: 36),
        ])

        syncSettingsState()
    }

    private func buildHeader(activeHotKeys: Int, totalHotKeys: Int) -> NSView {
        let faceplate = StudioHeaderFaceplate()

        let emblem = ShotLiteEmblemView()

        let wordmarkShadow = NSShadow()
        wordmarkShadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        wordmarkShadow.shadowOffset = NSSize(width: 0, height: -1)
        wordmarkShadow.shadowBlurRadius = 2.0

        let wordmark = NSTextField(labelWithString: "")
        wordmark.attributedStringValue = NSAttributedString(
            string: "ShotLite",
            attributes: [
                .font: NSFont.systemFont(ofSize: 16, weight: .bold),
                .foregroundColor: NSColor.white,
                .kern: -0.35,
                .shadow: wordmarkShadow,
            ]
        )
        wordmark.translatesAutoresizingMaskIntoConstraints = false

        let switcher = StudioSegmentedControl(
            segments: [
                L10n.text(en: "Capture", tr: "Yakala"),
                L10n.text(en: "Settings", tr: "Ayarlar"),
            ],
            initialIndex: activeTab.rawValue,
            height: 28,
            fontSize: 11.5,
            isHeaderFaceplate: true
        ) { [weak self] index in
            guard let tab = Tab(rawValue: index) else { return }
            self?.switchTab(to: tab)
        }
        tabControl = switcher

        faceplate.addSubview(emblem)
        faceplate.addSubview(wordmark)
        faceplate.addSubview(switcher)

        var constraints: [NSLayoutConstraint] = [
            emblem.leadingAnchor.constraint(equalTo: faceplate.leadingAnchor, constant: 14),
            emblem.centerYAnchor.constraint(equalTo: faceplate.centerYAnchor),

            wordmark.leadingAnchor.constraint(equalTo: emblem.trailingAnchor, constant: 9),
            wordmark.centerYAnchor.constraint(equalTo: faceplate.centerYAnchor),

            switcher.trailingAnchor.constraint(equalTo: faceplate.trailingAnchor, constant: -14),
            switcher.centerYAnchor.constraint(equalTo: faceplate.centerYAnchor),
            switcher.widthAnchor.constraint(equalToConstant: 144),
        ]

        if activeHotKeys < totalHotKeys {
            let warnDot = NSView()
            warnDot.wantsLayer = true
            warnDot.layer?.cornerRadius = 3
            warnDot.layer?.backgroundColor = NSColor.systemOrange.cgColor
            warnDot.toolTip = L10n.text(
                en: "\(activeHotKeys)/\(totalHotKeys) shortcuts active — check Shortcuts settings",
                tr: "\(activeHotKeys)/\(totalHotKeys) kısayol aktif — Kısayollar bölümünü kontrol edin"
            )
            warnDot.translatesAutoresizingMaskIntoConstraints = false
            faceplate.addSubview(warnDot)
            constraints.append(contentsOf: [
                warnDot.leadingAnchor.constraint(equalTo: wordmark.trailingAnchor, constant: 7),
                warnDot.centerYAnchor.constraint(equalTo: wordmark.centerYAnchor),
                warnDot.widthAnchor.constraint(equalToConstant: 6),
                warnDot.heightAnchor.constraint(equalToConstant: 6),
            ])
        }

        NSLayoutConstraint.activate(constraints)
        return faceplate
    }

    private func populateCapturePage(innerW: CGFloat) {
        let prefs = Preferences.shared

        // A. Featured Hero Capture Card with Live Vector Viewport Illustration
        let hero = HeroCaptureCard(
            title: L10n.text(en: "Area Capture", tr: "Alan Yakala"),
            subtitle: L10n.text(en: "Crop, annotate, or copy fast", tr: "Seç, çiz veya anında kopyala"),
            keycapTokens: prefs.areaHotKey.keycapTokens
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onAreaCapture()
        }
        interactiveCards.append(hero)
        capturePage.addArrangedSubview(hero)
        hero.widthAnchor.constraint(equalToConstant: innerW).isActive = true

        // B. 3-Column Sculpted Visual Mode Grid (Window | Full Screen | Timer)
        let windowTile = VisualModeTileCard(
            title: L10n.text(en: "Window", tr: "Pencere"),
            meta: "Space",
            stage: WindowModeStageView()
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onWindowCapture()
        }
        let fullTile = VisualModeTileCard(
            title: L10n.text(en: "Full Screen", tr: "Tam Ekran"),
            meta: prefs.fullScreenHotKey.displayString,
            stage: FullScreenModeStageView()
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onFullScreen()
        }
        let timerTile = VisualModeTileCard(
            title: L10n.text(en: "Timer", tr: "Zamanla"),
            meta: L10n.text(en: "3 sec", tr: "3 sn"),
            stage: TimerModeStageView()
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onDelayedCapture()
        }
        interactiveCards.append(contentsOf: [windowTile, fullTile, timerTile])

        let modeRow = NSStackView(views: [windowTile, fullTile, timerTile])
        modeRow.orientation = .horizontal
        modeRow.distribution = .fillEqually
        modeRow.spacing = 8
        modeRow.translatesAutoresizingMaskIntoConstraints = false
        modeRow.widthAnchor.constraint(equalToConstant: innerW).isActive = true
        capturePage.addArrangedSubview(modeRow)

        // C. 2-Column Split Precision Utility Tiles (Copy Text OCR | Color Picker HEX)
        let ocrTile = UtilityTileCard(
            title: L10n.text(en: "Copy Text", tr: "Metin Oku"),
            meta: "OCR · \(prefs.ocrHotKey.displayString)",
            stage: OCRGlyphStageView()
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onOCRCapture()
        }
        let colorTile = UtilityTileCard(
            title: L10n.text(en: "Color Picker", tr: "Renk Seçici"),
            meta: L10n.text(en: "HEX · Pixel", tr: "HEX · Piksel"),
            stage: EyedropperGlyphStageView()
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onEyedropper()
        }
        interactiveCards.append(contentsOf: [ocrTile, colorTile])

        let toolsRow = NSStackView(views: [ocrTile, colorTile])
        toolsRow.orientation = .horizontal
        toolsRow.distribution = .fillEqually
        toolsRow.spacing = 8
        toolsRow.translatesAutoresizingMaskIntoConstraints = false
        toolsRow.widthAnchor.constraint(equalToConstant: innerW).isActive = true
        capturePage.addArrangedSubview(toolsRow)

        // D. Recessed Light-Table Filmstrip (Only when recent captures exist)
        let recents = RecentCapturesStore.shared.items
        if !recents.isEmpty {
            let recentHeaderRow = NSView()
            recentHeaderRow.translatesAutoresizingMaskIntoConstraints = false

            let leftTitle = makeTrackedSectionHeader(L10n.text(en: "RECENT CAPTURES", tr: "SON YAKALAMALAR"))
            let dragHint = NSTextField(labelWithString: L10n.text(en: "Drag & drop", tr: "Sürükle & bırak"))
            dragHint.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
            dragHint.textColor = StudioPalette.textTertiary
            dragHint.translatesAutoresizingMaskIntoConstraints = false

            recentHeaderRow.addSubview(leftTitle)
            recentHeaderRow.addSubview(dragHint)
            NSLayoutConstraint.activate([
                recentHeaderRow.widthAnchor.constraint(equalToConstant: innerW),
                recentHeaderRow.heightAnchor.constraint(equalToConstant: 16),
                leftTitle.leadingAnchor.constraint(equalTo: recentHeaderRow.leadingAnchor, constant: 2),
                leftTitle.centerYAnchor.constraint(equalTo: recentHeaderRow.centerYAnchor),
                dragHint.trailingAnchor.constraint(equalTo: recentHeaderRow.trailingAnchor, constant: -2),
                dragHint.centerYAnchor.constraint(equalTo: recentHeaderRow.centerYAnchor),
            ])
            capturePage.addArrangedSubview(recentHeaderRow)
            capturePage.setCustomSpacing(5, after: recentHeaderRow)

            // Recessed photographic light-table tray
            let tray = NSView()
            tray.wantsLayer = true
            tray.layer?.cornerRadius = 11
            tray.layer?.cornerCurve = .continuous
            tray.layer?.backgroundColor = StudioPalette.recessFill.cgColor
            tray.layer?.borderWidth = 0.75
            tray.layer?.borderColor = NSColor.white.withAlphaComponent(0.08).cgColor
            tray.translatesAutoresizingMaskIntoConstraints = false

            let isSingle = recents.count == 1
            let cardHeight: CGFloat = isSingle ? 86 : 70
            var cards: [NSView] = []
            for item in recents {
                let card = RecentFilmstripCard(
                    item: item,
                    height: cardHeight,
                    showDimensions: isSingle,
                    onCopy: { [weak self] in
                        self?.callbacks.onCopyRecent(item)
                    },
                    onBeautify: { [weak self] in
                        self?.onRequestClose()
                        self?.callbacks.onBeautifyRecent(item)
                    }
                )
                recentCards.append(card)
                cards.append(card)
            }
            let filmstrip = NSStackView(views: cards)
            filmstrip.orientation = .horizontal
            filmstrip.distribution = .fillEqually
            filmstrip.spacing = 6
            filmstrip.translatesAutoresizingMaskIntoConstraints = false
            tray.addSubview(filmstrip)

            NSLayoutConstraint.activate([
                tray.widthAnchor.constraint(equalToConstant: innerW),
                filmstrip.leadingAnchor.constraint(equalTo: tray.leadingAnchor, constant: 6),
                filmstrip.trailingAnchor.constraint(equalTo: tray.trailingAnchor, constant: -6),
                filmstrip.topAnchor.constraint(equalTo: tray.topAnchor, constant: 6),
                filmstrip.bottomAnchor.constraint(equalTo: tray.bottomAnchor, constant: -6),
            ])
            capturePage.addArrangedSubview(tray)
        } else {
            // Subtle recessed empty light-table slot so Capture & Settings share the exact same cohesive frame height
            let emptyTray = NSView()
            emptyTray.wantsLayer = true
            emptyTray.layer?.cornerRadius = 9.5
            emptyTray.layer?.cornerCurve = .continuous
            emptyTray.layer?.backgroundColor = StudioPalette.recessFill.cgColor
            emptyTray.layer?.borderWidth = 0.75
            emptyTray.layer?.borderColor = NSColor.white.withAlphaComponent(0.065).cgColor
            emptyTray.translatesAutoresizingMaskIntoConstraints = false

            let iconView = NSImageView()
            if let sym = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
                iconView.image = sym.withSymbolConfiguration(cfg)
            }
            iconView.contentTintColor = StudioPalette.textTertiary
            iconView.translatesAutoresizingMaskIntoConstraints = false

            let emptyLabel = NSTextField(labelWithString: L10n.text(
                en: "Recent captures appear here",
                tr: "Son yakalamalar burada görünür"
            ))
            emptyLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            emptyLabel.textColor = StudioPalette.textTertiary
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false

            emptyTray.addSubview(iconView)
            emptyTray.addSubview(emptyLabel)
            NSLayoutConstraint.activate([
                emptyTray.widthAnchor.constraint(equalToConstant: innerW),
                emptyTray.heightAnchor.constraint(equalToConstant: 44),
                iconView.leadingAnchor.constraint(equalTo: emptyTray.leadingAnchor, constant: 12),
                iconView.centerYAnchor.constraint(equalTo: emptyTray.centerYAnchor),
                emptyLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
                emptyLabel.centerYAnchor.constraint(equalTo: emptyTray.centerYAnchor),
            ])
            capturePage.addArrangedSubview(emptyTray)
        }

        // E. Optional Active Pins Close Action
        let pinCount = PinManager.shared.activeCount
        if pinCount > 0 {
            let pinsRow = CommandActionRow(
                title: L10n.text(en: "Close pinned images (\(pinCount))", tr: "Sabit görselleri kapat (\(pinCount))"),
                symbol: "pin.slash",
                height: 40
            ) { [weak self] in
                self?.onRequestClose()
                self?.callbacks.onCloseAllPins()
            }
            commandRows.append(pinsRow)
            let pinsCard = GraphiteGroupCard(rows: [pinsRow], width: innerW)
            capturePage.addArrangedSubview(pinsCard)
        }
    }

    private func populateSettingsPage(innerW: CGFloat) {
        let prefs = Preferences.shared

        // Group 1: SAVE / KAYIT
        let saveLabel = makeTrackedSectionHeader(L10n.text(en: "SAVE", tr: "KAYIT"))
        settingsPage.addArrangedSubview(saveLabel)
        settingsPage.setCustomSpacing(5, after: saveLabel)

        let formatRow = NSView()
        formatRow.translatesAutoresizingMaskIntoConstraints = false
        let formatTitle = NSTextField(labelWithString: L10n.text(en: "File Format", tr: "Dosya Formatı"))
        formatTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        formatTitle.textColor = StudioPalette.textPrimary
        formatTitle.translatesAutoresizingMaskIntoConstraints = false

        let formatSeg = StudioSegmentedControl(
            segments: ["PNG", "JPEG"],
            initialIndex: prefs.imageFormat == .png ? 0 : 1,
            height: 24,
            fontSize: 11
        ) { [weak self] idx in
            Preferences.shared.imageFormat = (idx == 0) ? .png : .jpeg
            self?.syncSettingsState()
        }
        formatControl = formatSeg

        formatRow.addSubview(formatTitle)
        formatRow.addSubview(formatSeg)
        NSLayoutConstraint.activate([
            formatRow.heightAnchor.constraint(equalToConstant: 36),
            formatTitle.leadingAnchor.constraint(equalTo: formatRow.leadingAnchor, constant: 13),
            formatTitle.centerYAnchor.constraint(equalTo: formatRow.centerYAnchor),
            formatSeg.trailingAnchor.constraint(equalTo: formatRow.trailingAnchor, constant: -10),
            formatSeg.centerYAnchor.constraint(equalTo: formatRow.centerYAnchor),
            formatSeg.widthAnchor.constraint(equalToConstant: 112),
        ])

        let folderRow = NSView()
        folderRow.translatesAutoresizingMaskIntoConstraints = false

        let folderTitle = NSTextField(labelWithString: L10n.text(en: "Save Folder", tr: "Kayıt Klasörü"))
        folderTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        folderTitle.textColor = StudioPalette.textPrimary
        folderTitle.translatesAutoresizingMaskIntoConstraints = false

        let folderPath = NSTextField(labelWithString: prefs.saveFolderURL.lastPathComponent)
        folderPath.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        folderPath.textColor = StudioPalette.textSecondary
        folderPath.lineBreakMode = .byTruncatingMiddle
        folderPath.translatesAutoresizingMaskIntoConstraints = false

        let folderTextStack = NSStackView(views: [folderTitle, folderPath])
        folderTextStack.orientation = .vertical
        folderTextStack.alignment = .leading
        folderTextStack.spacing = 1.5
        folderTextStack.translatesAutoresizingMaskIntoConstraints = false

        let chooseBtn = GhostInlineButton(title: L10n.text(en: "Choose…", tr: "Seç…"), fontSize: 11, isBordered: true) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onChooseFolder()
        }
        let openBtn = GhostInlineButton(title: "Finder", fontSize: 11, isBordered: true) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onOpenFolder()
        }
        ghostButtons.append(contentsOf: [chooseBtn, openBtn])

        let folderActions = NSStackView(views: [chooseBtn, openBtn])
        folderActions.orientation = .horizontal
        folderActions.spacing = 6
        folderActions.translatesAutoresizingMaskIntoConstraints = false

        folderRow.addSubview(folderTextStack)
        folderRow.addSubview(folderActions)
        NSLayoutConstraint.activate([
            folderRow.heightAnchor.constraint(equalToConstant: 44),
            folderTextStack.leadingAnchor.constraint(equalTo: folderRow.leadingAnchor, constant: 13),
            folderTextStack.trailingAnchor.constraint(lessThanOrEqualTo: folderActions.leadingAnchor, constant: -8),
            folderTextStack.centerYAnchor.constraint(equalTo: folderRow.centerYAnchor),
            folderActions.trailingAnchor.constraint(equalTo: folderRow.trailingAnchor, constant: -10),
            folderActions.centerYAnchor.constraint(equalTo: folderRow.centerYAnchor),
        ])

        let saveGroup = GraphiteGroupCard(rows: [formatRow, folderRow], width: innerW)
        settingsPage.addArrangedSubview(saveGroup)

        // Group 2: EXPERIENCE / DENEYİM
        let expLabel = makeTrackedSectionHeader(L10n.text(en: "EXPERIENCE", tr: "DENEYİM"))
        settingsPage.addArrangedSubview(expLabel)
        settingsPage.setCustomSpacing(5, after: expLabel)

        let languageRow = NSView()
        languageRow.translatesAutoresizingMaskIntoConstraints = false
        let languageTitle = NSTextField(labelWithString: L10n.text(en: "Language", tr: "Dil"))
        languageTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        languageTitle.textColor = StudioPalette.textPrimary
        languageTitle.translatesAutoresizingMaskIntoConstraints = false

        let languages: [AppLanguage] = [.system, .english, .turkish]
        let langIndex = languages.firstIndex(of: prefs.appLanguage) ?? 0
        let langSeg = StudioSegmentedControl(
            segments: languages.map(\.shortLabel),
            initialIndex: langIndex,
            height: 24,
            fontSize: 10.5
        ) { [weak self] idx in
            guard languages.indices.contains(idx) else { return }
            let picked = languages[idx]
            guard Preferences.shared.appLanguage != picked else { return }
            Preferences.shared.appLanguage = picked
            self?.callbacks.onLanguageChanged(picked)
            self?.onLanguageReload?()
        }
        languageControl = langSeg

        languageRow.addSubview(languageTitle)
        languageRow.addSubview(langSeg)
        NSLayoutConstraint.activate([
            languageRow.heightAnchor.constraint(equalToConstant: 36),
            languageTitle.leadingAnchor.constraint(equalTo: languageRow.leadingAnchor, constant: 13),
            languageTitle.centerYAnchor.constraint(equalTo: languageRow.centerYAnchor),
            langSeg.trailingAnchor.constraint(equalTo: languageRow.trailingAnchor, constant: -10),
            langSeg.centerYAnchor.constraint(equalTo: languageRow.centerYAnchor),
            langSeg.widthAnchor.constraint(equalToConstant: 132),
        ])

        let copyRow = SettingsToggleRow(title: L10n.text(en: "Copy to Clipboard on Save", tr: "Kaydederken Panoya Kopyala"), isOn: prefs.copyOnSave) { isOn in
            Preferences.shared.copyOnSave = isOn
        }
        copyOnSaveRow = copyRow

        let previewToggle = SettingsToggleRow(title: L10n.text(en: "Quick Preview Card", tr: "Hızlı Önizleme Kartı"), isOn: prefs.showQuickPreview) { isOn in
            Preferences.shared.showQuickPreview = isOn
        }
        previewRow = previewToggle

        let soundToggle = SettingsToggleRow(title: L10n.text(en: "Shutter Sound", tr: "Deklanşör Sesi"), isOn: prefs.playSound) { isOn in
            Preferences.shared.playSound = isOn
        }
        soundRow = soundToggle

        let loginToggle = SettingsToggleRow(title: L10n.text(en: "Launch at Login", tr: "Girişte Otomatik Başlat"), isOn: prefs.launchAtLogin) { [weak self] _ in
            self?.callbacks.onToggleLaunchAtLogin()
            self?.syncSettingsState()
        }
        loginRow = loginToggle

        toggleRows = [copyRow, previewToggle, soundToggle, loginToggle]
        let expGroup = GraphiteGroupCard(rows: [languageRow, copyRow, previewToggle, soundToggle, loginToggle], width: innerW)
        settingsPage.addArrangedSubview(expGroup)

        // Group 3: SHORTCUTS / KISAYOLLAR
        let shortcutsRow = CommandActionRow(
            title: L10n.text(en: "Edit Keyboard Shortcuts", tr: "Klavye Kısayollarını Düzenle"),
            symbol: "keyboard",
            showChevron: true,
            height: 38
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onOpenShortcuts()
        }
        commandRows.append(shortcutsRow)
        let shortcutsGroup = GraphiteGroupCard(rows: [shortcutsRow], width: innerW)
        settingsPage.addArrangedSubview(shortcutsGroup)
    }

    private func buildFooterRail(ramText: String) -> NSView {
        let rail = NSView()
        rail.wantsLayer = true
        rail.layer?.backgroundColor = StudioPalette.footerWellBg.cgColor
        rail.translatesAutoresizingMaskIntoConstraints = false

        let topRule = NSView()
        topRule.wantsLayer = true
        topRule.layer?.backgroundColor = StudioPalette.hairline.cgColor
        topRule.translatesAutoresizingMaskIntoConstraints = false
        rail.addSubview(topRule)

        let prefs = Preferences.shared
        let folderBtn = GhostInlineButton(
            title: "\(prefs.saveFolderURL.lastPathComponent) · \(prefs.imageFormat.rawValue.uppercased())",
            symbol: "folder",
            fontSize: 11
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onOpenFolder()
        }
        folderBtn.toolTip = L10n.text(en: "Open save folder in Finder", tr: "Kayıt klasörünü Finder'da aç")
        footerFolderButton = folderBtn

        let vSep = NSView()
        vSep.wantsLayer = true
        vSep.layer?.backgroundColor = StudioPalette.hairline.cgColor
        vSep.translatesAutoresizingMaskIntoConstraints = false

        let ramLabel = NSTextField(labelWithString: ramText)
        ramLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        ramLabel.textColor = StudioPalette.textTertiary
        ramLabel.translatesAutoresizingMaskIntoConstraints = false

        let quitBtn = GhostInlineButton(
            title: L10n.text(en: "Quit", tr: "Çık"),
            fontSize: 11,
            isDestructive: true
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onQuit()
        }

        ghostButtons.append(contentsOf: [folderBtn, quitBtn])

        rail.addSubview(folderBtn)
        rail.addSubview(vSep)
        rail.addSubview(ramLabel)
        rail.addSubview(quitBtn)

        NSLayoutConstraint.activate([
            topRule.topAnchor.constraint(equalTo: rail.topAnchor),
            topRule.leadingAnchor.constraint(equalTo: rail.leadingAnchor),
            topRule.trailingAnchor.constraint(equalTo: rail.trailingAnchor),
            topRule.heightAnchor.constraint(equalToConstant: 0.5),

            folderBtn.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: 9),
            folderBtn.centerYAnchor.constraint(equalTo: rail.centerYAnchor),

            vSep.leadingAnchor.constraint(equalTo: folderBtn.trailingAnchor, constant: 4),
            vSep.centerYAnchor.constraint(equalTo: rail.centerYAnchor),
            vSep.widthAnchor.constraint(equalToConstant: 0.5),
            vSep.heightAnchor.constraint(equalToConstant: 12),

            ramLabel.leadingAnchor.constraint(equalTo: vSep.trailingAnchor, constant: 9),
            ramLabel.centerYAnchor.constraint(equalTo: rail.centerYAnchor),
            ramLabel.trailingAnchor.constraint(lessThanOrEqualTo: quitBtn.leadingAnchor, constant: -8),

            quitBtn.trailingAnchor.constraint(equalTo: rail.trailingAnchor, constant: -9),
            quitBtn.centerYAnchor.constraint(equalTo: rail.centerYAnchor),
        ])

        return rail
    }

    private func switchTab(to tab: Tab) {
        guard tab != activeTab else { return }
        activeTab = tab
        let incoming = (tab == .capture) ? capturePage : settingsPage
        let outgoing = (tab == .capture) ? settingsPage : capturePage
        if tab == .settings {
            syncSettingsState()
        }
        outgoing.layer?.removeAnimation(forKey: "shotlite.tabFade")
        outgoing.isHidden = true
        incoming.isHidden = false
        if let layer = incoming.layer {
            layer.removeAnimation(forKey: "shotlite.tabFade")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = Float(0.0)
            fade.toValue = Float(1.0)
            fade.duration = 0.11
            fade.timingFunction = Motion.snappyOut
            layer.add(fade, forKey: "shotlite.tabFade")
        }
    }

    private func syncSettingsState() {
        let prefs = Preferences.shared
        formatControl?.selectedIndex = (prefs.imageFormat == .png) ? 0 : 1
        let languages: [AppLanguage] = [.system, .english, .turkish]
        languageControl?.selectedIndex = languages.firstIndex(of: prefs.appLanguage) ?? 0
        copyOnSaveRow?.isOn = prefs.copyOnSave
        previewRow?.isOn = prefs.showQuickPreview
        soundRow?.isOn = prefs.playSound
        loginRow?.isOn = prefs.launchAtLogin
        footerFolderButton?.setTitle(
            "\(prefs.saveFolderURL.lastPathComponent) · \(prefs.imageFormat.rawValue.uppercased())"
        )
    }

    private func makeTrackedSectionHeader(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: StudioPalette.textTertiary,
            .kern: 0.85,
        ]
        label.attributedStringValue = NSAttributedString(string: text, attributes: attrs)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    func teardown() {
        tabControl?.teardown()
        tabControl = nil
        formatControl?.teardown()
        formatControl = nil
        languageControl?.teardown()
        languageControl = nil
        interactiveCards.forEach { $0.teardown() }
        interactiveCards.removeAll(keepingCapacity: false)
        commandRows.forEach { $0.teardown() }
        commandRows.removeAll(keepingCapacity: false)
        toggleRows.forEach { $0.teardown() }
        toggleRows.removeAll(keepingCapacity: false)
        ghostButtons.forEach { $0.teardown() }
        ghostButtons.removeAll(keepingCapacity: false)
        recentCards.forEach { $0.teardown() }
        recentCards.removeAll(keepingCapacity: false)
        footerFolderButton = nil
        copyOnSaveRow = nil
        previewRow = nil
        soundRow = nil
        loginRow = nil
    }
}
