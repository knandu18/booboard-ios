// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest

/// Runs on the simulator in CI after the first test: opens BooBoard's emoji panel (categories, recent, skin tones,
/// search) and its own clipboard (copy the selected text, paste, pin, delete) and saves screenshots 30-39 to
/// ~/booboard-shots on the Mac running the simulator.
final class ScreenshotsEmoji: XCTestCase {
    private let app = XCUIApplication()
    private var els: XCUIElementQuery { app.descendants(matching: .any) }

    override func setUp() {
        continueAfterFailure = true
    }

    func testEmojiAndClipboard() throws {
        app.launch()
        let field = app.textFields["tryField"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "the app's text field did not show")
        field.tap()
        sleep(3)
        guard showBooBoard() else {
            XCTFail("BooBoard's keyboard did not show")
            return
        }
        backToEnglish()
        sleep(1)

        // The emoji key sits right after 123 and before the space bar.
        let emojiKey = waitFor("key-emoji")
        note("keys: 123 maxX \(els["key-123"].frame.maxX), emoji minX \(emojiKey.frame.minX), space minX \(els["key-space"].frame.minX)")
        XCTAssertLessThan(els["key-123"].frame.maxX, emojiKey.frame.minX)
        XCTAssertLessThan(emojiKey.frame.maxX, els["key-space"].frame.minX)
        shot("30-emoji-key")

        // The panel: search pill, sections, tabs.
        emojiKey.tap()
        _ = waitFor("emoji-search")
        _ = waitFor("emoji-😀")
        sleep(1)
        shot("30-emoji-panel")
        for slug in ["recent", "smileys", "people", "animals", "food", "travel", "activities", "objects", "symbols", "flags", "clipboard"] {
            XCTAssertTrue(els["tab-\(slug)"].exists, "tab \(slug)")
        }
        XCTAssertTrue(els["emoji-abc"].exists)
        XCTAssertTrue(els["emoji-delete"].exists)
        XCTAssertFalse(els["key-h"].exists, "the letter keys are hidden while the panel is open")

        // A category tab jumps to its section.
        tap("tab-animals")
        sleep(1)
        _ = waitFor("emoji-🐶")
        note("title after the animals tab: \(els["emoji-title"].label)")
        XCTAssertEqual(els["emoji-title"].label, "Animals & Nature")
        shot("31-emoji-animals")

        // Tap an emoji: it goes into the text field.
        tap("tab-smileys")
        sleep(1)
        tap("emoji-😀")
        sleep(1)
        var text = field.value as? String ?? ""
        note("after tapping 😀: [\(text)]")
        XCTAssertTrue(text.contains("😀"), "the emoji reached the text field")

        // Hold a hand: the six skin tones show; pick the middle one.
        tap("tab-people")
        sleep(1)
        let wave = waitFor("emoji-👋")
        shot("32-emoji-people")
        if wave.exists { wave.press(forDuration: 1.2) }
        if els["tone-5"].waitForExistence(timeout: 5) {
            sleep(1)
            shot("32-emoji-tones")
            note("tone popup: " + (0...5).map { els["tone-\($0)"].exists ? "tone-\($0)" : "-" }.joined(separator: " "))
            els["tone-3"].tap()
            sleep(1)
            text = field.value as? String ?? ""
            note("after the tone: [\(text)]")
            XCTAssertTrue(text.contains("👋🏽"), "the medium skin tone was typed")
        } else {
            shot("32-emoji-tones")
            XCTFail("the tone popup did not open")
        }

        // Recent: what was used comes first.
        tap("tab-recent")
        sleep(1)
        XCTAssertTrue(els["recent-😀"].waitForExistence(timeout: 5), "recent shows 😀")
        XCTAssertTrue(els["recent-👋🏽"].exists, "recent shows the toned hand")
        shot("33-emoji-recent")

        // Search by word: letters go into the search, not into the app.
        let before = field.value as? String ?? ""
        tap("emoji-search")
        for c in "heart" { tap("search-key-\(c)") }
        sleep(1)
        note("search query: [\(els["emoji-query"].label)]")
        XCTAssertEqual(els["emoji-query"].label, "heart")
        XCTAssertEqual(field.value as? String ?? "", before, "searching typed nothing into the app")
        XCTAssertFalse(els["emoji-no-results"].exists, "heart found something")
        shot("34-emoji-search-heart")
        let heartFace = waitFor("emoji-🥰")
        heartFace.tap()
        sleep(1)
        text = field.value as? String ?? ""
        note("after tapping a search result: [\(text)]")
        XCTAssertTrue(text.contains("🥰"), "the search result was typed")
        tap("emoji-search-close")
        XCTAssertTrue(els["emoji-search"].waitForExistence(timeout: 5), "back to the grid")

        // Back to the letters, then clear the field and type a word to use with the clipboard.
        tap("emoji-abc")
        XCTAssertTrue(els["key-h"].waitForExistence(timeout: 5), "the letters are back")
        for _ in 0..<8 {
            if (field.value as? String ?? "") == "Try it here" || (field.value as? String ?? "").isEmpty { break }
            els["key-delete"].tap()
        }
        note("field after clearing: [\(field.value as? String ?? "")]")
        for c in "hello" { tap("key-\(c)") }
        text = field.value as? String ?? ""
        note("typed: [\(text)]")
        XCTAssertEqual(text, "Hello")

        // The clipboard tab, empty.
        tap("key-emoji")
        _ = waitFor("emoji-search")
        tap("tab-clipboard")
        _ = waitFor("clip-copy")
        clearClipboard()
        XCTAssertTrue(els["clip-empty"].waitForExistence(timeout: 5), "the clipboard starts empty")
        sleep(1)
        shot("35-clipboard-empty")

        // Copy with nothing selected: a hint, nothing saved.
        tap("clip-copy")
        sleep(1)
        note("hint: [\(els["clip-message"].exists ? els["clip-message"].label : "none")]")
        XCTAssertTrue(els["clip-message"].exists, "a hint shows when nothing is selected")
        XCTAssertTrue(els["clip-message"].label.contains("Select some text first"))
        XCTAssertFalse(els["clip-item-0"].exists)

        // Select the word in the app, then Copy.
        let saved = copySelection(field, expecting: "clip-item-0")
        XCTAssertTrue(saved, "the selected text was saved")
        note("first item: [\(els["clip-item-0"].label)]")
        XCTAssertEqual(els["clip-item-0"].label, "Hello")
        sleep(1)
        shot("36-clipboard-copied")

        // Move the cursor to the end (this also ends the selection), then paste by tapping the item.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        sleep(1)
        tap("clip-item-0")
        sleep(1)
        text = field.value as? String ?? ""
        note("after pasting: [\(text)]")
        XCTAssertEqual(text, "HelloHello")
        shot("37-clipboard-pasted")

        // A second item (the whole new word), then pin the first one: pinned items go on top.
        XCTAssertTrue(copySelection(field, expecting: "clip-item-1"), "the second text was saved")
        note("items: [\(els["clip-item-0"].label)] [\(els["clip-item-1"].label)]")
        XCTAssertEqual(els["clip-item-0"].label, "HelloHello", "newest first")
        tap("clip-more-1")
        _ = waitFor("clip-pin")
        shot("38-clipboard-actions")
        tap("clip-pin")
        sleep(1)
        note("after pinning: [\(els["clip-item-0"].label)] [\(els["clip-item-1"].label)]")
        XCTAssertEqual(els["clip-item-0"].label, "Hello", "the pinned item moved to the top")
        shot("38-clipboard-pinned")

        // Clear unpinned asks twice and keeps the pinned item.
        tap("clip-clear")
        sleep(1)
        note("clear button: [\(els["clip-clear"].label)]")
        XCTAssertTrue(els["clip-item-1"].exists, "one tap does not clear")
        shot("39-clipboard-clear-confirm")
        tap("clip-clear")
        sleep(1)
        XCTAssertFalse(els["clip-item-1"].exists, "the unpinned item went")
        XCTAssertEqual(els["clip-item-0"].label, "Hello", "the pinned item stayed")

        // Delete the pinned item too: the clipboard ends empty.
        tap("clip-more-0")
        _ = waitFor("clip-delete")
        tap("clip-delete")
        XCTAssertTrue(els["clip-empty"].waitForExistence(timeout: 5), "the clipboard is empty again")

        // Back to the letters: panel closed, English.
        tap("emoji-abc")
        XCTAssertTrue(els["key-h"].waitForExistence(timeout: 5), "the letters are back")
        XCTAssertFalse(els["emoji-search"].exists, "the panel is closed")
        XCTAssertTrue(els["key-emoji"].exists)
        sleep(1)
        shot("39-end-letters")
        note("ended with the letters showing, English, panel closed, clipboard empty")
    }

