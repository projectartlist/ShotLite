import Foundation
import os

/// Supported UI language preferences for ShotLite.
public enum AppLanguage: String, CaseIterable, Sendable, Equatable, Codable {
    case system
    case english
    case turkish

    public enum Resolved: String, Sendable, Equatable {
        case english = "en"
        case turkish = "tr"
    }

    /// Resolves `.system` against the provided macOS preferred language list.
    /// Defaults to English for all non-Turkish locales so global users get English out of the box.
    public func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> Resolved {
        switch self {
        case .english:
            return .english
        case .turkish:
            return .turkish
        case .system:
            if let primary = preferredLanguages.first?.lowercased(),
               primary == "tr" || primary.hasPrefix("tr-") || primary.hasPrefix("tr_") {
                return .turkish
            }
            return .english
        }
    }

    /// Compact segmented-control label.
    public var shortLabel: String {
        switch self {
        case .system:  return L10n.text(en: "Auto", tr: "Oto")
        case .english: return "EN"
        case .turkish: return "TR"
        }
    }

    /// Full menu label.
    public var displayName: String {
        switch self {
        case .system:  return L10n.text(en: "System Default", tr: "Sistem Dili")
        case .english: return "English"
        case .turkish: return "Türkçe"
        }
    }
}

/// Zero-dependency, zero-I/O, concurrency-safe localization helper (EN + TR).
public enum L10n {
    private static let state = OSAllocatedUnfairLock(initialState: AppLanguage.system)

    public static var languagePreference: AppLanguage {
        state.withLock { $0 }
    }

    public static var resolvedLanguage: AppLanguage.Resolved {
        languagePreference.resolved()
    }

    public static var isTurkish: Bool {
        resolvedLanguage == .turkish
    }

    public static func setLanguage(_ language: AppLanguage) {
        state.withLock { $0 = language }
    }

    @inline(__always)
    public static func text(en: String, tr: String) -> String {
        isTurkish ? tr : en
    }

    /// Formats percentages in locale-idiomatic style (`%78` in Turkish, `78%` in English).
    @inline(__always)
    public static func percent(_ value: Int) -> String {
        isTurkish ? "%\(value)" : "\(value)%"
    }
}
