// SPDX-License-Identifier: GPL-3.0-or-later

/// The letter keys of one layout (from the Android app's assets/layouts) and the accents held keys offer.
public struct LetterLayout: Equatable, Sendable {
    public let id: String
    /// Three rows of key characters; the third row sits between shift and delete.
    public let rows: [[String]]
    /// Holding a key offers these (the key's own letter comes first in the popup).
    public let accents: [String: [String]]

    /// A short stable number for this layout (FNV-1a over its rows), for cache files.
    public var code: UInt32 {
        var h: UInt32 = 2_166_136_261
        for unit in rows.map({ $0.joined() }).joined(separator: "|").utf8 {
            h = (h ^ UInt32(unit)) &* 16_777_619
        }
        return h
    }

    /// Key units across the board: 10, or more when a row has more letters (Russian and Ukrainian have 11). The
    /// shift and delete keys share what the third row leaves (see [Layouts]).
    public var columns: Double {
        max(10, Double(rows[0].count), Double(rows[1].count), Double(rows[2].count) + 2)
    }

    private static func row(_ s: String) -> [String] { s.map { String($0) } }

    /// Accents of the Android QWERTY layout.
    private static let latin: [String: [String]] = [
        "e": ["é", "è", "ê", "ë", "ē", "ė", "ę"], "y": ["ý", "ÿ"], "u": ["ú", "ù", "û", "ü", "ū"],
        "i": ["í", "ì", "î", "ï", "ī"], "o": ["ó", "ò", "ô", "ö", "õ", "ø", "ō", "œ"],
        "a": ["á", "à", "â", "ä", "æ", "ã", "å", "ā"], "s": ["ß", "ś", "š"], "z": ["ž", "ź", "ż"],
        "c": ["ç", "ć", "č"], "n": ["ñ", "ń"],
    ]

    public static let qwerty = LetterLayout(
        id: "qwerty", rows: [row("qwertyuiop"), row("asdfghjkl"), row("zxcvbnm")], accents: latin
    )

    /// Spanish and Filipino: ñ has its own key.
    public static let qwertyES: LetterLayout = {
        var accents = latin
        accents["a"] = ["á", "à", "ä", "â", "ã", "å", "ā"]
        accents["n"] = nil
        return LetterLayout(id: "qwerty_es", rows: [row("qwertyuiop"), row("asdfghjklñ"), row("zxcvbnm")], accents: accents)
    }()

    /// French AZERTY.
    public static let azerty = LetterLayout(
        id: "azerty", rows: [row("azertyuiop"), row("qsdfghjklm"), row("wxcvbn'")],
        accents: [
            "a": ["à", "â", "æ"], "e": ["é", "è", "ê", "ë"], "u": ["ù", "û", "ü"], "i": ["î", "ï"],
            "o": ["ô", "œ", "ö"], "s": ["ß"], "c": ["ç"], "'": ["’", "‘", "\""],
        ]
    )

    /// German QWERTZ.
    public static let qwertz = LetterLayout(
        id: "qwertz", rows: [row("qwertzuiop"), row("asdfghjkl"), row("yxcvbnm")],
        accents: [
            "z": ["ž", "ź", "ż"], "u": ["ü", "ú", "ù", "û", "ū"], "o": ["ö", "ó", "ò", "ô", "õ", "ø", "ō", "œ"],
            "a": ["ä", "á", "à", "â", "å", "ā", "æ"], "s": ["ß", "ś", "š"],
        ]
    )

    /// Russian ЙЦУКЕН (the Android app's jcuken_ru, 11 letters in the first two rows): ё is under е, ъ under ь.
    public static let jcukenRU = LetterLayout(
        id: "jcuken_ru", rows: [row("йцукенгшщзх"), row("фывапролджэ"), row("ячсмитьбю")],
        accents: ["е": ["ё"], "ь": ["ъ"]]
    )

    /// Ukrainian ЙЦУКЕН (the Android app's jcuken_uk): ґ is under г, ї under і, the apostrophe (U+02BC) under ь.
    public static let jcukenUK = LetterLayout(
        id: "jcuken_uk", rows: [row("йцукенгшщзх"), row("фівапролджє"), row("ячсмитьбю")],
        accents: ["г": ["ґ"], "і": ["ї"], "ь": ["\u{02BC}"]]
    )
}

/// A language the keyboard can type, with its layout and dictionary (Dictionaries/<id>.mdict).
public struct Language: Equatable, Identifiable, Sendable {
    public let id: String
    /// Its own name, shown on the space bar and in the list.
    public let name: String
    public let layout: LetterLayout

    public static let all: [Language] = [
        Language(id: "en", name: "English", layout: .qwerty),
        Language(id: "es", name: "Español", layout: .qwertyES),
        Language(id: "fr", name: "Français", layout: .azerty),
        Language(id: "de", name: "Deutsch", layout: .qwertz),
        Language(id: "pt-BR", name: "Português (Brasil)", layout: .qwerty),
        Language(id: "pt-PT", name: "Português (Portugal)", layout: .qwerty),
        Language(id: "id", name: "Bahasa Indonesia", layout: .qwerty),
        Language(id: "fil", name: "Filipino", layout: .qwertyES),
        Language(id: "ru", name: "Русский", layout: .jcukenRU),
        Language(id: "uk", name: "Українська", layout: .jcukenUK),
    ]

    public static let english = all[0]

    public static func with(id: String) -> Language? { all.first { $0.id == id } }
}