    // MARK: - Helpers

    @discardableResult
    private func waitFor(_ id: String, timeout: TimeInterval = 8) -> XCUIElement {
        let element = els[id]
        if !element.waitForExistence(timeout: timeout) { XCTFail("no element \(id)") }
        return element
    }

    private func tap(_ id: String) {
        let element = waitFor(id)
        if element.exists { element.tap() }
        usleep(300_000)
    }

    /// Switches keyboards with the globe until BooBoard's keys show.
    private func showBooBoard() -> Bool {
        var switches = 0
        while !els["key-h"].exists && switches < 4 {
            let next = app.buttons["Next keyboard"]
            guard next.exists else { break }
            next.tap()
            switches += 1
            sleep(2)
        }
        note("keyboard switches: \(switches), BooBoard found: \(els["key-h"].exists)")
        return els["key-h"].exists
    }

    /// Holds the space bar and picks English, whatever language the keyboard was left in.
    private func backToEnglish() {
        els["key-space"].press(forDuration: 1.0)
        if els["lang-en"].waitForExistence(timeout: 5) { els["lang-en"].tap() }
    }

    /// Double-tap the word at the start of the field to select it.
    private func selectWordInField(_ field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).doubleTap()
        sleep(1)
    }

    /// Selects the word in the field and taps Copy; tries Select All from the menu if the first way did not reach the
    /// keyboard. True when [id] (the new item) shows.
    private func copySelection(_ field: XCUIElement, expecting id: String) -> Bool {
        selectWordInField(field)
        tap("clip-copy")
        if els[id].waitForExistence(timeout: 4) { return true }
        note("a double tap did not reach the keyboard: [\(els["clip-message"].exists ? els["clip-message"].label : "none")]")
        selectAllFromMenu(field)
        tap("clip-copy")
        return els[id].waitForExistence(timeout: 4)
    }

    /// Hold the field and choose Select All from the menu iOS shows.
    private func selectAllFromMenu(_ field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).press(forDuration: 1.2)
        let selectAll = app.menuItems["Select All"]
        if selectAll.waitForExistence(timeout: 3) { selectAll.tap() }
        sleep(1)
    }

    /// Deletes every saved item (the clipboard tab must be showing).
    private func clearClipboard() {
        var guardCount = 0
        while els["clip-item-0"].exists && guardCount < 40 {
            els["clip-more-0"].tap()
            if els["clip-delete"].waitForExistence(timeout: 3) { els["clip-delete"].tap() }
            usleep(400_000)
            guardCount += 1
        }
    }

    // MARK: - Output

    private var outDir: URL? {
        guard let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else { return nil }
        let dir = URL(fileURLWithPath: home).appendingPathComponent("booboard-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = outDir {
            try? screenshot.pngRepresentation.write(to: dir.appendingPathComponent(name + ".png"))
        }
    }

    private func note(_ line: String) {
        print("BOOBOARD: " + line)
        guard let dir = outDir else { return }
        let url = dir.appendingPathComponent("notes.txt")
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }
}
