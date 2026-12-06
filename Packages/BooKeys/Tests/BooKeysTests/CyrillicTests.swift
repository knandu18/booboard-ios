// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import BooKeys

/// Russian and Ukrainian: 11-key rows, the Cyrillic text rules, the two dictionaries and swipe.
final class CyrillicTests: XCTestCase {
    private static let widths: [Double] = [320, 375, 390, 430]
    private static let latin: [LetterLayout] = [.qwerty, .qwertyES, .azerty, .qwertz]
    private static let cyrillic: [LetterLayout] = [.jcukenRU, .jcukenUK]

    private static func letterRows(_ layout: LetterLayout, shift: Shift = .off) -> [[Key]] {
        Layouts.rows(layer: .letters, shift: shift, showsGlobe: false, layout: layout, spaceLabel: "x")
    }

    /// The labels of the letter keys of a row (without shift and delete).
    private static func letterLabels(_ row: [Key]) -> String {
        var out = ""
        for key in row {
            if case .character = key.kind { out += key.label }
        }
        return out
    }

    // MARK: - Layouts

    func testRussianAndUkrainianLayouts() {
        XCTAssertEqual(LetterLayout.jcukenRU.rows.map { $0.joined() }, ["йцукенгшщзх", "фывапролджэ", "ячсмитьбю"])
        XCTAssertEqual(LetterLayout.jcukenUK.rows.map { $0.joined() }, ["йцукенгшщзх", "фівапролджє", "ячсмитьбю"])
        XCTAssertEqual(LetterLayout.jcukenRU.accents["е"], ["ё"])
        XCTAssertEqual(LetterLayout.jcukenRU.accents["ь"], ["ъ"])
        XCTAssertEqual(LetterLayout.jcukenUK.accents["г"], ["ґ"])
        XCTAssertEqual(LetterLayout.jcukenUK.accents["і"], ["ї"])
        XCTAssertEqual(LetterLayout.jcukenUK.accents["ь"], ["\u{02BC}"])
        for layout in Self.cyrillic {
            let letters = layout.rows.flatMap { $0 }
            XCTAssertEqual(Set(letters).count, letters.count, "\(layout.id): every letter once")
            XCTAssertEqual(layout.columns, 11, layout.id)
            // A held key's accents are not keys of their own, and never repeat.
            for (key, extra) in layout.accents {
                XCTAssertTrue(letters.contains(key), "\(layout.id): \(key) is a key")
                XCTAssertTrue(extra.allSatisfy { !letters.contains($0) }, "\(layout.id): \(key) accents")
            }
        }
        XCTAssertNotEqual(LetterLayout.jcukenRU.code, LetterLayout.jcukenUK.code)
        XCTAssertNotEqual(LetterLayout.jcukenRU.code, LetterLayout.qwerty.code)
        XCTAssertEqual(Language.with(id: "ru")?.name, "Русский")
        XCTAssertEqual(Language.with(id: "uk")?.name, "Українська")
        XCTAssertEqual(Language.all.suffix(2).map(\.id), ["ru", "uk"], "after the eight Latin languages")
    }

    func testKeyIdsAndShiftLabels() {
        XCTAssertEqual(Layouts.id(for: "й"), "key-u439")
        XCTAssertEqual(Layouts.id(for: "\u{02BC}"), "key-u2BC")
        let lower = Self.letterRows(.jcukenRU)
        let upper = Self.letterRows(.jcukenRU, shift: .on)
        XCTAssertEqual(lower[0].map(\.label).joined(), "йцукенгшщзх")
        XCTAssertEqual(upper[0].map(\.label).joined(), "ЙЦУКЕНГШЩЗХ")
        XCTAssertEqual(Self.letterLabels(upper[2]), "ЯЧСМИТЬБЮ")
        XCTAssertEqual(lower[0].map(\.id), upper[0].map(\.id), "ids do not change with shift")
        // Shift types capitals.
        var state = KeyboardState()
        let first = state.press(.character("ж"), before: nil, at: 0)
        XCTAssertEqual(first, [.insert("Ж")])
        let second = state.press(.character("ж"), before: "Ж", at: 1)
        XCTAssertEqual(second, [.insert("ж")])
        XCTAssertEqual(KeyboardState.startsSentence("Привет. "), true)
    }

