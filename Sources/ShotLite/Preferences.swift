import Foundation
import ServiceManagement
import ShotLiteCore

@MainActor
final class Preferences {
    static let shared = Preferences()

    private let defaults = UserDefaults.standard

    // In-memory cache eliminates repeated JSONDecoder/UserDefaults/FileManager lookups on every UI refresh.
    private var cachedSaveFolderURL: URL?
    private var cachedImageFormat: ImageFormat?
    private var cachedCopyOnSave: Bool?
    private var cachedShowQuickPreview: Bool?
    private var cachedPlaySound: Bool?
    private var cachedSecretShieldEnabled: Bool?
    private var cachedAreaHotKey: HotKeySpec?
    private var cachedFullScreenHotKey: HotKeySpec?
    private var cachedOCRHotKey: HotKeySpec?
    private var cachedBeautifyConfig: BeautifyConfig?
    private var cachedAppLanguage: AppLanguage?
    private var cachedClipFormat: ClipFormat?
    private var cachedClipShowClicks: Bool?
    private var cachedClipShowKeys: Bool?

    private enum Keys {
        static let saveFolderPath = "saveFolderPath"
        static let imageFormat = "imageFormat"
        static let copyOnSave = "copyOnSave"
        static let showQuickPreview = "showQuickPreview"
        static let playSound = "playSound"
        static let secretShieldEnabled = "secretShieldEnabled"
        static let areaHotKey = "areaHotKey"
        static let fullScreenHotKey = "fullScreenHotKey"
        static let ocrHotKey = "ocrHotKey"
        static let beautifyConfig = "beautifyConfig"
        static let appLanguage = "appLanguage"
        static let clipFormat = "clipFormat"
        static let clipShowClicks = "clipShowClicks"
        static let clipShowKeys = "clipShowKeys"
    }

    private init() {
        L10n.setLanguage(appLanguage)
    }

