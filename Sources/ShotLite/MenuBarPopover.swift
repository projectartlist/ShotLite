import AppKit
import CoreGraphics
import QuartzCore
import ShotLiteCore
import UniformTypeIdentifiers

/// Neutral Carbon Studio Menu Bar Popover (matte surfaces, crisp hairlines, zero AI slop).
/// Ephemeral by design: allocates on click, tears down completely on close (0 KB idle RAM / 0 KB IOSurface).
@MainActor
final class MenuBarPopoverController: NSObject, NSWindowDelegate {
    struct Callbacks {
        let onAreaCapture: () -> Void
        let onRecordClip: () -> Void
        let onWindowCapture: () -> Void
        let onFullScreen: () -> Void
        let onDelayedCapture: () -> Void
        let onScrollingCapture: () -> Void
        let onBeforeAfter: () -> Void
        let onScreenRuler: () -> Void
        let onOCRCapture: () -> Void
        let onEyedropper: () -> Void
        let onCopyRecent: (RecentCapturesStore.Item) -> Void
        let onBeautifyRecent: (RecentCapturesStore.Item) -> Void
        let onChooseFolder: () -> Void
        let onOpenFolder: () -> Void
        let onOpenShortcuts: () -> Void
        let onUnlockGhostPins: () -> Void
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
    var onClosed: (() -> Void)?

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

        let sheetWidth: CGFloat = 344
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
        let size = NSSize(width: sheetWidth, height: max(260, ceil(sheet.fittingSize.height)))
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
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = Float(0.0)
        fade.toValue = Float(1.0)
        fade.duration = 0.09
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
        let newHeight = max(260, ceil(newSheet.fittingSize.height))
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
            let closedCb = onClosed
            onClosed = nil
            closedCb?()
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

// MARK: - Compact Keycap Badge

@MainActor
private final class StudioKeycap: NSView {
    init(text: String) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 5
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = StudioTheme.recessed.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        let label = NSTextField(labelWithString: text)
        label.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium)
        label.textColor = StudioTheme.textSecondary
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 20),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Matte Interactive Surface Base

@MainActor
private class CarbonInteractiveSurface: NSView {
    private let baseBg: NSColor
    private let hoverBg: NSColor
    private let pressedBg: NSColor
    private let baseBorder: NSColor
    private let hoverBorder: NSColor
    private var onClick: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?
    private(set) var isHovered = false
    private(set) var isPressed = false
    private var trackingDown = false

