// SPDX-License-Identifier: GPL-3.0-or-later
import BooKeys
import UIKit
import XCTest

/// Runs on the simulator in CI after the English test: types Russian and Ukrainian with BooBoard (11-key rows,
/// autocorrect, shift, held letters, swipe) and saves screenshots 20-29 to ~/booboard-shots on the Mac.
final class ScreenshotsCyrillic: XCTestCase {
    private let app = XCUIApplication()
    private var ui: XCUIElementQuery { app.descendants(matching: .any) }

    override func setUp() {
        continueAfterFailure = true
    }

    func testRussianAndUkrainian() throws {
        app.launch()
        let field = app.textFields["tryField"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "the app's text field did not show")
        field.tap()
        sleep(3)

        var board = findBoard()
        var switches = 0
        while board == nil && switches < 4 {
            let next = app.buttons["Next keyboard"]
            guard next.exists else { break }
            next.tap()
            switches += 1
            sleep(2)
            board = findBoard()
        }
        guard let board else {
            XCTFail("BooBoard's keyboard did not show")
            return
        }
        note("cyrillic: keyboard switches \(switches), board origin \(board.origin), width \(board.width)")

        // MARK: Russian

        choose("ru", on: board, shootList: "20-russian-language-list")
        sleep(2)
        shot("21-russian-board")
        board.layout = .jcukenRU
        note("space bar in Russian: \(ui["key-space"].label)")
        let first = ui[Layouts.id(for: "й")], last = ui[Layouts.id(for: "х")], ninth = ui[Layouts.id(for: "ю")]
        XCTAssertTrue(first.exists && last.exists && ninth.exists, "Russian letter keys")
        XCTAssertFalse(ui[Layouts.id(for: "q")].exists, "no Latin keys in Russian")
        let unit = Metrics.unitWidth(width: board.width, columns: 11)
        note("й frame \(first.frame), х frame \(last.frame), expected key width \(unit)")
        XCTAssertEqual(Double(first.frame.width), unit, accuracy: 1.5, "11 keys across: й is one unit wide")
        XCTAssertEqual(Double(last.frame.maxX - first.frame.minX), board.width - 6, accuracy: 1.5, "the first row runs edge to edge")
        XCTAssertGreaterThan(last.frame.minX, ninth.frame.minX, "х is the last key of the first row")

        // A doubled letter: space fixes "ппривет".
        type("ппривет", on: board)
        sleep(1)
        shot("22-russian-typo")
        note("ru bar: " + barLabels().joined(separator: " | "))
        board.tap("key-space")
        sleep(1)
        let corrected = nfc(field.value as? String ?? "")
        note("ru text after space: [\(corrected)]")
        XCTAssertEqual(corrected.lowercased(), "привет ", "ппривет is fixed to привет")
        type("хорошо ", on: board)
        sleep(1)
        shot("23-russian-corrected")
        note("ru text: [\(field.value as? String ?? "")], bar: " + barLabels().joined(separator: " | "))

        // Shift shows capitals (and a second tap turns it off again).
        board.tap("key-shift")
        sleep(1)
        shot("24-russian-shift")
        note("shifted й label: \(ui[Layouts.id(for: "й")].label)")
        XCTAssertEqual(ui[Layouts.id(for: "й")].label, "Й", "shift shows upper-case Cyrillic")
        board.tap("key-shift")
        sleep(1)

        // Hold е, slide to ё and lift: "вс" + ё = "всё".
        type("вс", on: board)
        holdAccent(Layouts.id(for: "е"), index: 1, shootAs: "25-russian-accent-popup")
        sleep(1)
        let withYo = nfc(field.value as? String ?? "")
        note("ru text after ё: [\(withYo)]")
        XCTAssertTrue(withYo.hasSuffix("всё"), "ё from the held е key")
        board.tap("key-space")
        sleep(1)

        // A two-letter swipe: п to о makes "по".
        let status = ui["swipe-status"]
        waitForSwipe(status, seconds: 180)
        note("ru swipe status: \(status.label)")
        if status.label == "ready" {
            swipe(from: "п", to: "о")
            sleep(1)
            let swiped = nfc(field.value as? String ?? "")
            note("ru text after swipe: [\(swiped)], bar: " + barLabels().joined(separator: " | "))
            XCTAssertTrue(swiped.hasSuffix("по "), "swiped по")
            shot("26-russian-swiped")
        }

        // MARK: Ukrainian

        choose("uk", on: board, shootList: nil)
        sleep(2)
        board.layout = .jcukenUK
        shot("27-ukrainian-board")
        note("space bar in Ukrainian: \(ui["key-space"].label)")
        XCTAssertTrue(ui[Layouts.id(for: "і")].exists && ui[Layouts.id(for: "є")].exists, "і and є are keys")
        XCTAssertFalse(ui[Layouts.id(for: "ы")].exists, "no ы in Ukrainian")
        XCTAssertFalse(ui[Layouts.id(for: "э")].exists, "no э in Ukrainian")
        type("ппривіт ", on: board)
        sleep(1)
        let ukText = nfc(field.value as? String ?? "")
        note("uk text: [\(ukText)]")
        XCTAssertTrue(ukText.hasSuffix("привіт "), "ппривіт is fixed to привіт")

        // Hold і, slide to ї: "ї" + "жак".
        holdAccent(Layouts.id(for: "і"), index: 1, shootAs: "28-ukrainian-accent-popup")
        type("жак ", on: board)
        sleep(1)
        // The apostrophe letter is held on ь: "сім" + ʼ + "я".
        type("сім", on: board)
        holdAccent(Layouts.id(for: "ь"), index: 1, shootAs: nil)
        type("я", on: board)
        sleep(1)
        shot("29-ukrainian-typed")
        let ukWords = nfc(field.value as? String ?? "")
        note("uk text: [\(ukWords)], bar: " + barLabels().joined(separator: " | "))
        XCTAssertTrue(ukWords.contains("їжак "), "ї from the held і key")
        XCTAssertTrue(ukWords.hasSuffix("сім\u{02BC}я"), "ʼ from the held ь key")
        board.tap("key-space")
        sleep(1)
        note("uk text after space: [\(field.value as? String ?? "")]")

        // MARK: Back to English

        choose("en", on: board, shootList: nil)
        sleep(2)
        board.layout = .qwerty
        note("space bar back in English: \(ui["key-space"].label)")
        XCTAssertTrue(ui[Layouts.id(for: "q")].exists, "the English keys are back")
        XCTAssertFalse(ui[Layouts.id(for: "й")].exists, "no Cyrillic keys left")
        XCTAssertFalse(ui["lang-close"].exists, "the language list is closed")
        XCTAssertFalse(ui["forget-close"].exists, "the forget strip is closed")
    }

