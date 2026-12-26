import AppKit
import CoreGraphics
import ImageIO
import ShotLiteCore
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var statusIconResetWork: DispatchWorkItem?
    private let hotKeyManager = HotKeyManager()
    private let prefs = Preferences.shared

    // Active capture session state — strictly empty/nil whenever idle!
    private var overlayWindows: [CaptureOverlayWindow] = []
    private var overlayBackdrops: [CaptureBackdropView] = []
    private var overlayViews: [SelectionView] = []
    private var isCapturing = false
    private var previousFrontmostApp: NSRunningApplication?
    private var pendingBeforeAfterSecondPicked: ((CGImage, CGRect, NSScreen) -> Void)?
    private var pendingBeforeAfterSecondCancelled: (() -> Void)?

    // On-demand panels & control center (100% nil when idle -> 0 KB controller/view heap)
    private var shortcutController: ShortcutPanelController?
    private var popoverController: MenuBarPopoverController?
    private var statusMenu: NSMenu?

    // Dynamic menu elements refreshed only on menuWillOpen (zero background polling)
    private var brandHeaderView: MenuBrandHeaderView?
    private var captureAreaMenuItem: NSMenuItem?
    private var captureOCRMenuItem: NSMenuItem?
    private var captureFullMenuItem: NSMenuItem?
    private var folderInfoMenuItem: NSMenuItem?
    private var pngMenuItem: NSMenuItem?
    private var jpegMenuItem: NSMenuItem?
    private var copyOnSaveMenuItem: NSMenuItem?
    private var quickPreviewMenuItem: NSMenuItem?
    private var secretShieldMenuItem: NSMenuItem?
    private var soundMenuItem: NSMenuItem?
    private var unlockGhostPinsMenuItem: NSMenuItem?
    private var closePinsMenuItem: NSMenuItem?
    private var loginItemMenuItem: NSMenuItem?
    private var languageMenuItems: [AppLanguage: NSMenuItem] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.setLanguage(prefs.appLanguage)
        setupMinimalMainMenu()
        setupStatusItem()
        registerHotKeys()
        MemoryStats.installMemoryPressureShield {
            Task { @MainActor in
                ScreenCapturer.invalidateDisplayCache()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            MemoryStats.reclaimUnusedMemory()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isCapturing else { return }
            self.openMenuBarPopover()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusIconResetWork?.cancel()
        statusIconResetWork = nil
        closeMenuBarPopover()
        BeautifyStudioManager.shared.closeIfOpen()
        ScreenClipRecorder.shared.cancelForTermination()
        ScrollingCaptureController.shared.cancel()
        BeforeAfterCaptureController.shared.cancel()
        CountdownHUD.shared.cancel()
        tearDownOverlays(restorePreviousApp: false)
        PinManager.shared.closeAll()
        QuickPreviewHUD.shared.dismissImmediately()
        CaptureFlashEffect.cancelAll()
        ToastHUD.shared.dismissImmediately()
        RecentCapturesStore.shared.clearAll()
        hotKeyManager.unregisterAll()
    }

    // MARK: - Minimal Edit Menu (enables ⌘C/⌘V/⌘A/⌘Z inside NSSavePanel and inline Text fields)

    private func setupMinimalMainMenu() {
        let mainMenu = NSMenu()
        let editContainer = NSMenuItem()
        let editMenu = NSMenu(title: L10n.text(en: "Edit", tr: "Düzenle"))
        editMenu.addItem(withTitle: L10n.text(en: "Undo", tr: "Geri Al"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: L10n.text(en: "Cut", tr: "Kes"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.text(en: "Copy", tr: "Kopyala"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.text(en: "Paste", tr: "Yapıştır"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.text(en: "Select All", tr: "Tümünü Seç"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editContainer.submenu = editMenu
        mainMenu.addItem(editContainer)
        NSApp.mainMenu = mainMenu
    }

    // MARK: - Polished Icon-Rich Menu Bar Setup

    private func tintedSymbol(_ name: String, color: NSColor, pointSize: CGFloat = 14) -> NSImage? {
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: color))
        let configured = img.withSymbolConfiguration(config)
        configured?.isTemplate = false
        return configured
    }

    private func applyHotKey(_ spec: HotKeySpec, to item: NSMenuItem) {
        let keyEq = spec.menuKeyEquivalent
        if !keyEq.isEmpty {
            item.keyEquivalent = keyEq
            var flags: NSEvent.ModifierFlags = []
            if spec.carbonModifiers & HotKeySpec.cmdMask != 0     { flags.insert(.command) }
            if spec.carbonModifiers & HotKeySpec.shiftMask != 0   { flags.insert(.shift) }
            if spec.carbonModifiers & HotKeySpec.optionMask != 0  { flags.insert(.option) }
            if spec.carbonModifiers & HotKeySpec.controlMask != 0 { flags.insert(.control) }
            item.keyEquivalentModifierMask = flags
        } else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
        }
    }

    private func updateStatusItemTooltip() {
        statusItem?.button?.toolTip = L10n.text(
            en: "ShotLite — Ultra-Light Screenshot (\(prefs.areaHotKey.displayString)) · Right-Click: Classic Menu",
            tr: "ShotLite — Ultra-Hafif Ekran Görüntüsü (\(prefs.areaHotKey.displayString)) · Sağ Tık: Klasik Menü"
        )
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            setStatusButtonSymbol("viewfinder")
            updateStatusItemTooltip()
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    private func buildStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        // 1. Custom Compact Brand + Live RAM Header Card
        let headerView = MenuBrandHeaderView()
        let headerItem = NSMenuItem()
        headerItem.view = headerView
        menu.addItem(headerItem)
        brandHeaderView = headerView

        // 2. Capture Actions Section
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.text(en: "Capture Tools", tr: "Yakalama Araçları")))

        let areaItem = NSMenuItem(title: L10n.text(en: "Area Capture", tr: "Alan Yakala"), action: #selector(startAreaCaptureFromMenu), keyEquivalent: "")
        areaItem.target = self
        areaItem.image = tintedSymbol("viewfinder", color: .systemBlue)
        menu.addItem(areaItem)
        captureAreaMenuItem = areaItem

        let clipItem = NSMenuItem(title: L10n.text(en: "Record Clip (MP4 / GIF)", tr: "Klip Kaydet (MP4 / GIF)"), action: #selector(startRecordClipFromMenu), keyEquivalent: "")
        clipItem.target = self
        clipItem.image = tintedSymbol("record.circle", color: .systemRed)
        menu.addItem(clipItem)

        let windowItem = NSMenuItem(title: L10n.text(en: "Window Capture (Space)", tr: "Pencere Yakala (Space)"), action: #selector(startWindowCaptureFromMenu), keyEquivalent: "")
        windowItem.target = self
        windowItem.image = tintedSymbol("macwindow", color: .systemTeal)
        menu.addItem(windowItem)

        let ocrItem = NSMenuItem(title: L10n.text(en: "Copy Text (OCR)", tr: "Metin Kopyala (OCR)"), action: #selector(startOCRCaptureFromMenu), keyEquivalent: "")
        ocrItem.target = self
        ocrItem.image = tintedSymbol("text.viewfinder", color: .systemCyan)
        menu.addItem(ocrItem)
        captureOCRMenuItem = ocrItem

        let fullItem = NSMenuItem(title: L10n.text(en: "Copy Full Screen", tr: "Tam Ekranı Kopyala"), action: #selector(captureFullScreenFromMenu), keyEquivalent: "")
        fullItem.target = self
        fullItem.image = tintedSymbol("rectangle.inset.filled", color: .systemIndigo)
        menu.addItem(fullItem)
        captureFullMenuItem = fullItem

        let eyedropperItem = NSMenuItem(title: L10n.text(en: "Color Picker (Copy HEX)", tr: "Renk Seçici (HEX Kopyala)"), action: #selector(startEyedropperFromMenu), keyEquivalent: "")
        eyedropperItem.target = self
        eyedropperItem.image = tintedSymbol("eyedropper.halffull", color: .systemPink)
        menu.addItem(eyedropperItem)

        let delayedItem = NSMenuItem(title: L10n.text(en: "Delayed Capture (3 sec)", tr: "Gecikmeli Yakala (3 sn)"), action: #selector(startDelayedCaptureFromMenu), keyEquivalent: "")
        delayedItem.target = self
        delayedItem.image = tintedSymbol("timer", color: .systemOrange)
        menu.addItem(delayedItem)

        let scrollItem = NSMenuItem(title: L10n.text(en: "Scrolling Capture", tr: "Kaydırmalı Yakala"), action: #selector(startScrollingCaptureFromMenu), keyEquivalent: "")
        scrollItem.target = self
        scrollItem.image = tintedSymbol("arrow.up.and.down.text.horizontal", color: .secondaryLabelColor)
        menu.addItem(scrollItem)

        let beforeAfterItem = NSMenuItem(title: L10n.text(en: "Before / After (2-Step)", tr: "Önce / Sonra (2 Adım)"), action: #selector(startBeforeAfterFromMenu), keyEquivalent: "")
        beforeAfterItem.target = self
        beforeAfterItem.image = tintedSymbol("rectangle.split.2x1", color: .secondaryLabelColor)
        menu.addItem(beforeAfterItem)

        let rulerItem = NSMenuItem(title: L10n.text(en: "Screen Ruler (px / pt)", tr: "Ekran Cetveli (px / pt)"), action: #selector(startScreenRulerFromMenu), keyEquivalent: "")
        rulerItem.target = self
        rulerItem.image = tintedSymbol("ruler", color: .secondaryLabelColor)
        menu.addItem(rulerItem)

        menu.addItem(.separator())

        // 3. Save & Experience Section
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.text(en: "Save & Experience", tr: "Kayıt & Deneyim")))

        // Save Folder Submenu
        let folderParent = NSMenuItem(title: L10n.text(en: "Quick Save Folder", tr: "Hızlı Kayıt Klasörü"), action: nil, keyEquivalent: "")
        folderParent.image = tintedSymbol("folder.fill", color: .systemYellow)
        let folderSubmenu = NSMenu()

        let currentFolderItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        currentFolderItem.isEnabled = false
        currentFolderItem.image = tintedSymbol("folder", color: .secondaryLabelColor, pointSize: 13)
        folderSubmenu.addItem(currentFolderItem)
        folderInfoMenuItem = currentFolderItem

        folderSubmenu.addItem(.separator())

        let chooseFolderItem = NSMenuItem(title: L10n.text(en: "Choose Folder…", tr: "Klasör Seç…"), action: #selector(chooseSaveFolder), keyEquivalent: "")
        chooseFolderItem.target = self
        chooseFolderItem.image = tintedSymbol("folder.badge.gearshape", color: .systemBlue, pointSize: 13)
        folderSubmenu.addItem(chooseFolderItem)

        let openFolderItem = NSMenuItem(title: L10n.text(en: "Open in Finder", tr: "Finder'da Aç"), action: #selector(openSaveFolder), keyEquivalent: "")
        openFolderItem.target = self
        openFolderItem.image = tintedSymbol("arrow.up.forward.app", color: .systemGreen, pointSize: 13)
        folderSubmenu.addItem(openFolderItem)

        folderParent.submenu = folderSubmenu
        menu.addItem(folderParent)

        // Format Submenu
        let formatParent = NSMenuItem(title: L10n.text(en: "File Format", tr: "Kayıt Formatı"), action: nil, keyEquivalent: "")
        formatParent.image = tintedSymbol("photo.stack.fill", color: .systemGreen)
        let formatSubmenu = NSMenu()

        let pngItem = NSMenuItem(title: L10n.text(en: "PNG (Lossless)", tr: "PNG (Kayıpsız)"), action: #selector(selectPNGFormat), keyEquivalent: "")
        pngItem.target = self
        pngItem.image = tintedSymbol("doc.richtext", color: .systemTeal, pointSize: 13)
        formatSubmenu.addItem(pngItem)
        pngMenuItem = pngItem

        let jpgItem = NSMenuItem(title: L10n.text(en: "JPEG (Smaller Size)", tr: "JPEG (Küçük Boyut)"), action: #selector(selectJPEGFormat), keyEquivalent: "")
        jpgItem.target = self
        jpgItem.image = tintedSymbol("photo", color: .systemOrange, pointSize: 13)
        formatSubmenu.addItem(jpgItem)
        jpegMenuItem = jpgItem

        formatParent.submenu = formatSubmenu
        menu.addItem(formatParent)

        // Language Submenu
        let langParent = NSMenuItem(title: L10n.text(en: "Language", tr: "Dil"), action: nil, keyEquivalent: "")
        langParent.image = tintedSymbol("globe", color: .systemCyan)
        let langSubmenu = NSMenu()
        languageMenuItems.removeAll()
        for (idx, lang) in AppLanguage.allCases.enumerated() {
            let item = NSMenuItem(title: lang.displayName, action: #selector(selectLanguageFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.tag = idx
            langSubmenu.addItem(item)
            languageMenuItems[lang] = item
        }
        langParent.submenu = langSubmenu
        menu.addItem(langParent)

        let copyToggle = NSMenuItem(title: L10n.text(en: "Copy to Clipboard on Save", tr: "Kaydederken Panoya Kopyala"), action: #selector(toggleCopyOnSave), keyEquivalent: "")
        copyToggle.target = self
        copyToggle.image = tintedSymbol("doc.on.clipboard.fill", color: .systemTeal)
        menu.addItem(copyToggle)
        copyOnSaveMenuItem = copyToggle

        let previewToggle = NSMenuItem(title: L10n.text(en: "Quick Preview Card", tr: "Hızlı Önizleme Kartı"), action: #selector(toggleQuickPreview), keyEquivalent: "")
        previewToggle.target = self
        previewToggle.image = tintedSymbol("sparkles", color: .systemPurple)
        menu.addItem(previewToggle)
        quickPreviewMenuItem = previewToggle

        let secretShieldToggle = NSMenuItem(title: L10n.text(en: "Secret Shield (Auto-Detect PII)", tr: "Gizli Kalkan (Otomatik Sansür)"), action: #selector(toggleSecretShield), keyEquivalent: "")
        secretShieldToggle.target = self
        secretShieldToggle.image = tintedSymbol("lock.shield", color: .systemYellow)
        menu.addItem(secretShieldToggle)
        secretShieldMenuItem = secretShieldToggle

        let soundToggle = NSMenuItem(title: L10n.text(en: "Shutter Sound", tr: "Deklanşör Sesi"), action: #selector(toggleSoundFX), keyEquivalent: "")
        soundToggle.target = self
        soundToggle.image = tintedSymbol("speaker.wave.2.fill", color: .systemMint)
        menu.addItem(soundToggle)
        soundMenuItem = soundToggle

        menu.addItem(.separator())

        // 4. Shortcuts & System Section
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.text(en: "Shortcuts & System", tr: "Kısayol & Sistem")))

        let shortcutItem = NSMenuItem(title: L10n.text(en: "Configure Shortcuts…", tr: "Kısayolları Ayarla…"), action: #selector(openShortcutPanel), keyEquivalent: "")
        shortcutItem.target = self
        shortcutItem.image = tintedSymbol("keyboard.fill", color: .systemPurple)
        menu.addItem(shortcutItem)

        let unlockGhostItem = NSMenuItem(title: L10n.text(en: "Unlock Ghost Overlay Pins", tr: "Hayalet Sabitlemeleri Çöz"), action: #selector(unlockGhostPins), keyEquivalent: "")
        unlockGhostItem.target = self
        unlockGhostItem.image = tintedSymbol("square.stack.3d.up.slash", color: .systemYellow)
        unlockGhostItem.isHidden = true
        menu.addItem(unlockGhostItem)
        unlockGhostPinsMenuItem = unlockGhostItem

        let closePinsItem = NSMenuItem(title: L10n.text(en: "Close Pinned Images", tr: "Sabit Görselleri Kapat"), action: #selector(closeAllPins), keyEquivalent: "")
        closePinsItem.target = self
        closePinsItem.image = tintedSymbol("pin.slash.fill", color: .systemOrange)
        closePinsItem.isHidden = true
        menu.addItem(closePinsItem)
        closePinsMenuItem = closePinsItem

        let loginItem = NSMenuItem(title: L10n.text(en: "Launch at Login", tr: "Girişte Otomatik Başlat"), action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.image = tintedSymbol("bolt.circle.fill", color: .systemGreen)
        menu.addItem(loginItem)
        loginItemMenuItem = loginItem

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L10n.text(en: "Quit ShotLite", tr: "ShotLite'tan Çık"), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        quitItem.image = tintedSymbol("power", color: .systemRed)
        menu.addItem(quitItem)

        statusMenu = menu
        return menu
    }

    private func tearDownStatusMenu() {
        statusMenu?.delegate = nil
        statusMenu?.removeAllItems()
        statusMenu = nil
        brandHeaderView = nil
        captureAreaMenuItem = nil
        captureOCRMenuItem = nil
        captureFullMenuItem = nil
        folderInfoMenuItem = nil
        pngMenuItem = nil
        jpegMenuItem = nil
        copyOnSaveMenuItem = nil
        quickPreviewMenuItem = nil
        secretShieldMenuItem = nil
        soundMenuItem = nil
        unlockGhostPinsMenuItem = nil
        closePinsMenuItem = nil
        loginItemMenuItem = nil
        languageMenuItems.removeAll()
        MemoryStats.reclaimUnusedMemory()
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = (event?.type == .rightMouseUp || event?.type == .rightMouseDown)
            || (event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            closeMenuBarPopover()
            let menu = buildStatusMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
            return
        }

        toggleMenuBarPopover()
    }

    private func makePopoverCallbacks() -> MenuBarPopoverController.Callbacks {
        MenuBarPopoverController.Callbacks(
            onAreaCapture: { [weak self] in self?.startCapture(mode: .capture, allowToggleCancel: false) },
            onRecordClip: { [weak self] in self?.startCapture(mode: .clipSelect, allowToggleCancel: false) },
            onWindowCapture: { [weak self] in self?.startCapture(mode: .windowCapture, allowToggleCancel: false) },
            onFullScreen: { [weak self] in self?.captureFullScreenToClipboard() },
            onDelayedCapture: { [weak self] in self?.startDelayedCaptureFromMenu() },
            onScrollingCapture: { [weak self] in self?.startCapture(mode: .scrollSelect, allowToggleCancel: false) },
            onBeforeAfter: { [weak self] in self?.startCapture(mode: .beforeAfterSelect, allowToggleCancel: false) },
            onScreenRuler: { [weak self] in self?.startCapture(mode: .ruler, allowToggleCancel: false) },
            onOCRCapture: { [weak self] in self?.startCapture(mode: .ocrOnly, allowToggleCancel: false) },
            onEyedropper: { [weak self] in self?.startCapture(mode: .eyedropper, allowToggleCancel: false) },
            onCopyRecent: { [weak self] item in
                guard let self else { return }
                if item.isVideoOrGIF {
                    let targetURL = item.savedURL ?? item.tempPNGURL
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    if pb.writeObjects([targetURL as NSURL]) {
                        SoundFX.playShutter()
                        self.pulseStatusIconSuccess()
                        ToastHUD.shared.show(
                            message: L10n.text(en: "Clip copied to clipboard", tr: "Klip panoya kopyalandı"),
                            accent: .success
                        )
                    }
                    return
                }
                let fileURL = item.tempPNGURL
                Task { @MainActor [weak self] in
                    let data = await Task.detached(priority: .userInitiated) {
                        RecentCapturesStore.loadPNGData(from: fileURL)
                    }.value
                    guard let self, let data else { return }
                    if self.copyPNGDataToClipboard(data) {
                        SoundFX.playShutter()
                        self.pulseStatusIconSuccess()
                        ToastHUD.shared.show(
                            message: L10n.text(en: "Recent capture copied to clipboard", tr: "Son yakalama panoya kopyalandı"),
                            accent: .success
                        )
                    }
                }
            },
            onBeautifyRecent: { [weak self] item in
                guard let self, !item.isVideoOrGIF else { return }
                let fileURL = item.tempPNGURL
                Task { @MainActor [weak self] in
                    let img = await Task.detached(priority: .userInitiated) {
                        RecentCapturesStore.loadCGImage(from: fileURL)
                    }.value
                    guard let self,
                          let img,
                          let scr = ScreenCapturer.screenUnderCursor() ?? NSScreen.main else { return }
                    self.presentBeautifyStudio(for: img, on: scr)
                }
            },
            onChooseFolder: { [weak self] in self?.chooseSaveFolder() },
            onOpenFolder: { [weak self] in self?.openSaveFolder() },
            onOpenShortcuts: { [weak self] in self?.openShortcutPanel() },
            onUnlockGhostPins: { [weak self] in self?.unlockGhostPins() },
            onCloseAllPins: { [weak self] in self?.closeAllPins() },
            onToggleLaunchAtLogin: { [weak self] in self?.toggleLaunchAtLogin() },
            onLanguageChanged: { [weak self] _ in
                self?.setupMinimalMainMenu()
                self?.updateStatusItemTooltip()
            },
            onQuit: { [weak self] in self?.quitApp() }
        )
    }

    private func ensurePopoverController() -> MenuBarPopoverController {
        if let existing = popoverController {
            return existing
        }
        let ctrl = MenuBarPopoverController()
        ctrl.onClosed = { [weak self] in
            self?.popoverController = nil
        }
        popoverController = ctrl
        return ctrl
    }

    private func closeMenuBarPopover() {
        popoverController?.close()
        popoverController = nil
    }

    private func toggleMenuBarPopover() {
        guard let button = statusItem?.button else { return }
        if let existing = popoverController, existing.isOpen {
            closeMenuBarPopover()
            return
        }
        let ctrl = ensurePopoverController()
        ctrl.show(
            relativeTo: button,
            activeHotKeys: hotKeyManager.activeCount,
            totalHotKeys: HotKeyManager.Action.allCases.count,
            callbacks: makePopoverCallbacks()
        )
        ScreenCapturer.prewarm()
    }

    private func openMenuBarPopover() {
        guard let button = statusItem?.button else { return }
        let ctrl = ensurePopoverController()
        ctrl.show(
            relativeTo: button,
            activeHotKeys: hotKeyManager.activeCount,
            totalHotKeys: HotKeyManager.Action.allCases.count,
            callbacks: makePopoverCallbacks()
        )
        ScreenCapturer.prewarm()
    }

    /// Zero-SF-Symbol `@2x` CoreGraphics vector menu bar template icon.
    /// Avoids page-faulting `SFSymbols.framework` + `CoreGlyphs` + `CoreSVG` (`~2.5 MB` tables) on cold boot!
    private static func makeVectorStatusIcon(isCheckmark: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            if isCheckmark {
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.fillEllipse(in: CGRect(x: 2.0, y: 2.0, width: 14.0, height: 14.0))
                ctx.setBlendMode(.clear)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.setLineWidth(1.85)
                ctx.move(to: CGPoint(x: 5.7, y: 8.8))
                ctx.addLine(to: CGPoint(x: 8.0, y: 6.5))
                ctx.addLine(to: CGPoint(x: 12.4, y: 11.3))
                ctx.strokePath()
                return true
            }

            // Crisp 4-corner rounded viewfinder reticle + precision optical center dot
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineWidth(1.55)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            let minC: CGFloat = 2.6
            let maxC: CGFloat = 15.4
            let arm: CGFloat = 3.6
            let rad: CGFloat = 2.4

            // Bottom-left bracket
            ctx.move(to: CGPoint(x: minC, y: minC + arm))
            ctx.addArc(tangent1End: CGPoint(x: minC, y: minC), tangent2End: CGPoint(x: minC + arm, y: minC), radius: rad)
            ctx.addLine(to: CGPoint(x: minC + arm, y: minC))

            // Bottom-right bracket
            ctx.move(to: CGPoint(x: maxC - arm, y: minC))
            ctx.addArc(tangent1End: CGPoint(x: maxC, y: minC), tangent2End: CGPoint(x: maxC, y: minC + arm), radius: rad)
            ctx.addLine(to: CGPoint(x: maxC, y: minC + arm))

            // Top-right bracket
            ctx.move(to: CGPoint(x: maxC, y: maxC - arm))
            ctx.addArc(tangent1End: CGPoint(x: maxC, y: maxC), tangent2End: CGPoint(x: maxC - arm, y: maxC), radius: rad)
            ctx.addLine(to: CGPoint(x: maxC - arm, y: maxC))

            // Top-left bracket
            ctx.move(to: CGPoint(x: minC + arm, y: maxC))
            ctx.addArc(tangent1End: CGPoint(x: minC, y: maxC), tangent2End: CGPoint(x: minC, y: maxC - arm), radius: rad)
            ctx.addLine(to: CGPoint(x: minC, y: maxC - arm))

            ctx.strokePath()
            ctx.fillEllipse(in: CGRect(x: 8.1, y: 8.1, width: 1.8, height: 1.8))
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "ShotLite"
        return img
    }

    private func setStatusButtonSymbol(_ name: String) {
        guard let button = statusItem?.button else { return }
        button.image = Self.makeVectorStatusIcon(isCheckmark: name.hasPrefix("checkmark"))
    }

    /// Playful 0-KB-RAM visual checkmark pulse right on the menu bar icon after capture!
    private func pulseStatusIconSuccess() {
        statusIconResetWork?.cancel()
        setStatusButtonSymbol("checkmark.circle.fill")
        let work = DispatchWorkItem { [weak self] in
            self?.setStatusButtonSymbol("viewfinder")
            self?.statusIconResetWork = nil
        }
        statusIconResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95, execute: work)
    }

    func menuWillOpen(_ menu: NSMenu) {
        brandHeaderView?.refresh(
            ramText: MemoryStats.formattedFootprint(),
            activeHotKeys: hotKeyManager.activeCount,
            totalHotKeys: HotKeyManager.Action.allCases.count
        )

        if let areaItem = captureAreaMenuItem {
            applyHotKey(prefs.areaHotKey, to: areaItem)
        }
        if let ocrItem = captureOCRMenuItem {
            applyHotKey(prefs.ocrHotKey, to: ocrItem)
        }
        if let fullItem = captureFullMenuItem {
            applyHotKey(prefs.fullScreenHotKey, to: fullItem)
        }

        folderInfoMenuItem?.title = prefs.saveFolderURL.path.replacingOccurrences(
            of: FileManager.default.homeDirectoryForCurrentUser.path,
            with: "~"
        )
        pngMenuItem?.state = prefs.imageFormat == .png ? .on : .off
        jpegMenuItem?.state = prefs.imageFormat == .jpeg ? .on : .off
        copyOnSaveMenuItem?.state = prefs.copyOnSave ? .on : .off
        quickPreviewMenuItem?.state = prefs.showQuickPreview ? .on : .off
        secretShieldMenuItem?.state = prefs.secretShieldEnabled ? .on : .off
        soundMenuItem?.state = prefs.playSound ? .on : .off
        loginItemMenuItem?.state = prefs.launchAtLogin ? .on : .off
        for (lang, item) in languageMenuItems {
            item.state = (prefs.appLanguage == lang) ? .on : .off
        }

        unlockGhostPinsMenuItem?.isHidden = !PinManager.shared.hasGhostPins
        let pinCount = PinManager.shared.activeCount
        closePinsMenuItem?.isHidden = (pinCount == 0)
        closePinsMenuItem?.title = L10n.text(en: "Close Pinned Images (\(pinCount))", tr: "Sabit Görselleri Kapat (\(pinCount))")
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        DispatchQueue.main.async { [weak self] in
            self?.tearDownStatusMenu()
        }
    }

    // MARK: - Global Hotkeys

    private func registerHotKeys() {
        let okArea = registerHotKey(.captureArea, spec: prefs.areaHotKey)
        let okOCR = registerHotKey(.captureOCR, spec: prefs.ocrHotKey)
        let okFull = registerHotKey(.captureFullScreen, spec: prefs.fullScreenHotKey)

        if !okArea {
            ToastHUD.shared.show(
                message: L10n.text(
                    en: "Shortcut conflict (\(prefs.areaHotKey.displayString)) — change in menu",
                    tr: "Kısayol çakışması (\(prefs.areaHotKey.displayString)) — Menüden değiştirin"
                ),
                symbolName: "exclamationmark.triangle.fill",
                accent: .warning
            )
        } else if !okOCR || !okFull {
            ToastHUD.shared.show(
                message: L10n.text(
                    en: "Some secondary shortcuts conflicted — configure in menu",
                    tr: "Bazı ek kısayollar çakıştı — Menüden ayarlayabilirsiniz"
                ),
                symbolName: "exclamationmark.triangle.fill",
                accent: .warning
            )
        }
    }

    @discardableResult
    private func registerHotKey(_ action: HotKeyManager.Action, spec: HotKeySpec) -> Bool {
        switch action {
        case .captureArea:
            return hotKeyManager.register(action: .captureArea, spec: spec) { [weak self] in
                self?.startCapture(mode: .capture)
            }
        case .captureOCR:
            return hotKeyManager.register(action: .captureOCR, spec: spec) { [weak self] in
                self?.startCapture(mode: .ocrOnly)
            }
        case .captureFullScreen:
            return hotKeyManager.register(action: .captureFullScreen, spec: spec) { [weak self] in
                self?.captureFullScreenToClipboard()
            }
        }
    }

    // MARK: - Capture Flows

    @objc func startAreaCaptureFromMenu() {
        startCapture(mode: .capture, allowToggleCancel: false)
    }

    @objc func startRecordClipFromMenu() {
        startCapture(mode: .clipSelect, allowToggleCancel: false)
    }

    @objc func startWindowCaptureFromMenu() {
        startCapture(mode: .windowCapture, allowToggleCancel: false)
    }

    @objc func startOCRCaptureFromMenu() {
        startCapture(mode: .ocrOnly, allowToggleCancel: false)
    }

    @objc func startEyedropperFromMenu() {
        startCapture(mode: .eyedropper, allowToggleCancel: false)
    }

    @objc func startScrollingCaptureFromMenu() {
        startCapture(mode: .scrollSelect, allowToggleCancel: false)
    }

    @objc func startBeforeAfterFromMenu() {
        startCapture(mode: .beforeAfterSelect, allowToggleCancel: false)
    }

    @objc func startScreenRulerFromMenu() {
        startCapture(mode: .ruler, allowToggleCancel: false)
    }

    @objc func startDelayedCaptureFromMenu() {
        guard !isCapturing else { return }
        ScreenClipRecorder.shared.cancelRecording()
        QuickPreviewHUD.shared.dismissImmediately()
        ToastHUD.shared.dismissImmediately()
        let screen = ScreenCapturer.screenUnderCursor()
        CountdownHUD.shared.start(seconds: 3, on: screen) { [weak self] in
            self?.startCapture(mode: .capture, allowToggleCancel: false)
        }
    }

    @objc func captureFullScreenFromMenu() {
        captureFullScreenToClipboard()
    }

    func startCapture(mode: OverlayMode, allowToggleCancel: Bool = true) {
        closeMenuBarPopover()
        ScreenClipRecorder.shared.cancelRecording()
        ScrollingCaptureController.shared.cancel()
        if case .beforeAfterSelectSecond = mode {
            // Preserve pendingBeforeAfterSecondPicked / Cancelled while picking the 2nd region
        } else {
            pendingBeforeAfterSecondPicked = nil
            pendingBeforeAfterSecondCancelled = nil
            BeforeAfterCaptureController.shared.cancel()
        }
        CountdownHUD.shared.cancel()
        if isCapturing {
            if allowToggleCancel {
                tearDownOverlays(restorePreviousApp: true)
            }
            return
        }

        isCapturing = true
        QuickPreviewHUD.shared.dismissImmediately()
        ToastHUD.shared.dismissImmediately()

        let frontApp = NSWorkspace.shared.frontmostApplication
        if frontApp?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousFrontmostApp = frontApp
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let detectedWindows: [CGDirectDisplayID: [DetectedWindow]] = (mode == .windowCapture)
                    ? WindowDetector.captureWindows(for: NSScreen.screens)
                    : [:]
                let displays = try await ScreenCapturer.captureAllDisplays()
                guard self.isCapturing else { return }
                self.presentOverlays(for: displays, mode: mode, detectedWindowsByDisplay: detectedWindows)
            } catch {
                self.isCapturing = false
                let cancelSecond = self.pendingBeforeAfterSecondCancelled
                self.pendingBeforeAfterSecondPicked = nil
                self.pendingBeforeAfterSecondCancelled = nil
                cancelSecond?()
                self.handleCaptureError(error)
            }
        }
    }

    @objc func captureFullScreenToClipboard() {
        guard !isCapturing else { return }
        closeMenuBarPopover()
        ScreenClipRecorder.shared.cancelRecording()
        ScrollingCaptureController.shared.cancel()
        BeforeAfterCaptureController.shared.cancel()
        CountdownHUD.shared.cancel()
        QuickPreviewHUD.shared.dismissImmediately()
        ToastHUD.shared.dismissImmediately()

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let captured = try await ScreenCapturer.captureDisplayUnderCursor()
                self.finishCopyCapture(
                    image: captured.image,
                    screenRect: captured.screen.frame,
                    screen: captured.screen,
                    title: L10n.text(en: "Full Screen", tr: "Tam Ekran"),
                    statusText: L10n.text(en: "Full Screen Copied", tr: "Tam Ekran Kopyalandı"),
                    toastMessage: L10n.text(en: "Full screen copied · Paste with ⌘V", tr: "Tam ekran kopyalandı · ⌘V ile yapıştır"),
                    isFullScreen: true,
                    flyToPreview: true
                )
            } catch {
                self.handleCaptureError(error)
            }
        }
    }

    private func presentOverlays(
        for displays: [CapturedDisplay],
        mode: OverlayMode,
        detectedWindowsByDisplay: [CGDirectDisplayID: [DetectedWindow]] = [:]
    ) {
        var windows: [CaptureOverlayWindow] = []
        var backdrops: [CaptureBackdropView] = []
        var views: [SelectionView] = []
        let cursorScreen = ScreenCapturer.screenUnderCursor()

        for captured in displays {
            let screen = captured.screen
            let window = CaptureOverlayWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.isOpaque = true
            window.backgroundColor = .black
            window.hasShadow = false
            window.colorSpace = screen.colorSpace ?? .displayP3
            window.depthLimit = .twentyfourBitRGB
            window.ignoresMouseEvents = false
            window.acceptsMouseMovedEvents = true
            window.isReleasedWhenClosed = false

            let displayID = captured.displayID
            let view = SelectionView(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                image: captured.image,
                screen: screen,
                mode: mode,
                detectedWindows: detectedWindowsByDisplay[displayID] ?? [],
                onRequestWindows: { [weak screen] in
                    guard let screen else { return [] }
                    return WindowDetector.captureWindows(for: [screen])[displayID] ?? []
                }
            )

            view.onSelectionStarted = { [weak self, weak view] in
                guard let self else { return }
                for other in self.overlayViews where other !== view {
                    other.clearSelection()
                }
            }

            view.onAction = { [weak self] action in
                self?.handleOverlayAction(action)
            }

            let backdrop = CaptureBackdropView(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                image: captured.image,
                scaleFactor: screen.backingScaleFactor,
                selectionView: view
            )

            window.contentView = backdrop
            windows.append(window)
            backdrops.append(backdrop)
            views.append(view)
        }

        overlayWindows = windows
        overlayBackdrops = backdrops
        overlayViews = views

        NSApp.activate(ignoringOtherApps: true)
        let mouseLocation = NSEvent.mouseLocation
        var focusedWindow = windows.first
        for (idx, display) in displays.enumerated() {
            windows[idx].orderFrontRegardless()
            views[idx].animateEntrance(initialScreenCursor: display.screen == cursorScreen ? mouseLocation : nil)
            if display.screen == cursorScreen {
                focusedWindow = windows[idx]
            }
        }

        if let keyWin = focusedWindow, let idx = windows.firstIndex(where: { $0 === keyWin }) {
            keyWin.makeKeyAndOrderFront(nil)
            keyWin.makeFirstResponder(views[idx])
        }
        NSCursor.crosshair.set()
    }

    private func handleOverlayAction(_ action: OverlayAction) {
        switch action {
        case .cancel:
            let cancelFallback = pendingBeforeAfterSecondCancelled
            pendingBeforeAfterSecondPicked = nil
            pendingBeforeAfterSecondCancelled = nil
            tearDownOverlays(restorePreviousApp: cancelFallback == nil)
            cancelFallback?()

        case .copy(let image, let screenRect, let screen):
            tearDownOverlays(restorePreviousApp: true)
            finishCopyCapture(
                image: image,
                screenRect: screenRect,
                screen: screen,
                title: L10n.text(en: "Copied to Clipboard", tr: "Panoya Kopyalandı"),
                statusText: L10n.text(en: "Copied to Clipboard", tr: "Panoya Kopyalandı"),
                toastMessage: L10n.text(en: "Copied to clipboard · Paste with ⌘V", tr: "Panoya kopyalandı · ⌘V ile yapıştır"),
                isFullScreen: false,
                flyToPreview: true
            )

        case .quickSave(let image, let screenRect, let screen):
            tearDownOverlays(restorePreviousApp: true)
            performQuickSave(image: image, screenRect: screenRect, screen: screen, flyToPreview: true)

        case .saveAs(let image, let screen):
            tearDownOverlays(restorePreviousApp: false)
            presentSaveAsPanel(image: image, screen: screen)

        case .pin(let image, let size, let screenRect, let screen):
            tearDownOverlays(restorePreviousApp: false)
            SoundFX.playShutter()
            pinImage(image, size: size, captureRect: screenRect, on: screen)
            previousFrontmostApp?.activate()
            previousFrontmostApp = nil

        case .scrollRegion(let rect, let screen):
            tearDownOverlays(restorePreviousApp: true)
            SoundFX.playTick()
            ScrollingCaptureController.shared.start(
                region: rect,
                on: screen,
                onComplete: { [weak self] streamed, region, scr in
                    self?.finishStreamedPNGCapture(
                        streamed: streamed,
                        screenRect: region,
                        screen: scr,
                        title: L10n.text(en: "Scrolling Capture", tr: "Kaydırmalı Yakalama"),
                        statusText: L10n.text(en: "Scroll Copied", tr: "Kaydırma Kopyalandı"),
                        toastMessage: L10n.text(en: "Scrolling capture copied · Paste with ⌘V", tr: "Kaydırmalı yakalama kopyalandı · ⌘V ile yapıştır")
                    )
                },
                onCancel: {}
            )

        case .beforeAfterStart(let beforeImg, let screenRect, let screen):
            tearDownOverlays(restorePreviousApp: true)
            SoundFX.playShutter()
            BeforeAfterCaptureController.shared.begin(
                beforeImage: beforeImg,
                region: screenRect,
                on: screen,
                onRequestSecondSelection: { [weak self] refSize, onPicked, onCancelled in
                    guard let self else {
                        onCancelled()
                        return
                    }
                    self.pendingBeforeAfterSecondPicked = onPicked
                    self.pendingBeforeAfterSecondCancelled = onCancelled
                    self.startCapture(mode: .beforeAfterSelectSecond(refSize), allowToggleCancel: false)
                },
                onComplete: { [weak self] before, after, region, scr in
                    self?.presentBeforeAfterComparison(before: before, after: after, captureRect: region, on: scr)
                },
                onCancel: {}
            )

        case .beforeAfterSecond(let afterImg, let screenRect, let screen):
            let picked = pendingBeforeAfterSecondPicked
            pendingBeforeAfterSecondPicked = nil
            pendingBeforeAfterSecondCancelled = nil
            tearDownOverlays(restorePreviousApp: true)
            picked?(afterImg, screenRect, screen)

        case .clipRegion(let rect, let screen):
            tearDownOverlays(restorePreviousApp: true)
            SoundFX.playTick()
            ScreenClipRecorder.shared.start(
                region: rect,
                on: screen,
                onComplete: { [weak self] output in
                    let liveScreen = NSScreen.screens.contains(screen) ? screen : (NSScreen.main ?? NSScreen.screens.first ?? screen)
                    self?.finishRecordedClip(output, on: liveScreen)
                },
                onCancel: {}
            )

        case .copyRulerMeasurement(let text, let screen):
            tearDownOverlays(restorePreviousApp: true)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            SoundFX.playShutter()
            pulseStatusIconSuccess()
            ToastHUD.shared.show(
                message: L10n.text(en: "Copied \(text)", tr: "\(text) kopyalandı"),
                symbolName: "ruler",
                accent: .success,
                on: screen
            )

        case .beautify(let image, _, let screen):
            tearDownOverlays(restorePreviousApp: false)
            SoundFX.playTick()
            presentBeautifyStudio(for: image, on: screen)

        case .ocr(let image, let screen):
            tearDownOverlays(restorePreviousApp: true)
            runOutOfProcessOCR(image: image, screen: screen)

        case .copyColor(let color, let screen):
            tearDownOverlays(restorePreviousApp: true)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(color.hexString, forType: .string)
            SoundFX.playShutter()
            pulseStatusIconSuccess()
            ToastHUD.shared.show(
                message: L10n.text(
                    en: "\(color.hexString) copied (RGB: \(color.rgbString))",
                    tr: "\(color.hexString) kopyalandı (RGB: \(color.rgbString))"
                ),
                accent: .swatch(color.cgColor),
                on: screen
            )
        }
    }

    private func presentBeautifyStudio(for image: CGImage, on screen: NSScreen) {
        let callbacks = BeautifyStudioManager.Callbacks(
            onCopy: { [weak self] rendered, scr in
                self?.finishCopyCapture(
                    image: rendered,
                    screenRect: scr.frame,
                    screen: scr,
                    title: L10n.text(en: "Studio", tr: "Stüdyo"),
                    statusText: L10n.text(en: "Studio Copied", tr: "Stüdyo Kopyalandı"),
                    toastMessage: L10n.text(en: "Studio image copied · Paste with ⌘V", tr: "Stüdyo görseli kopyalandı · ⌘V ile yapıştır"),
                    isFullScreen: false,
                    flyToPreview: false
                )
            },
            onQuickSave: { [weak self] rendered, scr in
                self?.performQuickSave(image: rendered, screenRect: scr.frame, screen: scr, flyToPreview: false)
            },
            onSaveAs: { [weak self] rendered, scr in
                self?.presentSaveAsPanel(image: rendered, screen: scr)
            },
            onPin: { [weak self] rendered, size, scr in
                SoundFX.playShutter()
                self?.pinImage(rendered, size: size, on: scr)
            }
        )
        BeautifyStudioManager.shared.present(image: image, on: screen, callbacks: callbacks)
    }

    private func pinImage(_ image: CGImage, size: CGSize, captureRect: CGRect? = nil, on screen: NSScreen) {
        PinManager.shared.pin(
            image: image,
            initialSize: size,
            captureRect: captureRect,
            on: screen,
            onCopy: { [weak self] img, scr in
                guard let self else { return }
                SoundFX.playShutter()
                self.pulseStatusIconSuccess()
                Task { @MainActor [weak self] in
                    let pngData = await Task.detached(priority: .userInitiated) {
                        ImageEncoder.encode(img, format: .png)
                    }.value
                    guard let self, let pngData else { return }
                    if self.copyPNGDataToClipboard(pngData) {
                        ToastHUD.shared.show(message: L10n.text(en: "Pinned image copied", tr: "Sabit görsel kopyalandı"), accent: .success, on: scr)
                    }
                }
            },
            onSave: { [weak self] img, scr in
                self?.presentSaveAsPanel(image: img, screen: scr)
            },
            onReshoot: { rect, scr in
                try? await ScreenCapturer.captureRect(rect, on: scr)
            }
        )
    }

    private func presentBeforeAfterComparison(
        before: CGImage,
        after: CGImage,
        captureRect: CGRect,
        on screen: NSScreen
    ) {
        SoundFX.playShutter()
        pulseStatusIconSuccess()

        Task { @MainActor [weak self] in
            let diff = await Task.detached(priority: .userInitiated) {
                ImageDiffEngine.computeDiff(before: before, after: after)
            }.value

            guard let self else { return }
            let scale = max(1.0, screen.backingScaleFactor)
            let refCanvas = diff?.normalizedBeforeImage ?? before
            let initialSize = CGSize(
                width: max(120, CGFloat(refCanvas.width) / scale),
                height: max(84, CGFloat(refCanvas.height) / scale)
            )
            PinManager.shared.pinComparison(
                before: before,
                after: after,
                diffResult: diff,
                initialSize: initialSize,
                captureRect: captureRect,
                on: screen,
                onCopy: { [weak self] img, scr in
                    guard let self else { return }
                    SoundFX.playShutter()
                    self.pulseStatusIconSuccess()
                    Task { @MainActor [weak self] in
                        let pngData = await Task.detached(priority: .userInitiated) {
                            ImageEncoder.encode(img, format: .png)
                        }.value
                        guard let self, let pngData else { return }
                        if self.copyPNGDataToClipboard(pngData) {
                            ToastHUD.shared.show(message: L10n.text(en: "Pinned image copied", tr: "Sabit görsel kopyalandı"), accent: .success, on: scr)
                        }
                    }
                },
                onSave: { [weak self] img, scr in
                    self?.presentSaveAsPanel(image: img, screen: scr)
                },
                onReshoot: { rect, scr in
                    try? await ScreenCapturer.captureRect(rect, on: scr)
                }
            )

            let pct = diff.map { String(format: "%.1f%%", $0.changedPercent) } ?? ""
            let msg = pct.isEmpty
                ? L10n.text(en: "Before / After ready · Drag divider or ⌘E for PR card", tr: "Önce / Sonra hazır · Perdeyi sürükle veya ⌘E ile kart kopyala")
                : L10n.text(en: "Before / After ready (\(pct) diff) · ⌘E for PR card", tr: "Önce / Sonra hazır (\(pct) fark) · Kart için ⌘E")
            ToastHUD.shared.show(message: msg, symbolName: "rectangle.split.2x1", accent: .success, on: screen)
        }
    }

    private func finishRecordedClip(_ output: RecordedClipOutput, on screen: NSScreen) {
        let directory = prefs.validatedSaveFolderURL()
        let copyOnSave = prefs.copyOnSave
        let showPreview = prefs.showQuickPreview
        let poster = output.thumbnail
        let pixelSize = output.pixelSize
        let format = output.format
        let tempURL = output.tempFileURL
        let duration = output.durationSeconds

        SoundFX.playShutter()
        pulseStatusIconSuccess()

        struct ClipFinalizeResult: Sendable {
            let savedURL: URL
            let previewThumb: CGImage?
            let recentThumb: CGImage?
        }

        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<ClipFinalizeResult, Error> in
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let filename = ImageEncoder.defaultMediaFilename(fileExtension: format.fileExtension)
                let targetURL = ImageEncoder.uniqueFileURL(in: directory, baseFilename: filename)
                do {
                    try FileManager.default.copyItem(at: tempURL, to: targetURL)
                } catch {
                    return .failure(error)
                }
                let pThumb = ImageEncoder.makeThumbnail(
                    from: poster,
                    maxPixelWidth: 500,
                    maxPixelHeight: 300,
                    interpolation: .medium
                )
                let rThumb = ImageEncoder.makeThumbnail(
                    from: pThumb ?? poster,
                    maxPixelWidth: 220,
                    maxPixelHeight: 136,
                    interpolation: .high
                )
                return .success(ClipFinalizeResult(
                    savedURL: targetURL,
                    previewThumb: pThumb,
                    recentThumb: rThumb
                ))
            }.value

            guard let self else { return }
            switch result {
            case .failure(let error):
                try? FileManager.default.removeItem(at: tempURL)
                self.showErrorAlert(
                    title: L10n.text(en: "Clip Save Failed", tr: "Klip Kaydı Başarısız"),
                    message: error.localizedDescription
                )
            case .success(let finalized):
                var copied = false
                if copyOnSave {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    copied = pb.writeObjects([finalized.savedURL as NSURL])
                }

                let badgeText = "\(format.displayName) · \(String(format: "%.1fs", duration))"
                var tempRetained = false
                if let rThumb = finalized.recentThumb {
                    RecentCapturesStore.shared.recordPrepared(
                        thumbnail: rThumb,
                        pixelSize: pixelSize,
                        tempFileURL: tempURL,
                        savedURL: finalized.savedURL,
                        title: finalized.savedURL.lastPathComponent,
                        mediaBadge: format.displayName
                    )
                    tempRetained = true
                }

                if showPreview, let pThumb = finalized.previewThumb {
                    tempRetained = true
                    let status = copied
                        ? L10n.text(en: "\(format.displayName) Saved · Copied", tr: "\(format.displayName) Kaydedildi · Kopyalandı")
                        : L10n.text(en: "\(format.displayName) Saved", tr: "\(format.displayName) Kaydedildi")
                    self.showQuickPreview(
                        thumbnail: pThumb,
                        pixelSize: pixelSize,
                        backingFileURL: tempURL,
                        statusText: status,
                        savedURL: finalized.savedURL,
                        mediaBadge: badgeText,
                        skipSecretShield: true,
                        on: screen,
                        arrivalBounce: true
                    )
                } else {
                    if !tempRetained {
                        try? FileManager.default.removeItem(at: tempURL)
                    }
                    var msg = L10n.text(
                        en: "Saved \(badgeText): \(finalized.savedURL.lastPathComponent)",
                        tr: "Kaydedildi (\(badgeText)): \(finalized.savedURL.lastPathComponent)"
                    )
                    if copied {
                        msg += L10n.text(en: " · Copied", tr: " · Kopyalandı")
                    }
                    ToastHUD.shared.show(message: msg, symbolName: "film", accent: .success, on: screen)
                }
            }
        }
    }

    private func showQuickPreview(
        thumbnail: CGImage,
        pixelSize: CGSize,
        backingFileURL: URL,
        captureRect: CGRect? = nil,
        statusText: String,
        savedURL: URL?,
        mediaBadge: String? = nil,
        skipSecretShield: Bool = false,
        on screen: NSScreen,
        arrivalBounce: Bool = false
    ) {
        let actions = QuickPreviewHUD.Actions(
            onPin: { [weak self] fileURL, size, scr in
                Task { @MainActor [weak self] in
                    let decoded = await Task.detached(priority: .userInitiated) {
                        RecentCapturesStore.loadCGImage(from: fileURL)
                    }.value
                    guard let self, let decoded else { return }
                    self.pinImage(decoded, size: size, captureRect: captureRect, on: scr)
                }
            },
            onBeautify: { [weak self] fileURL, scr in
                Task { @MainActor [weak self] in
                    let decoded = await Task.detached(priority: .userInitiated) {
                        RecentCapturesStore.loadCGImage(from: fileURL)
                    }.value
                    guard let self, let decoded else { return }
                    self.presentBeautifyStudio(for: decoded, on: scr)
                }
            },
            onOCR: { [weak self] fileURL, scr in
                Task { @MainActor [weak self] in
                    let decoded = await Task.detached(priority: .userInitiated) {
                        RecentCapturesStore.loadCGImage(from: fileURL)
                    }.value
                    guard let self, let decoded else { return }
                    self.runOutOfProcessOCR(image: decoded, screen: scr)
                }
            },
            onSave: { [weak self] fileURL, scr in
                Task { @MainActor [weak self] in
                    let decoded = await Task.detached(priority: .userInitiated) {
                        RecentCapturesStore.loadCGImage(from: fileURL)
                    }.value
                    guard let self, let decoded else { return }
                    self.presentSaveAsPanel(image: decoded, screen: scr)
                }
            },
            onCopy: { [weak self] fileURL, scr in
                guard let self else { return }
                let ext = fileURL.pathExtension.lowercased()
                if ext == "mp4" || ext == "gif" {
                    let targetURL = savedURL ?? fileURL
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    if pb.writeObjects([targetURL as NSURL]) {
                        SoundFX.playShutter()
                        self.pulseStatusIconSuccess()
                        ToastHUD.shared.show(
                            message: L10n.text(en: "Clip copied to clipboard again", tr: "Klip panoya tekrar kopyalandı"),
                            accent: .success,
                            on: scr
                        )
                    }
                    return
                }
                Task { @MainActor [weak self] in
                    let data = await Task.detached(priority: .userInitiated) {
                        RecentCapturesStore.loadPNGData(from: fileURL)
                    }.value
                    guard let self, let data else { return }
                    if self.copyPNGDataToClipboard(data) {
                        SoundFX.playShutter()
                        self.pulseStatusIconSuccess()
                        ToastHUD.shared.show(message: L10n.text(en: "Copied to clipboard again", tr: "Panoya tekrar kopyalandı"), accent: .success, on: scr)
                    }
                }
            },
            onRevealInFinder: { url in
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        )

        let sessionID = QuickPreviewHUD.shared.show(
            thumbnail: thumbnail,
            pixelSize: pixelSize,
            backingFileURL: backingFileURL,
            statusText: statusText,
            savedURL: savedURL,
            mediaBadge: mediaBadge,
            on: screen,
            arrivalBounce: arrivalBounce,
            actions: actions
        )

        if prefs.secretShieldEnabled && !skipSecretShield {
            runSecretShieldScan(
                sessionID: sessionID,
                backingFileURL: backingFileURL,
                savedURL: savedURL,
                on: screen
            )
        }
    }

    private func runSecretShieldScan(
        sessionID: UUID,
        backingFileURL: URL,
        savedURL: URL?,
        on screen: NSScreen
    ) {
        Task { @MainActor [weak self] in
            let matches: [SensitiveMatch] = await Task.detached(priority: .utility) { () -> [SensitiveMatch] in
                // Zero-pixel header check (< 2 KB metadata, 0 MB CGImage decode in main ShotLite process!)
                guard let src = CGImageSourceCreateWithURL(
                    backingFileURL as CFURL,
                    [kCGImageSourceShouldCache: false] as CFDictionary
                ),
                let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                let w = props[kCGImagePropertyPixelWidth] as? Int,
                let h = props[kCGImagePropertyPixelHeight] as? Int,
                w >= 60, h >= 20 else {
                    return []
                }
                guard let lines = try? await OCRRunner.recognizeBoxes(fromFileURL: backingFileURL),
                      !lines.isEmpty else {
                    return []
                }
                return PIIRedactor.detectSensitiveRegions(in: lines)
            }.value

            guard let self, !matches.isEmpty else { return }
            var didTrigger = false
            QuickPreviewHUD.shared.attachSecretShieldWarning(
                sessionID: sessionID,
                matchCount: matches.count
            ) { [weak self] in
                guard let self, !didTrigger else { return }
                didTrigger = true
                self.applySecretShieldRedaction(
                    sessionID: sessionID,
                    backingFileURL: backingFileURL,
                    savedURL: savedURL,
                    matches: matches,
                    on: screen
                )
            }
        }
    }

    private func applySecretShieldRedaction(
        sessionID: UUID,
        backingFileURL: URL,
        savedURL: URL?,
        matches: [SensitiveMatch],
        on screen: NSScreen
    ) {
        Task { @MainActor [weak self] in
            struct RedactOutput: Sendable {
                let pngData: Data
                let previewThumb: CGImage?
                let recentThumb: CGImage?
            }

            let output: RedactOutput? = await Task.detached(priority: .userInitiated) {
                guard let source = RecentCapturesStore.loadCGImage(from: backingFileURL),
                      let redacted = PIIRedactor.redact(image: source, matches: matches),
                      let pngData = ImageEncoder.encode(redacted, format: .png) else {
                    return nil
                }

                // Overwrite temp backing file in its existing format
                if backingFileURL.pathExtension.lowercased() == "jpg" || backingFileURL.pathExtension.lowercased() == "jpeg" {
                    if let jpgData = ImageEncoder.encode(redacted, format: .jpeg) {
                        try? jpgData.write(to: backingFileURL, options: .atomic)
                    } else {
                        try? pngData.write(to: backingFileURL, options: .atomic)
                    }
                } else {
                    try? pngData.write(to: backingFileURL, options: .atomic)
                }

                // Also overwrite saved file on disk so unredacted PII is not left behind
                if let savedURL {
                    let ext = savedURL.pathExtension.lowercased()
                    if ext == "jpg" || ext == "jpeg" {
                        if let jpgData = ImageEncoder.encode(redacted, format: .jpeg) {
                            try? jpgData.write(to: savedURL, options: .atomic)
                        }
                    } else {
                        try? pngData.write(to: savedURL, options: .atomic)
                    }
                }

                let previewThumb = ImageEncoder.makeThumbnail(
                    from: redacted,
                    maxPixelWidth: 500,
                    maxPixelHeight: 300,
                    interpolation: .medium
                )
                let recentThumb = ImageEncoder.makeThumbnail(
                    from: previewThumb ?? redacted,
                    maxPixelWidth: 220,
                    maxPixelHeight: 136,
                    interpolation: .high
                )
                return RedactOutput(pngData: pngData, previewThumb: previewThumb, recentThumb: recentThumb)
            }.value

            guard let self, let output else {
                ToastHUD.shared.show(
                    message: L10n.text(en: "Could not redact image", tr: "Görsel sansürlenemedi"),
                    symbolName: "xmark.circle.fill",
                    accent: .error,
                    on: screen
                )
                return
            }

            _ = self.copyPNGDataToClipboard(output.pngData)
            if let rt = output.recentThumb {
                RecentCapturesStore.shared.replaceThumbnail(forTempURL: backingFileURL, with: rt)
            }
            QuickPreviewHUD.shared.markRedacted(
                sessionID: sessionID,
                updatedThumbnail: output.previewThumb,
                updatedBackingURL: backingFileURL
            )
            SoundFX.playShutter()
            self.pulseStatusIconSuccess()
            ToastHUD.shared.show(
                message: L10n.text(
                    en: "Redacted \(matches.count) sensitive item(s) & copied",
                    tr: "\(matches.count) hassas veri sansürlendi ve kopyalandı"
                ),
                symbolName: "lock.shield.fill",
                accent: .success,
                on: screen
            )
        }
    }

    private func runOutOfProcessOCR(image: CGImage, screen: NSScreen) {
        ToastHUD.shared.show(
            message: L10n.text(en: "Recognizing text…", tr: "Metin okunuyor…"),
            symbolName: "text.viewfinder",
            accent: .info,
            on: screen
        )

        Task { @MainActor [weak self] in
            do {
                let text = try await OCRRunner.recognizeText(from: image)
                if text.isEmpty {
                    ToastHUD.shared.show(
                        message: L10n.text(en: "No text found in selection", tr: "Seçili alanda metin bulunamadı"),
                        symbolName: "exclamationmark.circle.fill",
                        accent: .warning,
                        on: screen
                    )
                } else {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                    SoundFX.playShutter()
                    self?.pulseStatusIconSuccess()
                    let lineCount = text.components(separatedBy: .newlines).count
                    let isSingleBarcodeOrURL = lineCount == 1 && (
                        text.hasPrefix("http://") || text.hasPrefix("https://") || text.hasPrefix("WIFI:")
                    )
                    if isSingleBarcodeOrURL {
                        ToastHUD.shared.show(
                            message: L10n.text(
                                en: "Link / QR copied · Paste with ⌘V",
                                tr: "Bağlantı / QR kopyalandı · ⌘V ile yapıştır"
                            ),
                            symbolName: "qrcode.viewfinder",
                            accent: .success,
                            on: screen
                        )
                    } else {
                        let suffix = lineCount > 1
                            ? L10n.text(en: "\(lineCount) lines", tr: "\(lineCount) satır")
                            : L10n.text(en: "\(text.count) chars", tr: "\(text.count) karakter")
                        ToastHUD.shared.show(
                            message: L10n.text(
                                en: "Text copied (\(suffix)) · Paste with ⌘V",
                                tr: "Metin kopyalandı (\(suffix)) · ⌘V ile yapıştır"
                            ),
                            accent: .success,
                            on: screen
                        )
                    }
                }
            } catch {
                ToastHUD.shared.show(
                    message: error.localizedDescription,
                    symbolName: "xmark.circle.fill",
                    accent: .error,
                    on: screen
                )
            }
        }
    }

    private func tearDownOverlays(restorePreviousApp: Bool) {
        autoreleasepool {
            for backdrop in overlayBackdrops {
                backdrop.teardown()
            }
            for window in overlayWindows {
                window.releaseBackingStoreAndClose()
            }
            overlayViews.removeAll(keepingCapacity: false)
            overlayBackdrops.removeAll(keepingCapacity: false)
            overlayWindows.removeAll(keepingCapacity: false)
            isCapturing = false
            CATransaction.flush()
        }

        NSCursor.arrow.set()

        if restorePreviousApp, let app = previousFrontmostApp {
            app.activate()
        }
        if restorePreviousApp {
            previousFrontmostApp = nil
        }
        AnnotationRenderer.clearTransientCaches()
        ScreenCapturer.scheduleIdleCacheEviction()
        MemoryStats.reclaimUnusedMemory()
    }

    // MARK: - Single-Pass Non-Blocking Copy & Save Operations

    @discardableResult
    private func copyPNGDataToClipboard(_ pngData: Data) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setData(pngData, forType: .png)
    }

    private func finishCopyCapture(
        image: CGImage,
        screenRect: CGRect,
        screen: NSScreen,
        title: String,
        statusText: String,
        toastMessage: String,
        isFullScreen: Bool,
        flyToPreview: Bool
    ) {
        let pixelSize = CGSize(width: image.width, height: image.height)
        let showPreview = prefs.showQuickPreview
        let previewThumb = ImageEncoder.makeThumbnail(
            from: image,
            maxPixelWidth: 500,
            maxPixelHeight: 300,
            interpolation: .medium
        )

        // Immediate tactile & visual feedback on MainActor (0 ms wait for PNG encode)
        SoundFX.playShutter()
        if flyToPreview || isFullScreen {
            CaptureFlashEffect.flash(rect: screenRect, isFullScreen: isFullScreen)
        }
        pulseStatusIconSuccess()

        // Streaming PNG encode straight to temp disk + memory-mapped read (zero heap buffer doubling!)
        let encodeTask = Task.detached(priority: .userInitiated) { () -> (Data, URL, CGImage?)? in
            let tempURL = RecentCapturesStore.makeTempFileURL(fileExtension: "png")
            guard ImageEncoder.encodeToFile(image, outputURL: tempURL, format: .png),
                  let pngData = try? Data(contentsOf: tempURL, options: .mappedIfSafe) else {
                return nil
            }
            let recentThumb = ImageEncoder.makeThumbnail(
                from: previewThumb ?? image,
                maxPixelWidth: 220,
                maxPixelHeight: 136,
                interpolation: .high
            )
            return (pngData, tempURL, recentThumb)
        }

        // Start flight animation immediately with lightweight thumbnail (never retaining full 25 MB CGImage!)
        if showPreview, flyToPreview, let thumb = previewThumb {
            let target = QuickPreviewHUD.targetFrame(forPixelSize: pixelSize, on: screen)
            CaptureFlashEffect.flyThumbnail(
                image: thumb,
                from: screenRect,
                to: target,
                on: screen
            ) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, let (_, tempURL, _) = await encodeTask.value else { return }
                    self.showQuickPreview(
                        thumbnail: thumb,
                        pixelSize: pixelSize,
                        backingFileURL: tempURL,
                        captureRect: isFullScreen ? nil : screenRect,
                        statusText: statusText,
                        savedURL: nil,
                        on: screen,
                        arrivalBounce: true
                    )
                }
            }
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let (pngData, tempURL, recentThumb) = await encodeTask.value else {
                ToastHUD.shared.show(message: L10n.text(en: "Could not encode image", tr: "Görsel kodlanamadı"), symbolName: "xmark.circle.fill", accent: .error, on: screen)
                return
            }
            self.copyPNGDataToClipboard(pngData)
            if let rt = recentThumb {
                RecentCapturesStore.shared.recordPrepared(
                    thumbnail: rt,
                    pixelSize: pixelSize,
                    tempFileURL: tempURL,
                    savedURL: nil,
                    title: title
                )
            }
            if showPreview {
                if !flyToPreview, let thumb = previewThumb {
                    self.showQuickPreview(
                        thumbnail: thumb,
                        pixelSize: pixelSize,
                        backingFileURL: tempURL,
                        captureRect: isFullScreen ? nil : screenRect,
                        statusText: statusText,
                        savedURL: nil,
                        on: screen,
                        arrivalBounce: false
                    )
                }
            } else {
                ToastHUD.shared.show(
                    message: toastMessage,
                    accent: .success,
                    on: screen
                )
            }
        }
    }

    /// Zero-canvas completion path for `ScrollStitcher.streamStitchedPNG` (`< 256 KB` encoder scratch RAM even for 16,000 px captures).
    private func finishStreamedPNGCapture(
        streamed: ScrollingCaptureController.StreamedCaptureResult,
        screenRect: CGRect,
        screen: NSScreen,
        title: String,
        statusText: String,
        toastMessage: String
    ) {
        let showPreview = prefs.showQuickPreview
        SoundFX.playShutter()
        pulseStatusIconSuccess()

        Task { @MainActor [weak self] in
            let prepared = await Task.detached(priority: .userInitiated) { () -> (Data, CGImage?)? in
                guard let mappedPNG = try? Data(contentsOf: streamed.pngFileURL, options: .mappedIfSafe) else {
                    return nil
                }
                let recentThumb: CGImage?
                if let thumb = streamed.previewThumbnail {
                    recentThumb = ImageEncoder.makeThumbnail(
                        from: thumb,
                        maxPixelWidth: 220,
                        maxPixelHeight: 136,
                        interpolation: .high
                    ) ?? thumb
                } else {
                    recentThumb = nil
                }
                return (mappedPNG, recentThumb)
            }.value

            guard let self else { return }
            guard let (pngData, recentThumb) = prepared else {
                ToastHUD.shared.show(
                    message: L10n.text(en: "Could not encode image", tr: "Görsel kodlanamadı"),
                    symbolName: "xmark.circle.fill",
                    accent: .error,
                    on: screen
                )
                return
            }

            self.copyPNGDataToClipboard(pngData)
            if let rt = recentThumb {
                RecentCapturesStore.shared.recordPrepared(
                    thumbnail: rt,
                    pixelSize: streamed.pixelSize,
                    tempFileURL: streamed.pngFileURL,
                    savedURL: nil,
                    title: title
                )
            }

            if showPreview, let thumb = streamed.previewThumbnail ?? recentThumb {
                self.showQuickPreview(
                    thumbnail: thumb,
                    pixelSize: streamed.pixelSize,
                    backingFileURL: streamed.pngFileURL,
                    captureRect: screenRect,
                    statusText: statusText,
                    savedURL: nil,
                    on: screen,
                    arrivalBounce: false
                )
            } else {
                ToastHUD.shared.show(
                    message: toastMessage,
                    accent: .success,
                    on: screen
                )
            }
            MemoryStats.reclaimUnusedMemory()
        }
    }

    private func performQuickSave(
        image: CGImage,
        screenRect: CGRect,
        screen: NSScreen,
        flyToPreview: Bool = true
    ) {
        let format = prefs.imageFormat
        let copyOnSave = prefs.copyOnSave
        let showPreview = prefs.showQuickPreview
        let directory = prefs.validatedSaveFolderURL()
        let pixelSize = CGSize(width: image.width, height: image.height)
        let previewThumb = ImageEncoder.makeThumbnail(
            from: image,
            maxPixelWidth: 500,
            maxPixelHeight: 300,
            interpolation: .medium
        )

        SoundFX.playShutter()
        if flyToPreview {
            CaptureFlashEffect.flash(rect: screenRect)
        }
        pulseStatusIconSuccess()

        struct QuickSaveResult: Sendable {
            let savedURL: URL
            let tempFileURL: URL
            let clipboardPNG: Data?
            let recentThumb: CGImage?
        }

        let saveTask = Task.detached(priority: .userInitiated) { () -> Result<QuickSaveResult, Error> in
            guard let encoded = ImageEncoder.encode(image, format: format) else {
                return .failure(NSError(domain: "ShotLite", code: 10, userInfo: [NSLocalizedDescriptionKey: L10n.text(en: "Could not encode image", tr: "Görsel kodlanamadı")]))
            }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let filename = ImageEncoder.defaultFilename(format: format)
            let targetURL = ImageEncoder.uniqueFileURL(in: directory, baseFilename: filename)

            do {
                try encoded.write(to: targetURL, options: .atomic)
            } catch {
                return .failure(error)
            }

            // Single-pass: NEVER double-encode PNG for JPEG quick-save when copyOnSave is false!
            let clipboardPNG: Data?
            let tempFileURL: URL
            if format == .png {
                clipboardPNG = copyOnSave ? encoded : nil
                tempFileURL = RecentCapturesStore.makeTempFileURL(fileExtension: "png")
                try? encoded.write(to: tempFileURL, options: .atomic)
            } else if copyOnSave {
                let png = ImageEncoder.encode(image, format: .png)
                clipboardPNG = png
                if let png {
                    tempFileURL = RecentCapturesStore.makeTempFileURL(fileExtension: "png")
                    try? png.write(to: tempFileURL, options: .atomic)
                } else {
                    tempFileURL = RecentCapturesStore.makeTempFileURL(fileExtension: "jpg")
                    try? encoded.write(to: tempFileURL, options: .atomic)
                }
            } else {
                clipboardPNG = nil
                tempFileURL = RecentCapturesStore.makeTempFileURL(fileExtension: "jpg")
                try? encoded.write(to: tempFileURL, options: .atomic)
            }

            let recentThumb = ImageEncoder.makeThumbnail(
                from: previewThumb ?? image,
                maxPixelWidth: 220,
                maxPixelHeight: 136,
                interpolation: .high
            )
            return .success(QuickSaveResult(
                savedURL: targetURL,
                tempFileURL: tempFileURL,
                clipboardPNG: clipboardPNG,
                recentThumb: recentThumb
            ))
        }

        if showPreview, flyToPreview, let thumb = previewThumb {
            let target = QuickPreviewHUD.targetFrame(forPixelSize: pixelSize, on: screen)
            CaptureFlashEffect.flyThumbnail(
                image: thumb,
                from: screenRect,
                to: target,
                on: screen
            ) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if case .success(let res) = await saveTask.value {
                        let status = (res.clipboardPNG != nil)
                            ? L10n.text(en: "Saved · Copied", tr: "Kaydedildi · Kopyalandı")
                            : L10n.text(en: "Saved", tr: "Kaydedildi")
                        self.showQuickPreview(
                            thumbnail: thumb,
                            pixelSize: pixelSize,
                            backingFileURL: res.tempFileURL,
                            captureRect: screenRect,
                            statusText: status,
                            savedURL: res.savedURL,
                            on: screen,
                            arrivalBounce: true
                        )
                    }
                }
            }
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            switch await saveTask.value {
            case .failure(let error):
                self.showErrorAlert(title: L10n.text(en: "Save Failed", tr: "Kayıt Başarısız"), message: error.localizedDescription)
            case .success(let res):
                var copied = false
                if let png = res.clipboardPNG {
                    copied = self.copyPNGDataToClipboard(png)
                }
                if let rt = res.recentThumb {
                    RecentCapturesStore.shared.recordPrepared(
                        thumbnail: rt,
                        pixelSize: pixelSize,
                        tempFileURL: res.tempFileURL,
                        savedURL: res.savedURL,
                        title: res.savedURL.lastPathComponent
                    )
                }
                if showPreview {
                    if !flyToPreview, let thumb = previewThumb {
                        let status = copied
                            ? L10n.text(en: "Saved · Copied", tr: "Kaydedildi · Kopyalandı")
                            : L10n.text(en: "Saved", tr: "Kaydedildi")
                        self.showQuickPreview(
                            thumbnail: thumb,
                            pixelSize: pixelSize,
                            backingFileURL: res.tempFileURL,
                            captureRect: screenRect,
                            statusText: status,
                            savedURL: res.savedURL,
                            on: screen,
                            arrivalBounce: false
                        )
                    }
                } else {
                    var message = L10n.text(en: "Saved: \(res.savedURL.lastPathComponent)", tr: "Kaydedildi: \(res.savedURL.lastPathComponent)")
                    if copied { message += L10n.text(en: " · Copied", tr: " · Kopyalandı") }
                    ToastHUD.shared.show(message: message, accent: .success, on: screen)
                }
            }
        }
    }

    private func presentSaveAsPanel(image: CGImage, screen: NSScreen) {
        let panel = NSSavePanel()
        panel.title = L10n.text(en: "Save Screenshot", tr: "Ekran Görüntüsünü Kaydet")
        panel.directoryURL = prefs.saveFolderURL
        panel.canCreateDirectories = true

        var selectedFormat = prefs.imageFormat
        panel.allowedContentTypes = [selectedFormat.utType]
        panel.nameFieldStringValue = ImageEncoder.defaultFilename(format: selectedFormat)

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 34))
        let label = NSTextField(labelWithString: "Format:")
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false

        let segmented = NSSegmentedControl(labels: ["PNG", "JPEG"], trackingMode: .selectOne, target: nil, action: nil)
        segmented.selectedSegment = selectedFormat == .png ? 0 : 1
        segmented.translatesAutoresizingMaskIntoConstraints = false

        let formatObserver = FormatSelectionProxy { newFormat in
            selectedFormat = newFormat
            panel.allowedContentTypes = [newFormat.utType]
            let currentName = panel.nameFieldStringValue
            let stem = (currentName as NSString).deletingPathExtension
            let cleanStem = stem.isEmpty ? "ShotLite" : stem
            panel.nameFieldStringValue = "\(cleanStem).\(newFormat.fileExtension)"
        }
        segmented.target = formatObserver
        segmented.action = #selector(FormatSelectionProxy.segmentChanged(_:))

        accessory.addSubview(label)
        accessory.addSubview(segmented)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: accessory.leadingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: accessory.centerYAnchor),
            segmented.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 10),
            segmented.centerYAnchor.constraint(equalTo: accessory.centerYAnchor),
        ])
        panel.accessoryView = accessory

        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        withExtendedLifetime(formatObserver) {}

        let restoreApp = previousFrontmostApp
        previousFrontmostApp = nil

        guard response == .OK, let destinationURL = panel.url else {
            restoreApp?.activate()
            return
        }

        let copyOnSave = prefs.copyOnSave
        prefs.saveFolderURL = destinationURL.deletingLastPathComponent()
        prefs.imageFormat = selectedFormat
        restoreApp?.activate()

        let formatToSave = selectedFormat
        Task { @MainActor [weak self] in
            let result: Result<(String, Data?), Error> = await Task.detached(priority: .userInitiated) {
                guard let encoded = ImageEncoder.encode(image, format: formatToSave) else {
                    return .failure(NSError(domain: "ShotLite", code: 11, userInfo: [NSLocalizedDescriptionKey: L10n.text(en: "Could not encode image", tr: "Görsel kodlanamadı")]))
                }
                do {
                    try encoded.write(to: destinationURL, options: .atomic)
                    let clipboardPNG: Data? = copyOnSave
                        ? (formatToSave == .png ? encoded : ImageEncoder.encode(image, format: .png))
                        : nil
                    return .success((destinationURL.lastPathComponent, clipboardPNG))
                } catch {
                    return .failure(error)
                }
            }.value

            guard let self else { return }
            switch result {
            case .failure(let error):
                if (error as NSError).code == 11 {
                    ToastHUD.shared.show(message: L10n.text(en: "Could not encode image", tr: "Görsel kodlanamadı"), symbolName: "xmark.circle.fill", accent: .error, on: screen)
                } else {
                    self.showErrorAlert(title: L10n.text(en: "Save Failed", tr: "Kayıt Başarısız"), message: error.localizedDescription)
                }
            case .success(let (filename, clipboardPNG)):
                var message = L10n.text(en: "Saved: \(filename)", tr: "Kaydedildi: \(filename)")
                if let png = clipboardPNG, self.copyPNGDataToClipboard(png) {
                    message += L10n.text(en: " · Copied", tr: " · Kopyalandı")
                }
                SoundFX.playShutter()
                self.pulseStatusIconSuccess()
                ToastHUD.shared.show(message: message, on: screen)
            }
        }
    }

    // MARK: - Menu Actions

    @objc private func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.title = L10n.text(en: "Choose Quick Save Folder", tr: "Hızlı Kayıt Klasörü Seç")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = prefs.saveFolderURL

        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            prefs.saveFolderURL = url
            ToastHUD.shared.show(message: L10n.text(en: "Folder updated: \(url.lastPathComponent)", tr: "Klasör güncellendi: \(url.lastPathComponent)"))
        }
    }

    @objc private func openSaveFolder() {
        NSWorkspace.shared.open(prefs.saveFolderURL)
    }

    @objc private func selectPNGFormat() { prefs.imageFormat = .png }
    @objc private func selectJPEGFormat() { prefs.imageFormat = .jpeg }
    @objc private func selectLanguageFromMenu(_ sender: NSMenuItem) {
        let all = AppLanguage.allCases
        guard all.indices.contains(sender.tag) else { return }
        prefs.appLanguage = all[sender.tag]
        setupMinimalMainMenu()
        updateStatusItemTooltip()
    }
    @objc private func toggleCopyOnSave() { prefs.copyOnSave.toggle() }
    @objc private func toggleQuickPreview() { prefs.showQuickPreview.toggle() }
    @objc private func toggleSecretShield() { prefs.secretShieldEnabled.toggle() }
    @objc private func toggleSoundFX() { prefs.playSound.toggle() }

    @objc private func unlockGhostPins() {
        PinManager.shared.unlockAllGhostPins()
        ToastHUD.shared.show(
            message: L10n.text(en: "Ghost overlay pins unlocked", tr: "Hayalet sabitlemeler kilitten çıkarıldı"),
            symbolName: "lock.open",
            accent: .info
        )
    }

    @objc private func closeAllPins() {
        PinManager.shared.closeAll()
        ToastHUD.shared.show(message: L10n.text(en: "All pinned images closed", tr: "Tüm sabit görseller kapatıldı"), symbolName: "pin.slash.fill", accent: .info)
    }

    @objc private func toggleLaunchAtLogin() {
        let next = !prefs.launchAtLogin
        do {
            try prefs.setLaunchAtLogin(next)
            ToastHUD.shared.show(message: next
                ? L10n.text(en: "Launch at login enabled", tr: "Girişte başlatma açıldı")
                : L10n.text(en: "Launch at login disabled", tr: "Girişte başlatma kapatıldı"))
        } catch {
            showErrorAlert(
                title: L10n.text(en: "Could Not Update Launch at Login", tr: "Girişte Başlatma Ayarlanamadı"),
                message: L10n.text(
                    en: "Enable ShotLite in System Settings → General → Login Items.\n(\(error.localizedDescription))",
                    tr: "Sistem Ayarları → Genel → Oturum Açma Öğeleri üzerinden izin verebilirsiniz.\n(\(error.localizedDescription))"
                )
            )
        }
    }

    @objc private func openShortcutPanel() {
        shortcutController?.closePanel()
        let controller = ShortcutPanelController()
        shortcutController = controller
        controller.show(
            area: prefs.areaHotKey,
            ocr: prefs.ocrHotKey,
            fullScreen: prefs.fullScreenHotKey,
            onChange: { [weak self] target, newSpec in
                guard let self else { return false }
                let action: HotKeyManager.Action
                switch target {
                case .area:       action = .captureArea
                case .ocr:        action = .captureOCR
                case .fullScreen: action = .captureFullScreen
                }
                let ok = self.registerHotKey(action, spec: newSpec)
                if ok {
                    switch target {
                    case .area:
                        self.prefs.areaHotKey = newSpec
                        self.updateStatusItemTooltip()
                    case .ocr:
                        self.prefs.ocrHotKey = newSpec
                    case .fullScreen:
                        self.prefs.fullScreenHotKey = newSpec
                    }
                    ToastHUD.shared.show(message: L10n.text(
                        en: "\(target.title) shortcut: \(newSpec.displayString)",
                        tr: "\(target.title) kısayolu: \(newSpec.displayString)"
                    ))
                }
                return ok
            },
            onClose: { [weak self] in
                self?.shortcutController = nil
            }
        )
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Error & Permission Alerts

    private func handleCaptureError(_ error: Error) {
        if let captureError = error as? CaptureError, case .permissionDenied = captureError {
            CGRequestScreenCaptureAccess()
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = L10n.text(en: "Screen Recording Permission Required", tr: "Ekran Kaydı İzni Gerekiyor")
            alert.informativeText = L10n.text(
                en: "Enable ShotLite in System Settings → Privacy & Security → Screen & System Audio Recording.\n\nIf ShotLite isn't listed, click '+' at the bottom left, add ShotLite from Applications, and relaunch.",
                tr: "Sistem Ayarları → Gizlilik ve Güvenlik → Ekran ve Sistem Sesi Kaydı ekranında ShotLite'ı etkinleştirin.\n\nListede görünmüyorsa sol alttaki '+' butonuna tıklayıp Uygulamalar klasöründen ShotLite'ı ekleyin ve yeniden açın."
            )
            alert.addButton(withTitle: L10n.text(en: "Open System Settings", tr: "Sistem Ayarlarını Aç"))
            alert.addButton(withTitle: L10n.text(en: "Cancel", tr: "İptal"))
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
            return
        }

        showErrorAlert(title: L10n.text(en: "Screen Capture Failed", tr: "Ekran Yakalanamadı"), message: error.localizedDescription)
    }

    private func showErrorAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.text(en: "OK", tr: "Tamam"))
        alert.runModal()
    }
}

@MainActor
private final class FormatSelectionProxy: NSObject {
    private let onSelect: (ImageFormat) -> Void

    init(onSelect: @escaping (ImageFormat) -> Void) {
        self.onSelect = onSelect
    }

    @objc func segmentChanged(_ sender: NSSegmentedControl) {
        onSelect(sender.selectedSegment == 0 ? .png : .jpeg)
    }
}
