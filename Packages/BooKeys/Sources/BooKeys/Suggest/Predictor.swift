// SPDX-License-Identifier: GPL-3.0-or-later
// Suggestions, autocorrect and next-word prediction for one dictionary (a port of the Android app's
// text_predictor.dart, without on-device learning yet). Nothing typed is stored or logged.
import Foundation

public struct Suggestion: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case typed, correction, completion, prediction
    }

    public let text: String
    public let kind: Kind
    public let score: Double

    public init(_ text: String, kind: Kind, score: Double = 0) {
        self.text = text
        self.kind = kind
        self.score = score
    }
}

public struct SuggestionResult: Equatable, Sendable {
    /// Best first; the typed word itself is in the list too (kind .typed).
    public var suggestions: [Suggestion]
    /// What space would turn the word into, if anything.
    public var autoCorrection: Suggestion?

    public static let empty = SuggestionResult(suggestions: [], autoCorrection: nil)
}

public final class Predictor {
    /// Weight of the language model against the key-distance cost.
    static let languageWeight = 0.6
    /// Log probability assumed for a word the dictionary does not know.
    static let unknownLogProb = -21.0
    static let backoff = log(0.4)

    public let dict: MDict
    private let searcher: TrieSearcher
    private var spatial: SpatialModel
    /// Words whose autocorrection the user undid in this session: never corrected again.
    private var noCorrect: Set<String> = []
    /// Never suggest words flagged as possibly offensive unless typed in full.
    public var blockOffensive = true

    public init(dict: MDict, keyboardWidth: Double = 390) {
        self.dict = dict
        searcher = TrieSearcher(dict)
        spatial = SpatialModel(width: keyboardWidth)
    }

    /// The keyboard's width changed (rotation, other phone): key distances follow.
    public func setKeyboardWidth(_ width: Double) {
        guard width > 0, abs(width - spatial.width) > 0.5 else { return }
        spatial = SpatialModel(width: width)
    }

    public func autoCorrectionReverted(original: String) {
        noCorrect.insert(TextFold.key(original))
    }

    // MARK: - Suggest

    private static let protectedChars = Set("@#/.:_\\+=&%$")

    /// Numbers, addresses, camelCase: left alone.
    static func isProtected(_ raw: String) -> Bool {
        var prevLower = false
        for ch in raw {
            if ch.isNumber || protectedChars.contains(ch) { return true }
            if ch.isUppercase && prevLower { return true }
            prevLower = ch.isLowercase
        }
        return false
    }