    // MARK: - Helpers

    /// Text as the keyboard types it (composed letters: ё, ї, й).
    private func nfc(_ text: String) -> String { text.precomposedStringWithCanonicalMapping }

    private func barLabels() -> [String] {
        (0..<3).map { ui["bar-\($0)"].label }
    }

    private func type(_ text: String, on board: Board) {
        for c in text {
            board.tap(c == " " ? "key-space" : Layouts.id(for: String(c)))
        }
    }

    /// Holds the space bar, scrolls the list to the bottom (ru and uk are the last two) and taps [id].
    private func choose(_ id: String, on board: Board, shootList: String?) {
        ui["key-space"].press(forDuration: 1.0)
        let item = ui["lang-\(id)"]
        if !ui["lang-en"].waitForExistence(timeout: 5) {
            XCTFail("the language list did not open")
            return
        }
        var tries = 0
        while !(item.exists && item.isHittable) && tries < 4 {
            board.drag(fromY: 190, toY: 40)
            sleep(1)
            tries += 1
        }
        if let shootList { shot(shootList) }
        if item.exists {
            item.tap()
        } else {
            XCTFail("no language \(id) in the list")
        }
    }

    /// Holds a letter key until its accent popup opens, slides to cell [index] (0 is the key's own letter) and lifts.
    /// With [shootAs] a screenshot is taken from another thread while the finger is still down (a test cannot take
    /// one in the middle of its own gesture).
    private func holdAccent(_ id: String, index: Int, shootAs name: String?) {
        let key = ui[id]
        guard key.exists else {
            XCTFail("no key \(id)")
            return
        }
        let start = key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let target = start.withOffset(CGVector(dx: key.frame.width * CGFloat(index), dy: -(key.frame.height + 6)))
        let group = DispatchGroup()
        if let name {
            group.enter()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2.6) { [self] in
                shotFile(name)
                group.leave()
            }
        }
        start.press(forDuration: 0.8, thenDragTo: target, withVelocity: .default, thenHoldForDuration: name == nil ? 0.2 : 3.5)
        if name != nil { _ = group.wait(timeout: .now() + 8) }
    }

    private func waitForSwipe(_ status: XCUIElement, seconds: Double) {
        let deadline = Date().addingTimeInterval(seconds)
        while status.label != "ready" && Date() < deadline { sleep(2) }
    }

    /// A straight swipe from one letter key's centre to another's.
    private func swipe(from: String, to: String) {
        let a = ui[Layouts.id(for: from)].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let b = ui[Layouts.id(for: to)].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        a.press(forDuration: 0.05, thenDragTo: b)
    }

    // MARK: - Finding the keyboard

    /// Where BooBoard's keys are on screen, and which letters it shows now.
    final class Board {
        let app: XCUIApplication
        /// Top-left of the keyboard's key area, in points.
        let origin: CGPoint
        let width: Double
        var layout: LetterLayout = .qwerty

        init(app: XCUIApplication, origin: CGPoint, width: Double) {
            self.app = app
            self.origin = origin
            self.width = width
        }

        func tap(_ id: String) {
            let element = app.descendants(matching: .any)[id]
            if element.exists && element.isHittable {
                element.tap()
                return
            }
            let rows = Layouts.rows(layer: .letters, shift: .off, showsGlobe: false, layout: layout)
            guard let rect = Metrics.frames(rows: rows, width: width).first(where: { $0.key.id == id })?.rect else {
                XCTFail("no key \(id)")
                return
            }
            let point = CGVector(dx: origin.x + rect.midX, dy: origin.y + rect.midY)
            app.coordinate(withNormalizedOffset: .zero).withOffset(point).tap()
            usleep(250_000)
        }

        /// A vertical drag in the middle of the key area, from [fromY] to [toY] (points inside the key area).
        func drag(fromY: Double, toY: Double) {
            let x = origin.x + width / 2
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: origin.y + fromY))
            let to = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: origin.y + toY))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
    }

    /// BooBoard's keyboard if it is showing (its keys have accessibility names, whatever the language).
    private func findBoard() -> Board? {
        let width = Double(app.frame.width)
        let enter = ui["key-enter"]
        guard enter.exists, ui["key-space"].exists else { return nil }
        let rows = Layouts.rows(layer: .letters, shift: .off, showsGlobe: false)
        guard let rect = Metrics.frames(rows: rows, width: width).first(where: { $0.key.id == "key-enter" })?.rect else { return nil }
        let origin = CGPoint(x: Double(enter.frame.maxX) - rect.maxX, y: Double(enter.frame.minY) - rect.y)
        return Board(app: app, origin: origin, width: width)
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

    /// Only the file (no attachment), so it may be called from another thread.
    private func shotFile(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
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
