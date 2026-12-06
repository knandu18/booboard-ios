// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import BooKeys

/// Typing in two languages at once (English with Spanish), with the real dictionaries.
final class BlendTests: XCTestCase {
    static let english = PredictorTests.dict
    static let spanish = LanguageTests.dict("es")

    /// A hand-made Cyrillic layout (the Russian rows), to check script rules without the Cyrillic languages.
    static let cyrillic = LetterLayout(
        id: "ycuken",
        rows: ["йцукенгшщзх", "фывапролджэ", "ячсмитьбю"].map { row in row.map { String($0) } },
        accents: [:]
    )
    static let russian = Language(id: "ru", name: "Русский", layout: cyrillic)
    static let ukrainian = Language(id: "uk", name: "Українська", layout: cyrillic)

    /// English first, Spanish second.
    private func blended() -> Predictor {
        Predictor(dict: Self.english, layout: .qwerty, second: BlendLanguage(id: "es", dict: Self.spanish))
    }

    private func assertBiases(_ got: [Double], _ want: [Double], line: UInt = #line) {
        XCTAssertEqual(got.count, want.count, line: line)
        for (a, b) in zip(got, want) { XCTAssertEqual(a, b, accuracy: 1e-9, line: line) }
    }

    // MARK: - Scripts and rules

    func testScripts() {
        for layout in [LetterLayout.qwerty, .qwertyES, .azerty, .qwertz] {
            XCTAssertEqual(layout.script, .latin, layout.id)
        }
        XCTAssertEqual(Self.cyrillic.script, .cyrillic)
        XCTAssertEqual(LetterLayout(id: "digits", rows: [["1", "2"]], accents: [:]).script, .other)
    }

    func testWhichLanguagesMayBlend() {
        let en = Language.english, es = Language.with(id: "es")!, de = Language.with(id: "de")!
        XCTAssertTrue(en.canBlend(with: es))
        XCTAssertTrue(es.canBlend(with: en))
        XCTAssertTrue(de.canBlend(with: es))
        XCTAssertFalse(en.canBlend(with: en), "a language is not blended with itself")
        XCTAssertFalse(en.canBlend(with: Self.russian), "Latin and Cyrillic do not blend")
        XCTAssertFalse(Self.russian.canBlend(with: es))
        XCTAssertTrue(Self.russian.canBlend(with: Self.ukrainian), "Cyrillic blends with Cyrillic")
        // A new first language keeps the second one only when they can still blend.
        XCTAssertEqual(de.keepingBlend(es), es)
        XCTAssertNil(Self.russian.keepingBlend(es))
        XCTAssertNil(es.keepingBlend(es))
        XCTAssertNil(en.keepingBlend(nil))
    }

    func testSpaceBarLabel() {
        let en = Language.english, es = Language.with(id: "es")!
        XCTAssertEqual(Language.spaceLabel(en, nil), "English")
        XCTAssertEqual(Language.spaceLabel(en, es), "English \u{00B7} Español")
        let ptBR = Language.with(id: "pt-BR")!, ptPT = Language.with(id: "pt-PT")!
        XCTAssertEqual(Language.spaceLabel(ptBR, ptPT), "PT-BR \u{00B7} PT-PT", "long names fall back to short ones")
    }

    func testAccentsOfTwoLayouts() {
        // Own accents first, in their order; the second layout's after them; nothing twice.
        let enEs = LetterLayout.qwerty.blendedAccents(with: .qwertyES)
        XCTAssertEqual(enEs["n"], ["ñ", "ń"])
        XCTAssertEqual(Array(enEs["a"]!.prefix(3)), ["á", "à", "â"])
        XCTAssertEqual(Set(enEs["a"]!).count, enEs["a"]!.count)
        // German has no accent for n: Spanish's ñ (a key of its own there) is offered under n.
        XCTAssertEqual(LetterLayout.qwertz.blendedAccents(with: .qwertyES)["n"], ["ñ"])
        XCTAssertEqual(LetterLayout.azerty.blendedAccents(with: .qwertyES)["n"], ["ñ"])
        // French has ß under s; German adds its other s accents after it.
        XCTAssertEqual(LetterLayout.azerty.blendedAccents(with: .qwertz)["s"], ["ß", "ś", "š"])
        // One language alone offers what it always did.
        XCTAssertNil(LetterLayout.qwertz.accents["n"])
    }

