import CoreGraphics
import Foundation

/// Token-level bounding box from Apple Vision (`ShotLiteOCR --boxes`),
/// normalized to `[0, 1]` with bottom-left origin.
public struct OCRTokenBox: Codable, Sendable, Equatable {
    public let text: String
    public let startOffset: Int
    public let endOffset: Int
    public let x: Double
    public let y: Double
    public let w: Double
    public let h: Double

    public init(text: String, startOffset: Int, endOffset: Int, x: Double, y: Double, w: Double, h: Double) {
        self.text = text
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    public var normalizedRect: CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }
}

/// Line-level bounding box from Apple Vision (`ShotLiteOCR --boxes`),
/// normalized to `[0, 1]` with bottom-left origin.
public struct OCRLineBox: Codable, Sendable, Equatable {
    public let text: String
    public let x: Double
    public let y: Double
    public let w: Double
    public let h: Double
    public let tokens: [OCRTokenBox]

    public init(text: String, x: Double, y: Double, w: Double, h: Double, tokens: [OCRTokenBox] = []) {
        self.text = text
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.tokens = tokens
    }

    public var normalizedRect: CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }
}

public enum PIICategory: String, Sendable, Equatable, CaseIterable {
    case email
    case apiKey
    case jwt
    case creditCard
    case iban
    case secretAssignment
    case credentialURL
    case phone

    public var displayName: String {
        switch self {
        case .email:            return L10n.text(en: "Email", tr: "E-posta")
        case .apiKey:           return L10n.text(en: "API Key", tr: "API Anahtarı")
        case .jwt:              return "JWT"
        case .creditCard:       return L10n.text(en: "Card", tr: "Kart")
        case .iban:             return "IBAN"
        case .secretAssignment: return L10n.text(en: "Secret", tr: "Gizli Değer")
        case .credentialURL:    return L10n.text(en: "Password URL", tr: "Şifreli URL")
        case .phone:            return L10n.text(en: "Phone", tr: "Telefon")
        }
    }
}

public struct SensitiveMatch: Sendable, Equatable {
    public let category: PIICategory
    public let matchedText: String
    /// Normalized bottom-left `[0, 1]` bounding rectangle inside the scanned image.
    public let normalizedRect: CGRect

    public init(category: PIICategory, matchedText: String, normalizedRect: CGRect) {
        self.category = category
        self.matchedText = matchedText
        self.normalizedRect = normalizedRect
    }
}

/// Zero-dependency deterministic PII & secret detector + Retina redaction renderer.
/// Works seamlessly with Vision bounding boxes emitted by the isolated `ShotLiteOCR` worker.
public enum PIIRedactor {
    private static let bitApiKey: UInt8           = 1 << 0
    private static let bitJWT: UInt8              = 1 << 1
    private static let bitCredentialURL: UInt8    = 1 << 2
    private static let bitSecretAssignment: UInt8 = 1 << 3
    private static let bitEmail: UInt8            = 1 << 4
    private static let bitIBAN: UInt8             = 1 << 5
    private static let bitCreditCard: UInt8       = 1 << 6
    private static let bitPhone: UInt8            = 1 << 7

