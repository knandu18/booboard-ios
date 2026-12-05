// SPDX-License-Identifier: GPL-3.0-or-later
// Suggestions, autocorrect, next-word prediction and on-device learning for one dictionary (a port of the
// Android app's text_predictor.dart). Learned words stay in memory and in the keyboard's own file; nothing typed
// is logged.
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
    /// What the user's typing taught the keyboard.
    public private(set) var learned: LearnedData
    /// Today as a day number (days since 1970, UTC); replaceable in tests.
    public var today: () -> Int = { Int(Date().timeIntervalSince1970 / 86_400) }
    /// Words whose autocorrection the user undid in this session: never corrected again.
    private var noCorrect: Set<String> = []
    /// Never suggest words flagged as possibly offensive unless typed in full.
    public var blockOffensive = true

    public let layout: LetterLayout

    public init(dict: MDict, keyboardWidth: Double = 390, learned: LearnedData = LearnedData(), layout: LetterLayout = .qwerty) {
        self.dict = dict
        self.learned = learned
        self.layout = layout
        searcher = TrieSearcher(dict)
        spatial = SpatialModel(width: keyboardWidth, layout: layout)
    }

    /// The keyboard's width changed (rotation, other phone): key distances follow.
    public func setKeyboardWidth(_ width: Double) {
        guard width > 0, abs(width - spatial.width) > 0.5 else { return }
        spatial = SpatialModel(width: width, layout: layout)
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

    private struct Entry {
        let key: String
        let text: String
        let score: Double
        let isCompletion: Bool
        let cost: Double
        let edits: Int
        let extraChars: Int
        let lm: Double
    }

    /// Suggestions for the word being typed. [taps] has one point per character when known.
    public func suggest(
        typed raw: String, previous: String?, taps: [KeyPoint?] = [], startOfSentence: Bool = false, autocorrect: Bool = true
    ) -> SuggestionResult {
        guard !raw.isEmpty else { return .empty }
        if Self.isProtected(raw) || raw.count > 32 {
            return SuggestionResult(suggestions: [Suggestion(raw, kind: .typed)], autoCorrection: nil)
        }
        let day = today()
        let typedKey = TextFold.key(raw)
        let previousKey = previous.map { TextFold.key($0) }
        let fold = dict.fold(raw)
        let units = fold.utf16.map { Int($0) }
        let positions = spatial.positions(units, taps: units.count == taps.count ? taps : [])
        let prevId = previous.map { dict.idOf($0) } ?? -1

        // The typed word: known, and how likely.
        let typedId = dict.idOf(raw)
        let inDictionary = typedId >= 0
        var typedKnown = inDictionary
        var typedLm = inDictionary ? lm(prevId, previous != nil, typedId) : Self.unknownLogProb
        if !typedKnown && learned.isConfirmed(typedKey) {
            typedKnown = true
            typedLm = learnedLm(typedKey, day)
        }
        let ownCost = positions.reduce(0) { $0 + $1.ownCost }
        let typedScore = -ownCost + Self.languageWeight * typedLm + learnedBoost(typedKey, previousKey, day)

        var entries: [String: Entry] = [:]
        for cand in searcher.search(units, positions).values {
            let surface = dict.wordOf(cand.id)
            let key = TextFold.key(surface)
            // Same letters with other accents or case is offered, never the typed text itself.
            if key == typedKey && TextFold.key(surface, stripAccents: false) == TextFold.key(raw, stripAccents: false) { continue }
            if learned.blocked.contains(key) { continue }
            if blockOffensive && dict.isOffensiveId(cand.id) { continue }
            let l = lm(prevId, previous != nil, cand.id)
            let score = -cand.cost + Self.languageWeight * l + learnedBoost(key, previousKey, day)
            if let old = entries[key], old.score >= score { continue }
            entries[key] = Entry(
                key: key, text: TextFold.applyCase(of: raw, to: surface), score: score, isCompletion: cand.isCompletion,
                cost: cand.cost, edits: cand.edits, extraChars: cand.extraChars, lm: l
            )
        }
        addLearnedCandidates(&entries, raw: raw, typedKey: typedKey, previousKey: previousKey, day: day)

        // Always-applied corrections ("dont" -> "don't", "i" -> "I").
        var forced: String? = dict.corrections[typedKey].map { TextFold.applyCase(of: raw, to: $0) }
        if forced == raw { forced = nil }

        // Autocorrect decision.
        var auto: Suggestion?
        let onlyLearned = learned.isConfirmed(typedKey) && !inDictionary
        let allowAuto = autocorrect && !noCorrect.contains(typedKey) && !onlyLearned
        if allowAuto, let forced {
            auto = Suggestion(forced, kind: .correction, score: typedScore + 10)
        } else if allowAuto && raw.count >= 2 && !inDictionary {
            let pattern = TextFold.casePattern(raw)
            let skip = (pattern == .capitalized && !startOfSentence) || pattern == .mixed
            if !skip {
                let pool = entries.values.filter { e in
                    !e.isCompletion
                        ? (e.edits <= 1 || (!typedKnown && e.edits == 2 && e.cost <= 4.6))
                        : (!typedKnown && raw.count >= 4 && e.edits == 0 && e.extraChars == 1)
                }.sorted { $0.score > $1.score }
                if let top = pool.first {
                    let gap = pool.count > 1 ? top.score - pool[1].score : Double.infinity
                    let margin = top.score - typedScore
                    let shouting = pattern == .upper
                    let ok = typedKnown
                        ? top.lm - typedLm >= 6.0 && top.cost <= 2.4 && margin >= 3.6 && gap >= 0.6 && !top.isCompletion
                        : margin >= (top.isCompletion ? 3.0 : 2.0) + (shouting ? 1.5 : 0) && gap >= 0.3
                    if ok { auto = Suggestion(top.text, kind: .correction, score: top.score) }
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

    // MARK: - Learning

    private func learnedLm(_ key: String, _ day: Int) -> Double {
        var best = -9.0
        if let w = learned.words[key], w.commits >= LearnedData.commitsToKnow {
            best = max(best, -9.0 + 0.8 * log(max(1.0, w.scoreAt(day))))
        }
        return min(best, -2.0)
    }

    /// Extra score for words (and pairs) the user has used.
    private func learnedBoost(_ key: String, _ previousKey: String?, _ day: Int) -> Double {
        var boost = 0.0
        if let w = learned.words[key], w.commits >= 2 { boost = max(boost, min(2.4, 0.7 * log(1 + w.scoreAt(day)))) }
        if let previousKey {
            let b = learned.bigramScore(previousKey, key, day)
            if b > 0 { boost += min(2.4, log(1 + b)) }
        }
        return boost
    }

    /// The user's own known words that match what is typed: as completions, or one edit away.
    private func addLearnedCandidates(_ entries: inout [String: Entry], raw: String, typedKey: String, previousKey: String?, day: Int) {
        for (key, w) in learned.words where w.novel && w.commits >= LearnedData.commitsToKnow {
            if key == typedKey || learned.blocked.contains(key) { continue }
            let cost: Double
            var edits = 0, extra = 0, completion = false
            if key.count > typedKey.count && key.hasPrefix(typedKey) {
                extra = key.count - typedKey.count
                cost = Double(extra) * 0.2
                completion = true
            } else if abs(key.count - typedKey.count) <= 1 && Self.withinOneEdit(key, typedKey) {
                cost = 3.2
                edits = 1
            } else {
                continue
            }
            let l = -9.0 + 0.8 * log(max(1.0, w.scoreAt(day)))
            let score = -cost + Self.languageWeight * min(l, -2.0) + learnedBoost(key, previousKey, day)
            if let old = entries[key], old.score >= score { continue }
            entries[key] = Entry(
                key: key, text: TextFold.applyCase(of: raw, to: w.surface), score: score, isCompletion: completion,
                cost: cost, edits: edits, extraChars: extra, lm: l
            )
        }
    }

    static func withinOneEdit(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 1 { return false }
        var i = 0
        while i < x.count && i < y.count && x[i] == y[i] { i += 1 }
        if i == x.count || i == y.count { return true }
        if x.count == y.count {
            if x[(i + 1)...] == y[(i + 1)...] { return true }   // substitution
            return i + 1 < x.count && x[i] == y[i + 1] && x[i + 1] == y[i] && x[(i + 2)...] == y[(i + 2)...]   // swap
        }
        return x.count > y.count ? x[(i + 1)...] == y[i...] : y[(i + 1)...] == x[i...]
    }

    /// A word was finished (space, punctuation, a picked suggestion). Learns it when [allowLearning].
    public func wordCommitted(_ word: String, previous: String?, allowLearning: Bool) {
        guard allowLearning else { return }
        let text = word.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let key = TextFold.key(text)
        if learned.blocked.contains(key) { return }
        let known = dict.idOf(text) >= 0
        if !known && !LearnFilter.isLearnable(text) { return }
        if text.count < 2 && !known { return }
        let day = today()
        learned.commitWord(key, surface: text, today: day, novel: !known)
        if let previous {
            let prev = previous.trimmingCharacters(in: .whitespaces)
            let prevKey = TextFold.key(prev)
            if !prev.isEmpty && (dict.idOf(prev) >= 0 || LearnFilter.isLearnable(prev)) && !learned.blocked.contains(prevKey) {
                learned.commitBigram(prevKey, key, today: day)
            }
        }
    }

    /// Never suggest [word] again, and forget what was learned about it.
    public func blockWord(_ word: String) {
        let key = TextFold.key(word.trimmingCharacters(in: .whitespaces))
        guard !key.isEmpty else { return }
        learned.removeWord(key)
        learned.blocked.insert(key)
    }

    /// Forgets everything learned, including the "never suggest" list.
    public func clearLearned() {
        learned.clear()
        noCorrect.removeAll()
    }

    // MARK: - Swipe

    /// Orders swipe candidates with the language model, as the Android app does: geometry + 0.3 * log P(word |
    /// previous word). Blocked words are dropped. Best first.
    public func rankSwipe(_ candidates: [SwipeDecoder.Candidate], previous: String?, max: Int = 6) -> [String] {
        let prevId = previous.map { dict.idOf($0) } ?? -1
        var scored: [(Double, String)] = []
        var seen = Set<String>()
        for c in candidates {
            let key = TextFold.key(c.word)
            if learned.blocked.contains(key) || !seen.insert(key).inserted { continue }
            let lp = c.id >= 0 ? lm(prevId, previous != nil, c.id) : c.logProb
            scored.append((c.geo + 0.3 * lp, c.word))
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(max).map(\.1)
    }

    /// The user's own known words that are not in the dictionary, for swiping, with their log probability.
    public func swipeLearnedWords() -> [(word: String, logProb: Double)] {
        let day = today()
        return learned.words.values
            .filter { $0.novel && $0.commits >= LearnedData.commitsToKnow && !learned.blocked.contains(TextFold.key($0.surface)) }
            .map { (word: $0.surface, logProb: min(-2.0, -9.0 + 0.8 * log(Swift.max(1.0, $0.scoreAt(day))))) }
    }

    // MARK: - Next word

    private static let starters = ["I", "The", "Thanks", "Hi", "Hey", "Yes", "What", "How"]

    /// Likely next words after [previous] (nil at the start of a sentence), best first.
    public func predictNext(previous: String?, max: Int = 3) -> [Suggestion] {
        guard max > 0 else { return [] }
        let day = today()
        var scored: [String: Suggestion] = [:]
        func offer(_ key: String, _ text: String, _ score: Double) {
            if learned.blocked.contains(key) { return }
            if let old = scored[key], old.score >= score { return }
            scored[key] = Suggestion(text, kind: .prediction, score: score)
        }
        if let previous {
            for s in dict.successors(dict.idOf(previous)) {
                if blockOffensive && dict.isOffensiveId(s.id) { continue }
                let text = dict.wordOf(s.id)
                offer(TextFold.key(text), text, s.logProb)
            }
            // Pairs the user writes.
            for (key, pair) in learned.bigrams[TextFold.key(previous)] ?? [:] {
                let p = min(0.9, 0.15 * (1 + pair.scoreAt(day)))
                let base = log(p)
                let existing = scored[key]
                let surface = learned.words[key]?.surface ?? existing?.text ?? surfaceFor(key) ?? key
                offer(key, existing?.text ?? surface, existing.map { Swift.max($0.score, base) + 0.5 } ?? base)
            }
        } else if dict.language.hasPrefix("en") {
            for (rank, w) in Self.starters.enumerated() where dict.idOf(w) >= 0 {
                offer(TextFold.key(w), w, -1.5 - 0.1 * Double(rank))
            }
        } else {
            // Other languages: their most frequent words of two letters or more.
            var rank = 0
            for id in dict.mostFrequent(12) where dict.wordOf(id).count >= 2 && !(blockOffensive && dict.isOffensiveId(id)) {
                let w = dict.wordOf(id)
                offer(TextFold.key(w), w, -2.0 - 0.1 * Double(rank))
                rank += 1
                if rank >= 6 { break }
            }
        }
        if previous == nil {
            // Nothing to go on: lean on what the user writes most.
            let top = learned.words.filter { $0.value.commits >= LearnedData.commitsToKnow }
                .sorted { $0.value.scoreAt(day) > $1.value.scoreAt(day) }
                .prefix(max)
            for (key, w) in top { offer(key, w.surface, -3.0 + 0.3 * log(1 + w.scoreAt(day))) }
        }
        return Array(scored.values.sorted { $0.score > $1.score }.prefix(max))
    }

    private func surfaceFor(_ key: String) -> String? {
        let id = dict.idOf(key)
        return id >= 0 ? dict.wordOf(id) : nil
    }

    /// True when the dictionary or the user's own words know [word].
    public func isKnown(_ word: String) -> Bool {
        !word.isEmpty && (dict.idOf(word) >= 0 || learned.isConfirmed(TextFold.key(word)))
    }
}