    func testSentenceWords() {
        XCTAssertEqual(TextContext.sentenceWords("Hello there. Gracias amigo mi"), ["Gracias", "amigo"])
        XCTAssertEqual(TextContext.sentenceWords("a b c d e f "), ["c", "d", "e", "f"])
        XCTAssertEqual(TextContext.sentenceWords("Hola, que tal? bien"), [])
        XCTAssertEqual(TextContext.sentenceWords("Hola, que tal?  bien gracias "), ["bien", "gracias"])
        XCTAssertEqual(TextContext.sentenceWords(nil), [])
        XCTAssertEqual(TextContext.sentenceWords(""), [])
    }

    // MARK: - Suggestions and autocorrect

    func testSpanishTypoIsFixedWithEnglishFirst() {
        let p = blended()
        XCTAssertEqual(p.suggest(typed: "gracais", previous: nil).autoCorrection?.text, "gracias")
        XCTAssertNotEqual(Predictor(dict: Self.english).suggest(typed: "gracais", previous: nil).autoCorrection?.text, "gracias")
    }

    func testEnglishTyposAreStillFixed() {
        let p = blended()
        XCTAssertEqual(p.suggest(typed: "tomorow", previous: nil).autoCorrection?.text, "tomorrow")
        XCTAssertEqual(p.suggest(typed: "teh", previous: nil).autoCorrection?.text, "the")
        XCTAssertEqual(p.suggest(typed: "helo", previous: nil).autoCorrection?.text, "hello")
        XCTAssertEqual(p.suggest(typed: "dont", previous: "I").autoCorrection?.text, "don't")
        XCTAssertEqual(p.suggest(typed: "i", previous: nil).autoCorrection?.text, "I")
    }

    func testWordsOfEitherLanguageAreLeftAlone() {
        let p = blended()
        for word in ["gracias", "hola", "hello", "the", "amigo"] {
            XCTAssertNil(p.suggest(typed: word, previous: nil).autoCorrection, word)
        }
        // "manana" is mañana without its tilde: the Spanish dictionary knows it, so it is offered, not forced.
        let r = p.suggest(typed: "manana", previous: nil)
        XCTAssertNil(r.autoCorrection)
        XCTAssertTrue(r.suggestions.map(\.text).contains("mañana"), "\(r.suggestions.map(\.text))")
    }

    func testOneLanguageIgnoresTheSentence() {
        let p = Predictor(dict: Self.english)
        XCTAssertFalse(p.isBlending)
        assertBiases(p.languageBiases(sentence: ["gracias", "hola"]), [0])
        XCTAssertEqual(
            p.suggest(typed: "teh", previous: "to"),
            p.suggest(typed: "teh", previous: "to", sentence: ["gracias", "hola"])
        )
        XCTAssertEqual(p.predictNext(previous: "thank"), p.predictNext(previous: "thank", sentence: ["hola"]))
        XCTAssertEqual(p.predictNext(previous: nil).count, 3)
    }

    func testTheSentencesLanguageGetsABoost() {
        let p = blended()
        assertBiases(p.languageBiases(sentence: []), [0, -0.4])
        assertBiases(p.languageBiases(sentence: ["gracias", "hola"]), [0, 0.2])
        assertBiases(p.languageBiases(sentence: ["see", "you"]), [0.6, -0.4])
        assertBiases(p.languageBiases(sentence: ["amigo"]), [0, -0.4])   // both dictionaries know it: no evidence
        // The same typo scores higher for its Spanish fix in a Spanish sentence.
        let inSpanish = p.suggest(typed: "gracais", previous: nil, sentence: ["hola"]).autoCorrection
        let inEnglish = p.suggest(typed: "gracais", previous: nil, sentence: ["see", "you"]).autoCorrection
        XCTAssertEqual(inSpanish?.text, "gracias")
        XCTAssertEqual(inEnglish?.text, "gracias")
        XCTAssertEqual((inSpanish?.score ?? 0) - (inEnglish?.score ?? 0), Predictor.sentenceBoost, accuracy: 1e-9)
    }

