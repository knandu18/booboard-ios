// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The groups of the emoji panel, in the order it shows them. [recent] is made from what the user used.
public enum EmojiCategory: String, CaseIterable, Hashable, Sendable {
    case recent, smileys, people, animals, food, travel, activities, objects, symbols, flags

    /// The heading above the section.
    public var title: String {
        switch self {
        case .recent: return "Recent"
        case .smileys: return "Smileys & Emotion"
        case .people: return "People & Body"
        case .animals: return "Animals & Nature"
        case .food: return "Food & Drink"
        case .travel: return "Travel & Places"
        case .activities: return "Activities"
        case .objects: return "Objects"
        case .symbols: return "Symbols"
        case .flags: return "Flags"
        }
    }

    /// The SF Symbol on the tab.
    public var symbol: String {
        switch self {
        case .recent: return "clock"
        case .smileys: return "face.smiling"
        case .people: return "hand.raised"
        case .animals: return "leaf"
        case .food: return "fork.knife"
        case .travel: return "car"
        case .activities: return "soccerball"
        case .objects: return "lightbulb"
        case .symbols: return "number"
        case .flags: return "flag"
        }
    }

    /// The group number used in the data file (0 = smileys ... 8 = flags); nil for [recent].
    public var group: Int? {
        switch self {
        case .recent: return nil
        case .smileys: return 0
        case .people: return 1
        case .animals: return 2
        case .food: return 3
        case .travel: return 4
        case .activities: return 5
        case .objects: return 6
        case .symbols: return 7
        case .flags: return 8
        }
    }

    /// The category of a data group number.
    public static func with(group: Int) -> EmojiCategory? {
        allCases.first { $0.group == group }
    }
}

/// One emoji of the catalogue: the base form and, for some, the five skin-tone forms.
public struct EmojiItem: Equatable, Sendable {
    public let text: String
    /// Emoji version times ten (14.0 is 140, 15.1 is 151).
    public let version: Int
    public let group: Int
    /// The English name, for VoiceOver.
    public let name: String
    /// Light to dark; empty when the emoji takes no skin tone.
    public let tones: [String]

    public var hasTones: Bool { tones.count == 5 }

    /// The base form first, then the five tones: what the tone popup offers.
    public var choices: [String] { hasTones ? [text] + tones : [text] }
}

/// Every emoji with its group and version, read from `Emoji/emoji_items.tsv` (built from the Android app's data).
public struct EmojiCatalog: Sendable {
    public let unicodeVersion: String
    public let items: [EmojiItem]

    public init(unicodeVersion: String, items: [EmojiItem]) {
        self.unicodeVersion = unicodeVersion
        self.items = items
    }

    /// Reads the file: a first line `#emoji <unicode version>`, then one emoji a line, fields separated by tabs:
    /// text, version x 10, group, English name, the five tones separated by spaces (or nothing).
    public static func parse(_ text: String) -> EmojiCatalog? {
        var unicode = ""
        var items: [EmojiItem] = []
        for line in text.split(whereSeparator: { $0.isNewline }) {
            if line.hasPrefix("#emoji ") {
                unicode = String(line.dropFirst(7))
                continue
            }
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 4, let version = Int(f[1]), let group = Int(f[2]) else { continue }
            let tones = f.count > 4 ? f[4].split(separator: " ").map(String.init) : []
            items.append(EmojiItem(
                text: String(f[0]), version: version, group: group, name: String(f[3]),
                tones: tones.count == 5 ? tones : []
            ))
        }
        return items.isEmpty ? nil : EmojiCatalog(unicodeVersion: unicode, items: items)
    }

    /// The newest emoji version an iOS release can draw (times ten). Newer emoji show as empty boxes, so the panel
    /// hides them: iOS 16.0 draws Emoji 14.0, 16.4 draws 15.0, 17.4 draws 15.1, 18.4 draws 16.0, 26.4 draws 17.0.
    public static func maxVersion(iOSMajor major: Int, minor: Int) -> Int {
        let v = major * 100 + minor
        if v >= 2604 { return 170 }
        if v >= 1804 { return 160 }
        if v >= 1704 { return 151 }
        if v >= 1604 { return 150 }
        return 140
    }

    /// The emoji of [category] that iOS [maxVersion] can draw, in catalogue order.
    public func items(in category: EmojiCategory, maxVersion: Int) -> [EmojiItem] {
        guard let group = category.group else { return [] }
        return items.filter { $0.group == group && $0.version <= maxVersion }
    }

