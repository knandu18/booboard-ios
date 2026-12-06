// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Folding and case rules shared by the dictionary and the suggestions (same as the Android app's text_fold.dart).
public enum TextFold {
    private static let specialFolds: [Character: String] = [
        "ø": "o", "Ø": "o", "ł": "l", "Ł": "l", "đ": "d", "Đ": "d", "ħ": "h", "Ħ": "h",
        "ı": "i", "æ": "ae", "Æ": "ae", "œ": "oe", "Œ": "oe", "ß": "ss",
    ]

    /// The dictionary key of [text]: NFC, lower case, ’ and ʼ as ', and (when [stripAccents]) no accents.
    public static func key(_ text: String, stripAccents: Bool = true) -> String {
        let lower = text.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "ʼ", with: "'")
            .replacingOccurrences(of: "’", with: "'")
        guard stripAccents else { return lower }
        if lower.utf16.allSatisfy({ $0 < 0xC0 }) { return lower }
        var out = ""
        for ch in lower {
            if let special = specialFolds[ch] {
                out += special
            } else if ch.isASCII {
                out.append(ch)
            } else if let first = ch.unicodeScalars.first, !Self.isLatin(first) {
                // Other scripts keep their letters (Cyrillic й and ё are letters of their own, as in the Android
                // app's dictionaries); only stray combining marks, such as a stress accent, go.
                out.unicodeScalars.append(contentsOf: ch.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) })
            } else {
                // Strip combining marks: é -> e.
                let base = String(ch).decomposedStringWithCanonicalMapping.unicodeScalars
                    .filter { !(0x300...0x36F).contains($0.value) }
                out.unicodeScalars.append(contentsOf: base)
            }
        }
        return out
    }

    /// Latin letters, with their accents (Basic Latin to IPA, and Latin Extended Additional).
    private static func isLatin(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x250 || (0x1E00...0x1EFF).contains(scalar.value)
    }

    public enum CasePattern: Equatable {
        case lower, capitalized, upper, mixed
    }

    public static func casePattern(_ text: String) -> CasePattern {
        var upper = 0, lower = 0, firstUpper = false
        for (index, ch) in text.enumerated() {
            if ch.isUppercase {
                upper += 1
                if index == 0 { firstUpper = true }
            } else if ch.isLowercase {
                lower += 1
            }
        }
        if upper == 0 { return .lower }
        if lower == 0 { return upper > 1 ? .upper : .capitalized }
        if firstUpper && upper == 1 { return .capitalized }
        return .mixed
    }

    /// [surface] written with the case the user typed: "Teh" -> "The", "TEH" -> "THE".
    public static func applyCase(of typed: String, to surface: String) -> String {
        switch casePattern(typed) {
        case .upper: return surface.uppercased()
        case .capitalized: return capitalize(surface)
        case .lower, .mixed: return surface
        }
    }

    static func capitalize(_ s: String) -> String {
        guard let first = s.first else { return s }
        return String(first).uppercased() + s.dropFirst()
    }
}
