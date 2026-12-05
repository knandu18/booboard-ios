// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import BooKeys

/// Uses the real English dictionary from Dictionaries/en.mdict.
final class PredictorTests: XCTestCase {
    static let dict: MDict = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }   // .../Packages/BooKeys/Tests/BooKeysTests/file -> repo root
        return try! MDict(path: url.appendingPathComponent("Dictionaries/en.mdict").path)
    }()

    private var predictor: Predictor { Predictor(dict: Self.dict) }

    func testDictionaryOpens() {
        XCTAssertEqual(Self.dict.language, "en")
        XCTAssertGreaterThan(Self.dict.size, 100_000)
        XCTAssertGreaterThanOrEqual(Self.dict.idOf("hello"), 0)
        XCTAssertEqual(Self.dict.wordOf(Self.dict.idOf("Hello")), "hello")
        XCTAssertEqual(Self.dict.idOf("teh"), -1)
        XCTAssertEqual(Self.dict.corrections["dont"], "don't")
    }

    func testCommonTyposAreCorrected() {
        let p = predictor
        XCTAssertEqual(p.suggest(typed: "teh", previous: nil).autoCorrection?.text, "the")
        XCTAssertEqual(p.suggest(typed: "helo", previous: nil).autoCorrection?.text, "hello")
        XCTAssertEqual(p.suggest(typed: "recieve", previous: "to").autoCorrection?.text, "receive")
        XCTAssertEqual(p.suggest(typed: "tomorow", previous: nil).autoCorrection?.text, "tomorrow")
    }

    func testFixedCorrections() {
        let p = predictor
        XCTAssertEqual(p.suggest(typed: "dont", previous: "I").autoCorrection?.text, "don't")
        XCTAssertEqual(p.suggest(typed: "i", previous: nil).autoCorrection?.text, "I")
        XCTAssertEqual(p.suggest(typed: "Im", previous: nil, startOfSentence: true).autoCorrection?.text, "I'm")
    }

    func testKnownWordsAreLeftAlone() {
        let p = predictor
        for word in ["form", "rain", "hello", "the"] {
            XCTAssertNil(p.suggest(typed: word, previous: nil).autoCorrection, word)
        }
    }

    func testCaseIsKept() {
        XCTAssertEqual(predictor.suggest(typed: "Teh", previous: nil, startOfSentence: true).autoCorrection?.text, "The")
    }

    func testCompletions() {
        let words = predictor.suggest(typed: "tomorr", previous: nil).suggestions.map(\.text)
        XCTAssertTrue(words.contains("tomorrow"), "\(words)")
    }

    func testNumbersAreLeftAlone() {
        let r = predictor.suggest(typed: "abc123", previous: nil)
        XCTAssertNil(r.autoCorrection)
    }

    func testUndoneCorrectionIsNotRepeated() {
        let p = predictor
        p.autoCorrectionReverted(original: "teh")
        XCTAssertNil(p.suggest(typed: "teh", previous: nil).autoCorrection)
    }

    func testNextWord() {
        let next = predictor.predictNext(previous: "thank").map(\.text)
        XCTAssertTrue(next.contains("you"), "\(next)")
        XCTAssertEqual(predictor.predictNext(previous: nil).count, 3)
    }

    func testNearbyKeyTapFixesTheLetter() {
        // "gello": the g was tapped right next to h.
        let p = predictor
        let frames = Metrics.frames(rows: Layouts.rows(layer: .letters, shift: .off, showsGlobe: false), width: 390)
        func centre(_ id: String) -> KeyPoint {
            let r = frames.first { $0.key.id == id }!.rect
            return KeyPoint(x: r.midX, y: r.midY)
        }
        let g = frames.first { $0.key.id == "key-g" }!.rect
        let taps: [KeyPoint?] = [KeyPoint(x: g.maxX - 2, y: g.midY), centre("key-e"), centre("key-l"), centre("key-l"), centre("key-o")]
        XCTAssertEqual(p.suggest(typed: "gello", previous: nil, taps: taps).autoCorrection?.text, "hello")
    }
}