    /// The item whose base form is [text], or whose tone form is.
    public func item(for text: String) -> EmojiItem? {
        items.first { $0.text == text || $0.tones.contains(text) }
    }
}

/// One language's emoji words: keyword to emoji, and each emoji's short name in that language.
public struct EmojiKeywords: Sendable {
    public let language: String
    /// Sorted by their UTF-8 bytes, so a prefix search is a binary search.
    let keys: [String]
    /// Parallel to [keys]: catalogue indices.
    let refs: [[Int]]
    /// Catalogue index to the short name.
    let shortNames: [Int: String]

    /// Reads `emoji_keywords_<language>.txt`: a `[short]` part (`index<TAB>name`, index in base 36) and a `[keys]`
    /// part (`keyword<TAB>indices`, each index in base 36 as the step from the one before).
    public static func parse(_ text: String, language: String) -> EmojiKeywords {
        var keys: [String] = []
        var refs: [[Int]] = []
        var shortNames: [Int: String] = [:]
        var inKeys = false
        for line in text.split(whereSeparator: { $0.isNewline }) {
            if line == "[short]" { continue }
            if line == "[keys]" { inKeys = true; continue }
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let head = line[line.startIndex..<tab]
            let tail = line[line.index(after: tab)...]
            if !inKeys {
                if let index = Int(head, radix: 36) { shortNames[index] = String(tail) }
                continue
            }
            var list: [Int] = []
            var previous = 0
            for token in tail.split(separator: " ") {
                guard let step = Int(token, radix: 36) else { continue }
                previous += step
                list.append(previous)
            }
            keys.append(String(head))
            refs.append(list)
        }
        return EmojiKeywords(language: language, keys: keys, refs: refs, shortNames: shortNames)
    }

    /// The file's language for a keyboard language id: "pt-BR" and "pt-PT" both read the Portuguese words.
    public static func code(forLanguage id: String) -> String {
        String(id.split(separator: "-").first ?? "en")
    }

    private func lowerBound(_ key: String) -> Int {
        var lo = 0
        var hi = keys.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if keys[mid].utf8.lexicographicallyPrecedes(key.utf8) { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// Scores catalogue indices for the lower-case [query]: a short name equal to it 4, a keyword equal to it 3, a
    /// keyword starting with it 1. Looks at no more than [scanLimit] keywords, so a one-letter query stays cheap.
    func score(_ query: String, into scores: inout [Int: Int], scanLimit: Int, scanned: inout Int) {
        var i = lowerBound(query)
        while i < keys.count && scanned < scanLimit {
            let key = keys[i]
            guard key.utf8.starts(with: query.utf8) else { break }
            scanned += 1
            let exactKey = key.utf8.count == query.utf8.count
            for ref in refs[i] {
                let isName = shortNames[ref]?.lowercased() == query
                let s = isName ? 4 : (exactKey ? 3 : 1)
                if s > (scores[ref] ?? 0) { scores[ref] = s }
            }
            i += 1
        }
    }
}

/// Emoji search over the keywords of the typing language, with English as the fallback.
public struct EmojiSearch: Sendable {
    public let catalog: EmojiCatalog
    public let tables: [EmojiKeywords]

    public init(catalog: EmojiCatalog, tables: [EmojiKeywords]) {
        self.catalog = catalog
        self.tables = tables
    }

    /// Catalogue indices matching [query], best first (an exact word before a longer one, then catalogue order),
    /// leaving out emoji newer than [maxVersion].
    public func search(_ query: String, maxVersion: Int, limit: Int = 60, scanLimit: Int = 600) -> [Int] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        var scores: [Int: Int] = [:]
        var scanned = 0
        for table in tables {
            table.score(q, into: &scores, scanLimit: scanLimit, scanned: &scanned)
        }
        let ranked = scores.keys
            .filter { $0 >= 0 && $0 < catalog.items.count && catalog.items[$0].version <= maxVersion }
            .sorted { a, b in
                let sa = scores[a] ?? 0, sb = scores[b] ?? 0
                return sa != sb ? sa > sb : a < b
            }
        return Array(ranked.prefix(limit))
    }

    /// The name VoiceOver reads for catalogue index [index], in the first language that has one.
    public func name(of index: Int) -> String {
        for table in tables { if let n = table.shortNames[index] { return n } }
        return catalog.items.indices.contains(index) ? catalog.items[index].name : ""
    }
}
