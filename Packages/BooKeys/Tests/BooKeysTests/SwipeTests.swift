// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import BooKeys

/// Swipe typing with the real dictionary: the word paths are built once into a temporary file.
final class SwipeTests: XCTestCase {
    static let cacheURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("booboard-swipe-tests-\(ProcessInfo.processInfo.processIdentifier)")
        .appendingPathComponent("swipe_en.bin")

    static let decoder: SwipeDecoder = {
        try? FileManager.default.removeItem(at: cacheURL)
        return SwipeDecoder.open(dict: PredictorTests.dict, dictBytes: 1, cacheURL: cacheURL)!
    }()

    /// A finger path for [word] on a board [width] wide: through each key's centre, with points in between and a
    /// small wobble.
    static func path(_ word: String, width: Double = 390, wobble: Double = 2, layout: LetterLayout = .qwerty) -> [KeyPoint] {
        let frames = Metrics.frames(rows: Layouts.rows(layer: .letters, shift: .off, showsGlobe: false, layout: layout), width: width)
        let centres = word.map { ch -> KeyPoint in
            let r = frames.first { $0.key.id == Layouts.id(for: String(ch)) }!.rect
            return KeyPoint(x: r.midX, y: r.midY)
        }
        var out: [KeyPoint] = [centres[0]]
        var step = 0.0
        for (a, b) in zip(centres, centres.dropFirst()) {
            for i in 1...10 {
                let t = Double(i) / 10
                step += 1
                out.append(KeyPoint(x: a.x + (b.x - a.x) * t + wobble * sin(step), y: a.y + (b.y - a.y) * t + wobble * cos(step * 0.7)))
            }
        }
        return out
    }

    private func best(_ word: String, width: Double = 390, previous: String? = nil) -> String? {
        let p = Predictor(dict: PredictorTests.dict)
        return p.rankSwipe(Self.decoder.decode(Self.path(word, width: width), width: width), previous: previous).first
    }

    func testCommonWords() {
        XCTAssertGreaterThan(Self.decoder.templateCount, 50_000)
        for word in ["hello", "the", "keyboard", "thanks", "private", "you", "today", "where"] {
            XCTAssertEqual(best(word), word, word)
        }
    }

    func testPreviewFindsTheWordSoFar() {
        // The quick preview finds the word too, and returns just one.
        XCTAssertEqual(Self.decoder.decode(Self.path("keyboard"), width: 390, preview: true).first?.word, "keyboard")
        XCTAssertEqual(Self.decoder.decode(Self.path("hello"), width: 390, preview: true).count, 1)
    }

    func testOtherPhoneWidths() {
        XCTAssertEqual(best("hello", width: 375), "hello")
        XCTAssertEqual(best("keyboard", width: 440), "keyboard")
    }

    func testATapIsNotASwipe() {
        let frames = Metrics.frames(rows: Layouts.rows(layer: .letters, shift: .off, showsGlobe: false), width: 390)
        let h = frames.first { $0.key.id == "key-h" }!.rect
        let wobble = [KeyPoint(x: h.midX, y: h.midY), KeyPoint(x: h.midX + 3, y: h.midY + 2)]
        XCTAssertTrue(Self.decoder.decode(wobble, width: 390).isEmpty)
    }

    func testCacheIsReused() {
        _ = Self.decoder
        let started = Date()
        let again = SwipeDecoder.open(dict: PredictorTests.dict, dictBytes: 1, cacheURL: Self.cacheURL)
        XCTAssertNotNil(again)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0, "the file should be opened, not rebuilt")
    }

    func testLearnedWordsCanBeSwiped() {
        let decoder = SwipeDecoder.open(dict: PredictorTests.dict, dictBytes: 1, cacheURL: Self.cacheURL)!
        decoder.setLearnedWords([(word: "zorblax", logProb: -6)])
        let p = Predictor(dict: PredictorTests.dict)
        XCTAssertEqual(p.rankSwipe(decoder.decode(Self.path("zorblax"), width: 390), previous: nil).first, "zorblax")
    }

    func testEngineSwipe() {
        let engine = TypingEngine(predictor: Predictor(dict: PredictorTests.dict))
        engine.swipeDecoder = Self.decoder
        var text = ""
        func apply(_ edits: [TextEdit]) {
            for e in edits {
                switch e {
                case .insert(let s): text += s
                case .deleteBackward: if !text.isEmpty { text.removeLast() }
                case .nextKeyboard: break
                }
            }
            engine.textChanged(before: text)
        }
        apply(engine.swipe(Self.path("hello"), width: 390, before: text))
        XCTAssertEqual(text, "Hello ", "capital at the start, a space after")
        apply(engine.swipe(Self.path("there"), width: 390, before: text))
        XCTAssertEqual(text, "Hello there ")
        XCTAssertEqual(engine.bar[1]?.text, "there", "the swiped word sits in the middle of the bar")
        // Delete removes the whole swiped word.
        apply(engine.press(Key(id: "key-delete", kind: .delete, label: "", width: 1.5), before: text, now: 1))
        XCTAssertEqual(text, "Hello ")
        // A comma goes before the automatic space.
        apply(engine.swipe(Self.path("today"), width: 390, before: text))
        apply(engine.press(Key(id: "x", kind: .character(","), label: ",", width: 1), before: text, now: 2))
        XCTAssertEqual(text, "Hello today,")
    }
}
