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
    /// The second language of a blend (typed on the first language's layout), or nil when one language is typed.
    public let second: BlendLanguage?

    /// The second language trails the first by this much (the Android app's rule), unless the sentence is in it.
    static let secondPenalty = 0.4
    /// Added to the language the sentence so far is in.
    static let sentenceBoost = 0.6

    public init(
        dict: MDict, keyboardWidth: Double = 390, learned: LearnedData = LearnedData(), layout: LetterLayout = .qwerty,
        second: BlendLanguage? = nil
    ) {
        self.dict = dict
        self.learned = learned
        self.layout = layout
        self.second = second
        searcher = TrieSearcher(dict)
        spatial = SpatialModel(width: keyboardWidth, layout: layout)
    }

    // MARK: - Blending

    /// One dictionary taking part: the first language, then the second language of a blend.
    private struct Slot {
        let dict: MDict
        let searcher: TrieSearcher
        let learned: LearnedData
    }

    private var slots: [Slot] {
        var out = [Slot(dict: dict, searcher: searcher, learned: learned)]
        if let second { out.append(Slot(dict: second.dict, searcher: second.searcher, learned: second.learned)) }
        return out
    }

    /// True when two languages are being typed.
    public var isBlending: Bool { second != nil }

    /// The learned words of every language taking part.
    private var learnedSets: [LearnedData] {
        if let second { return [learned, second.learned] }
        return [learned]
    }

    /// True when any language's learned data changed since it was saved.
    public var learnedDirty: Bool { learnedSets.contains { $0.dirty } }

    /// What each language's scores get added: nothing for one language. With two, the second trails by
    /// [secondPenalty], and the language of the sentence so far (words only one of the dictionaries knows, among the
    /// last four) gets [sentenceBoost].
    public func languageBiases(sentence: [String]) -> [Double] {
        biases(slots, sentence: sentence)
    }

    private func biases(_ slots: [Slot], sentence: [String]) -> [Double] {
        guard slots.count > 1 else { return [0] }
        var out = [0.0, -Self.secondPenalty]
        var votes = [0, 0]
        for word in sentence.suffix(4) {
            let first = slots[0].dict.idOf(word) >= 0
            let other = slots[1].dict.idOf(word) >= 0
            if first != other { votes[first ? 0 : 1] += 1 }
        }
        if votes[0] != votes[1] { out[votes[1] > votes[0] ? 1 : 0] += Self.sentenceBoost }
        return out
    }

    private func isBlocked(_ key: String) -> Bool { learnedSets.contains { $0.blocked.contains(key) } }

    private func isLearnedConfirmed(_ key: String) -> Bool { learnedSets.contains { $0.isConfirmed(key) } }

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

    /// Suggestions for the word being typed. [taps] has one point per character when known. [sentence] is the words
    /// of the current sentence before the typed one; with two languages blended it shows which one the sentence is in.
    public func suggest(
        typed raw: String, previous: String?, taps: [KeyPoint?] = [], startOfSentence: Bool = false, autocorrect: Bool = true,
        sentence: [String] = []
    ) -> SuggestionResult {
        guard !raw.isEmpty else { return .empty }
        if Self.isProtected(raw) || raw.count > 32 {
            return SuggestionResult(suggestions: [Suggestion(raw, kind: .typed)], autoCorrection: nil)
        }
        let day = today()
        let typedKey = TextFold.key(raw)
        let previousKey = previous.map { TextFold.key($0) }
        let slots = self.slots
        let bias = biases(slots, sentence: sentence)

        // Key distances for a folded spelling (the dictionaries of a blend may fold differently).
        var positionCache: [String: [PositionCandidates]] = [:]
        func positionsFor(_ fold: String) -> [PositionCandidates] {
            if let known = positionCache[fold] { return known }
            let units = fold.utf16.map { Int($0) }
            let made = spatial.positions(units, taps: units.count == taps.count ? taps : [])
            positionCache[fold] = made
            return made
        }

        // The typed word: known to a dictionary (the likeliest reading wins), and how likely.
        var inDictionary = false
        var typedLm = Self.unknownLogProb
        var typedBias = 0.0
        var bestTyped = -Double.infinity
        for (i, s) in slots.enumerated() {
            let typedId = s.dict.idOf(raw)
            if typedId < 0 { continue }
            let prevId = previous.map { s.dict.idOf($0) } ?? -1
            let l = lm(s.dict, prevId, previous != nil, typedId)
            if Self.languageWeight * l + bias[i] > bestTyped {
                bestTyped = Self.languageWeight * l + bias[i]
                typedLm = l
                typedBias = bias[i]
            }
            inDictionary = true
        }
        var typedKnown = inDictionary
        if !typedKnown && isLearnedConfirmed(typedKey) {
            typedKnown = true
            typedLm = learnedLm(typedKey, day)
        }
        let ownCost = positionsFor(dict.fold(raw)).reduce(0) { $0 + $1.ownCost }
        let typedScore = -ownCost + Self.languageWeight * typedLm + typedBias + learnedBoost(typedKey, previousKey, day)

        var entries: [String: Entry] = [:]
        for (i, s) in slots.enumerated() {
            let fold = s.dict.fold(raw)
            let units = fold.utf16.map { Int($0) }
            let prevId = previous.map { s.dict.idOf($0) } ?? -1
            for cand in s.searcher.search(units, positionsFor(fold)).values {
                let surface = s.dict.wordOf(cand.id)
                let key = TextFold.key(surface)
                // Same letters with other accents or case is offered, never the typed text itself.
                if key == typedKey && TextFold.key(surface, stripAccents: false) == TextFold.key(raw, stripAccents: false) { continue }
                if isBlocked(key) { continue }
                if blockOffensive && s.dict.isOffensiveId(cand.id) { continue }
                let l = lm(s.dict, prevId, previous != nil, cand.id)
                let score = -cand.cost + Self.languageWeight * l + learnedBoost(key, previousKey, day) + bias[i]
                if let old = entries[key], old.score >= score { continue }
                entries[key] = Entry(
                    key: key, text: TextFold.applyCase(of: raw, to: surface), score: score, isCompletion: cand.isCompletion,
                    cost: cand.cost, edits: cand.edits, extraChars: cand.extraChars, lm: l
                )
            }
        }
        addLearnedCandidates(&entries, raw: raw, typedKey: typedKey, previousKey: previousKey, day: day)

        // Always-applied corrections ("dont" -> "don't", "i" -> "I"): the first language that has one for the word.
        var forced: String?
        for s in slots {
            if let target = s.dict.corrections[typedKey] {
                forced = TextFold.applyCase(of: raw, to: target)
                break
            }
        }
        if forced == raw { forced = nil }

        // Autocorrect decision.
        var auto: Suggestion?
        let onlyLearned = isLearnedConfirmed(typedKey) && !inDictionary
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

    /// Language-model log probability of word [id] of [dict] after the previous word.
    private func lm(_ dict: MDict, _ previousId: Int, _ hasPrevious: Bool, _ id: Int) -> Double {
        let unigram = MDict.dequantize(dict.qOfId(id))
        guard hasPrevious, previousId >= 0 else { return unigram }
        return dict.bigramBetween(previousId, id) ?? unigram + Self.backoff
    }

    // MARK: - Learning

    private func learnedLm(_ key: String, _ day: Int) -> Double {
        var best = -9.0
        for data in learnedSets {
            if let w = data.words[key], w.commits >= LearnedData.commitsToKnow {
                best = max(best, -9.0 + 0.8 * log(max(1.0, w.scoreAt(day))))
            }
        }
        return min(best, -2.0)
    }

    /// Extra score for words (and pairs) the user has used.
    private func learnedBoost(_ key: String, _ previousKey: String?, _ day: Int) -> Double {
        var boost = 0.0
        for data in learnedSets {
            if let w = data.words[key], w.commits >= 2 { boost = max(boost, min(2.4, 0.7 * log(1 + w.scoreAt(day)))) }
            if let previousKey {
                let b = data.bigramScore(previousKey, key, day)
                if b > 0 { boost += min(2.4, log(1 + b)) }
            }
        }
        return boost
    }

    /// The user's own known words that match what is typed: as completions, or one edit away.
    private func addLearnedCandidates(_ entries: inout [String: Entry], raw: String, typedKey: String, previousKey: String?, day: Int) {
        for data in learnedSets {
            for (key, w) in data.words where w.novel && w.commits >= LearnedData.commitsToKnow {
                if key == typedKey || isBlocked(key) { continue }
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
        if isBlocked(key) { return }
        // With two languages the word goes to the file of the first language whose dictionary knows it (as the
        // Android app does); a word no dictionary knows goes to the first language's file.
        let slots = self.slots
        let home = slots.firstIndex { $0.dict.idOf(text) >= 0 }
        let known = home != nil
        if !known && !LearnFilter.isLearnable(text) { return }
        if text.count < 2 && !known { return }
        let day = today()
        let data = slots[home ?? 0].learned
        data.commitWord(key, surface: text, today: day, novel: !known)
        if let previous {
            let prev = previous.trimmingCharacters(in: .whitespaces)
            let prevKey = TextFold.key(prev)
            let prevKnown = slots.contains { $0.dict.idOf(prev) >= 0 }
            if !prev.isEmpty && (prevKnown || LearnFilter.isLearnable(prev)) && !isBlocked(prevKey) {
                data.commitBigram(prevKey, key, today: day)
            }
        }
    }

    /// Never suggest [word] again, and forget what was learned about it (in every language of the blend).
    public func blockWord(_ word: String) {
        let key = TextFold.key(word.trimmingCharacters(in: .whitespaces))
        guard !key.isEmpty else { return }
        let slots = self.slots
        let home = slots.first { $0.dict.idOf(word) >= 0 } ?? slots[0]
        for data in learnedSets { data.removeWord(key) }
        home.learned.blocked.insert(key)
    }

    /// Forgets everything learned, in every language of the blend, including the "never suggest" lists.
    public func clearLearned() {
        for data in learnedSets { data.clear() }
        noCorrect.removeAll()
    }

    // MARK: - Swipe

    /// Orders swipe candidates with the language model, as the Android app does: geometry + 0.3 * log P(word |
    /// previous word). Blocked words are dropped. Best first.
    public func rankSwipe(
        _ candidates: [SwipeDecoder.Candidate], previous: String?, max: Int = 6, sentence: [String] = []
    ) -> [String] {
        let slots = self.slots
        let bias = biases(slots, sentence: sentence)
        let prevIds = slots.map { s in previous.map { s.dict.idOf($0) } ?? -1 }
        var scored: [(Double, String)] = []
        var seen = Set<String>()
        for c in candidates {
            let key = TextFold.key(c.word)
            if isBlocked(key) || !seen.insert(key).inserted { continue }
            var lp = c.logProb
            var extra = 0.0
            if c.id >= 0 && c.slot < slots.count {
                lp = lm(slots[c.slot].dict, prevIds[c.slot], previous != nil, c.id)
                extra = bias[c.slot]
            }
            scored.append((c.geo + 0.3 * lp + 0.3 * extra, c.word))
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(max).map(\.1)
    }

    /// The user's own known words that are not in a dictionary, for swiping, with their log probability.
    public func swipeLearnedWords() -> [(word: String, logProb: Double)] {
        let day = today()
        var out: [(word: String, logProb: Double)] = []
        for data in learnedSets {
            for w in data.words.values where w.novel && w.commits >= LearnedData.commitsToKnow && !isBlocked(TextFold.key(w.surface)) {
                out.append((word: w.surface, logProb: min(-2.0, -9.0 + 0.8 * log(Swift.max(1.0, w.scoreAt(day))))))
            }
        }
        return out
    }

    // MARK: - Next word

    private static let starters = ["I", "The", "Thanks", "Hi", "Hey", "Yes", "What", "How"]

    /// Likely next words after [previous] (nil at the start of a sentence), best first.
    public func predictNext(previous: String?, max: Int = 3, sentence: [String] = []) -> [Suggestion] {
        guard max > 0 else { return [] }
        let day = today()
        let slots = self.slots
        let bias = biases(slots, sentence: sentence)
        var scored: [String: Suggestion] = [:]
        func offer(_ key: String, _ text: String, _ score: Double) {
            if isBlocked(key) { return }
            if let old = scored[key], old.score >= score { return }
            scored[key] = Suggestion(text, kind: .prediction, score: score)
        }
        for (i, s) in slots.enumerated() {
            let d = s.dict
            if let previous {
                for next in d.successors(d.idOf(previous)) {
                    if blockOffensive && d.isOffensiveId(next.id) { continue }
                    let text = d.wordOf(next.id)
                    offer(TextFold.key(text), text, next.logProb + bias[i])
                }
                // Pairs the user writes.
                for (key, pair) in s.learned.bigrams[TextFold.key(previous)] ?? [:] {
                    let p = min(0.9, 0.15 * (1 + pair.scoreAt(day)))
                    let base = log(p)
                    let existing = scored[key]
                    let surface = s.learned.words[key]?.surface ?? existing?.text ?? surfaceFor(key) ?? key
                    offer(key, existing?.text ?? surface, existing.map { Swift.max($0.score, base) + 0.5 } ?? base)
                }
            } else if d.language.hasPrefix("en") {
                for (rank, w) in Self.starters.enumerated() where d.idOf(w) >= 0 {
                    offer(TextFold.key(w), w, -1.5 - 0.1 * Double(rank) + bias[i])
                }
            } else {
                // Other languages: their most frequent words of two letters or more.
                var rank = 0
                for id in d.mostFrequent(12) where d.wordOf(id).count >= 2 && !(blockOffensive && d.isOffensiveId(id)) {
                    let w = d.wordOf(id)
                    offer(TextFold.key(w), w, -2.0 - 0.1 * Double(rank) + bias[i])
                    rank += 1
                    if rank >= 6 { break }
                }
            }
            if previous == nil {
                // Nothing to go on: lean on what the user writes most.
                let top = s.learned.words.filter { $0.value.commits >= LearnedData.commitsToKnow }
                    .sorted { $0.value.scoreAt(day) > $1.value.scoreAt(day) }
                    .prefix(max)
                for (key, w) in top { offer(key, w.surface, -3.0 + 0.3 * log(1 + w.scoreAt(day))) }
            }
        }
        return Array(scored.values.sorted { $0.score > $1.score }.prefix(max))
    }

    private func surfaceFor(_ key: String) -> String? {
        for s in slots {
            let id = s.dict.idOf(key)
            if id >= 0 { return s.dict.wordOf(id) }
        }
        return nil
    }

    /// True when a dictionary or the user's own words know [word].
    public func isKnown(_ word: String) -> Bool {
        !word.isEmpty && (slots.contains { $0.dict.idOf(word) >= 0 } || isLearnedConfirmed(TextFold.key(word)))
    }
}