    var saveFolderURL: URL {
        get {
            if let cached = cachedSaveFolderURL {
                return cached
            }
            let resolved: URL
            if let path = defaults.string(forKey: Keys.saveFolderPath), !path.isEmpty {
                let url = URL(fileURLWithPath: path, isDirectory: true)
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    resolved = url
                } else {
                    resolved = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
                }
            } else {
                resolved = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
            }
            cachedSaveFolderURL = resolved
            return resolved
        }
        set {
            cachedSaveFolderURL = newValue
            defaults.set(newValue.path, forKey: Keys.saveFolderPath)
        }
    }

    /// Re-verifies the saved folder exists right before writing a file, falling back cleanly to Desktop if deleted.
    func validatedSaveFolderURL() -> URL {
        let url = saveFolderURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return url
        }
        let fallback = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        cachedSaveFolderURL = fallback
        return fallback
    }

    var imageFormat: ImageFormat {
        get {
            if let cached = cachedImageFormat { return cached }
            let resolved: ImageFormat
            if let raw = defaults.string(forKey: Keys.imageFormat), let format = ImageFormat(rawValue: raw) {
                resolved = format
            } else {
                resolved = .png
            }
            cachedImageFormat = resolved
            return resolved
        }
        set {
            cachedImageFormat = newValue
            defaults.set(newValue.rawValue, forKey: Keys.imageFormat)
        }
    }

    /// When enabled, Quick Save and Save As also copy the screenshot to the clipboard.
    var copyOnSave: Bool {
        get {
            if let cached = cachedCopyOnSave { return cached }
            let resolved = defaults.object(forKey: Keys.copyOnSave) == nil ? true : defaults.bool(forKey: Keys.copyOnSave)
            cachedCopyOnSave = resolved
            return resolved
        }
        set {
            cachedCopyOnSave = newValue
            defaults.set(newValue, forKey: Keys.copyOnSave)
        }
    }

    /// Floating CleanShot-style Quick Preview card after copy / save (destroys itself after dismiss).
    var showQuickPreview: Bool {
        get {
            if let cached = cachedShowQuickPreview { return cached }
            let resolved = defaults.object(forKey: Keys.showQuickPreview) == nil ? true : defaults.bool(forKey: Keys.showQuickPreview)
            cachedShowQuickPreview = resolved
            return resolved
        }
        set {
            cachedShowQuickPreview = newValue
            defaults.set(newValue, forKey: Keys.showQuickPreview)
        }
    }

    /// Subtle tactile shutter feedback sound on capture completion.
    var playSound: Bool {
        get {
            if let cached = cachedPlaySound { return cached }
            let resolved = defaults.object(forKey: Keys.playSound) == nil ? true : defaults.bool(forKey: Keys.playSound)
            cachedPlaySound = resolved
            return resolved
        }
        set {
            cachedPlaySound = newValue
            defaults.set(newValue, forKey: Keys.playSound)
        }
    }

    /// Background Secret Shield guard: scans captures via the isolated OCR helper and warns in Quick Preview
    /// if emails, API keys, JWTs, IBANs, or secrets are exposed so users can redact & re-copy in one click.
    var secretShieldEnabled: Bool {
        get {
            if let cached = cachedSecretShieldEnabled { return cached }
            let resolved = defaults.object(forKey: Keys.secretShieldEnabled) == nil ? true : defaults.bool(forKey: Keys.secretShieldEnabled)
            cachedSecretShieldEnabled = resolved
            return resolved
        }
        set {
            cachedSecretShieldEnabled = newValue
            defaults.set(newValue, forKey: Keys.secretShieldEnabled)
        }
    }

    var areaHotKey: HotKeySpec {
        get {
            if let cached = cachedAreaHotKey { return cached }
            let resolved = loadHotKey(forKey: Keys.areaHotKey) ?? .defaultAreaCapture
            cachedAreaHotKey = resolved
            return resolved
        }
        set {
            cachedAreaHotKey = newValue
            saveHotKey(newValue, forKey: Keys.areaHotKey)
        }
    }

    var fullScreenHotKey: HotKeySpec {
        get {
            if let cached = cachedFullScreenHotKey { return cached }
            let resolved = loadHotKey(forKey: Keys.fullScreenHotKey) ?? .defaultFullScreenCapture
            cachedFullScreenHotKey = resolved
            return resolved
        }
        set {
            cachedFullScreenHotKey = newValue
            saveHotKey(newValue, forKey: Keys.fullScreenHotKey)
        }
    }

    var ocrHotKey: HotKeySpec {
        get {
            if let cached = cachedOCRHotKey { return cached }
            let resolved = loadHotKey(forKey: Keys.ocrHotKey) ?? .defaultOCRCapture
            cachedOCRHotKey = resolved
            return resolved
        }
        set {
            cachedOCRHotKey = newValue
            saveHotKey(newValue, forKey: Keys.ocrHotKey)
        }
    }

    var beautifyConfig: BeautifyConfig {
        get {
            if let cached = cachedBeautifyConfig { return cached }
            let resolved: BeautifyConfig
            if let data = defaults.data(forKey: Keys.beautifyConfig),
               let decoded = try? JSONDecoder().decode(BeautifyConfig.self, from: data) {
                resolved = decoded
            } else {
                resolved = BeautifyConfig()
            }
            cachedBeautifyConfig = resolved
            return resolved
        }
        set {
            cachedBeautifyConfig = newValue
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.beautifyConfig)
            }
        }
    }

    var appLanguage: AppLanguage {
        get {
            if let cached = cachedAppLanguage { return cached }
            let resolved: AppLanguage
            if let raw = defaults.string(forKey: Keys.appLanguage),
               let parsed = AppLanguage(rawValue: raw) {
                resolved = parsed
            } else {
                resolved = .system
            }
            cachedAppLanguage = resolved
            return resolved
        }
        set {
            cachedAppLanguage = newValue
            defaults.set(newValue.rawValue, forKey: Keys.appLanguage)
            L10n.setLanguage(newValue)
        }
    }

    var clipFormat: ClipFormat {
        get {
            if let cached = cachedClipFormat { return cached }
            let resolved: ClipFormat
            if let raw = defaults.string(forKey: Keys.clipFormat),
               let parsed = ClipFormat(rawValue: raw) {
                resolved = parsed
            } else {
                resolved = .mp4
            }
            cachedClipFormat = resolved
            return resolved
        }
        set {
            cachedClipFormat = newValue
            defaults.set(newValue.rawValue, forKey: Keys.clipFormat)
        }
    }

    var clipShowClicks: Bool {
        get {
            if let cached = cachedClipShowClicks { return cached }
            let resolved = defaults.object(forKey: Keys.clipShowClicks) == nil
                ? true
                : defaults.bool(forKey: Keys.clipShowClicks)
            cachedClipShowClicks = resolved
            return resolved
        }
        set {
            cachedClipShowClicks = newValue
            defaults.set(newValue, forKey: Keys.clipShowClicks)
        }
    }

    var clipShowKeys: Bool {
        get {
            if let cached = cachedClipShowKeys { return cached }
            let resolved = defaults.object(forKey: Keys.clipShowKeys) == nil
                ? true
                : defaults.bool(forKey: Keys.clipShowKeys)
            cachedClipShowKeys = resolved
            return resolved
        }
        set {
            cachedClipShowKeys = newValue
            defaults.set(newValue, forKey: Keys.clipShowKeys)
        }
    }

    var launchAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    private func loadHotKey(forKey key: String) -> HotKeySpec? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotKeySpec.self, from: data)
    }

    private func saveHotKey(_ spec: HotKeySpec, forKey key: String) {
        if let data = try? JSONEncoder().encode(spec) {
            defaults.set(data, forKey: key)
        }
    }
}