final class TypingEngineTests: XCTestCase {
    /// Types [text] key by key through the engine into a pretend field.
    private final class Field {
        var text = ""
        let engine = TypingEngine(predictor: Predictor(dict: PredictorTests.dict))
        var clock = 100.0

        func key(_ kind: KeyKind) {
            let key = Key(id: "x", kind: kind, label: "", width: 1)
            apply(engine.press(key, before: text, now: clock))
            clock += 1
            engine.textChanged(before: text)
        }

        func type(_ s: String) {
            for ch in s {
                key(ch == " " ? .space : .character(String(ch).lowercased()))
            }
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

    func testSentenceWithTypos() {
        let f = Field()
        f.type("i dont like teh rain ")
        XCTAssertEqual(f.text, "I don't like the rain ")
    }

    func testDeleteUndoesTheCorrection() {
        let f = Field()
        f.type("teh ")
        XCTAssertEqual(f.text, "The ")
        f.key(.delete)
        XCTAssertEqual(f.text, "Teh")
        f.type(" ")
        XCTAssertEqual(f.text, "Teh ", "an undone correction is not made again")
    }

    func testPunctuationAppliesTheCorrection() {
        let f = Field()
        f.type("helo")
        f.key(.character(","))
        XCTAssertEqual(f.text, "Hello,")
    }

    func testBarWhileTyping() {
        let f = Field()
        f.type("teh")
        XCTAssertEqual(f.engine.bar[0], BarItem("Teh", role: .keep))
        XCTAssertEqual(f.engine.bar[1], BarItem("The", role: .correction))
    }

    func testPickingAPrediction() {
        let f = Field()
        f.type("thank ")
        let items = f.engine.bar.compactMap { $0 }
        XCTAssertTrue(items.contains(BarItem("you", role: .prediction)), "\(items)")
        f.apply(f.engine.pick(BarItem("you", role: .prediction), before: f.text))
        XCTAssertEqual(f.text, "Thank you ")
    }

    func testPickingTheTypedWordKeepsIt() {
        let f = Field()
        f.type("teh")
        f.apply(f.engine.pick(BarItem("Teh", role: .keep), before: f.text))
        f.engine.textChanged(before: f.text)
        XCTAssertEqual(f.text, "Teh ")
    }

    func testWords() {
        XCTAssertEqual(TextContext.currentWord("I don't"), "don't")
        XCTAssertEqual(TextContext.currentWord("hi "), "")
        XCTAssertEqual(TextContext.previousWord("thank you"), "thank")
        XCTAssertEqual(TextContext.previousWord("thank "), "thank")
        XCTAssertNil(TextContext.previousWord("Hi. you"))
    }
}

final class LearningTests: XCTestCase {
    private final class Field {
        var text = ""
        let engine: TypingEngine
        var clock = 100.0

        init(learned: LearnedData = LearnedData()) {
            engine = TypingEngine(predictor: Predictor(dict: PredictorTests.dict, learned: learned))
        }

        var predictor: Predictor { engine.predictor! }

        func key(_ kind: KeyKind) {
            apply(engine.press(Key(id: "x", kind: kind, label: "", width: 1), before: text, now: clock))
            clock += 1
            engine.textChanged(before: text)
        }

        func type(_ s: String) {
            for ch in s { key(ch == " " ? .space : .character(String(ch).lowercased())) }
        }

        /// Types [word] and a space; if space "fixed" it, undoes the fix with delete and presses space again.
        func typeKeeping(_ word: String) {
            type(word + " ")
            if !text.lowercased().hasSuffix(word + " ") {
                key(.delete)
                key(.space)
            }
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

        var barTexts: [String] { engine.bar.compactMap { $0?.text } }
    }

    func testNewWordIsLearnedAfterTwoUses() {
        let f = Field()
        f.typeKeeping("zorblax")
        XCTAssertFalse(f.predictor.learned.isConfirmed("zorblax"))
        f.typeKeeping("zorblax")
        XCTAssertTrue(f.predictor.learned.isConfirmed("zorblax"))
        f.type("zorbl")
        XCTAssertTrue(f.barTexts.contains("zorblax"), "\(f.barTexts)")
    }

