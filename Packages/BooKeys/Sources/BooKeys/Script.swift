// SPDX-License-Identifier: GPL-3.0-or-later
// Which alphabet a layout types, and which two languages may be blended (typed at the same time).

/// The alphabet of a layout's letter keys. Only languages with the same script can be blended.
public enum Script: String, Sendable {
    case latin, cyrillic, other

    /// The script of one letter, from its Unicode block.
    static func of(_ letter: Character) -> Script {
        guard let value = letter.unicodeScalars.first?.value else { return .other }
        switch value {
        case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF:
            return .latin
        case 0x400...0x52F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F:
            return .cyrillic
        default:
            return .other
        }
    }
}

extension LetterLayout {
    /// The script most of the layout's letter keys are in (apostrophes and other symbols do not count).
    public var script: Script {
        var counts: [Script: Int] = [:]
        for key in rows.joined() {
            for ch in key where ch.isLetter { counts[Script.of(ch), default: 0] += 1 }
        }
        return counts.max { $0.value < $1.value }?.key ?? .other
    }

    /// The accents a held key offers while [second] is blended in: this layout's own first (in its order), then the
    /// second layout's, then the second layout's letters that have no key here under their base letter (ñ under n
    /// when this layout has no ñ key). Letters are never listed twice.
    public func blendedAccents(with second: LetterLayout) -> [String: [String]] {
        var out = accents
        func add(_ letter: String, under key: String) {
            guard letter != key else { return }
            var list = out[key] ?? []
            if list.contains(letter) { return }
            list.append(letter)
            out[key] = list
        }
        for (key, list) in second.accents {
            for letter in list { add(letter, under: key) }
        }
        let own = Set(rows.joined())
        for letter in second.rows.joined() where !own.contains(letter) {
            let base = TextFold.key(letter)
            if base != letter && own.contains(base) { add(letter, under: base) }
        }
        return out
    }
}

extension Language {
    public var script: Script { layout.script }

    /// Short name for tight places: "EN", "ES", "PT-BR".
    public var blendTag: String { id.uppercased() }

    /// True when [other] can be typed at the same time as this language: another language with the same alphabet.
    public func canBlend(with other: Language) -> Bool {
        id != other.id && script != .other && script == other.script
    }

    /// [second] when it can still be blended with this language as the primary one, else nil (a new primary language
    /// with another alphabet, or the second language itself, drops the blend).
    public func keepingBlend(_ second: Language?) -> Language? {
        guard let second, canBlend(with: second) else { return nil }
        return second
    }

    /// What the space bar says: the language, or both names ("English · Español"), or their short names when the
    /// names do not fit ("PT-BR · PT-PT").
    public static func spaceLabel(_ primary: Language, _ second: Language?) -> String {
        guard let second else { return primary.name }
        let long = "\(primary.name) \u{00B7} \(second.name)"
        return long.count <= 24 ? long : "\(primary.blendTag) \u{00B7} \(second.blendTag)"
    }
}