    init(
        cornerRadius: CGFloat = 10,
        baseBg: NSColor = StudioTheme.elevated,
        hoverBg: NSColor = StudioTheme.hover,
        pressedBg: NSColor = StudioTheme.pressed,
        baseBorder: NSColor = StudioTheme.hairline,
        hoverBorder: NSColor = StudioTheme.hairlineHover,
        borderWidth: CGFloat = 0.75,
        onClick: @escaping () -> Void
    ) {
        self.baseBg = baseBg
        self.hoverBg = hoverBg
        self.pressedBg = pressedBg
        self.baseBorder = baseBorder
        self.hoverBorder = hoverBorder
        self.onClick = onClick
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = borderWidth
        applyColors(animated: false)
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
        applyColors(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        if !trackingDown { isPressed = false }
        applyColors(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        trackingDown = true
        isPressed = true
        applyColors(animated: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard trackingDown else { return }
        trackingDown = false
        let pt = convert(event.locationInWindow, from: nil)
        let fire = bounds.insetBy(dx: -4, dy: -4).contains(pt)
        isPressed = false
        isHovered = bounds.contains(pt)
        applyColors(animated: true)
        if fire { onClick?() }
    }

    private func applyColors(animated: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.10 : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        if isPressed {
            layer?.backgroundColor = pressedBg.cgColor
            layer?.borderColor = baseBorder.cgColor
        } else if isHovered {
            layer?.backgroundColor = hoverBg.cgColor
            layer?.borderColor = hoverBorder.cgColor
        } else {
            layer?.backgroundColor = baseBg.cgColor
            layer?.borderColor = baseBorder.cgColor
        }
        CATransaction.commit()
    }

    func teardown() {
        onClick = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Primary Capture Row (Area Capture)

@MainActor
private final class PrimaryCaptureRow: CarbonInteractiveSurface {
    init(title: String, subtitle: String, shortcut: String, onClick: @escaping () -> Void) {
        super.init(
            cornerRadius: 10,
            baseBg: StudioTheme.elevated,
            hoverBg: StudioTheme.hover,
            pressedBg: StudioTheme.pressed,
            baseBorder: StudioTheme.hairlineStrong,
            hoverBorder: StudioTheme.hairlineHover,
            borderWidth: 0.75,
            onClick: onClick
        )

        let iconWrap = NSView()
        iconWrap.wantsLayer = true
        iconWrap.layer?.cornerRadius = 7
        iconWrap.layer?.cornerCurve = .continuous
        iconWrap.layer?.backgroundColor = StudioTheme.accent.withAlphaComponent(0.16).cgColor
        iconWrap.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        if let sym = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }
        iconView.contentTintColor = StudioTheme.accent
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWrap.addSubview(iconView)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = StudioTheme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let subLabel = NSTextField(labelWithString: subtitle)
        subLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subLabel.textColor = StudioTheme.textSecondary
        subLabel.lineBreakMode = .byTruncatingTail
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel, subLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let keycap = StudioKeycap(text: shortcut)

        addSubview(iconWrap)
        addSubview(textStack)
        addSubview(keycap)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 48),
            iconWrap.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            iconWrap.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWrap.widthAnchor.constraint(equalToConstant: 28),
            iconWrap.heightAnchor.constraint(equalToConstant: 28),
            iconView.centerXAnchor.constraint(equalTo: iconWrap.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWrap.centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: iconWrap.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: keycap.leadingAnchor, constant: -8),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            keycap.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            keycap.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Studio Clip Recorder Row (60 FPS MP4 / GIF)

@MainActor
private final class ClipCaptureRow: CarbonInteractiveSurface {
    init(title: String, subtitle: String, formatBadge: String, onClick: @escaping () -> Void) {
        super.init(
            cornerRadius: 10,
            baseBg: StudioTheme.elevated,
            hoverBg: StudioTheme.hover,
            pressedBg: StudioTheme.pressed,
            baseBorder: StudioTheme.hairlineStrong,
            hoverBorder: StudioTheme.hairlineHover,
            borderWidth: 0.75,
            onClick: onClick
        )

        let iconWrap = NSView()
        iconWrap.wantsLayer = true
        iconWrap.layer?.cornerRadius = 7
        iconWrap.layer?.cornerCurve = .continuous
        iconWrap.layer?.backgroundColor = StudioTheme.vermilion.withAlphaComponent(0.15).cgColor
        iconWrap.translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        if let sym = NSImage(systemSymbolName: "record.circle", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 14.5, weight: .semibold)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }
        iconView.contentTintColor = StudioTheme.vermilion
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconWrap.addSubview(iconView)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = StudioTheme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let subLabel = NSTextField(labelWithString: subtitle)
        subLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        subLabel.textColor = StudioTheme.textSecondary
        subLabel.lineBreakMode = .byTruncatingTail
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel, subLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 0.5
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let badge = StudioKeycap(text: formatBadge)

        addSubview(iconWrap)
        addSubview(textStack)
        addSubview(badge)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            iconWrap.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            iconWrap.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWrap.widthAnchor.constraint(equalToConstant: 28),
            iconWrap.heightAnchor.constraint(equalToConstant: 28),
            iconView.centerXAnchor.constraint(equalTo: iconWrap.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWrap.centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: iconWrap.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -8),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - 3-Up Quick Action Tile (Window / Full Screen / Timer)

@MainActor
private final class QuickModeTile: CarbonInteractiveSurface {
    init(title: String, symbol: String, shortcut: String? = nil, onClick: @escaping () -> Void) {
        super.init(cornerRadius: 10, onClick: onClick)

        let iconView = NSImageView()
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }
        iconView.contentTintColor = StudioTheme.textPrimary
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        titleLabel.textColor = StudioTheme.textPrimary
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(titleLabel)

        var constraints: [NSLayoutConstraint] = [
            heightAnchor.constraint(equalToConstant: 62),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 15),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11),
        ]

        if let shortcut, !shortcut.isEmpty {
            let scLabel = NSTextField(labelWithString: shortcut)
            scLabel.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .medium)
            scLabel.textColor = StudioTheme.textTertiary
            scLabel.translatesAutoresizingMaskIntoConstraints = false
            addSubview(scLabel)
            constraints.append(contentsOf: [
                scLabel.topAnchor.constraint(equalTo: topAnchor, constant: 5),
                scLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            ])
        }

        NSLayoutConstraint.activate(constraints)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - 2×2 Compact Tool Tile (Scrolling / Screen Ruler / OCR / Color Picker)

@MainActor
private final class ToolGridTile: CarbonInteractiveSurface {
    init(title: String, subtitle: String, symbol: String, onClick: @escaping () -> Void) {
        super.init(cornerRadius: 9, onClick: onClick)

        let iconView = NSImageView()
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }
        iconView.contentTintColor = StudioTheme.textPrimary
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        titleLabel.textColor = StudioTheme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let subLabel = NSTextField(labelWithString: subtitle)
        subLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        subLabel.textColor = StudioTheme.textTertiary
        subLabel.lineBreakMode = .byTruncatingTail
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel, subLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 0.5
        textStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(textStack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 46),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Segmented Control (Recessed Matte Carbon Track)

@MainActor
private final class CarbonSegmentedControl: NSView {
    private var segments: [String]
    private var labels: [NSTextField] = []
    private let thumbLayer = CALayer()
    private var onSelect: ((Int) -> Void)?
    private var trackingAreaRef: NSTrackingArea?
    private var hoveredIndex: Int?

    var selectedIndex: Int {
        didSet {
            if oldValue != selectedIndex {
                updateThumb(animated: true)
                updateLabelColors()
            }
        }
    }

    init(
        segments: [String],
        initialIndex: Int = 0,
        height: CGFloat = 24,
        fontSize: CGFloat = 11,
        onSelect: @escaping (Int) -> Void
    ) {
        self.segments = segments
        self.selectedIndex = max(0, min(segments.count - 1, initialIndex))
        self.onSelect = onSelect
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = StudioTheme.recessed.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.hairline.cgColor

        thumbLayer.cornerRadius = 5.5
        thumbLayer.cornerCurve = .continuous
        thumbLayer.backgroundColor = StudioTheme.hover.cgColor
        thumbLayer.borderWidth = 0.75
        thumbLayer.borderColor = StudioTheme.hairlineStrong.cgColor
        layer?.addSublayer(thumbLayer)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        for title in segments {
            let lbl = NSTextField(labelWithString: title)
            lbl.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
            lbl.alignment = .center
            lbl.lineBreakMode = .byTruncatingTail
            lbl.translatesAutoresizingMaskIntoConstraints = false
            labels.append(lbl)
            stack.addArrangedSubview(lbl)
        }

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        updateLabelColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        updateThumb(animated: false)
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

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        hoveredIndex = indexForPoint(pt)
        updateLabelColors()
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        updateLabelColors()
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard let idx = indexForPoint(pt), idx != selectedIndex else { return }
        selectedIndex = idx
        onSelect?(idx)
    }

    private func indexForPoint(_ pt: NSPoint) -> Int? {
        guard !segments.isEmpty, bounds.width > 0 else { return nil }
        let segW = bounds.width / CGFloat(segments.count)
        return max(0, min(segments.count - 1, Int(pt.x / segW)))
    }

    private func updateThumb(animated: Bool) {
        guard !segments.isEmpty, bounds.width > 4 else { return }
        let inset: CGFloat = 2
        let usableW = bounds.width - inset * 2
        let segW = usableW / CGFloat(segments.count)
        let frame = CGRect(
            x: inset + segW * CGFloat(selectedIndex),
            y: inset,
            width: segW,
            height: max(2, bounds.height - inset * 2)
        )
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.14 : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        thumbLayer.frame = frame
        CATransaction.commit()
    }

    private func updateLabelColors() {
        for (idx, lbl) in labels.enumerated() {
            if idx == selectedIndex {
                lbl.textColor = StudioTheme.textPrimary
            } else if idx == hoveredIndex {
                lbl.textColor = StudioTheme.textPrimary.withAlphaComponent(0.85)
            } else {
                lbl.textColor = StudioTheme.textSecondary
            }
        }
    }

    func teardown() {
        onSelect = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Settings Toggle Row

@MainActor
private final class CarbonToggleRow: NSView {
    private let titleLabel: NSTextField
    private let trackLayer = CALayer()
    private let knobLayer = CALayer()
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var onToggle: ((Bool) -> Void)?

    var isOn: Bool {
        didSet {
            if oldValue != isOn { updateSwitch(animated: true) }
        }
    }

    init(title: String, tooltip: String? = nil, isOn: Bool, onToggle: @escaping (Bool) -> Void) {
        self.isOn = isOn
        self.onToggle = onToggle
        self.titleLabel = NSTextField(labelWithString: title)
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = tooltip

        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        titleLabel.textColor = StudioTheme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        let switchHost = NSView()
        switchHost.wantsLayer = true
        switchHost.translatesAutoresizingMaskIntoConstraints = false
        addSubview(switchHost)

        trackLayer.cornerRadius = 8.5
        trackLayer.frame = CGRect(x: 0, y: 0, width: 30, height: 17)
        switchHost.layer?.addSublayer(trackLayer)

        knobLayer.cornerRadius = 6.5
        knobLayer.backgroundColor = NSColor.white.cgColor
        knobLayer.shadowColor = NSColor.black.cgColor
        knobLayer.shadowOpacity = 0.30
        knobLayer.shadowRadius = 1.5
        knobLayer.shadowOffset = CGSize(width: 0, height: -0.5)
        trackLayer.addSublayer(knobLayer)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 32),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: switchHost.leadingAnchor, constant: -8),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            switchHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            switchHost.centerYAnchor.constraint(equalTo: centerYAnchor),
            switchHost.widthAnchor.constraint(equalToConstant: 30),
            switchHost.heightAnchor.constraint(equalToConstant: 17),
        ])

        updateSwitch(animated: false)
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
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.035).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard bounds.contains(pt) else { return }
        isOn.toggle()
        onToggle?(isOn)
    }

    private func updateSwitch(animated: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.14 : 0.0)
        CATransaction.setAnimationTimingFunction(Motion.snappyOut)
        trackLayer.backgroundColor = isOn
            ? StudioTheme.accent.cgColor
            : NSColor.white.withAlphaComponent(0.16).cgColor
        knobLayer.frame = CGRect(x: isOn ? 15 : 2, y: 2, width: 13, height: 13)
        CATransaction.commit()
    }

    func teardown() {
        onToggle = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Command Action Row (Inside Group Card)

@MainActor
private final class CarbonCommandRow: NSView {
    private var onClick: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?

    init(
        title: String,
        symbol: String,
        accentColor: NSColor? = nil,
        showChevron: Bool = false,
        height: CGFloat = 34,
        onClick: @escaping () -> Void
    ) {
        self.onClick = onClick
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
            iconView.image = sym.withSymbolConfiguration(cfg)
        }
        iconView.contentTintColor = accentColor ?? StudioTheme.textSecondary
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 12, weight: accentColor != nil ? .medium : .regular)
        label.textColor = accentColor ?? StudioTheme.textPrimary
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(label)

        var constraints: [NSLayoutConstraint] = [
            heightAnchor.constraint(equalToConstant: height),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ]

        if showChevron {
            let chevron = NSImageView()
            if let sym = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
                chevron.image = sym.withSymbolConfiguration(cfg)
            }
            chevron.contentTintColor = StudioTheme.textTertiary
            chevron.translatesAutoresizingMaskIntoConstraints = false
            addSubview(chevron)
            constraints.append(contentsOf: [
                chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
                chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
                label.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -8),
            ])
        } else {
            constraints.append(label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -11))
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
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.045).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if bounds.contains(pt) { onClick?() }
    }

    func teardown() {
        onClick = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Grouped Carbon Container Card

@MainActor
private final class CarbonGroupCard: NSView {
    init(rows: [NSView], width: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = StudioTheme.elevated.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.hairline.cgColor

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        for (idx, row) in rows.enumerated() {
            if idx > 0 {
                let sep = NSView()
                sep.wantsLayer = true
                sep.layer?.backgroundColor = StudioTheme.hairline.cgColor
                sep.translatesAutoresizingMaskIntoConstraints = false
                stack.addArrangedSubview(sep)
                NSLayoutConstraint.activate([
                    sep.widthAnchor.constraint(equalToConstant: width - 24),
                    sep.heightAnchor.constraint(equalToConstant: 0.5),
                    sep.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 12),
                ])
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: width).isActive = true
        }

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Inline Subtle Button (Folder / Choose / Quit)

@MainActor
private final class CarbonInlineButton: NSView {
    private let titleLabel: NSTextField
    private var iconView: NSImageView?
    private let isBordered: Bool
    private let isDestructive: Bool
    private var onClick: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false

    init(
        title: String,
        symbol: String? = nil,
        fontSize: CGFloat = 11,
        isBordered: Bool = false,
        isDestructive: Bool = false,
        onClick: @escaping () -> Void
    ) {
        self.titleLabel = NSTextField(labelWithString: title)
        self.isBordered = isBordered
        self.isDestructive = isDestructive
        self.onClick = onClick
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous

        titleLabel.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        titleLabel.textColor = StudioTheme.textSecondary
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        var views: [NSView] = []
        if let symbol, let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let iv = NSImageView()
            let cfg = NSImage.SymbolConfiguration(pointSize: fontSize, weight: .medium)
            iv.image = sym.withSymbolConfiguration(cfg)
            iv.contentTintColor = StudioTheme.textSecondary
            iv.translatesAutoresizingMaskIntoConstraints = false
            self.iconView = iv
            views.append(iv)
        }
        views.append(titleLabel)

        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let hPad: CGFloat = isBordered ? 8 : 6
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: isBordered ? 22 : 24),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: hPad),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -hPad),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        applyState()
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
        applyState()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        applyState()
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if bounds.contains(pt) { onClick?() }
    }

    private func applyState() {
        if isHovered {
            layer?.backgroundColor = isDestructive
                ? StudioTheme.vermilion.withAlphaComponent(0.16).cgColor
                : StudioTheme.hover.cgColor
            layer?.borderWidth = isBordered ? 0.75 : 0
            layer?.borderColor = StudioTheme.hairlineHover.cgColor
            titleLabel.textColor = isDestructive ? StudioTheme.vermilion : StudioTheme.textPrimary
            iconView?.contentTintColor = isDestructive ? StudioTheme.vermilion : StudioTheme.textPrimary
        } else {
            layer?.backgroundColor = isBordered ? StudioTheme.recessed.cgColor : NSColor.clear.cgColor
            layer?.borderWidth = isBordered ? 0.75 : 0
            layer?.borderColor = StudioTheme.hairline.cgColor
            titleLabel.textColor = StudioTheme.textSecondary
            iconView?.contentTintColor = StudioTheme.textSecondary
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

// MARK: - Recent Capture Card (Light-Table Filmstrip Thumbnail + Hover Actions + Drag Out)

@MainActor
private final class RecentThumbCard: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
    private nonisolated static let dragQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.shotlite.recent.drag"
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 2
        return q
    }()

    private let item: RecentCapturesStore.Item
    private nonisolated let backingURL: URL
    private let thumbLayer = CALayer()
    private let overlayBar = NSView()
    private var hoverBtns: [GlassIconButton] = []
    private var trackingAreaRef: NSTrackingArea?
    private var mouseDownPoint: NSPoint?
    private var didStartDrag = false
    private var onCopy: ((RecentCapturesStore.Item) -> Void)?
    private var onBeautify: ((RecentCapturesStore.Item) -> Void)?

    init(
        item: RecentCapturesStore.Item,
        onCopy: @escaping (RecentCapturesStore.Item) -> Void,
        onBeautify: @escaping (RecentCapturesStore.Item) -> Void
    ) {
        self.item = item
        self.backingURL = item.tempPNGURL
        self.onCopy = onCopy
        self.onBeautify = onBeautify
        super.init(frame: .zero)

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = StudioTheme.elevated.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        thumbLayer.contents = item.thumbnail
        thumbLayer.contentsGravity = .resizeAspectFill
        thumbLayer.minificationFilter = .trilinear
        thumbLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        layer?.addSublayer(thumbLayer)

        if let badge = item.mediaBadge, !badge.isEmpty {
            let pill = NSView()
            pill.wantsLayer = true
            pill.layer?.cornerRadius = 4
            pill.layer?.cornerCurve = .continuous
            pill.layer?.backgroundColor = NSColor(calibratedWhite: 0.05, alpha: 0.84).cgColor
            pill.layer?.borderWidth = 0.5
            pill.layer?.borderColor = NSColor(calibratedWhite: 1.0, alpha: 0.16).cgColor
            pill.translatesAutoresizingMaskIntoConstraints = false

            let lbl = NSTextField(labelWithString: badge)
            lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)
            lbl.textColor = StudioTheme.textPrimary
            lbl.translatesAutoresizingMaskIntoConstraints = false
            pill.addSubview(lbl)
            addSubview(pill)

            NSLayoutConstraint.activate([
                lbl.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 4),
                lbl.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -4),
                lbl.topAnchor.constraint(equalTo: pill.topAnchor, constant: 1.5),
                lbl.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -1.5),
                pill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
                pill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            ])
        }

        overlayBar.wantsLayer = true
        overlayBar.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor
        overlayBar.alphaValue = 0
        overlayBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(overlayBar)

        let copyBtn = GlassIconButton(
            symbol: "doc.on.doc",
            tooltip: L10n.text(en: "Copy", tr: "Kopyala"),
            size: 22,
            iconPointSize: 10.5,
            iconBox: 12,
            cornerRadius: 5
        ) { [weak self] in
            guard let self else { return }
            self.onCopy?(self.item)
        }

        if item.isVideoOrGIF {
            hoverBtns = [copyBtn]
        } else {
            let beautifyBtn = GlassIconButton(
                symbol: "sparkles",
                tooltip: L10n.text(en: "Beautify Studio", tr: "Stüdyo Güzelleştir"),
                size: 22,
                iconPointSize: 10.5,
                iconBox: 12,
                cornerRadius: 5
            ) { [weak self] in
                guard let self else { return }
                self.onBeautify?(self.item)
            }
            hoverBtns = [copyBtn, beautifyBtn]
        }

        let stack = NSStackView(views: hoverBtns)
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        overlayBar.addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 60),
            overlayBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            overlayBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            overlayBar.topAnchor.constraint(equalTo: topAnchor),
            overlayBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: overlayBar.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: overlayBar.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        thumbLayer.frame = bounds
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
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.10
            overlayBar.animator().alphaValue = 1.0
        }
        layer?.borderColor = StudioTheme.hairlineHover.cgColor
    }

    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            overlayBar.animator().alphaValue = 0.0
        }
        layer?.borderColor = StudioTheme.hairlineStrong.cgColor
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let start = mouseDownPoint else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if hypot(pt.x - start.x, pt.y - start.y) > 4 {
            didStartDrag = true
            let dragItem: NSDraggingItem
            if item.isVideoOrGIF {
                let dragURL = item.savedURL ?? backingURL
                dragItem = NSDraggingItem(pasteboardWriter: dragURL as NSURL)
            } else {
                let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: self)
                dragItem = NSDraggingItem(pasteboardWriter: provider)
            }
            let preview = NSImage(cgImage: item.thumbnail, size: bounds.size)
            dragItem.setDraggingFrame(bounds, contents: preview)
            beginDraggingSession(with: [dragItem], event: event, source: self)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let wasDrag = didStartDrag
        mouseDownPoint = nil
        didStartDrag = false
        if !wasDrag {
            let pt = convert(event.locationInWindow, from: nil)
            if bounds.contains(pt) {
                onCopy?(item)
            }
        }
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
        guard let png = RecentCapturesStore.loadPNGData(from: backingURL) else {
            completionHandler(NSError(domain: "ShotLite", code: 2))
            return
        }
        do {
            try png.write(to: url, options: .atomic)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }

    func teardown() {
        onCopy = nil
        onBeautify = nil
        hoverBtns.forEach { $0.teardown() }
        hoverBtns.removeAll(keepingCapacity: false)
        thumbLayer.contents = nil
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
            trackingAreaRef = nil
        }
    }
}