    func testNextWordComesFromTheSentencesLanguage() {
        let p = blended()
        let spanish = p.predictNext(previous: "gracias", max: 3, sentence: ["hola", "gracias"]).map(\.text)
        XCTAssertTrue(["porque", "sobre", "también"].contains { spanish.contains($0) }, "\(spanish)")
        let english = p.predictNext(previous: "thank", max: 3, sentence: ["thank"]).map(\.text)
        XCTAssertTrue(english.contains("you"), "\(english)")
        XCTAssertEqual(p.predictNext(previous: nil).count, 3)
    }

    // MARK: - Learning

    func testLearningGoesToTheLanguageOfTheWord() {
        let p = blended()
        p.wordCommitted("gracias", previous: nil, allowLearning: true)
        p.wordCommitted("tomorrow", previous: nil, allowLearning: true)
        p.wordCommitted("zorblax", previous: "gracias", allowLearning: true)
        let second = p.second!.learned
        XCTAssertNotNil(second.words["gracias"], "a Spanish word goes to the Spanish file")
        XCTAssertNil(p.learned.words["gracias"])
        XCTAssertNotNil(p.learned.words["tomorrow"], "an English word goes to the English file")
        XCTAssertNil(second.words["tomorrow"])
        XCTAssertNotNil(p.learned.words["zorblax"], "a word no dictionary knows goes to the first language")
        XCTAssertTrue(p.learnedDirty)
    }

    func testNeverSuggestAndForgetAllActOnBothLanguages() {
        let p = blended()
        p.wordCommitted("gracias", previous: nil, allowLearning: true)
        p.wordCommitted("tomorrow", previous: nil, allowLearning: true)
        p.blockWord("gracias")
        XCTAssertTrue(p.second!.learned.blocked.contains("gracias"))
        XCTAssertNil(p.second!.learned.words["gracias"])
        XCTAssertFalse(p.suggest(typed: "graci", previous: nil).suggestions.map(\.text).contains("gracias"))
        p.blockWord("tomorrow")
        XCTAssertTrue(p.learned.blocked.contains("tomorrow"))
        p.wordCommitted("gracias", previous: nil, allowLearning: true)
        XCTAssertNil(p.second!.learned.words["gracias"], "a blocked word is not learned again")
        p.clearLearned()
        XCTAssertTrue(p.learned.isEmpty)
        XCTAssertTrue(p.second!.learned.isEmpty)
    }

    func testLearnedWordsOfBothLanguagesAreSuggested() {
        let first = LearnedData(), other = LearnedData()
        for _ in 0..<2 {
            first.commitWord("zorblax", surface: "zorblax", today: 20_000, novel: true)
            other.commitWord("quuxel", surface: "quuxel", today: 20_000, novel: true)
        }
        let p = Predictor(dict: Self.english, learned: first, second: BlendLanguage(id: "es", dict: Self.spanish, learned: other))
        p.today = { 20_000 }
        XCTAssertTrue(p.suggest(typed: "zorbl", previous: nil).suggestions.map(\.text).contains("zorblax"))
        XCTAssertTrue(p.suggest(typed: "quuxe", previous: nil).suggestions.map(\.text).contains("quuxel"))
        XCTAssertNil(p.suggest(typed: "quuxel", previous: nil).autoCorrection, "a learned word is not corrected")
        XCTAssertEqual(Set(p.swipeLearnedWords().map(\.word)), ["zorblax", "quuxel"])
    }

    // MARK: - Typing through the engine

    private final class Field {
        var text = ""
        let engine = TypingEngine(
            predictor: Predictor(dict: BlendTests.english, layout: .qwerty, second: BlendLanguage(id: "es", dict: BlendTests.spanish))
        )
        var clock = 100.0

        func key(_ kind: KeyKind) {
            apply(engine.press(Key(id: "x", kind: kind, label: "", width: 1), before: text, now: clock))
            clock += 1
            engine.textChanged(before: text)
        }

        func type(_ s: String) {
            for ch in s { key(ch == " " ? .space : .character(String(ch).lowercased())) }
        }

