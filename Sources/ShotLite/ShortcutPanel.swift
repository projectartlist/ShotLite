import AppKit
import QuartzCore
import ShotLiteCore

/// Polished on-demand multi-shortcut recorder panel with live keycap rendering & 1-click presets.
/// Allocated strictly when opened and destroyed completely on close (0 KB idle RAM).
@MainActor
final class ShortcutPanelController: NSObject, NSWindowDelegate {
    enum ShortcutTarget: Int, CaseIterable {
        case area = 0
        case ocr = 1
        case fullScreen = 2

        var title: String {
            switch self {
            case .area:       return L10n.text(en: "Area Capture", tr: "Alan Yakala")
            case .ocr:        return L10n.text(en: "OCR Text", tr: "OCR Metin")
            case .fullScreen: return L10n.text(en: "Full Screen", tr: "Tam Ekran")
            }
        }

        var defaultSpec: HotKeySpec {
            switch self {
            case .area:       return .defaultAreaCapture
            case .ocr:        return .defaultOCRCapture
            case .fullScreen: return .defaultFullScreenCapture
            }
        }
    }

    private var panel: NSPanel?
    private var monitor: Any?
    private var selectedTarget: ShortcutTarget = .area
    private var currentSpecs: [ShortcutTarget: HotKeySpec] = [:]
    private var onChange: ((ShortcutTarget, HotKeySpec) -> Bool)?
    private var onClose: (() -> Void)?

    private var targetSelector: NSSegmentedControl?
    private var keycapStack: NSStackView?
    private var keycapBox: NSView?
    private var statusLabel: NSTextField?
    private var resetButton: NSButton?