// MARK: - Studio Sheet Root View (Neutral Carbon, Zero Layout Shift Between Tabs)

@MainActor
final class StudioSheetView: NSView {
    enum Tab {
        case capture
        case settings
    }

    private let callbacks: MenuBarPopoverController.Callbacks
    private let onRequestClose: () -> Void
    private let onLanguageReload: (() -> Void)?
    private var activeTab: Tab

    private let capturePage = NSStackView()
    private let settingsPage = NSStackView()
    private var tabControl: CarbonSegmentedControl?
    private var formatControl: CarbonSegmentedControl?
    private var clipFormatControl: CarbonSegmentedControl?
    private var languageControl: CarbonSegmentedControl?
    private var footerFolderButton: CarbonInlineButton?

    private var secretShieldRow: CarbonToggleRow?
    private var copyOnSaveRow: CarbonToggleRow?
    private var previewRow: CarbonToggleRow?
    private var soundRow: CarbonToggleRow?
    private var loginRow: CarbonToggleRow?

    private var interactiveSurfaces: [CarbonInteractiveSurface] = []
    private var commandRows: [CarbonCommandRow] = []
    private var toggleRows: [CarbonToggleRow] = []
    private var inlineButtons: [CarbonInlineButton] = []
    private var recentCards: [RecentThumbCard] = []