        func apply(_ edits: [TextEdit]) {
            for e in edits {
                switch e {
                case .insert(let s): text += s
                case .deleteBackward: if !text.isEmpty { text.removeLast() }
                case .nextKeyboard: break
                }
            }
        }
    }

    func testTypingBothLanguagesInOneSentence() {
        let f = Field()
        f.type("gracais amigo see you tomorow ")
        XCTAssertEqual(f.text, "Gracias amigo see you tomorrow ")
    }

    func testEnglishSentenceStillCorrectedWhileBlending() {
        let f = Field()
        f.type("i dont like teh rain ")
        XCTAssertEqual(f.text, "I don't like the rain ")
    }

    func testBarOffersTheSpanishFixAndKeepsTheTypedWord() {
        let f = Field()
        f.type("gracais")
        XCTAssertEqual(f.engine.bar[0], BarItem("Gracais", role: .keep))
        XCTAssertEqual(f.engine.bar[1], BarItem("Gracias", role: .correction))
    }

    // MARK: - Swipe

    static let swipe: SwipeDecoder = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("booboard-blend-tests-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.removeItem(at: dir)
        let es = Language.with(id: "es")!
        return SwipeDecoder.openBlended(
            dict: english, dictBytes: 1, cacheURL: dir.appendingPathComponent("swipe_en.bin"), layout: .qwerty,
            secondDict: spanish, secondBytes: 1,
            secondCacheURL: dir.appendingPathComponent(SwipeDecoder.cacheFileName(language: es, on: .qwerty))
        )!
    }()

    func testSwipeFindsSpanishWordsOnTheEnglishLayout() {
        let p = blended()
        func best(_ word: String) -> String? {
            p.rankSwipe(Self.swipe.decode(SwipeTests.path(word), width: 390), previous: nil).first
        }
        // ñ has no key on the English layout: the path goes through n.
        XCTAssertEqual(SwipeKeys(layout: .qwerty).path(for: "mañana"), SwipeKeys(layout: .qwerty).path(for: "manana"))
        XCTAssertEqual(best("manana"), "mañana")
        XCTAssertEqual(best("gracias"), "gracias")
        XCTAssertEqual(best("hello"), "hello")
        XCTAssertEqual(best("keyboard"), "keyboard")
        let spanish = Self.swipe.decode(SwipeTests.path("gracias"), width: 390).first { $0.word == "gracias" }
        XCTAssertEqual(spanish?.slot, 1, "the Spanish dictionary's word")
        XCTAssertEqual(Self.swipe.decode(SwipeTests.path("hello"), width: 390).first?.slot, 0)
        XCTAssertGreaterThan(Self.swipe.templateCount, 80_000, "both word lists have paths")
    }

    func testSwipeCacheFilesAreKeptPerLayout() {
        let en = Language.english, es = Language.with(id: "es")!, ptBR = Language.with(id: "pt-BR")!
        XCTAssertEqual(SwipeDecoder.cacheFileName(language: en, on: .qwerty), "swipe_en.bin")
        XCTAssertEqual(SwipeDecoder.cacheFileName(language: es, on: .qwertyES), "swipe_es.bin")
        XCTAssertEqual(SwipeDecoder.cacheFileName(language: ptBR, on: .qwerty), "swipe_pt-BR.bin")
        let blendedName = SwipeDecoder.cacheFileName(language: es, on: .qwerty)
        XCTAssertEqual(blendedName, "swipe_es@\(String(LetterLayout.qwerty.code, radix: 16)).bin")
        XCTAssertNotEqual(blendedName, SwipeDecoder.cacheFileName(language: es, on: .azerty))
    }

    func testBlendedSwipeThroughTheEngine() {
        let engine = TypingEngine(predictor: blended())
        engine.swipeDecoder = Self.swipe
        var text = ""
        for word in ["gracias", "hello"] {
            for e in engine.swipe(SwipeTests.path(word), width: 390, before: text) {
                if case .insert(let s) = e { text += s }
            }
            engine.textChanged(before: text)
        }
        XCTAssertEqual(text, "Gracias hello ")
    }
}