    // MARK: - Geometry

    /// The frames function of the 10-column keyboard before the column count came from the layout.
    private static func oldFrames(rows: [[Key]], width: Double) -> [(key: Key, rect: KeyRect)] {
        let room = max(0, width - 2 * Metrics.sidePadding)
        let unit = max(0, (room - 9 * Metrics.keyGap) / 10)
        func fixedWidth(_ units: Double) -> Double { units * unit + max(0, units - 1) * Metrics.keyGap }
        var out: [(key: Key, rect: KeyRect)] = []
        for (rowIndex, row) in rows.enumerated() {
            let gaps = Double(max(0, row.count - 1)) * Metrics.keyGap
            let fixed = row.filter { $0.width > 0 }.reduce(0.0) { $0 + fixedWidth($1.width) }
            let flexCount = Double(row.filter { $0.width <= 0 }.count)
            let flex = flexCount > 0 ? max(0, (room - fixed - gaps) / flexCount) : 0
            let total = fixed + flex * flexCount + gaps
            var x = Metrics.sidePadding + max(0, (room - total) / 2)
            let y = Metrics.topPadding + Double(rowIndex) * (Metrics.keyHeight + Metrics.rowGap)
            for key in row {
                let w = key.width > 0 ? fixedWidth(key.width) : flex
                out.append((key, KeyRect(x: x, y: y, width: w, height: Metrics.keyHeight)))
                x += w + Metrics.keyGap
            }
        }
        return out
    }

    func testLatinFramesAreExactlyAsBefore() {
        for layout in Self.latin {
            XCTAssertEqual(layout.columns, 10, layout.id)
            for layer in [Layer.letters, .numbers, .symbols] {
                for globe in [false, true] {
                    let rows = Layouts.rows(layer: layer, shift: .off, showsGlobe: globe, layout: layout)
                    XCTAssertEqual(Metrics.columns(rows: rows), 10, "\(layout.id) \(layer)")
                    for width in Self.widths {
                        let now = Metrics.frames(rows: rows, width: width)
                        let before = Self.oldFrames(rows: rows, width: width)
                        XCTAssertEqual(now.count, before.count)
                        for (a, b) in zip(now, before) {
                            XCTAssertEqual(a.key, b.key)
                            XCTAssertEqual(a.rect, b.rect, "\(layout.id) \(layer) \(a.key.id) at \(width)")
                        }
                    }
                }
            }
        }
        XCTAssertEqual(SwipeKeys.unitWidth(390), 33, accuracy: 1e-12)
        XCTAssertEqual(SwipeKeys(layout: .qwerty).keyWidth, 33, accuracy: 1e-12)
    }

    func testQwertyFramesPinned() {
        let rows = Layouts.rows(layer: .letters, shift: .off, showsGlobe: false)
        func rect(_ id: String, _ width: Double) -> KeyRect {
            Metrics.frames(rows: rows, width: width).first { $0.key.id == id }!.rect
        }
        // 390 points: unit 33, gap 6.
        XCTAssertEqual(rect("key-q", 390), KeyRect(x: 3, y: 8, width: 33, height: 46.75))
        XCTAssertEqual(rect("key-w", 390).x, 42, accuracy: 1e-9)
        XCTAssertEqual(rect("key-p", 390).maxX, 387, accuracy: 1e-9)
        XCTAssertEqual(rect("key-a", 390).x, 22.5, accuracy: 1e-9)
        XCTAssertEqual(rect("key-shift", 390).width, 52.5, accuracy: 1e-9)
        XCTAssertEqual(rect("key-z", 390).x, 61.5, accuracy: 1e-9)
        // 375 points: unit 31.5.
        XCTAssertEqual(rect("key-q", 375), KeyRect(x: 3, y: 8, width: 31.5, height: 46.75))
        XCTAssertEqual(rect("key-w", 375).x, 40.5, accuracy: 1e-9)
        XCTAssertEqual(rect("key-a", 375).x, 21.75, accuracy: 1e-9)
        XCTAssertEqual(rect("key-p", 375).maxX, 372, accuracy: 1e-9)
    }