    func show(
        area: HotKeySpec,
        ocr: HotKeySpec,
        fullScreen: HotKeySpec,
        onChange: @escaping (ShortcutTarget, HotKeySpec) -> Bool,
        onClose: @escaping () -> Void
    ) {
        self.currentSpecs = [
            .area: area,
            .ocr: ocr,
            .fullScreen: fullScreen,
        ]
        self.selectedTarget = .area
        self.onChange = onChange
        self.onClose = onClose

        let width: CGFloat = 396
        let height: CGFloat = 258

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = L10n.text(en: "ShotLite Shortcuts", tr: "ShotLite Kısayolları")
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.center()

        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.appearance = NSAppearance(named: .darkAqua)

        let obsidianTint = NSView(frame: bg.bounds)
        obsidianTint.autoresizingMask = [.width, .height]
        obsidianTint.wantsLayer = true
        obsidianTint.layer?.backgroundColor = NSColor(srgbRed: 0.082, green: 0.088, blue: 0.106, alpha: 0.93).cgColor
        bg.addSubview(obsidianTint)

        let segmented = NSSegmentedControl(
            labels: ShortcutTarget.allCases.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(targetChanged(_:))
        )
        segmented.selectedSegment = 0
        segmented.translatesAutoresizingMaskIntoConstraints = false
        self.targetSelector = segmented

        let instruction = NSTextField(labelWithString: L10n.text(
            en: "Press a new key combination (or pick a preset below):",
            tr: "Yeni tuş kombinasyonuna basın (veya alttan hazır seçin):"
        ))
        instruction.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        instruction.textColor = NSColor.white.withAlphaComponent(0.78)
        instruction.alignment = .center
        instruction.translatesAutoresizingMaskIntoConstraints = false

        let keyBox = NSView()
        keyBox.wantsLayer = true
        keyBox.layer?.cornerRadius = 12
        keyBox.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        keyBox.layer?.borderWidth = 1.0
        keyBox.layer?.borderColor = NSColor(srgbRed: 0.20, green: 0.65, blue: 1.0, alpha: 0.55).cgColor
        keyBox.translatesAutoresizingMaskIntoConstraints = false
        self.keycapBox = keyBox

        let capStack = NSStackView()
        capStack.orientation = .horizontal
        capStack.alignment = .centerY
        capStack.spacing = 8
        capStack.translatesAutoresizingMaskIntoConstraints = false
        keyBox.addSubview(capStack)
        self.keycapStack = capStack

        let legend = NSTextField(labelWithString: "⌥ Option (Alt)   ·   ⇧ Shift   ·   ⌘ Command   ·   ⌃ Control")
        legend.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        legend.textColor = NSColor.white.withAlphaComponent(0.48)
        legend.alignment = .center
        legend.translatesAutoresizingMaskIntoConstraints = false

        // 1-click quick preset buttons
        let presetSpecs: [(String, HotKeySpec)] = [
            ("⌥⇧A", HotKeySpec(keyCode: 0, carbonModifiers: HotKeySpec.optionMask | HotKeySpec.shiftMask)),
            ("⌘⇧2", HotKeySpec(keyCode: 19, carbonModifiers: HotKeySpec.cmdMask | HotKeySpec.shiftMask)),
            ("⌃⇧A", HotKeySpec(keyCode: 0, carbonModifiers: HotKeySpec.controlMask | HotKeySpec.shiftMask)),
            ("⌥⌘A", HotKeySpec(keyCode: 0, carbonModifiers: HotKeySpec.optionMask | HotKeySpec.cmdMask)),
        ]
        var presetButtons: [NSView] = []
        let presetTag = NSTextField(labelWithString: L10n.text(en: "Quick:", tr: "Hızlı:"))
        presetTag.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        presetTag.textColor = NSColor.white.withAlphaComponent(0.56)
        presetButtons.append(presetTag)

        for (idx, item) in presetSpecs.enumerated() {
            let btn = NSButton(title: item.0, target: self, action: #selector(presetTapped(_:)))
            btn.tag = idx
            btn.bezelStyle = .recessed
            btn.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
            presetButtons.append(btn)
        }
        let presetRow = NSStackView(views: presetButtons)
        presetRow.orientation = .horizontal
        presetRow.alignment = .centerY
        presetRow.spacing = 6
        presetRow.translatesAutoresizingMaskIntoConstraints = false

        let status = NSTextField(labelWithString: L10n.text(
            en: "● Listening for shortcut — press keys to save",
            tr: "● Kısayol dinleniyor — kaydetmek için tuşlara basın"
        ))
        status.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        status.textColor = NSColor(srgbRed: 0.30, green: 0.85, blue: 0.45, alpha: 0.92)
        status.alignment = .center
        status.translatesAutoresizingMaskIntoConstraints = false
        self.statusLabel = status

        let resetBtn = NSButton(title: L10n.text(en: "Default", tr: "Varsayılan"), target: self, action: #selector(handleReset))
        resetBtn.bezelStyle = .rounded
        resetBtn.translatesAutoresizingMaskIntoConstraints = false
        self.resetButton = resetBtn

        let closeBtn = NSButton(title: L10n.text(en: "Done", tr: "Tamam"), target: self, action: #selector(handleClose))
        closeBtn.bezelStyle = .rounded
        closeBtn.keyEquivalent = "\r"
        closeBtn.translatesAutoresizingMaskIntoConstraints = false

        let buttonRow = NSStackView(views: [resetBtn, closeBtn])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 10
        buttonRow.translatesAutoresizingMaskIntoConstraints = false

        bg.addSubview(segmented)
        bg.addSubview(instruction)
        bg.addSubview(keyBox)
        bg.addSubview(legend)
        bg.addSubview(presetRow)
        bg.addSubview(status)
        bg.addSubview(buttonRow)

        NSLayoutConstraint.activate([
            segmented.topAnchor.constraint(equalTo: bg.topAnchor, constant: 34),
            segmented.centerXAnchor.constraint(equalTo: bg.centerXAnchor),

            instruction.topAnchor.constraint(equalTo: segmented.bottomAnchor, constant: 12),
            instruction.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 16),
            instruction.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -16),

            keyBox.topAnchor.constraint(equalTo: instruction.bottomAnchor, constant: 10),
            keyBox.centerXAnchor.constraint(equalTo: bg.centerXAnchor),
            keyBox.widthAnchor.constraint(greaterThanOrEqualToConstant: 186),
            keyBox.heightAnchor.constraint(equalToConstant: 48),

            capStack.centerXAnchor.constraint(equalTo: keyBox.centerXAnchor),
            capStack.centerYAnchor.constraint(equalTo: keyBox.centerYAnchor),
            capStack.leadingAnchor.constraint(greaterThanOrEqualTo: keyBox.leadingAnchor, constant: 16),
            capStack.trailingAnchor.constraint(lessThanOrEqualTo: keyBox.trailingAnchor, constant: -16),

            legend.topAnchor.constraint(equalTo: keyBox.bottomAnchor, constant: 7),
            legend.centerXAnchor.constraint(equalTo: bg.centerXAnchor),

            presetRow.topAnchor.constraint(equalTo: legend.bottomAnchor, constant: 11),
            presetRow.centerXAnchor.constraint(equalTo: bg.centerXAnchor),

            status.topAnchor.constraint(equalTo: presetRow.bottomAnchor, constant: 9),
            status.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 16),
            status.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -16),

            buttonRow.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -14),
            buttonRow.centerXAnchor.constraint(equalTo: bg.centerXAnchor),
        ])

        panel.contentView = bg
        self.panel = panel

        refreshKeycaps(animatePulse: false)

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleRecordedKey(event)
        }
    }

    private func refreshKeycaps(animatePulse: Bool) {
        guard let stack = keycapStack else { return }
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let spec = currentSpecs[selectedTarget] ?? selectedTarget.defaultSpec
        for token in spec.keycapTokens {
            let cap = makeKeycapView(token)
            stack.addArrangedSubview(cap)
        }

        resetButton?.title = L10n.text(
            en: "Default (\(selectedTarget.defaultSpec.displayString))",
            tr: "Varsayılan (\(selectedTarget.defaultSpec.displayString))"
        )

        if animatePulse, let box = keycapBox, let layer = box.layer {
            box.layoutSubtreeIfNeeded()
            Motion.animateSpringBounce(layer, bounds: box.bounds, peakScale: 1.07)
        }
    }

    private func makeKeycapView(_ token: String) -> NSView {
        let cap = NSView()
        cap.wantsLayer = true
        cap.layer?.cornerRadius = 7
        cap.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        cap.layer?.borderWidth = 0.85
        cap.layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        cap.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: token)
        label.font = NSFont.monospacedSystemFont(ofSize: 16, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        cap.addSubview(label)

        NSLayoutConstraint.activate([
            cap.widthAnchor.constraint(greaterThanOrEqualToConstant: 32),
            cap.heightAnchor.constraint(equalToConstant: 32),
            label.leadingAnchor.constraint(equalTo: cap.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: cap.trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: cap.centerYAnchor),
        ])
        return cap
    }

    private func applyNewSpec(_ spec: HotKeySpec) {
        let ok = onChange?(selectedTarget, spec) ?? false
        if ok {
            currentSpecs[selectedTarget] = spec
            refreshKeycaps(animatePulse: true)
            statusLabel?.stringValue = L10n.text(
                en: "✓ \(selectedTarget.title) saved: \(spec.displayString)",
                tr: "✓ \(selectedTarget.title) kaydedildi: \(spec.displayString)"
            )
            statusLabel?.textColor = NSColor(srgbRed: 0.25, green: 0.88, blue: 0.45, alpha: 1.0)
        } else {
            NSSound.beep()
            statusLabel?.stringValue = L10n.text(
                en: "⚠ \(spec.displayString) is already used by another app",
                tr: "⚠ \(spec.displayString) başka bir uygulama tarafından kullanılıyor"
            )
            statusLabel?.textColor = NSColor(srgbRed: 1.0, green: 0.78, blue: 0.15, alpha: 1.0)
        }
    }

    private func handleRecordedKey(_ event: NSEvent) -> NSEvent? {
        if event.keyCode == 53 { // Escape closes without changing
            closePanel()
            return nil
        }

        // Ignore pure modifier presses
        let pureModifiers: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        if pureModifiers.contains(event.keyCode) {
            return nil
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= HotKeySpec.cmdMask }
        if flags.contains(.shift)   { carbon |= HotKeySpec.shiftMask }
        if flags.contains(.option)  { carbon |= HotKeySpec.optionMask }
        if flags.contains(.control) { carbon |= HotKeySpec.controlMask }

        // Require at least one primary modifier (⌘, ⌥, or ⌃) so normal typing isn't hijacked.
        let hasPrimaryMod = (carbon & (HotKeySpec.cmdMask | HotKeySpec.optionMask | HotKeySpec.controlMask)) != 0
        guard hasPrimaryMod else {
            NSSound.beep()
            statusLabel?.stringValue = L10n.text(
                en: "⚠ Include at least one ⌘, ⌥, or ⌃ modifier key",
                tr: "⚠ En az bir ⌘, ⌥ veya ⌃ tuşu ekleyin"
            )
            statusLabel?.textColor = NSColor(srgbRed: 1.0, green: 0.78, blue: 0.15, alpha: 1.0)
            return nil
        }

        let spec = HotKeySpec(keyCode: UInt32(event.keyCode), carbonModifiers: carbon)
        applyNewSpec(spec)
        return nil
    }

    @objc private func targetChanged(_ sender: NSSegmentedControl) {
        if let next = ShortcutTarget(rawValue: sender.selectedSegment) {
            selectedTarget = next
            refreshKeycaps(animatePulse: false)
            statusLabel?.stringValue = L10n.text(
                en: "● Press keys for \(next.title)",
                tr: "● \(next.title) için tuşlara basın"
            )
            statusLabel?.textColor = NSColor(srgbRed: 0.35, green: 0.80, blue: 1.0, alpha: 0.95)
        }
    }

    @objc private func presetTapped(_ sender: NSButton) {
        let presets: [HotKeySpec] = [
            HotKeySpec(keyCode: 0, carbonModifiers: HotKeySpec.optionMask | HotKeySpec.shiftMask),
            HotKeySpec(keyCode: 19, carbonModifiers: HotKeySpec.cmdMask | HotKeySpec.shiftMask),
            HotKeySpec(keyCode: 0, carbonModifiers: HotKeySpec.controlMask | HotKeySpec.shiftMask),
            HotKeySpec(keyCode: 0, carbonModifiers: HotKeySpec.optionMask | HotKeySpec.cmdMask),
        ]
        guard sender.tag >= 0, sender.tag < presets.count else { return }
        applyNewSpec(presets[sender.tag])
    }

    @objc private func handleReset() {
        applyNewSpec(selectedTarget.defaultSpec)
    }

    @objc private func handleClose() {
        closePanel()
    }

    func closePanel() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        panel?.delegate = nil
        panel?.releaseBackingStoreAndClose()
        panel = nil
        CATransaction.flush()
        MemoryStats.reclaimUnusedMemory()
        targetSelector = nil
        keycapStack = nil
        keycapBox = nil
        statusLabel = nil
        resetButton = nil
        let done = onClose
        onClose = nil
        onChange = nil
        done?()
    }

    func windowWillClose(_ notification: Notification) {
        closePanel()
    }
}
