// SPDX-License-Identifier: GPL-3.0-or-later

/// Reading words out of the text before the cursor.
public enum TextContext {
    static func isWordChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "'" || c == "’" || c == "-"
    }

    /// The word being typed: the letters right before the cursor.
    public static func currentWord(_ before: String?) -> String {
        guard let before else { return "" }
        var start = before.endIndex
        while start > before.startIndex {
            let prev = before.index(before: start)
            guard isWordChar(before[prev]) else { break }
            start = prev
        }
        return String(before[start...])
    }

    /// The word before the current one, when only spaces (or a comma) sit between them. Nil after a full stop.
    public static func previousWord(_ before: String?) -> String? {
        guard let before else { return nil }
        let word = currentWord(before)
        var rest = before.dropLast(word.count)
        var sawSeparator = false
        while let last = rest.last, last == " " || last == "," {
            rest = rest.dropLast()
            sawSeparator = true
        }
        guard sawSeparator || word.isEmpty else { return nil }
        let previous = currentWord(String(rest))
        return previous.isEmpty ? nil : previous
    }

    /// The last [max] words of the current sentence before the word being typed (oldest first). With two languages
    /// blended they show which language the sentence is in.
    public static func sentenceWords(_ before: String?, max: Int = 4) -> [String] {
        guard let before else { return [] }
        var rest = String(before.dropLast(currentWord(before).count))
        let enders: Set<Character> = [".", "!", "?", ";", ":", "\n"]
        if let end = rest.lastIndex(where: { enders.contains($0) }) { rest = String(rest[rest.index(after: end)...]) }
        var out: [String] = []
        while out.count < max {
            while let last = rest.last, !isWordChar(last) { rest.removeLast() }
            let word = currentWord(rest)
            if word.isEmpty { break }
            out.insert(word, at: 0)
            rest.removeLast(word.count)
        }
        return out
    }
}

/// One slot of the suggestion bar.
public struct BarItem: Equatable, Sendable {
    public enum Role: Equatable, Sendable {
        /// The typed word itself, shown in quotes: picking it keeps it as typed.
        case keep
        /// What space will change the word to (shown bold).
        case correction
        case candidate
        case prediction
    }

    public let text: String
    public let role: Role

    public init(_ text: String, role: Role) {
        self.text = text
        self.role = role
    }
}

/// The keyboard's typing logic: shift and layers ([KeyboardState]), the suggestion bar, autocorrect on space or
/// punctuation, and undoing an autocorrection with delete. Pure: it is told the text before the cursor and returns edits.
public final class TypingEngine {
    public private(set) var state = KeyboardState()
    /// Three slots, left to right; nil is an empty slot.
    public private(set) var bar: [BarItem?] = [nil, nil, nil]
    public var predictor: Predictor?

    /// What the text field allows. Email, web-address and number fields: no suggestions at all. Fields that turn
    /// autocorrect off: suggestions, but no autocorrect and no learning.
    public var suggestionsEnabled = true
    public var autocorrectEnabled = true
    public var learningEnabled = true

    /// Swipe typing; nil until its word paths are ready.
    public var swipeDecoder: SwipeDecoder?
    /// The last swiped word while it is still right before the cursor: the bar shows the other guesses, picking one
    /// swaps it in, and delete removes the whole word.
    private var lastSwipe: (lead: String, word: String, candidates: [String])?

    /// Tap points of the word being typed, one per character.
    private var taps: [KeyPoint?] = []
    private var tapsWord = ""
    /// The last autocorrection, while delete can still undo it.
    private var lastCorrection: (original: String, corrected: String, tail: String)?

    /// Characters that end a word and apply an autocorrection, like space does.
    static let wordEnders: Set<String> = [".", ",", "?", "!", ";", ":"]

    public init(predictor: Predictor? = nil) {
        self.predictor = predictor
    }