    /// Suggestions for the word being typed. [taps] has one point per character when known.
    public func suggest(typed raw: String, previous: String?, taps: [KeyPoint?] = [], startOfSentence: Bool = false) -> SuggestionResult {
        guard !raw.isEmpty else { return .empty }
        if Self.isProtected(raw) || raw.count > 32 {
            return SuggestionResult(suggestions: [Suggestion(raw, kind: .typed)], autoCorrection: nil)
        }
        let typedKey = TextFold.key(raw)
        let fold = dict.fold(raw)
        let units = fold.utf16.map { Int($0) }
        let positions = spatial.positions(units, taps: units.count == taps.count ? taps : [])
        let prevId = previous.map { dict.idOf($0) } ?? -1

        // The typed word: known, and how likely.
        let typedId = dict.idOf(raw)
        let typedKnown = typedId >= 0
        let typedLm = typedKnown ? lm(prevId, previous != nil, typedId) : Self.unknownLogProb
        let ownCost = positions.reduce(0) { $0 + $1.ownCost }
        let typedScore = -ownCost + Self.languageWeight * typedLm

        struct Entry {
            let key: String
            let text: String
            let score: Double
            let isCompletion: Bool
            let cost: Double
            let edits: Int
            let extraChars: Int
            let lm: Double
        }
        var entries: [String: Entry] = [:]
        for cand in searcher.search(units, positions).values {
            let surface = dict.wordOf(cand.id)
            let key = TextFold.key(surface)
            // Same letters with other accents or case is offered, never the typed text itself.
            if key == typedKey && TextFold.key(surface, stripAccents: false) == TextFold.key(raw, stripAccents: false) { continue }
            if blockOffensive && dict.isOffensiveId(cand.id) { continue }
            let l = lm(prevId, previous != nil, cand.id)
            let score = -cand.cost + Self.languageWeight * l
            if let old = entries[key], old.score >= score { continue }
            entries[key] = Entry(
                key: key, text: TextFold.applyCase(of: raw, to: surface), score: score, isCompletion: cand.isCompletion,
                cost: cand.cost, edits: cand.edits, extraChars: cand.extraChars, lm: l
            )
        }

        // Always-applied corrections ("dont" -> "don't", "i" -> "I").
        var forced: String? = dict.corrections[typedKey].map { TextFold.applyCase(of: raw, to: $0) }
        if forced == raw { forced = nil }

        // Autocorrect decision.
        var auto: Suggestion?
        let allowAuto = !noCorrect.contains(typedKey)
        if allowAuto, let forced {
            auto = Suggestion(forced, kind: .correction, score: typedScore + 10)
        } else if allowAuto && raw.count >= 2 && !typedKnown {
            let pattern = TextFold.casePattern(raw)
            let skip = (pattern == .capitalized && !startOfSentence) || pattern == .mixed
            if !skip {
                let pool = entries.values.filter { e in
                    !e.isCompletion
                        ? (e.edits <= 1 || (e.edits == 2 && e.cost <= 4.6))
                        : (raw.count >= 4 && e.edits == 0 && e.extraChars == 1)
                }.sorted { $0.score > $1.score }
                if let top = pool.first {
                    let gap = pool.count > 1 ? top.score - pool[1].score : Double.infinity
                    let margin = top.score - typedScore
                    let shouting = pattern == .upper
                    if margin >= (top.isCompletion ? 3.0 : 2.0) + (shouting ? 1.5 : 0) && gap >= 0.3 {
                        auto = Suggestion(top.text, kind: .correction, score: top.score)
                    }
                }
            }
        }

        // Assemble: [correction?, typed, ...best first].
        let sorted = entries.values.sorted { $0.score > $1.score }
        var out: [Suggestion] = []
        var seen = Set<String>()
        if let auto {
            out.append(auto)
            seen.insert(TextFold.key(auto.text))
        }
        out.append(Suggestion(raw, kind: .typed, score: typedScore))
        let floor = (sorted.first?.score ?? 0) - 14
        for e in sorted {
            if out.count >= 8 { break }
            if e.score < floor || seen.contains(e.key) { continue }
            seen.insert(e.key)
            out.append(Suggestion(e.text, kind: e.isCompletion ? .completion : .correction, score: e.score))
        }
        if let forced, auto == nil, !seen.contains(TextFold.key(forced)) {
            // Not applied (the user undid it) but still offered.
            out.insert(Suggestion(forced, kind: .correction, score: typedScore + 10), at: min(1, out.count))
        }
        return SuggestionResult(suggestions: out, autoCorrection: auto)
    }

    /// Language-model log probability of word [id] after the previous word.
    private func lm(_ previousId: Int, _ hasPrevious: Bool, _ id: Int) -> Double {
        let unigram = MDict.dequantize(dict.qOfId(id))
        guard hasPrevious, previousId >= 0 else { return unigram }
        return dict.bigramBetween(previousId, id) ?? unigram + Self.backoff
    }

    // MARK: - Next word

    private static let starters = ["I", "The", "Thanks", "Hi", "Hey", "Yes", "What", "How"]

    /// Likely next words after [previous] (nil at the start of a sentence), best first.
    public func predictNext(previous: String?, max: Int = 3) -> [Suggestion] {
        guard max > 0 else { return [] }
        var scored: [String: Suggestion] = [:]
        func offer(_ text: String, _ score: Double) {
            let key = TextFold.key(text)
            if let old = scored[key], old.score >= score { return }
            scored[key] = Suggestion(text, kind: .prediction, score: score)
        }
        if let previous {
            for s in dict.successors(dict.idOf(previous)) {
                if blockOffensive && dict.isOffensiveId(s.id) { continue }
                offer(dict.wordOf(s.id), s.logProb)
            }
        } else {
            for (rank, w) in Self.starters.enumerated() where dict.idOf(w) >= 0 {
                offer(w, -1.5 - 0.1 * Double(rank))
            }
        }
        return Array(scored.values.sorted { $0.score > $1.score }.prefix(max))
    }

    /// True when the dictionary knows [word].
    public func isKnown(_ word: String) -> Bool { !word.isEmpty && dict.idOf(word) >= 0 }
}