    func testElevenKeyRowsFillTheBoard() {
        for layout in Self.cyrillic {
            for width in Self.widths {
                let rows = Self.letterRows(layout)
                XCTAssertEqual(Metrics.columns(rows: rows), 11, "\(layout.id)")
                let frames = Metrics.frames(rows: rows, width: width)
                let unit = Metrics.unitWidth(width: width, columns: 11)
                XCTAssertEqual(unit, (width - 6 - 60) / 11, accuracy: 1e-9)
                for placed in frames {
                    switch placed.key.kind {
                    case .character, .shift, .delete:
                        XCTAssertEqual(placed.rect.width, unit, accuracy: 1e-9, "\(layout.id) \(placed.key.id) at \(width)")
                    default:
                        break
                    }
                }
                // The first two rows and the third (with shift and delete) run from edge to edge.
                for row in 0..<3 {
                    let cells = frames.filter { abs($0.rect.y - (Metrics.topPadding + Double(row) * (Metrics.keyHeight + Metrics.rowGap))) < 0.001 }
                    XCTAssertEqual(cells.count, rows[row].count)
                    let left = cells.map { $0.rect.x }.min() ?? -1
                    let right = cells.map { $0.rect.maxX }.max() ?? -1
                    XCTAssertEqual(left, 3, accuracy: 1e-9, "\(layout.id) row \(row) at \(width)")
                    XCTAssertEqual(right, width - 3, accuracy: 1e-9, "\(layout.id) row \(row) at \(width)")
                }
                XCTAssertEqual(Metrics.columns(rows: rows), layout.columns)
            }
        }
    }

    func testEveryLayoutFitsAndNothingOverlaps() {
        for layout in Self.latin + Self.cyrillic {
            for layer in [Layer.letters, .numbers, .symbols] {
                for width in Self.widths {
                    let rows = Layouts.rows(layer: layer, shift: .on, showsGlobe: true, layout: layout, spaceLabel: "x")
                    let frames = Metrics.frames(rows: rows, width: width)
                    let name = "\(layout.id) \(layer) at \(width)"
                    XCTAssertEqual(Set(frames.map(\.key.id)).count, frames.count, "\(name): ids are unique")
                    for f in frames {
                        XCTAssertGreaterThan(f.rect.width, 10, "\(name) \(f.key.id)")
                        XCTAssertGreaterThanOrEqual(f.rect.x, 0, "\(name) \(f.key.id)")
                        XCTAssertLessThanOrEqual(f.rect.maxX, width + 1e-9, "\(name) \(f.key.id)")
                        XCTAssertLessThanOrEqual(f.rect.maxY, Metrics.height, "\(name) \(f.key.id)")
                    }
                    for (i, a) in frames.enumerated() {
                        for b in frames[(i + 1)...] {
                            let across = a.rect.x < b.rect.maxX - 0.001 && b.rect.x < a.rect.maxX - 0.001
                            let down = a.rect.y < b.rect.maxY - 0.001 && b.rect.y < a.rect.maxY - 0.001
                            XCTAssertFalse(across && down, "\(name): \(a.key.id) overlaps \(b.key.id)")
                        }
                    }
                }
            }
        }
    }

    func testLetterSizeShrinksOnlyForElevenKeys() {
        for width in Self.widths { XCTAssertEqual(Metrics.letterFontSize(width: width, columns: 10), 23, "\(width)") }
        XCTAssertEqual(Metrics.letterFontSize(width: 390, columns: 11), 29.4545454 * 0.72, accuracy: 0.001)
        XCTAssertEqual(Metrics.letterFontSize(width: 430, columns: 11), 23, "wide phones keep the full size")
        XCTAssertLessThan(Metrics.letterFontSize(width: 320, columns: 11), Metrics.letterFontSize(width: 375, columns: 11))
        XCTAssertGreaterThan(Metrics.letterFontSize(width: 320, columns: 11), 14)
    }