    public func press(_ key: Key, at point: KeyPoint? = nil, before: String?, now: Double) -> [TextEdit] {
        // Right after a swipe: delete takes the whole word, and punctuation goes before the automatic space.
        if let s = activeSwipe(before), let before {
            switch key.kind {
            case .delete:
                lastSwipe = nil
                return Array(repeating: TextEdit.deleteBackward, count: (s.lead + s.word + " ").count)
            case .character(let c) where Self.wordEnders.contains(c):
                lastSwipe = nil
                return [.deleteBackward] + state.press(key.kind, before: String(before.dropLast()), at: now)
            case .shift, .layer, .globe:
                break
            default:
                lastSwipe = nil
            }
        } else if key.kind != .shift, key.kind != .globe {
            if case .layer = key.kind {} else { lastSwipe = nil }
        }
        let word = TextContext.currentWord(before)
        switch key.kind {
        case .delete:
            if let lc = lastCorrection, let before, before.hasSuffix(lc.corrected + lc.tail) {
                lastCorrection = nil
                predictor?.autoCorrectionReverted(original: lc.original)
                return Array(repeating: TextEdit.deleteBackward, count: (lc.corrected + lc.tail).count) + [.insert(lc.original)]
            }
            lastCorrection = nil
            return state.press(.delete, before: before, at: now)

        case .space:
            let base = state.press(.space, before: before, at: now)
            lastCorrection = nil
            if base == [.insert(" ")], let fix = autoCorrection(for: word, before: before) {
                lastCorrection = (word, fix, " ")
                commit(fix, before: before)
                return replace(word, with: fix) + base
            }
            commit(word, before: before)
            return base

        case .character(let c) where Self.wordEnders.contains(c):
            let base = state.press(key.kind, before: before, at: now)
            lastCorrection = nil
            if let fix = autoCorrection(for: word, before: before) {
                lastCorrection = (word, fix, c)
                commit(fix, before: before)
                return replace(word, with: fix) + base
            }
            commit(word, before: before)
            return base

        case .character:
            lastCorrection = nil
            if word != tapsWord { taps = Array(repeating: nil, count: word.count) }
            let base = state.press(key.kind, before: before, at: now)
            if case .insert(let text)? = base.first {
                taps.append(point)
                tapsWord = word + text
            }
            return base

        case .enter:
            lastCorrection = nil
            commit(word, before: before)
            return state.press(key.kind, before: before, at: now)

        case .shift, .layer, .globe, .emoji:
            return state.press(key.kind, before: before, at: now)
        }
    }

    /// True when a swipe can be decoded here: letters showing, suggestions allowed, word paths ready.
    public var canSwipe: Bool {
        swipeDecoder != nil && predictor != nil && suggestionsEnabled && state.layer == .letters
    }

    /// A swipe over the letters, in key-area points on a board [width] points wide. Puts in the best word with a
    /// space before it when needed and one after it, cased by shift; the bar then offers the other guesses.
    public func swipe(_ path: [KeyPoint], width: Double, before: String?) -> [TextEdit] {
        guard canSwipe, let decoder = swipeDecoder, let predictor else { return [] }
        let typing = TextContext.currentWord(before)
        let previous = typing.isEmpty ? TextContext.previousWord(before) : typing
        var words = predictor.rankSwipe(decoder.decode(path, width: width), previous: previous, sentence: sentence(before))
        guard !words.isEmpty else { return [] }
        switch state.shift {
        case .on: words = words.map { TextFold.capitalize($0) }
        case .locked: words = words.map { $0.uppercased() }
        case .off: break
        }
        let word = words[0]
        let last = before?.last
        let needsLead = last.map { $0.isLetter || $0.isNumber || Self.wordEnders.contains(String($0)) } ?? false
        let lead = needsLead ? " " : ""
        lastCorrection = nil
        commit(word, before: (before ?? "") + lead)
        lastSwipe = (lead, word, words)
        return [.insert(lead + word + " ")]
    }

    private func activeSwipe(_ before: String?) -> (lead: String, word: String, candidates: [String])? {
        guard let s = lastSwipe, let before, before.hasSuffix(s.lead + s.word + " ") else { return nil }
        return s
    }

