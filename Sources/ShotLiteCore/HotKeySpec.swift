import Foundation

/// Portable keyboard shortcut descriptor compatible with Carbon `RegisterEventHotKey`.
public struct HotKeySpec: Equatable, Sendable, Codable {
    public let keyCode: UInt32
    /// Carbon modifier mask: cmdKey=256, shiftKey=512, optionKey=2048, controlKey=4096.
    public let carbonModifiers: UInt32

    public static let cmdMask: UInt32 = 1 << 8       // 256
    public static let shiftMask: UInt32 = 1 << 9     // 512
    public static let optionMask: UInt32 = 1 << 11   // 2048
    public static let controlMask: UInt32 = 1 << 12  // 4096

    /// Default Area Capture shortcut: Option + Shift + A (kVK_ANSI_A = 0).
    public static let defaultAreaCapture = HotKeySpec(
        keyCode: 0,
        carbonModifiers: optionMask | shiftMask
    )

    /// Default Full Screen Capture shortcut: Option + Shift + F (kVK_ANSI_F = 3).
    public static let defaultFullScreenCapture = HotKeySpec(
        keyCode: 3,
        carbonModifiers: optionMask | shiftMask
    )

    /// Default OCR Capture shortcut: Option + Shift + T (kVK_ANSI_T = 17).
    public static let defaultOCRCapture = HotKeySpec(
        keyCode: 17,
        carbonModifiers: optionMask | shiftMask
    )

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    public var isValid: Bool {
        carbonModifiers != 0
    }

    public var displayString: String {
        var result = ""
        if carbonModifiers & Self.controlMask != 0 { result += "⌃" }
        if carbonModifiers & Self.optionMask != 0 { result += "⌥" }
        if carbonModifiers & Self.shiftMask != 0 { result += "⇧" }
        if carbonModifiers & Self.cmdMask != 0 { result += "⌘" }
        result += Self.keyLabel(for: keyCode)
        return result
    }

    /// Individual glyphs for keycap UI rendering (e.g. ["⌥", "⇧", "A"]).
    public var keycapTokens: [String] {
        var tokens: [String] = []
        if carbonModifiers & Self.controlMask != 0 { tokens.append("⌃") }
        if carbonModifiers & Self.optionMask != 0 { tokens.append("⌥") }
        if carbonModifiers & Self.shiftMask != 0 { tokens.append("⇧") }
        if carbonModifiers & Self.cmdMask != 0 { tokens.append("⌘") }
        tokens.append(Self.keyLabel(for: keyCode))
        return tokens
    }

    /// Single-character lowercase key equivalent suitable for native `NSMenuItem.keyEquivalent`.
    public var menuKeyEquivalent: String {
        let label = Self.keyLabel(for: keyCode)
        if label.count == 1 {
            return label.lowercased()
        }
        if label == "Space" {
            return " "
        }
        return ""
    }

    public static func keyLabel(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 37: return "L"
        case 38: return "J"
        case 40: return "K"
        case 45: return "N"
        case 46: return "M"
        case 49: return "Space"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 109: return "F10"
        case 111: return "F12"
        case 118: return "F4"
        case 120: return "F2"
        case 122: return "F1"
        default: return "Key(\(keyCode))"
        }
    }
}
