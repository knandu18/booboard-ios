// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import BooKeys

/// The emoji data (Emoji/ in the repo), its versions, skin tones, search and the recent list.
final class EmojiTests: XCTestCase {
    static var folder: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return url.appendingPathComponent("Emoji")
    }

    static let catalog: EmojiCatalog = {
        let text = try! String(contentsOf: folder.appendingPathComponent("emoji_items.tsv"), encoding: .utf8)
        return EmojiCatalog.parse(text)!
    }()

    static func keywords(_ language: String) -> EmojiKeywords {
        let text = try! String(contentsOf: folder.appendingPathComponent("emoji_keywords_\(language).txt"), encoding: .utf8)
        return EmojiKeywords.parse(text, language: language)
    }

    private func index(of emoji: String) -> Int {
        Self.catalog.items.firstIndex { $0.text == emoji }!
    }

    func testCatalogHasEveryCategory() {
        XCTAssertEqual(Self.catalog.unicodeVersion, "18.0")
        XCTAssertGreaterThan(Self.catalog.items.count, 2_000)
        for category in EmojiCategory.allCases where category != .recent {
            XCTAssertGreaterThan(Self.catalog.items(in: category, maxVersion: 999).count, 50, category.rawValue)
        }
        XCTAssertEqual(Self.catalog.items(in: .recent, maxVersion: 999).count, 0)
        XCTAssertEqual(Self.catalog.items[0].text, "😀")
        XCTAssertEqual(Self.catalog.items[0].name, "grinning face")
        XCTAssertEqual(EmojiCategory.with(group: 8), .flags)
        XCTAssertEqual(EmojiCategory.allCases.count, 10)
    }

    func testParseSkipsBrokenLines() {
        let text = "#emoji 1.0\nnot a row\n😀\t10\t0\tgrin\t\n👋\t6\t1\twave\t👋🏻 👋🏼 👋🏽 👋🏾 👋🏿\nx\tbad\t0\tname\t\n"
        let c = EmojiCatalog.parse(text)
        XCTAssertEqual(c?.items.map(\.text), ["😀", "👋"])
        XCTAssertEqual(c?.unicodeVersion, "1.0")
        XCTAssertNil(EmojiCatalog.parse("#emoji 1.0\n"))
    }

    func testVersionFilter() {
        // iOS 16.0 draws Emoji 14.0, 16.4 draws 15.0, 17.4 draws 15.1, 18.4 draws 16.0, 26.4 draws 17.0.
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 16, minor: 0), 140)
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 16, minor: 3), 140)
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 16, minor: 4), 150)
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 17, minor: 3), 150)
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 17, minor: 4), 151)
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 18, minor: 0), 151)
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 18, minor: 5), 160)
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 26, minor: 0), 160)
        XCTAssertEqual(EmojiCatalog.maxVersion(iOSMajor: 26, minor: 4), 170)

        let smileys14 = Self.catalog.items(in: .smileys, maxVersion: 140).map(\.text)
        let smileys15 = Self.catalog.items(in: .smileys, maxVersion: 150).map(\.text)
        let smileys16 = Self.catalog.items(in: .smileys, maxVersion: 160).map(\.text)
        XCTAssertTrue(smileys14.contains("🫠"), "melting face is Emoji 14.0")
        XCTAssertFalse(smileys14.contains("🫨"), "shaking face is Emoji 15.0")
        XCTAssertTrue(smileys15.contains("🫨"))
        XCTAssertFalse(smileys15.contains("🫩"), "face with bags under eyes is Emoji 16.0")
        XCTAssertTrue(smileys16.contains("🫩"))
        XCTAssertTrue(smileys14.count < smileys15.count && smileys15.count < smileys16.count)
        for item in Self.catalog.items(in: .objects, maxVersion: 140) { XCTAssertLessThanOrEqual(item.version, 140) }
    }

    func testSkinTones() {
        let wave = Self.catalog.item(for: "👋")!
        XCTAssertTrue(wave.hasTones)
        XCTAssertEqual(wave.tones.count, 5)
        XCTAssertEqual(wave.choices.count, 6)
        XCTAssertEqual(wave.choices.first, "👋")
        XCTAssertEqual(wave.tones[0], "👋🏻")
        XCTAssertEqual(wave.tones[4], "👋🏿")
        XCTAssertEqual(Self.catalog.item(for: "👋🏿")?.text, "👋", "a tone form finds its base emoji")
        let grin = Self.catalog.item(for: "😀")!
        XCTAssertFalse(grin.hasTones)
        XCTAssertEqual(grin.choices, ["😀"])
    }

    func testEnglishSearch() {
        let search = EmojiSearch(catalog: Self.catalog, tables: [Self.keywords("en")])
        let hearts = search.search("heart", maxVersion: 999, limit: 300)
        XCTAssertTrue(hearts.contains(index(of: "❤️")))
        XCTAssertGreaterThan(hearts.count, 40)
        XCTAssertEqual(search.search("pizza", maxVersion: 999).first, index(of: "🍕"), "a short name ranks first")
        XCTAssertEqual(search.search("  PIZZA ", maxVersion: 999).first, index(of: "🍕"), "case and blanks do not matter")
        XCTAssertTrue(search.search("", maxVersion: 999).isEmpty)
        XCTAssertTrue(search.search("qqqzzzxx", maxVersion: 999).isEmpty)
        XCTAssertEqual(search.search("heart", maxVersion: 999, limit: 5).count, 5)
        // A prefix finds words that continue it.
        XCTAssertTrue(search.search("pizz", maxVersion: 999).contains(index(of: "🍕")))
        XCTAssertEqual(search.name(of: index(of: "🍕")), "pizza")
    }

    func testSearchHidesNewEmoji() {
        let search = EmojiSearch(catalog: Self.catalog, tables: [Self.keywords("en")])
        let all = search.search("face", maxVersion: 999, limit: 1_000)
        let old = search.search("face", maxVersion: 140, limit: 1_000)
        XCTAssertGreaterThan(all.count, old.count)
        for i in old { XCTAssertLessThanOrEqual(Self.catalog.items[i].version, 140) }
    }

    func testOtherLanguages() {
        let es = EmojiSearch(catalog: Self.catalog, tables: [Self.keywords("es"), Self.keywords("en")])
        let heart = index(of: "❤️")
        XCTAssertTrue(es.search("corazón", maxVersion: 999, limit: 300).contains(heart))
        XCTAssertTrue(es.search("corazon", maxVersion: 999, limit: 300).contains(heart), "without the accent")
        XCTAssertTrue(es.search("gato", maxVersion: 999).contains(index(of: "🐱")))
        // English is the fallback: "pizza" is not Spanish for anything else.
        XCTAssertTrue(es.search("heart", maxVersion: 999, limit: 300).contains(heart))
        let de = EmojiSearch(catalog: Self.catalog, tables: [Self.keywords("de"), Self.keywords("en")])
        XCTAssertTrue(de.search("herz", maxVersion: 999, limit: 300).contains(heart))
        let ru = EmojiSearch(catalog: Self.catalog, tables: [Self.keywords("ru"), Self.keywords("en")])
        XCTAssertFalse(ru.search("сердце", maxVersion: 999).isEmpty)
        XCTAssertEqual(ru.search("пицца", maxVersion: 999).first, index(of: "🍕"))
        for language in ["fr", "pt", "id", "fil", "uk"] {
            let table = Self.keywords(language)
            XCTAssertGreaterThan(table.keys.count, 3_000, language)
            XCTAssertGreaterThan(table.shortNames.count, 2_000, language)
        }
    }

    func testKeywordLanguageCode() {
        XCTAssertEqual(EmojiKeywords.code(forLanguage: "pt-BR"), "pt")
        XCTAssertEqual(EmojiKeywords.code(forLanguage: "pt-PT"), "pt")
        XCTAssertEqual(EmojiKeywords.code(forLanguage: "en"), "en")
        XCTAssertEqual(EmojiKeywords.code(forLanguage: "fil"), "fil")
    }

    func testKeywordFileIsSorted() {
        let table = Self.keywords("en")
        for (a, b) in zip(table.keys, table.keys.dropFirst()) {
            XCTAssertTrue(a.utf8.lexicographicallyPrecedes(b.utf8), "\(a) before \(b)")
        }
    }

    func testBottomRowHasTheEmojiKey() {
        for layer in [Layer.letters, .numbers, .symbols] {
            for globe in [false, true] {
                let row = Layouts.rows(layer: layer, shift: .off, showsGlobe: globe)[3]
                XCTAssertEqual(row[1].id, "key-emoji", "right after the layer key")
                XCTAssertEqual(row[1].kind, .emoji)
                XCTAssertEqual(row[1].width, 1.25)
                XCTAssertEqual(row.last?.id, "key-enter")
                let frames = Metrics.frames(rows: Layouts.rows(layer: layer, shift: .off, showsGlobe: globe), width: 390)
                let space = frames.first { $0.key.id == "key-space" }!.rect
                XCTAssertGreaterThan(space.width, 120, "the space bar stays wide")
            }
        }
        XCTAssertEqual(Key(id: "key-emoji", kind: .emoji, label: "", width: 1.25).spokenName, "emoji")
        XCTAssertTrue(Key(id: "key-emoji", kind: .emoji, label: "", width: 1.25).isFunction)
    }

    func testEmojiKeyTypesNothing() {
        var state = KeyboardState()
        XCTAssertEqual(state.press(.emoji, before: "hi", at: 0), [])
        XCTAssertEqual(state.layer, .letters)
        let engine = TypingEngine()
        let key = Key(id: "key-emoji", kind: .emoji, label: "", width: 1.25)
        XCTAssertEqual(engine.press(key, before: "hi", now: 0), [])
    }

    func testSearchKeyboardLayout() {
        for layout in [LetterLayout.qwerty, .azerty, .qwertz, .qwertyES] {
            let rows = EmojiSearchLayout.rows(layout: layout)
            XCTAssertEqual(rows.count, 4)
            XCTAssertEqual(rows[0].map(\.label).joined(), layout.rows[0].joined())
            XCTAssertEqual(rows[2].last?.kind, KeyKind.delete)
            XCTAssertEqual(rows[3].map(\.id), ["key-space", "key-enter"])
            for row in rows { for key in row { XCTAssertNotEqual(key.kind, .shift); XCTAssertNotEqual(key.kind, .emoji) } }
            for f in EmojiSearchLayout.frames(rows: rows, width: 390) {
                XCTAssertGreaterThanOrEqual(f.rect.y, EmojiSearchLayout.resultsHeight, f.key.id)
                XCTAssertLessThanOrEqual(f.rect.maxY, Metrics.height, f.key.id)
                XCTAssertGreaterThan(f.rect.height, 30, f.key.id)
            }
        }
    }

    // MARK: Recents

    func testRecentsOrderAndCap() {
        var r = EmojiRecents()
        XCTAssertTrue(r.isEmpty)
        r.use("😀"); r.use("👍"); r.use("😀")
        XCTAssertEqual(r.recent, ["😀", "👍"], "newest first, no copies")
        XCTAssertTrue(r.dirty)
        for i in 0..<50 { r.use("e\(i)") }
        XCTAssertEqual(r.recent.count, EmojiRecents.maxRecent)
        XCTAssertEqual(r.recent.first, "e49")
        XCTAssertEqual(r.recent.last, "e18")
        r.use("")
        XCTAssertEqual(r.recent.count, 32)
    }

    func testTonesAreRememberedPerEmoji() {
        var r = EmojiRecents()
        XCTAssertEqual(r.tone(forBase: "👋"), 0)
        r.setTone(4, forBase: "👋")
        r.setTone(2, forBase: "👍")
        XCTAssertEqual(r.tone(forBase: "👋"), 4)
        XCTAssertEqual(r.tone(forBase: "👍"), 2)
        XCTAssertEqual(r.tone(forBase: "🙏"), 0, "another emoji keeps its own tone")
        r.setTone(0, forBase: "👋")
        XCTAssertEqual(r.tone(forBase: "👋"), 0)
        r.setTone(9, forBase: "👍")
        XCTAssertEqual(r.tone(forBase: "👍"), 5, "clamped")
    }

    func testRecentsRoundTrip() {
        var r = EmojiRecents()
        r.use("😀"); r.use("👋🏽"); r.setTone(3, forBase: "👋")
        let back = EmojiRecents.decode(r.encode())
        XCTAssertEqual(back.recent, ["👋🏽", "😀"])
        XCTAssertEqual(back.tone(forBase: "👋"), 3)
        XCTAssertFalse(back.dirty)
        XCTAssertTrue(EmojiRecents.decode(nil).isEmpty)
        XCTAssertTrue(EmojiRecents.decode(Data("not json".utf8)).isEmpty)
        XCTAssertTrue(EmojiRecents.decode(Data(#"{"v":2,"recent":["x"],"tones":{}}"#.utf8)).isEmpty)
    }

    func testRecentsFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("booboard-emoji-\(ProcessInfo.processInfo.processIdentifier)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = EmojiRecentsStore(url: dir.appendingPathComponent("emoji_recent.json"))
        var r = store.load()
        XCTAssertTrue(r.isEmpty)
        r.use("🍕")
        XCTAssertTrue(store.save(&r))
        XCTAssertFalse(r.dirty)
        XCTAssertEqual(store.load().recent, ["🍕"])
    }
}