    /// The user tapped a slot of the bar.
    public func pick(_ item: BarItem, before: String?) -> [TextEdit] {
        lastCorrection = nil
        if let s = activeSwipe(before) {
            // Swap the swiped word for another guess.
            lastSwipe = (s.lead, item.text, s.candidates)
            return Array(repeating: TextEdit.deleteBackward, count: (s.word + " ").count) + [.insert(item.text + " ")]
        }
        lastSwipe = nil
        let word = TextContext.currentWord(before)
        switch item.role {
        case .prediction:
            var edits: [TextEdit] = []
            if let last = before?.last, !last.isWhitespace { edits.append(.insert(" ")) }
            commit(item.text, before: before)
            return edits + [.insert(item.text + " ")]
        case .keep:
            predictor?.autoCorrectionReverted(original: word)
            commit(item.text, before: before)
            return replace(word, with: item.text) + [.insert(" ")]
        case .correction, .candidate:
            commit(item.text, before: before)
            return replace(word, with: item.text) + [.insert(" ")]
        }
    }

    /// "Never suggest" a word: it is forgotten and kept out of the bar.
    public func neverSuggest(_ text: String) {
        predictor?.blockWord(text)
    }

    /// Forgets every learned word and the "never suggest" list.
    public func forgetAll() {
        predictor?.clearLearned()
    }

    /// Learned data changed since the last save.
    public var learnedNeedsSaving: Bool { predictor?.learnedDirty ?? false }

    /// Call after every change to the text: updates shift and the bar.
    public func textChanged(before: String?) {
        state.textChanged(before: before)
        guard let predictor, suggestionsEnabled else {
            bar = [nil, nil, nil]
            return
        }
        if let s = activeSwipe(before) {
            let others = s.candidates.filter { $0 != s.word }.map { BarItem($0, role: .candidate) }
            bar = [others.first, BarItem(s.word, role: .candidate), others.count > 1 ? others[1] : nil]
            return
        }
        lastSwipe = nil
        let word = TextContext.currentWord(before)
        if word.isEmpty {
            // Between words: next-word predictions (only after a space, or at the start).
            if let last = before?.last, !last.isWhitespace {
                bar = [nil, nil, nil]
                return
            }
            let previous = KeyboardState.startsSentence(before) ? nil : TextContext.previousWord(before)
            let p = predictor.predictNext(previous: previous, max: 3, sentence: sentence(before)).map { BarItem($0.text, role: .prediction) }
            bar = [p.count > 1 ? p[1] : nil, p.first, p.count > 2 ? p[2] : nil]
            return
        }
        let result = suggestions(for: word, before: before)
        let keep = BarItem(word, role: .keep)
        let others = result.suggestions
            .filter { $0.kind != .typed && $0.text != result.autoCorrection?.text && $0.text != word }
            .map { BarItem($0.text, role: .candidate) }
        if let auto = result.autoCorrection {
            bar = [keep, BarItem(auto.text, role: .correction), others.first]
        } else {
            bar = [others.first, keep, others.count > 1 ? others[1] : nil]
        }
    }

    // MARK: - Helpers

    private func suggestions(for word: String, before: String?) -> SuggestionResult {
        guard let predictor, !word.isEmpty else { return .empty }
        let wordTaps = (word == tapsWord && taps.count == word.count) ? taps : []
        let head = before.map { String($0.dropLast(word.count)) }
        return predictor.suggest(
            typed: word,
            previous: TextContext.previousWord(before),
            taps: wordTaps,
            startOfSentence: KeyboardState.startsSentence(head),
            autocorrect: autocorrectEnabled,
            sentence: sentence(before)
        )
    }

    /// The words of the sentence so far, for telling which of two blended languages it is in (none for one language).
    private func sentence(_ before: String?) -> [String] {
        predictor?.isBlending == true ? TextContext.sentenceWords(before) : []
    }

    private func autoCorrection(for word: String, before: String?) -> String? {
        guard suggestionsEnabled, autocorrectEnabled, !word.isEmpty,
              let fix = suggestions(for: word, before: before).autoCorrection?.text, fix != word else { return nil }
        return fix
    }

    /// The word before the cursor was finished as [text]: the predictor may learn it.
    private func commit(_ text: String, before: String?) {
        guard suggestionsEnabled, !text.isEmpty, let predictor else { return }
        predictor.wordCommitted(text, previous: TextContext.previousWord(before), allowLearning: learningEnabled)
    }

    private func replace(_ word: String, with text: String) -> [TextEdit] {
        Array(repeating: TextEdit.deleteBackward, count: word.count) + [.insert(text)]
    }
}
