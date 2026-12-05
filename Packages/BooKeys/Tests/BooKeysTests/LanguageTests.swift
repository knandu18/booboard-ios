// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import BooKeys

/// The Latin-letter languages: their dictionaries, layouts, suggestions and swipe.
final class LanguageTests: XCTestCase {
    static func dict(_ id: String) -> MDict {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return try! MDict(path: url.appendingPathComponent("Dictionaries/\(id).mdict").path)
    }

    func testEveryLanguageHasADictionary() {
        for language in Language.all {
            let d = Self.dict(language.id)
            XCTAssertGreaterThan(d.size, 5_000, language.id)
            XCTAssertEqual(d.language, language.id, language.id)
        }
    }

    func testLayouts() {
        XCTAssertEqual(LetterLayout.azerty.rows[0].joined(), "azertyuiop")
        XCTAssertEqual(LetterLayout.qwertz.rows[0].joined(), "qwertzuiop")
        XCTAssertEqual(LetterLayout.qwertyES.rows[1].last, "ñ")
        XCTAssertNotEqual(LetterLayout.azerty.code, LetterLayout.qwerty.code)
        for layout in [LetterLayout.qwerty, .qwertyES, .azerty, .qwertz] {
            let rows = Layouts.rows(layer: .letters, shift: .off, showsGlobe: false, layout: layout, spaceLabel: "x")
            let frames = Metrics.frames(rows: rows, width: 390)
            for f in frames {
                XCTAssertGreaterThanOrEqual(f.rect.x, 0, "\(layout.id) \(f.key.id)")
                XCTAssertLessThanOrEqual(f.rect.maxX, 390, "\(layout.id) \(f.key.id)")
            }
            XCTAssertEqual(Set(frames.map(\.key.id)).count, frames.count, "\(layout.id): ids are unique")
        }
        XCTAssertEqual(Layouts.id(for: "ñ"), "key-uF1")
    }

    func testSpanishSuggestsTheAccentedWord() {
        let p = Predictor(dict: Self.dict("es"), layout: .qwertyES)
        let words = p.suggest(typed: "manana", previous: nil).suggestions.map(\.text)
        XCTAssertTrue(words.contains("mañana"), "\(words)")
        XCTAssertEqual(p.predictNext(previous: nil).count, 3, "Spanish starts with its most frequent words")
    }

    func testFrenchAndGermanTypos() {
        let fr = Predictor(dict: Self.dict("fr"), layout: .azerty)
        XCTAssertTrue(fr.suggest(typed: "bonjout", previous: nil).suggestions.map(\.text).contains("bonjour"))
        let de = Predictor(dict: Self.dict("de"), layout: .qwertz)
        XCTAssertTrue(de.suggest(typed: "danle", previous: nil).suggestions.map(\.text).contains("danke"))
    }

    func testSpanishSwipeUsesTheÑKey() {
        let keys = SwipeKeys(layout: .qwertyES)
        let n = keys.path(for: "ano")!, ñ = keys.path(for: "año")!
        XCTAssertNotEqual(n, ñ, "año goes through ñ, not n")
        XCTAssertEqual(SwipeKeys(layout: .qwerty).path(for: "año"), SwipeKeys(layout: .qwerty).path(for: "ano"), "without an ñ key it folds to n")
    }

    func testFrenchSwipe() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("booboard-swipe-fr-\(ProcessInfo.processInfo.processIdentifier).bin")
        try? FileManager.default.removeItem(at: url)
        let dict = Self.dict("fr")
        let decoder = SwipeDecoder.open(dict: dict, dictBytes: 1, cacheURL: url, layout: .azerty)!
        let p = Predictor(dict: dict, layout: .azerty)
        for word in ["bonjour", "merci", "maison"] {
            let best = p.rankSwipe(decoder.decode(SwipeTests.path(word, layout: .azerty), width: 390), previous: nil).first
            XCTAssertEqual(best, word, word)
        }
        // The English paths do not fit the French layout: a cache made for another layout is rebuilt.
        let english = SwipeDecoder.open(dict: dict, dictBytes: 1, cacheURL: url, layout: .qwerty)
        XCTAssertNotNil(english)
        try? FileManager.default.removeItem(at: url)
    }
}