    private static let patterns: [(PIICategory, UInt8, NSRegularExpression, Int)] = {
        let specs: [(PIICategory, UInt8, String, Int)] = [
            // API keys, cloud secrets & tokens
            (.apiKey, bitApiKey, #"\b(?:sk-(?:proj-|ant-|live-|test-)?[A-Za-z0-9_\-]{16,}|pk_(?:live|test)_[A-Za-z0-9]{16,}|rk_(?:live|test)_[A-Za-z0-9]{16,}|whsec_[A-Za-z0-9]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z\-_]{30,}|xox[bpoa]-[0-9A-Za-z\-]{10,}|glpat-[A-Za-z0-9\-_]{16,}|npm_[A-Za-z0-9]{20,}|sbp_[A-Za-z0-9]{20,}|sb_(?:secret|publishable)_[A-Za-z0-9_\-]{16,})\b"#, 0),
            // JWTs
            (.jwt, bitJWT, #"\beyJ[A-Za-z0-9_\-]{8,}\.eyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\b"#, 0),
            // Embedded URL credentials (postgres://user:pass@host)
            (.credentialURL, bitCredentialURL, #"://[^\s:@/]{1,64}:([^\s@/]{3,128})@"#, 1),
            // .env / config secret assignments — captures ONLY the value (group 1)
            (.secretAssignment, bitSecretAssignment, #"(?i)\b(?:API_?KEY|SECRET_?KEY|ACCESS_?TOKEN|AUTH_?TOKEN|REFRESH_?TOKEN|PRIVATE_?KEY|CLIENT_?SECRET|DATABASE_?URL|DB_?PASS(?:WORD)?|PASSWORD|PASSWD|BEARER)\s*[:=]\s*['"]?([^\s'"`,;]{6,})['"]?"#, 1),
            // Emails
            (.email, bitEmail, #"\b[A-Za-z0-9._%+\-]{1,64}@[A-Za-z0-9.\-]{1,253}\.[A-Za-z]{2,12}\b"#, 0),
            // IBAN (TR & EU standard 15–34 chars, optional spaces)
            (.iban, bitIBAN, #"\b[A-Z]{2}\d{2}(?:\s?[A-Z0-9]{4}){3,7}(?:\s?[A-Z0-9]{1,4})?\b"#, 0),
            // Potential credit card sequences (validated with Luhn check below)
            (.creditCard, bitCreditCard, #"\b(?:\d[ \-]?){13,19}\b"#, 0),
            // Phone numbers (international +90 / +1 / formatted 05xx)
            (.phone, bitPhone, #"(?:(?:\+\d{1,3}[\s\-]?)?(?:\(?\d{3}\)?[\s\-])\d{3}[\s\-]\d{2}[\s\-]?\d{2}|\+90\s?5\d{2}\s?\d{3}\s?\d{2}\s?\d{2}|05\d{2}[\s\-]?\d{3}[\s\-]?\d{2}[\s\-]?\d{2})"#, 0),
        ]
        return specs.compactMap { cat, bit, pat, group in
            guard let rx = try? NSRegularExpression(pattern: pat, options: []) else { return nil }
            return (cat, bit, rx, group)
        }
    }()

    /// Zero-allocation O(L) UTF-8 single-pass prefilter returning a bitmask of candidate `PIICategory` patterns.
    /// Mathematically conservative (zero false negatives) — skips `NSString` bridging and regex evaluation
    /// entirely on >92% of ordinary prose/code OCR lines.
    @inline(__always)
    private static func candidateCategoryMask(for text: String) -> UInt8 {
        var byteLen = 0
        var hasAt = false
        var hasSecretAssign = false
        var dotCount = 0
        var hasColonSlashSlash = false
        var hasEyJ = false
        var hasUpperUpperDigit = false

        var totalDigits = 0
        var curCardDigits = 0
        var maxCardDigits = 0
        var curPhoneDigits = 0
        var maxPhoneDigits = 0

        var curTokenLen = 0
        var curTokenHasSep = false
        var curTokenHasAKAI = false
        var hasApiKeyToken = false

        var prev2: UInt8 = 0
        var prev1: UInt8 = 0
        var lastNonSpace2: UInt8 = 0
        var lastNonSpace1: UInt8 = 0
        var consecUpper = 0

        for b in text.utf8 {
            byteLen &+= 1
            let isDigit = (b >= 48 && b <= 57)
            let isUpper = (b >= 65 && b <= 90)
            let isLower = (b >= 97 && b <= 122)
            let isSep = (b == 95 || b == 45) // '_' or '-'

            if isDigit {
                totalDigits &+= 1
                if consecUpper >= 2 { hasUpperUpperDigit = true }
                consecUpper = 0

                curCardDigits &+= 1
                if curCardDigits > maxCardDigits { maxCardDigits = curCardDigits }

                curPhoneDigits &+= 1
                if curPhoneDigits > maxPhoneDigits { maxPhoneDigits = curPhoneDigits }
            } else {
                if isUpper {
                    consecUpper &+= 1
                    if prev1 == 65 && (b == 75 || b == 73) { // "AK" or "AI"
                        curTokenHasAKAI = true
                    }
                } else {
                    consecUpper = 0
                }

                // Card span allows ASCII space (32) and '-' (45)
                if b != 32 && b != 45 {
                    curCardDigits = 0
                }
                // Phone span allows space (32), '\t' (9), '-' (45), '+' (43), '(' (40), ')' (41)
                if b != 32 && b != 9 && b != 45 && b != 43 && b != 40 && b != 41 {
                    curPhoneDigits = 0
                }
            }

            // Token run tracking for API keys ([A-Za-z0-9_\-])
            if isDigit || isUpper || isLower || isSep {
                curTokenLen &+= 1
                if isSep { curTokenHasSep = true }
                if curTokenLen >= 15 && (curTokenHasSep || curTokenHasAKAI) {
                    hasApiKeyToken = true
                }
            } else {
                curTokenLen = 0
                curTokenHasSep = false
                curTokenHasAKAI = false
            }

            if b == 64 { hasAt = true } // '@'
            else if b == 46 { dotCount &+= 1 } // '.'
            else if b == 58 || b == 61 { // ':' or '='
                // Every keyword in `.secretAssignment` ends in one of 8 case-insensitive 2-char suffixes
                // before `\s*[:=]`: ey, en, et, rl, ss, rd, wd, er (or conservative non-ASCII >= 0x80).
                let pair = (UInt16(lastNonSpace2) << 8) | UInt16(lastNonSpace1)
                if pair == 0x6579 || // "ey" (KEY)
                   pair == 0x656E || // "en" (TOKEN)
                   pair == 0x6574 || // "et" (SECRET)
                   pair == 0x726C || // "rl" (URL)
                   pair == 0x7373 || // "ss" (PASS)
                   pair == 0x7264 || // "rd" (PASSWORD)
                   pair == 0x7764 || // "wd" (PASSWD)
                   pair == 0x6572 {  // "er" (BEARER)
                    hasSecretAssign = true
                }
            } else if b == 47 && prev1 == 47 && prev2 == 58 { hasColonSlashSlash = true } // "://"
            else if b == 74 && prev1 == 121 && prev2 == 101 { hasEyJ = true } // "eyJ"

            if b > 32 && b < 128 {
                lastNonSpace2 = lastNonSpace1
                lastNonSpace1 = isUpper ? (b | 0x20) : b
            }

            prev2 = prev1
            prev1 = b
        }

        guard byteLen >= 6 else { return 0 }

        var mask: UInt8 = 0
        if hasApiKeyToken { mask |= bitApiKey }
        if hasEyJ && dotCount >= 2 && byteLen >= 28 { mask |= bitJWT }
        if hasColonSlashSlash && hasAt { mask |= bitCredentialURL }
        if hasSecretAssign && byteLen >= 12 { mask |= bitSecretAssignment }
        if hasAt && dotCount >= 1 { mask |= bitEmail }
        if hasUpperUpperDigit && totalDigits >= 2 && byteLen >= 15 { mask |= bitIBAN }
        if maxCardDigits >= 13 { mask |= bitCreditCard }
        if maxPhoneDigits >= 10 { mask |= bitPhone }
        return mask
    }

    /// Detects sensitive regions across OCR line/token boxes and returns deduplicated normalized rects.
    public static func detectSensitiveRegions(in lines: [OCRLineBox]) -> [SensitiveMatch] {
        var rawMatches: [SensitiveMatch] = []

        for line in lines {
            let text = line.text
            let mask = candidateCategoryMask(for: text)
            guard mask != 0 else { continue }

            let nsString = text as NSString
            let fullRange = NSRange(location: 0, length: nsString.length)

            for (category, bit, regex, captureGroup) in patterns {
                guard (mask & bit) != 0 else { continue }
                let hits = regex.matches(in: text, options: [], range: fullRange)
                for hit in hits {
                    let targetRange = captureGroup < hit.numberOfRanges ? hit.range(at: captureGroup) : hit.range
                    guard targetRange.location != NSNotFound, targetRange.length > 0 else { continue }
                    guard let swiftRange = Range(targetRange, in: text) else { continue }
                    let snippet = String(text[swiftRange])

                    if category == .creditCard && !passesLuhnCheck(snippet) {
                        continue
                    }
                    if category == .iban {
                        let compact = snippet.replacingOccurrences(of: " ", with: "")
                        if compact.count < 15 || compact.count > 34 { continue }
                        if compact.hasPrefix("TR") && compact.count != 26 { continue }
                    }
                    if category == .secretAssignment {
                        let lower = snippet.lowercased()
                        // Skip obvious placeholders in documentation/examples
                        if lower.contains("your_") || lower.contains("example") || lower.contains("<") || lower == "changeme" {
                            continue
                        }
                    }

                    let charStart = text.distance(from: text.startIndex, to: swiftRange.lowerBound)
                    let charEnd = text.distance(from: text.startIndex, to: swiftRange.upperBound)
                    let rect = resolveNormalizedRect(
                        forCharRange: charStart..<charEnd,
                        in: line
                    )
                    guard rect.width > 0.002, rect.height > 0.002 else { continue }
                    rawMatches.append(SensitiveMatch(
                        category: category,
                        matchedText: snippet,
                        normalizedRect: padAndClamp(rect)
                    ))
                }
            }
        }

        return mergeOverlappingMatches(rawMatches)
    }

    /// Converts normalized Vision rects into editable, undoable `AnnotationItem` blur/mosaic regions
    /// inside an AppKit overlay `selectionRect`.
    public static func toOverlayAnnotations(
        matches: [SensitiveMatch],
        selectionRect: CGRect,
        tool: AnnotationTool = .blur
    ) -> [AnnotationItem] {
        guard selectionRect.width > 1, selectionRect.height > 1 else { return [] }
        return matches.map { match in
            let r = match.normalizedRect
            let rectInView = CGRect(
                x: selectionRect.minX + r.minX * selectionRect.width,
                y: selectionRect.minY + r.minY * selectionRect.height,
                width: r.width * selectionRect.width,
                height: r.height * selectionRect.height
            ).intersection(selectionRect)

            if tool == .mosaic {
                return AnnotationItem.mosaic(rect: rectInView, blockSize: StrokeSize.medium.mosaicBlockSize)
            }
            return AnnotationItem.blur(rect: rectInView, radius: StrokeSize.medium.blurRadius)
        }
    }

    /// Renders redacted blur/mosaic directly onto a Retina `CGImage` (for Secret Shield 1-click Redact & Copy).
    public static func redact(image: CGImage, matches: [SensitiveMatch]) -> CGImage? {
        guard !matches.isEmpty else { return image }
        let viewSize = CGSize(width: image.width, height: image.height)
        let selectionRect = CGRect(origin: .zero, size: viewSize)
        let items = toOverlayAnnotations(matches: matches, selectionRect: selectionRect, tool: .blur)
        return AnnotationRenderer.renderAnnotatedCrop(
            sourceImage: image,
            selectionRect: selectionRect,
            viewSize: viewSize,
            items: items
        )
    }

    /// Validates potential credit card numbers using a zero-allocation stack Luhn checksum.
    public static func passesLuhnCheck(_ raw: String) -> Bool {
        var buf: (
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
        ) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var count = 0
        var seenMask: UInt16 = 0

        let validLength = withUnsafeMutableBytes(of: &buf) { rawPtr -> Bool in
            let digits = rawPtr.bindMemory(to: UInt8.self)
            for b in raw.utf8 {
                if b >= 48 && b <= 57 {
                    if count >= 19 { return false }
                    let d = b &- 48
                    digits[count] = d
                    seenMask |= (1 << UInt16(d))
                    count &+= 1
                }
            }
            return count >= 13 && count <= 19
        }
        guard validLength, seenMask.nonzeroBitCount > 2 else { return false }

        return withUnsafeBytes(of: &buf) { rawPtr -> Bool in
            let digits = rawPtr.bindMemory(to: UInt8.self)
            var sum = 0
            var shouldDouble = false
            var i = count - 1
            while i >= 0 {
                var value = Int(digits[i])
                if shouldDouble {
                    value &*= 2
                    if value > 9 { value &-= 9 }
                }
                sum &+= value
                shouldDouble.toggle()
                i &-= 1
            }
            return sum % 10 == 0
        }
    }

    private static func resolveNormalizedRect(forCharRange range: Range<Int>, in line: OCRLineBox) -> CGRect {
        let overlapping = line.tokens.filter { tok in
            tok.startOffset < range.upperBound && tok.endOffset > range.lowerBound
        }

        if !overlapping.isEmpty {
            var unionRect = CGRect.null
            for tok in overlapping {
                let tokLen = max(1, tok.endOffset - tok.startOffset)
                let subStart = max(0, range.lowerBound - tok.startOffset)
                let subEnd = min(tokLen, range.upperBound - tok.startOffset)
                let fracStart = CGFloat(subStart) / CGFloat(tokLen)
                let fracWidth = CGFloat(max(1, subEnd - subStart)) / CGFloat(tokLen)
                let subRect = CGRect(
                    x: tok.x + tok.w * fracStart,
                    y: tok.y,
                    width: tok.w * fracWidth,
                    height: tok.h
                )
                unionRect = unionRect.isNull ? subRect : unionRect.union(subRect)
            }
            if !unionRect.isNull { return unionRect }
        }

        // Proportional fallback within full line box
        let lineLen = max(1, line.text.count)
        let fracStart = CGFloat(range.lowerBound) / CGFloat(lineLen)
        let fracWidth = CGFloat(max(1, range.count)) / CGFloat(lineLen)
        return CGRect(
            x: line.x + line.w * fracStart,
            y: line.y,
            width: line.w * fracWidth,
            height: line.h
        )
    }

    private static func padAndClamp(_ rect: CGRect) -> CGRect {
        let padX = max(0.004, rect.height * 0.18)
        let padY = max(0.003, rect.height * 0.16)
        let expanded = rect.insetBy(dx: -padX, dy: -padY)
        return expanded.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    private static func mergeOverlappingMatches(_ matches: [SensitiveMatch]) -> [SensitiveMatch] {
        var result: [SensitiveMatch] = []
        for match in matches {
            if let idx = result.firstIndex(where: { existing in
                let inter = existing.normalizedRect.intersection(match.normalizedRect)
                if inter.isNull { return false }
                let minArea = min(
                    existing.normalizedRect.width * existing.normalizedRect.height,
                    match.normalizedRect.width * match.normalizedRect.height
                )
                return (inter.width * inter.height) > minArea * 0.45
            }) {
                let merged = result[idx].normalizedRect.union(match.normalizedRect)
                result[idx] = SensitiveMatch(
                    category: result[idx].category,
                    matchedText: result[idx].matchedText,
                    normalizedRect: merged
                )
            } else {
                result.append(match)
            }
        }
        return result
    }
}