    func testSwipeMapsBoardsOntoTheReference() {
        // On every width a key's centre lands on the same key's centre of the 390-point board.
        for layout in Self.cyrillic {
            let reference = Metrics.frames(rows: Self.letterRows(layout), width: SwipeKeys.referenceWidth)
            for width in [320.0, 375, 430] {
                for placed in Metrics.frames(rows: Self.letterRows(layout), width: width) {
                    guard case .character = placed.key.kind else { continue }
                    guard let ref = reference.first(where: { $0.key.id == placed.key.id }) else { continue }
                    let mapped = SwipeKeys.toReference(KeyPoint(x: placed.rect.midX, y: placed.rect.midY), width: width, columns: 11)
                    XCTAssertEqual(mapped.x, ref.rect.midX, accuracy: 1e-6, "\(layout.id) \(placed.key.id) at \(width)")
                    XCTAssertEqual(mapped.y, ref.rect.midY, accuracy: 1e-6)
                }
            }
            XCTAssertEqual(SwipeKeys(layout: layout).columns, 11)
            XCTAssertEqual(SwipeKeys(layout: layout).keyWidth, Metrics.unitWidth(width: 390, columns: 11), accuracy: 1e-12)
        }
    }

    // MARK: - Text rules

    func testCyrillicFolding() {
        XCTAssertEqual(TextFold.key("Привет"), "привет")
        XCTAssertEqual(TextFold.key("ЙОД"), "йод", "й is a letter of its own, not и with a mark")
        XCTAssertEqual(TextFold.key("Ёлка"), "ёлка", "the dictionary keeps ё, as the Android app's does")
        XCTAssertEqual(TextFold.key("и\u{0306}од"), "йод", "typed as и and a combining breve")
        XCTAssertEqual(TextFold.key("а\u{0301}"), "а", "a stress mark is dropped")
        XCTAssertEqual(TextFold.key("м’ята"), "м'ята")
        XCTAssertEqual(TextFold.key("м\u{02BC}ята"), "м'ята")
        XCTAssertEqual(TextFold.key("Ґанок"), "ґанок")
        // Latin folding is unchanged.
        XCTAssertEqual(TextFold.key("Café"), "cafe")
        XCTAssertEqual(TextFold.key("straße"), "strasse")
        XCTAssertEqual(TextFold.key("Привет café"), "привет cafe")
    }

    func testCyrillicCase() {
        XCTAssertEqual(TextFold.casePattern("привет"), .lower)
        XCTAssertEqual(TextFold.casePattern("Привет"), .capitalized)
        XCTAssertEqual(TextFold.casePattern("ПРИВЕТ"), .upper)
        XCTAssertEqual(TextFold.casePattern("пРивет"), .mixed)
        XCTAssertEqual(TextFold.applyCase(of: "Ппривет", to: "привет"), "Привет")
        XCTAssertEqual(TextFold.applyCase(of: "ППРИВЕТ", to: "привет"), "ПРИВЕТ")
        XCTAssertEqual(TextFold.applyCase(of: "ґанок", to: "ґанок"), "ґанок")
        XCTAssertEqual(TextFold.applyCase(of: "Ґ", to: "ґанок"), "Ґанок")
        XCTAssertEqual(TextContext.currentWord("мама м\u{02BC}ята"), "м\u{02BC}ята", "the apostrophe letter belongs to the word")
        XCTAssertEqual(TextContext.currentWord("мама сім'я"), "сім'я")
    }

    func testCyrillicWordsMayBeLearned() {
        XCTAssertTrue(LearnFilter.isLearnable("пирожок"))
        XCTAssertTrue(LearnFilter.isLearnable("Київ"))
        XCTAssertTrue(LearnFilter.isLearnable("м\u{02BC}ята"))
        XCTAssertFalse(LearnFilter.isLearnable("привет123"))
        XCTAssertFalse(LearnFilter.isLearnable("ыыыыы"))
        XCTAssertFalse(LearnFilter.isLearnable("п"))
    }

    // MARK: - Dictionaries