    init(
        width: CGFloat,
        ramText: String,
        activeHotKeys: Int,
        totalHotKeys: Int,
        initialTab: Tab,
        callbacks: MenuBarPopoverController.Callbacks,
        onRequestClose: @escaping () -> Void,
        onLanguageReload: (() -> Void)? = nil
    ) {
        self.callbacks = callbacks
        self.onRequestClose = onRequestClose
        self.onLanguageReload = onLanguageReload
        self.activeTab = initialTab
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 420))

        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = StudioTheme.canvas.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = StudioTheme.hairlineStrong.cgColor

        let header = buildHeader()
        let headerRule = makeHairline()
        let footer = buildFooter(ramText: ramText)

        let pagesHost = NSView()
        pagesHost.translatesAutoresizingMaskIntoConstraints = false

        let innerW = width - 24
        capturePage.orientation = .vertical
        capturePage.alignment = .leading
        capturePage.spacing = 10
        capturePage.translatesAutoresizingMaskIntoConstraints = false

        settingsPage.orientation = .vertical
        settingsPage.alignment = .leading
        settingsPage.spacing = 8
        settingsPage.translatesAutoresizingMaskIntoConstraints = false

        populateCapturePage(innerW: innerW)
        populateSettingsPage(innerW: innerW)

        capturePage.isHidden = (initialTab != .capture)
        settingsPage.isHidden = (initialTab != .settings)

        pagesHost.addSubview(capturePage)
        pagesHost.addSubview(settingsPage)

        addSubview(header)
        addSubview(headerRule)
        addSubview(pagesHost)
        addSubview(footer)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),

            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 46),

            headerRule.topAnchor.constraint(equalTo: header.bottomAnchor),
            headerRule.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerRule.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerRule.heightAnchor.constraint(equalToConstant: 0.5),

            pagesHost.topAnchor.constraint(equalTo: headerRule.bottomAnchor, constant: 12),
            pagesHost.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            pagesHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            // Both pages pin top + bottom<=host so sheet height equals max(capture, settings) -> ZERO layout shift!
            capturePage.topAnchor.constraint(equalTo: pagesHost.topAnchor),
            capturePage.leadingAnchor.constraint(equalTo: pagesHost.leadingAnchor),
            capturePage.trailingAnchor.constraint(equalTo: pagesHost.trailingAnchor),
            capturePage.bottomAnchor.constraint(lessThanOrEqualTo: pagesHost.bottomAnchor),

            settingsPage.topAnchor.constraint(equalTo: pagesHost.topAnchor),
            settingsPage.leadingAnchor.constraint(equalTo: pagesHost.leadingAnchor),
            settingsPage.trailingAnchor.constraint(equalTo: pagesHost.trailingAnchor),
            settingsPage.bottomAnchor.constraint(lessThanOrEqualTo: pagesHost.bottomAnchor),

            footer.topAnchor.constraint(equalTo: pagesHost.bottomAnchor, constant: 12),
            footer.leadingAnchor.constraint(equalTo: leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 34),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func switchTab(to tab: Tab) {
        guard tab != activeTab else { return }
        activeTab = tab
        tabControl?.selectedIndex = (tab == .capture) ? 0 : 1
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
            fade.duration = 0.09
            fade.timingFunction = Motion.snappyOut
            layer.add(fade, forKey: "shotlite.tabFade")
        }
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 48 { // Tab
            switchTab(to: activeTab == .capture ? .settings : .capture)
            return true
        }
        if flags == .command && key == "," {
            switchTab(to: .settings)
            return true
        }
        if flags == .command && key == "q" {
            onRequestClose()
            callbacks.onQuit()
            return true
        }
        guard activeTab == .capture, flags.isEmpty else { return false }
        switch key {
        case "1":
            onRequestClose(); callbacks.onAreaCapture(); return true
        case "2":
            onRequestClose(); callbacks.onWindowCapture(); return true
        case "3":
            onRequestClose(); callbacks.onFullScreen(); return true
        case "4":
            onRequestClose(); callbacks.onScrollingCapture(); return true
        case "5":
            onRequestClose(); callbacks.onDelayedCapture(); return true
        case "6":
            onRequestClose(); callbacks.onBeforeAfter(); return true
        case "7":
            onRequestClose(); callbacks.onScreenRuler(); return true
        case "8":
            onRequestClose(); callbacks.onOCRCapture(); return true
        case "9":
            onRequestClose(); callbacks.onEyedropper(); return true
        case "r":
            onRequestClose(); callbacks.onRecordClip(); return true
        default:
            return false
        }
    }

    // MARK: - Header

    private func buildHeader() -> NSView {
        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false

        let glyph = NSImageView()
        if let sym = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "ShotLite") {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
            glyph.image = sym.withSymbolConfiguration(cfg)
        }
        glyph.contentTintColor = StudioTheme.textPrimary
        glyph.translatesAutoresizingMaskIntoConstraints = false

        let wordmark = NSTextField(labelWithString: "ShotLite")
        wordmark.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        wordmark.textColor = StudioTheme.textPrimary
        wordmark.translatesAutoresizingMaskIntoConstraints = false

        let seg = CarbonSegmentedControl(
            segments: [
                L10n.text(en: "Capture", tr: "Yakala"),
                L10n.text(en: "Settings", tr: "Ayarlar"),
            ],
            initialIndex: activeTab == .capture ? 0 : 1,
            height: 24,
            fontSize: 11
        ) { [weak self] idx in
            self?.switchTab(to: idx == 0 ? .capture : .settings)
        }
        tabControl = seg

        bar.addSubview(glyph)
        bar.addSubview(wordmark)
        bar.addSubview(seg)

        NSLayoutConstraint.activate([
            glyph.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 13),
            glyph.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            wordmark.leadingAnchor.constraint(equalTo: glyph.trailingAnchor, constant: 7),
            wordmark.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            seg.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12),
            seg.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            seg.widthAnchor.constraint(equalToConstant: 146),
        ])

        return bar
    }

    // MARK: - Capture Tab

    private func populateCapturePage(innerW: CGFloat) {
        let prefs = Preferences.shared

        // 1. Primary Action — Area Capture + Studio Clip Recorder
        let areaRow = PrimaryCaptureRow(
            title: L10n.text(en: "Area Capture", tr: "Alan Yakala"),
            subtitle: L10n.text(en: "Drag region or press Space", tr: "Alan çiz veya Space ile pencere seç"),
            shortcut: prefs.areaHotKey.displayString
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onAreaCapture()
        }
        interactiveSurfaces.append(areaRow)
        capturePage.addArrangedSubview(areaRow)
        areaRow.widthAnchor.constraint(equalToConstant: innerW).isActive = true
        capturePage.setCustomSpacing(6, after: areaRow)

        let clipRow = ClipCaptureRow(
            title: L10n.text(en: "Record Clip", tr: "Klip Kaydet"),
            subtitle: L10n.text(en: "60 FPS MP4 or GIF · Clicks & Keys", tr: "60 FPS MP4 veya GIF · Tık & Kısayol"),
            formatBadge: prefs.clipFormat.displayName
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onRecordClip()
        }
        interactiveSurfaces.append(clipRow)
        capturePage.addArrangedSubview(clipRow)
        clipRow.widthAnchor.constraint(equalToConstant: innerW).isActive = true

        // 2. Four-up Core Modes: Window / Full Screen / Scrolling / Timer
        let windowTile = QuickModeTile(
            title: L10n.text(en: "Window", tr: "Pencere"),
            symbol: "macwindow"
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onWindowCapture()
        }
        let fullTile = QuickModeTile(
            title: L10n.text(en: "Full Screen", tr: "Tam Ekran"),
            symbol: "rectangle.inset.filled",
            shortcut: prefs.fullScreenHotKey.displayString
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onFullScreen()
        }
        let scrollTile = QuickModeTile(
            title: L10n.text(en: "Scrolling", tr: "Uzun Sayfa"),
            symbol: "arrow.up.and.down.text.horizontal"
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onScrollingCapture()
        }
        let timerTile = QuickModeTile(
            title: L10n.text(en: "Timer 3s", tr: "3 sn"),
            symbol: "timer"
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onDelayedCapture()
        }
        interactiveSurfaces.append(contentsOf: [windowTile, fullTile, scrollTile, timerTile])

        let modesRow = NSStackView(views: [windowTile, fullTile, scrollTile, timerTile])
        modesRow.orientation = .horizontal
        modesRow.distribution = .fillEqually
        modesRow.spacing = 6
        modesRow.translatesAutoresizingMaskIntoConstraints = false
        capturePage.addArrangedSubview(modesRow)
        modesRow.widthAnchor.constraint(equalToConstant: innerW).isActive = true

        // 3. Tools 2×2 Grid (Before/After takes top-left spotlight slot)
        let toolsHeader = makeSectionHeader(L10n.text(en: "TOOLS", tr: "ARAÇLAR"))
        capturePage.addArrangedSubview(toolsHeader)
        capturePage.setCustomSpacing(5, after: toolsHeader)

        let beforeAfterTile = ToolGridTile(
            title: L10n.text(en: "Before / After", tr: "Önce / Sonra"),
            subtitle: L10n.text(en: "Any 2 areas & diff", tr: "İstediğin 2 alanı kıyasla"),
            symbol: "rectangle.split.2x1"
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onBeforeAfter()
        }
        let rulerTile = ToolGridTile(
            title: L10n.text(en: "Screen Ruler", tr: "Ekran Cetveli"),
            subtitle: L10n.text(en: "Measure px & pt", tr: "Piksel mesafesi ölç"),
            symbol: "ruler"
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onScreenRuler()
        }
        let ocrTile = ToolGridTile(
            title: L10n.text(en: "Copy Text", tr: "Metin Kopyala"),
            subtitle: L10n.text(en: "OCR & QR · \(prefs.ocrHotKey.displayString)", tr: "OCR & QR · \(prefs.ocrHotKey.displayString)"),
            symbol: "text.viewfinder"
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onOCRCapture()
        }
        let colorTile = ToolGridTile(
            title: L10n.text(en: "Color Picker", tr: "Renk Seçici"),
            subtitle: L10n.text(en: "Sample HEX & RGB", tr: "HEX ve RGB kopyala"),
            symbol: "eyedropper.halffull"
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onEyedropper()
        }
        interactiveSurfaces.append(contentsOf: [beforeAfterTile, rulerTile, ocrTile, colorTile])

        let toolsRow1 = NSStackView(views: [beforeAfterTile, rulerTile])
        toolsRow1.orientation = .horizontal
        toolsRow1.distribution = .fillEqually
        toolsRow1.spacing = 7
        toolsRow1.translatesAutoresizingMaskIntoConstraints = false

        let toolsRow2 = NSStackView(views: [ocrTile, colorTile])
        toolsRow2.orientation = .horizontal
        toolsRow2.distribution = .fillEqually
        toolsRow2.spacing = 7
        toolsRow2.translatesAutoresizingMaskIntoConstraints = false

        let toolsGrid = NSStackView(views: [toolsRow1, toolsRow2])
        toolsGrid.orientation = .vertical
        toolsGrid.spacing = 7
        toolsGrid.translatesAutoresizingMaskIntoConstraints = false
        capturePage.addArrangedSubview(toolsGrid)
        NSLayoutConstraint.activate([
            toolsGrid.widthAnchor.constraint(equalToConstant: innerW),
            toolsRow1.widthAnchor.constraint(equalToConstant: innerW),
            toolsRow2.widthAnchor.constraint(equalToConstant: innerW),
        ])

        // 4. Recent Captures Light Table
        let recentHeader = makeSectionHeader(L10n.text(en: "RECENT", tr: "SON YAKALAMALAR"))
        capturePage.addArrangedSubview(recentHeader)
        capturePage.setCustomSpacing(5, after: recentHeader)

        let recentItems = RecentCapturesStore.shared.items
        if !recentItems.isEmpty {
            let tray = NSView()
            tray.wantsLayer = true
            tray.layer?.cornerRadius = 9
            tray.layer?.cornerCurve = .continuous
            tray.layer?.backgroundColor = StudioTheme.recessed.cgColor
            tray.layer?.borderWidth = 0.75
            tray.layer?.borderColor = StudioTheme.hairline.cgColor
            tray.translatesAutoresizingMaskIntoConstraints = false

            var slots: [NSView] = []
            for item in recentItems.prefix(3) {
                let card = RecentThumbCard(
                    item: item,
                    onCopy: { [weak self] picked in
                        self?.onRequestClose()
                        self?.callbacks.onCopyRecent(picked)
                    },
                    onBeautify: { [weak self] picked in
                        self?.onRequestClose()
                        self?.callbacks.onBeautifyRecent(picked)
                    }
                )
                recentCards.append(card)
                slots.append(card)
            }
            while slots.count < 3 {
                let placeholder = NSView()
                placeholder.wantsLayer = true
                placeholder.layer?.cornerRadius = 7
                placeholder.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.02).cgColor
                placeholder.layer?.borderWidth = 0.5
                placeholder.layer?.borderColor = StudioTheme.hairline.cgColor
                placeholder.translatesAutoresizingMaskIntoConstraints = false
                placeholder.heightAnchor.constraint(equalToConstant: 60).isActive = true
                slots.append(placeholder)
            }

            let strip = NSStackView(views: slots)
            strip.orientation = .horizontal
            strip.distribution = .fillEqually
            strip.spacing = 6
            strip.translatesAutoresizingMaskIntoConstraints = false
            tray.addSubview(strip)

            NSLayoutConstraint.activate([
                tray.widthAnchor.constraint(equalToConstant: innerW),
                strip.leadingAnchor.constraint(equalTo: tray.leadingAnchor, constant: 6),
                strip.trailingAnchor.constraint(equalTo: tray.trailingAnchor, constant: -6),
                strip.topAnchor.constraint(equalTo: tray.topAnchor, constant: 6),
                strip.bottomAnchor.constraint(equalTo: tray.bottomAnchor, constant: -6),
            ])
            capturePage.addArrangedSubview(tray)
        } else {
            let emptyTray = NSView()
            emptyTray.wantsLayer = true
            emptyTray.layer?.cornerRadius = 9
            emptyTray.layer?.cornerCurve = .continuous
            emptyTray.layer?.backgroundColor = StudioTheme.recessed.cgColor
            emptyTray.layer?.borderWidth = 0.75
            emptyTray.layer?.borderColor = StudioTheme.hairline.cgColor
            emptyTray.translatesAutoresizingMaskIntoConstraints = false

            let iconView = NSImageView()
            if let sym = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
                iconView.image = sym.withSymbolConfiguration(cfg)
            }
            iconView.contentTintColor = StudioTheme.textTertiary
            iconView.translatesAutoresizingMaskIntoConstraints = false

            let emptyLabel = NSTextField(labelWithString: L10n.text(
                en: "Recent captures appear here",
                tr: "Son yakalamalar burada görünür"
            ))
            emptyLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            emptyLabel.textColor = StudioTheme.textTertiary
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false

            let row = NSStackView(views: [iconView, emptyLabel])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 7
            row.translatesAutoresizingMaskIntoConstraints = false
            emptyTray.addSubview(row)

            NSLayoutConstraint.activate([
                emptyTray.widthAnchor.constraint(equalToConstant: innerW),
                emptyTray.heightAnchor.constraint(equalToConstant: 72),
                row.centerXAnchor.constraint(equalTo: emptyTray.centerXAnchor),
                row.centerYAnchor.constraint(equalTo: emptyTray.centerYAnchor),
            ])
            capturePage.addArrangedSubview(emptyTray)
        }

        // 5. Conditional Pin Controls (Unlock Ghost Pins & Close All Pins)
        var pinRows: [NSView] = []
        if PinManager.shared.hasGhostPins {
            let unlockRow = CarbonCommandRow(
                title: L10n.text(en: "Unlock Ghost Overlay Pins", tr: "Hayalet Şablon Kilidini Aç"),
                symbol: "lock.open.fill",
                accentColor: StudioTheme.amber,
                height: 34
            ) { [weak self] in
                self?.onRequestClose()
                self?.callbacks.onUnlockGhostPins()
            }
            commandRows.append(unlockRow)
            pinRows.append(unlockRow)
        }
        let pinCount = PinManager.shared.activeCount
        if pinCount > 0 {
            let closePinsRow = CarbonCommandRow(
                title: L10n.text(en: "Close pinned images (\(pinCount))", tr: "Sabit görselleri kapat (\(pinCount))"),
                symbol: "pin.slash",
                height: 34
            ) { [weak self] in
                self?.onRequestClose()
                self?.callbacks.onCloseAllPins()
            }
            commandRows.append(closePinsRow)
            pinRows.append(closePinsRow)
        }
        if !pinRows.isEmpty {
            capturePage.addArrangedSubview(CarbonGroupCard(rows: pinRows, width: innerW))
        }
    }

    // MARK: - Settings Tab

    private func populateSettingsPage(innerW: CGFloat) {
        let prefs = Preferences.shared

        // 1. OUTPUT
        let outputHeader = makeSectionHeader(L10n.text(en: "OUTPUT", tr: "ÇIKTI"))
        settingsPage.addArrangedSubview(outputHeader)
        settingsPage.setCustomSpacing(4, after: outputHeader)

        let formatRow = NSView()
        formatRow.translatesAutoresizingMaskIntoConstraints = false
        let formatTitle = NSTextField(labelWithString: L10n.text(en: "File Format", tr: "Dosya Formatı"))
        formatTitle.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        formatTitle.textColor = StudioTheme.textPrimary
        formatTitle.translatesAutoresizingMaskIntoConstraints = false

        let formatSeg = CarbonSegmentedControl(
            segments: ["PNG", "JPEG"],
            initialIndex: prefs.imageFormat == .png ? 0 : 1,
            height: 22,
            fontSize: 10.5
        ) { [weak self] idx in
            Preferences.shared.imageFormat = (idx == 0) ? .png : .jpeg
            self?.syncSettingsState()
        }
        formatControl = formatSeg

        formatRow.addSubview(formatTitle)
        formatRow.addSubview(formatSeg)
        NSLayoutConstraint.activate([
            formatRow.heightAnchor.constraint(equalToConstant: 33),
            formatTitle.leadingAnchor.constraint(equalTo: formatRow.leadingAnchor, constant: 12),
            formatTitle.centerYAnchor.constraint(equalTo: formatRow.centerYAnchor),
            formatSeg.trailingAnchor.constraint(equalTo: formatRow.trailingAnchor, constant: -10),
            formatSeg.centerYAnchor.constraint(equalTo: formatRow.centerYAnchor),
            formatSeg.widthAnchor.constraint(equalToConstant: 104),
        ])

        let clipFormatRow = NSView()
        clipFormatRow.translatesAutoresizingMaskIntoConstraints = false
        let clipFormatTitle = NSTextField(labelWithString: L10n.text(en: "Clip Format", tr: "Klip Formatı"))
        clipFormatTitle.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        clipFormatTitle.textColor = StudioTheme.textPrimary
        clipFormatTitle.translatesAutoresizingMaskIntoConstraints = false

        let clipFormatSeg = CarbonSegmentedControl(
            segments: ["MP4", "GIF"],
            initialIndex: prefs.clipFormat == .mp4 ? 0 : 1,
            height: 22,
            fontSize: 10.5
        ) { [weak self] idx in
            Preferences.shared.clipFormat = (idx == 0) ? .mp4 : .gif
            self?.syncSettingsState()
        }
        clipFormatControl = clipFormatSeg

        clipFormatRow.addSubview(clipFormatTitle)
        clipFormatRow.addSubview(clipFormatSeg)
        NSLayoutConstraint.activate([
            clipFormatRow.heightAnchor.constraint(equalToConstant: 33),
            clipFormatTitle.leadingAnchor.constraint(equalTo: clipFormatRow.leadingAnchor, constant: 12),
            clipFormatTitle.centerYAnchor.constraint(equalTo: clipFormatRow.centerYAnchor),
            clipFormatSeg.trailingAnchor.constraint(equalTo: clipFormatRow.trailingAnchor, constant: -10),
            clipFormatSeg.centerYAnchor.constraint(equalTo: clipFormatRow.centerYAnchor),
            clipFormatSeg.widthAnchor.constraint(equalToConstant: 104),
        ])

        let folderRow = NSView()
        folderRow.translatesAutoresizingMaskIntoConstraints = false
        let folderTitle = NSTextField(labelWithString: L10n.text(en: "Save Folder", tr: "Kayıt Klasörü"))
        folderTitle.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        folderTitle.textColor = StudioTheme.textPrimary
        folderTitle.translatesAutoresizingMaskIntoConstraints = false

        let folderPath = NSTextField(labelWithString: prefs.saveFolderURL.lastPathComponent)
        folderPath.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        folderPath.textColor = StudioTheme.textTertiary
        folderPath.lineBreakMode = .byTruncatingMiddle
        folderPath.translatesAutoresizingMaskIntoConstraints = false

        let folderTextStack = NSStackView(views: [folderTitle, folderPath])
        folderTextStack.orientation = .vertical
        folderTextStack.alignment = .leading
        folderTextStack.spacing = 0.5
        folderTextStack.translatesAutoresizingMaskIntoConstraints = false

        let chooseBtn = CarbonInlineButton(title: L10n.text(en: "Choose…", tr: "Seç…"), fontSize: 10.5, isBordered: true) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onChooseFolder()
        }
        let openBtn = CarbonInlineButton(title: "Finder", fontSize: 10.5, isBordered: true) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onOpenFolder()
        }
        inlineButtons.append(contentsOf: [chooseBtn, openBtn])

        let folderActions = NSStackView(views: [chooseBtn, openBtn])
        folderActions.orientation = .horizontal
        folderActions.spacing = 5
        folderActions.translatesAutoresizingMaskIntoConstraints = false

        folderRow.addSubview(folderTextStack)
        folderRow.addSubview(folderActions)
        NSLayoutConstraint.activate([
            folderRow.heightAnchor.constraint(equalToConstant: 38),
            folderTextStack.leadingAnchor.constraint(equalTo: folderRow.leadingAnchor, constant: 12),
            folderTextStack.trailingAnchor.constraint(lessThanOrEqualTo: folderActions.leadingAnchor, constant: -8),
            folderTextStack.centerYAnchor.constraint(equalTo: folderRow.centerYAnchor),
            folderActions.trailingAnchor.constraint(equalTo: folderRow.trailingAnchor, constant: -10),
            folderActions.centerYAnchor.constraint(equalTo: folderRow.centerYAnchor),
        ])

        settingsPage.addArrangedSubview(CarbonGroupCard(rows: [formatRow, clipFormatRow, folderRow], width: innerW))

        // 2. PRIVACY & BEHAVIOR
        let privHeader = makeSectionHeader(L10n.text(en: "PRIVACY & BEHAVIOR", tr: "GİZLİLİK VE DAVRANIŞ"))
        settingsPage.addArrangedSubview(privHeader)
        settingsPage.setCustomSpacing(4, after: privHeader)

        let shieldRow = CarbonToggleRow(
            title: L10n.text(en: "Secret Shield (Auto-Detect PII)", tr: "Gizli Veri Kalkanı (Otomatik Tespit)"),
            tooltip: L10n.text(
                en: "Warns in Quick Preview if API keys, emails, JWTs, or IBANs are visible so you can redact & re-copy in one click.",
                tr: "API anahtarı, e-posta, JWT veya IBAN görünüyorsa Hızlı Önizleme'de uyarır ve tek tıkla sansürler."
            ),
            isOn: prefs.secretShieldEnabled
        ) { isOn in
            Preferences.shared.secretShieldEnabled = isOn
        }
        secretShieldRow = shieldRow

        let copyRow = CarbonToggleRow(
            title: L10n.text(en: "Copy to Clipboard on Save", tr: "Kaydederken Panoya Kopyala"),
            isOn: prefs.copyOnSave
        ) { isOn in
            Preferences.shared.copyOnSave = isOn
        }
        copyOnSaveRow = copyRow

        let previewToggle = CarbonToggleRow(
            title: L10n.text(en: "Quick Preview Card", tr: "Hızlı Önizleme Kartı"),
            isOn: prefs.showQuickPreview
        ) { isOn in
            Preferences.shared.showQuickPreview = isOn
        }
        previewRow = previewToggle

        let soundToggle = CarbonToggleRow(
            title: L10n.text(en: "Shutter Sound", tr: "Deklanşör Sesi"),
            isOn: prefs.playSound
        ) { isOn in
            Preferences.shared.playSound = isOn
        }
        soundRow = soundToggle

        let loginToggle = CarbonToggleRow(
            title: L10n.text(en: "Launch at Login", tr: "Girişte Otomatik Başlat"),
            isOn: prefs.launchAtLogin
        ) { [weak self] _ in
            self?.callbacks.onToggleLaunchAtLogin()
            self?.syncSettingsState()
        }
        loginRow = loginToggle

        toggleRows = [shieldRow, copyRow, previewToggle, soundToggle, loginToggle]
        settingsPage.addArrangedSubview(CarbonGroupCard(rows: toggleRows, width: innerW))

        // 3. GENERAL
        let genHeader = makeSectionHeader(L10n.text(en: "GENERAL", tr: "GENEL"))
        settingsPage.addArrangedSubview(genHeader)
        settingsPage.setCustomSpacing(4, after: genHeader)

        let languageRow = NSView()
        languageRow.translatesAutoresizingMaskIntoConstraints = false
        let languageTitle = NSTextField(labelWithString: L10n.text(en: "Language", tr: "Dil"))
        languageTitle.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        languageTitle.textColor = StudioTheme.textPrimary
        languageTitle.translatesAutoresizingMaskIntoConstraints = false

        let languages: [AppLanguage] = [.system, .english, .turkish]
        let langIndex = languages.firstIndex(of: prefs.appLanguage) ?? 0
        let langSeg = CarbonSegmentedControl(
            segments: languages.map(\.shortLabel),
            initialIndex: langIndex,
            height: 22,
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
            languageRow.heightAnchor.constraint(equalToConstant: 33),
            languageTitle.leadingAnchor.constraint(equalTo: languageRow.leadingAnchor, constant: 12),
            languageTitle.centerYAnchor.constraint(equalTo: languageRow.centerYAnchor),
            langSeg.trailingAnchor.constraint(equalTo: languageRow.trailingAnchor, constant: -10),
            langSeg.centerYAnchor.constraint(equalTo: languageRow.centerYAnchor),
            langSeg.widthAnchor.constraint(equalToConstant: 124),
        ])

        let shortcutsRow = CarbonCommandRow(
            title: L10n.text(en: "Keyboard Shortcuts", tr: "Klavye Kısayolları"),
            symbol: "keyboard",
            showChevron: true,
            height: 33
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onOpenShortcuts()
        }
        commandRows.append(shortcutsRow)

        settingsPage.addArrangedSubview(CarbonGroupCard(rows: [languageRow, shortcutsRow], width: innerW))
    }

    // MARK: - Footer Rail

    private func buildFooter(ramText: String) -> NSView {
        let rail = NSView()
        rail.wantsLayer = true
        rail.layer?.backgroundColor = StudioTheme.footer.cgColor
        rail.translatesAutoresizingMaskIntoConstraints = false

        let topRule = makeHairline()
        rail.addSubview(topRule)

        let prefs = Preferences.shared
        let folderBtn = CarbonInlineButton(
            title: "\(prefs.saveFolderURL.lastPathComponent) · \(prefs.imageFormat.rawValue.uppercased())",
            symbol: "folder",
            fontSize: 10.5
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onOpenFolder()
        }
        folderBtn.toolTip = L10n.text(en: "Open save folder in Finder", tr: "Kayıt klasörünü Finder'da aç")
        footerFolderButton = folderBtn

        let vSep = NSView()
        vSep.wantsLayer = true
        vSep.layer?.backgroundColor = StudioTheme.hairline.cgColor
        vSep.translatesAutoresizingMaskIntoConstraints = false

        let ramLabel = NSTextField(labelWithString: ramText)
        ramLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        ramLabel.textColor = StudioTheme.textTertiary
        ramLabel.translatesAutoresizingMaskIntoConstraints = false

        let quitBtn = CarbonInlineButton(
            title: L10n.text(en: "Quit", tr: "Çık"),
            fontSize: 10.5,
            isDestructive: true
        ) { [weak self] in
            self?.onRequestClose()
            self?.callbacks.onQuit()
        }
        inlineButtons.append(contentsOf: [folderBtn, quitBtn])

        rail.addSubview(folderBtn)
        rail.addSubview(vSep)
        rail.addSubview(ramLabel)
        rail.addSubview(quitBtn)

        NSLayoutConstraint.activate([
            topRule.topAnchor.constraint(equalTo: rail.topAnchor),
            topRule.leadingAnchor.constraint(equalTo: rail.leadingAnchor),
            topRule.trailingAnchor.constraint(equalTo: rail.trailingAnchor),
            topRule.heightAnchor.constraint(equalToConstant: 0.5),

            folderBtn.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: 8),
            folderBtn.centerYAnchor.constraint(equalTo: rail.centerYAnchor),

            vSep.leadingAnchor.constraint(equalTo: folderBtn.trailingAnchor, constant: 4),
            vSep.centerYAnchor.constraint(equalTo: rail.centerYAnchor),
            vSep.widthAnchor.constraint(equalToConstant: 0.5),
            vSep.heightAnchor.constraint(equalToConstant: 11),

            ramLabel.leadingAnchor.constraint(equalTo: vSep.trailingAnchor, constant: 8),
            ramLabel.centerYAnchor.constraint(equalTo: rail.centerYAnchor),
            ramLabel.trailingAnchor.constraint(lessThanOrEqualTo: quitBtn.leadingAnchor, constant: -8),

            quitBtn.trailingAnchor.constraint(equalTo: rail.trailingAnchor, constant: -8),
            quitBtn.centerYAnchor.constraint(equalTo: rail.centerYAnchor),
        ])

        return rail
    }

    private func syncSettingsState() {
        let prefs = Preferences.shared
        formatControl?.selectedIndex = (prefs.imageFormat == .png) ? 0 : 1
        clipFormatControl?.selectedIndex = (prefs.clipFormat == .mp4) ? 0 : 1
        let languages: [AppLanguage] = [.system, .english, .turkish]
        languageControl?.selectedIndex = languages.firstIndex(of: prefs.appLanguage) ?? 0
        secretShieldRow?.isOn = prefs.secretShieldEnabled
        copyOnSaveRow?.isOn = prefs.copyOnSave
        previewRow?.isOn = prefs.showQuickPreview
        soundRow?.isOn = prefs.playSound
        loginRow?.isOn = prefs.launchAtLogin
        footerFolderButton?.setTitle(
            "\(prefs.saveFolderURL.lastPathComponent) · \(prefs.imageFormat.rawValue.uppercased())"
        )
    }

    private func makeSectionHeader(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: StudioTheme.textTertiary,
            .kern: 0.75,
        ]
        label.attributedStringValue = NSAttributedString(string: text, attributes: attrs)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func makeHairline() -> NSView {
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = StudioTheme.hairline.cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        return line
    }

    func teardown() {
        tabControl?.teardown()
        tabControl = nil
        formatControl?.teardown()
        formatControl = nil
        clipFormatControl?.teardown()
        clipFormatControl = nil
        languageControl?.teardown()
        languageControl = nil
        interactiveSurfaces.forEach { $0.teardown() }
        interactiveSurfaces.removeAll(keepingCapacity: false)
        commandRows.forEach { $0.teardown() }
        commandRows.removeAll(keepingCapacity: false)
        toggleRows.forEach { $0.teardown() }
        toggleRows.removeAll(keepingCapacity: false)
        inlineButtons.forEach { $0.teardown() }
        inlineButtons.removeAll(keepingCapacity: false)
        recentCards.forEach { $0.teardown() }
        recentCards.removeAll(keepingCapacity: false)
        footerFolderButton = nil
        secretShieldRow = nil
        copyOnSaveRow = nil
        previewRow = nil
        soundRow = nil
        loginRow = nil
    }
}