    func testLearnedWordIsNotCorrectedInANewSession() {
        let first = Field()
        first.typeKeeping("zorblax")
        first.typeKeeping("zorblax")
        let saved = LearnedData.decode(first.predictor.learned.encode())
        let next = Field(learned: saved)
        next.type("zorblax ")
        XCTAssertEqual(next.text, "Zorblax ")
    }

    func testNeverSuggest() {
        let f = Field()
        f.typeKeeping("zorblax")
        f.typeKeeping("zorblax")
        f.engine.neverSuggest("zorblax")
        f.type("zorbl")
        XCTAssertFalse(f.barTexts.contains("zorblax"), "\(f.barTexts)")
        XCTAssertTrue(f.predictor.learned.blocked.contains("zorblax"))
    }

    func testForgetAll() {
        let f = Field()
        f.typeKeeping("zorblax")
        f.typeKeeping("zorblax")
        f.engine.forgetAll()
        XCTAssertTrue(f.predictor.learned.isEmpty)
    }

    func testNoLearningWhenTheFieldSaysNo() {
        let f = Field()
        f.engine.learningEnabled = false
        f.typeKeeping("zorblax")
        f.typeKeeping("zorblax")
        XCTAssertTrue(f.predictor.learned.words.isEmpty)
    }

    func testLearnedPairsComeFirst() {
        let f = Field()
        for _ in 0..<3 {
            f.type("thank ")
            f.typeKeeping("zorblax")
        }
        XCTAssertGreaterThan(f.predictor.learned.bigramScore("thank", "zorblax", f.predictor.today()), 0)
        f.type("thank ")
        XCTAssertTrue(f.barTexts.contains("zorblax"), "\(f.barTexts)")
    }

    func testSecretsAreNeverLearned() {
        XCTAssertTrue(LearnFilter.isLearnable("hello"))
        XCTAssertTrue(LearnFilter.isLearnable("don't"))
        XCTAssertFalse(LearnFilter.isLearnable("abc123"))
        XCTAssertFalse(LearnFilter.isLearnable("camelCase"))
        XCTAssertFalse(LearnFilter.isLearnable("aaaa"))
        XCTAssertFalse(LearnFilter.isLearnable("xkcdqzt"))
        XCTAssertFalse(LearnFilter.isLearnable("a"))
        XCTAssertFalse(LearnFilter.isLearnable("qwzrtplkmnbvcx"))
    }

    func testSavedFileRoundTrip() throws {
        let data = LearnedData()
        data.commitWord("zorblax", surface: "zorblax", today: 20_000, novel: true)
        data.commitWord("zorblax", surface: "zorblax", today: 20_001, novel: true)
        data.commitBigram("thank", "zorblax", today: 20_001)
        data.blocked.insert("meh")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LearnedStore(url: dir.appendingPathComponent("learned_en.json"))
        XCTAssertTrue(store.save(data))
        XCTAssertFalse(data.dirty)
        let back = store.load()
        XCTAssertTrue(back.isConfirmed("zorblax"))
        XCTAssertGreaterThan(back.bigramScore("thank", "zorblax", 20_001), 0)
        XCTAssertEqual(back.blocked, ["meh"])
        back.clear()
        XCTAssertTrue(store.save(back))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path))
        try? FileManager.default.removeItem(at: dir)
    }

    func testCorruptFileGivesEmptyData() {
        XCTAssertTrue(LearnedData.decode(Data("not json".utf8)).isEmpty)
        XCTAssertTrue(LearnedData.decode(Data("{\"v\":99}".utf8)).isEmpty)
    }

    func testCountsFade() {
        let data = LearnedData()
        data.commitWord("zorblax", surface: "zorblax", today: 1000, novel: true)
        XCTAssertEqual(data.words["zorblax"]!.scoreAt(1090), 0.5, accuracy: 0.001)
    }
}