    func testRussianDictionary() {
        let d = LanguageTests.dict("ru")
        XCTAssertEqual(d.language, "ru")
        XCTAssertGreaterThan(d.size, 70_000)
        for word in ["привет", "спасибо", "хорошо", "всё", "объект", "ещё"] {
            XCTAssertGreaterThanOrEqual(d.idOf(word), 0, word)
            XCTAssertEqual(d.wordOf(d.idOf(word.uppercased())), word, "case does not matter: \(word)")
        }
        XCTAssertEqual(d.idOf("привёт"), -1)
        XCTAssertEqual(d.corrections["чтоли"], "что ли")
    }

    func testUkrainianDictionary() {
        let d = LanguageTests.dict("uk")
        XCTAssertEqual(d.language, "uk")
        XCTAssertGreaterThan(d.size, 80_000)
        for word in ["привіт", "дякую", "їжак", "ґанок", "добрий", "день"] {
            XCTAssertGreaterThanOrEqual(d.idOf(word), 0, word)
        }
        // м'ята-style words: the apostrophe key, the typographic one and U+02BC all find the same word.
        let family = d.idOf("сім'я")
        XCTAssertGreaterThanOrEqual(family, 0)
        XCTAssertEqual(d.idOf("сім\u{02BC}я"), family)
        XCTAssertEqual(d.idOf("сім’я"), family)
        XCTAssertEqual(d.wordOf(family), "сім'я")
    }

    func testRussianTyposAreCorrected() {
        let p = Predictor(dict: LanguageTests.dict("ru"), layout: .jcukenRU)
        let doubled = p.suggest(typed: "ппривет", previous: nil)
        XCTAssertEqual(doubled.autoCorrection?.text, "привет")
        XCTAssertEqual(p.suggest(typed: "спасиббо", previous: nil).autoCorrection?.text, "спасибо")
        // A neighbouring key: к is next to е.
        let neighbour = p.suggest(typed: "привкт", previous: nil).suggestions.map(\.text)
        XCTAssertTrue(neighbour.contains("привет"), "\(neighbour)")
        // Capitals follow what was typed.
        XCTAssertEqual(p.suggest(typed: "Ппривет", previous: nil, startOfSentence: true).autoCorrection?.text, "Привет")
        // Completions.
        let completions = p.suggest(typed: "пожалуйс", previous: nil).suggestions.map(\.text)
        XCTAssertTrue(completions.contains("пожалуйста"), "\(completions)")
        // Known words are left alone, also with ё.
        for word in ["привет", "хорошо", "всё", "Москва"] {
            XCTAssertNil(p.suggest(typed: word, previous: nil).autoCorrection, word)
        }
        XCTAssertEqual(p.predictNext(previous: nil).count, 3, "starts with the most frequent words")
    }

    func testUkrainianTyposAreCorrected() {
        let p = Predictor(dict: LanguageTests.dict("uk"), layout: .jcukenUK)
        XCTAssertEqual(p.suggest(typed: "ппривіт", previous: nil).autoCorrection?.text, "привіт")
        // The apostrophe is optional while typing: сімя -> сім'я.
        let family = p.suggest(typed: "сімя", previous: nil).suggestions.map(\.text)
        XCTAssertTrue(family.contains("сім'я"), "\(family)")
        // Typed with the apostrophe letter held on ь, it is a known word.
        XCTAssertNil(p.suggest(typed: "сім\u{02BC}я", previous: nil).autoCorrection)
        for word in ["привіт", "їжак", "ґанок", "Україна"] {
            XCTAssertNil(p.suggest(typed: word, previous: nil).autoCorrection, word)
        }
        XCTAssertEqual(p.predictNext(previous: nil).count, 3)
    }

    func testTypingThroughTheEngine() {
        let engine = TypingEngine(predictor: Predictor(dict: LanguageTests.dict("ru"), layout: .jcukenRU))
        var text = ""
        var clock = 100.0
        func press(_ kind: KeyKind) {
            for edit in engine.press(Key(id: "x", kind: kind, label: "", width: 1), before: text, now: clock) {
                switch edit {
                case .insert(let s): text += s
                case .deleteBackward: if !text.isEmpty { text.removeLast() }
                case .nextKeyboard: break
                }
            }
            clock += 1
            engine.textChanged(before: text)
        }
        for ch in "ппривет" { press(.character(String(ch))) }
        XCTAssertEqual(text, "Ппривет", "a capital at the start of the text")
        press(.space)
        XCTAssertEqual(text, "Привет ")
        press(.delete)
        XCTAssertEqual(text, "Ппривет", "delete undoes the correction")
        // A sentence: capital after a full stop.
        text = ""
        engine.textChanged(before: text)
        for ch in "хорошо" { press(.character(String(ch))) }
        press(.character("."))
        press(.space)
        XCTAssertEqual(text, "Хорошо. ")
        XCTAssertEqual(engine.state.shift, .on)
        press(.character("д"))
        XCTAssertEqual(text, "Хорошо. Д")
    }

    // MARK: - Swipe

    func testRussianAndUkrainianSwipePaths() {
        let ru = SwipeKeys(layout: .jcukenRU), uk = SwipeKeys(layout: .jcukenUK)
        XCTAssertEqual(ru.count, 31)
        XCTAssertEqual(uk.count, 31)
        XCTAssertEqual(ru.path(for: "всё"), ru.path(for: "все"), "ё is on the е key")
        XCTAssertEqual(ru.path(for: "объект"), ru.path(for: "обьект"), "ъ is on the ь key")
        XCTAssertNotNil(ru.path(for: "Привет"))
        XCTAssertNil(ru.path(for: "кіт"), "і is not a Russian letter")
        XCTAssertEqual(uk.path(for: "їжак"), uk.path(for: "іжак"), "ї is on the і key")
        XCTAssertNotEqual(uk.path(for: "іжак"), uk.path(for: "ижак"))
        XCTAssertEqual(uk.path(for: "ґанок"), uk.path(for: "ганок"), "ґ is on the г key")
        XCTAssertEqual(uk.path(for: "сім'я"), uk.path(for: "сімя"), "apostrophes are not keys")
        XCTAssertEqual(uk.path(for: "сім\u{02BC}я"), uk.path(for: "сімя"))
        XCTAssertNotNil(uk.path(for: "дякую"))
    }

    func testRussianSwipeDecodesLongWords() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("booboard-swipe-ru-\(ProcessInfo.processInfo.processIdentifier).bin")
        try? FileManager.default.removeItem(at: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let dict = LanguageTests.dict("ru")
        let decoder = SwipeDecoder.open(dict: dict, dictBytes: 1, cacheURL: url, layout: .jcukenRU)!
        XCTAssertGreaterThan(decoder.templateCount, 50_000)
        let p = Predictor(dict: dict, layout: .jcukenRU)
        for word in ["привет", "спасибо", "хорошо", "сегодня", "человек"] {
            let ranked = p.rankSwipe(decoder.decode(SwipeTests.path(word, layout: .jcukenRU), width: 390), previous: nil)
            XCTAssertTrue(ranked.prefix(3).contains(word), "\(word) -> \(ranked)")
        }
        // Another phone's width.
        let narrow = p.rankSwipe(decoder.decode(SwipeTests.path("привет", width: 375, layout: .jcukenRU), width: 375), previous: nil)
        XCTAssertTrue(narrow.prefix(3).contains("привет"), "\(narrow)")
        let preview = decoder.decode(SwipeTests.path("привет", width: 375, layout: .jcukenRU), width: 375, preview: true)
        XCTAssertLessThanOrEqual(preview.count, 1)
    }

    func testUkrainianSwipeDecodesWords() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("booboard-swipe-uk-\(ProcessInfo.processInfo.processIdentifier).bin")
        try? FileManager.default.removeItem(at: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let dict = LanguageTests.dict("uk")
        let decoder = SwipeDecoder.open(dict: dict, dictBytes: 1, cacheURL: url, layout: .jcukenUK)!
        let p = Predictor(dict: dict, layout: .jcukenUK)
        for word in ["привіт", "добрий", "дякую", "гарно"] {
            let ranked = p.rankSwipe(decoder.decode(SwipeTests.path(word, layout: .jcukenUK), width: 390), previous: nil)
            XCTAssertTrue(ranked.prefix(3).contains(word), "\(word) -> \(ranked)")
        }
    }
}
