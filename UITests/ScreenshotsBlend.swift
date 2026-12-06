// SPDX-License-Identifier: GPL-3.0-or-later
import BooKeys
import UIKit
import XCTest

/// Runs on the simulator in CI after the first test: blends Spanish into English and screenshots the language list
/// with its + buttons, the space bar, a Spanish and an English typo fixed in one sentence, and ñ typed on the German
/// layout. Always starts from English alone and ends there. Shots 40-49.
final class ScreenshotsBlend: XCTestCase {
    private let app = XCUIApplication()
    private var any: XCUIElementQuery { app.descendants(matching: .any) }

    override func setUp() {
        continueAfterFailure = true
    }

    func testBlendTwoLanguages() throws {
        app.launch()
        let field = app.textFields["tryField"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "the app's text field did not show")
        field.tap()
        sleep(3)

        var board = findBooBoard()
        var switches = 0
        while board == nil && switches < 4 {
            let next = app.buttons["Next keyboard"]
            guard next.exists else { break }
            next.tap()
            switches += 1
            sleep(2)
            board = findBooBoard()
        }
        note("blend test: keyboard switches \(switches), BooBoard found: \(board.map { $0.how } ?? "no")")
        guard let board else {
            XCTFail("BooBoard's keyboard did not show")
            return
        }

        // Start from English alone, whatever the keyboard was left in.
        XCTAssertTrue(openLanguages(), "language list did not open")
        any["lang-en"].tap()
        sleep(2)
        if spaceName().contains("\u{00B7}") {
            XCTAssertTrue(openLanguages(), "language list did not open")
            for id in ["es", "fr", "de", "pt-BR", "pt-PT", "id", "fil"] {
                let button = any["blend-\(id)"]
                if button.exists, (button.value as? String) == "on" {
                    button.tap()
                    break
                }
            }
            sleep(2)
        }
        note("blend test: start, space bar: \(spaceName())")

        // The language list: every other Latin language has a + button; the language on the keys has none.
        XCTAssertTrue(openLanguages(), "language list did not open")
        sleep(1)
        shot("40-language-list-with-blend-buttons")
        let blendES = any["blend-es"]
        let hasFR = any["blend-fr"].exists, hasEN = any["blend-en"].exists
        note("list: blend-es \(blendES.exists) label [\(blendES.label)] value [\(blendES.value as? String ?? "?")], blend-fr \(hasFR), blend-en \(hasEN)")
        XCTAssertTrue(blendES.exists, "no + button for Spanish")
        XCTAssertFalse(any["blend-en"].exists, "the language on the keys has no + button")
        XCTAssertEqual(blendES.label, "Also type in Español")

        // Blend Spanish into English: the space bar names both.
        blendES.tap()
        sleep(2)
        shot("41-space-bar-english-spanish")
        note("space bar while blending: \(spaceName())")
        XCTAssertEqual(spaceName(), "English \u{00B7} Español")

        // A Spanish typo is fixed on the English layout.
        type("gracais", on: board)
        sleep(1)
        let spanishBar = barLabels()
        note("bar for gracais: " + spanishBar.joined(separator: " | "))
        shot("42-spanish-typo-in-bar")
        XCTAssertTrue(spanishBar.contains("Gracias"), "Spanish fix not offered: \(spanishBar)")
        type(" amigo ", on: board)
        sleep(1)
        shot("43-spanish-typo-fixed")
        let afterSpanish = field.value as? String ?? ""
        note("text after the Spanish typo: [\(afterSpanish)]")
        XCTAssertTrue(afterSpanish.hasPrefix("Gracias amigo"), "Spanish typo not fixed: \(afterSpanish)")

        // An English typo is fixed in the same sentence.
        type("see you tomorow", on: board)
        sleep(1)
        let englishBar = barLabels()
        note("bar for tomorow: " + englishBar.joined(separator: " | "))
        shot("44-english-typo-in-bar")
        XCTAssertTrue(englishBar.contains("tomorrow"), "English fix not offered: \(englishBar)")
        type(" ", on: board)
        sleep(1)
        shot("45-english-typo-fixed")
        let afterEnglish = field.value as? String ?? ""
        note("text after the English typo: [\(afterEnglish)]")
        XCTAssertTrue(afterEnglish.contains("see you tomorrow "), "English typo not fixed: \(afterEnglish)")

        // Next words after a Spanish word come from the Spanish dictionary.
        type("gracias ", on: board)
        sleep(1)
        shot("46-next-words-after-gracias")
        note("bar after gracias: " + barLabels().joined(separator: " | "))

        // German first, Spanish still blended: ñ has no key on QWERTZ, so holding n offers it.
        XCTAssertTrue(openLanguages(), "language list did not open")
        any["lang-de"].tap()
        sleep(2)
        shot("47-german-plus-spanish")
        note("space bar, German + Spanish: \(spaceName())")
        XCTAssertEqual(spaceName(), "Deutsch \u{00B7} Español")
        let n = any["key-n"]
        let start = n.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let accent = start.withOffset(CGVector(dx: n.frame.width, dy: -(n.frame.height + 6)))
        start.press(forDuration: 0.8, thenDragTo: accent)
        sleep(1)
        let afterEnye = field.value as? String ?? ""
        note("text after holding n on the German layout: [\(afterEnye)]")
        shot("48-enye-from-the-blend")
        XCTAssertTrue(afterEnye.hasSuffix("ñ"), "ñ not typed from the accent popup: \(afterEnye)")

        // Back to English alone.
        XCTAssertTrue(openLanguages(), "language list did not open")
        any["lang-en"].tap()
        sleep(2)
        note("space bar, English + Spanish again: \(spaceName())")
        XCTAssertTrue(openLanguages(), "language list did not open")
        let remove = any["blend-es"]
        XCTAssertEqual(remove.value as? String, "on", "Spanish is still the second language")
        remove.tap()
        sleep(2)
        shot("49-english-only-again")
        note("space bar at the end: \(spaceName())")
        XCTAssertEqual(spaceName(), "English")
        XCTAssertFalse(any["lang-en"].exists, "the language list is closed")
        XCTAssertTrue(any["key-q"].exists, "letters showing")
    }

    // MARK: - Helpers

    /// Holds the space bar until the language list shows.
    private func openLanguages() -> Bool {
        any["key-space"].press(forDuration: 1.0)
        return any["lang-en"].waitForExistence(timeout: 5)
    }

    /// What the space bar says (its accessibility value): the language, or both languages while blending.
    private func spaceName() -> String {
        any["key-space"].value as? String ?? ""
    }

    private func barLabels() -> [String] {
        (0..<3).map { any["bar-\($0)"].label }
    }

    private func type(_ text: String, on board: Board) {
        for c in text {
            board.tap(c == " " ? "key-space" : Layouts.id(for: String(c)))
        }
    }

    // MARK: - Finding the keyboard

    /// Where BooBoard's keys are on screen.
    struct Board {
        let app: XCUIApplication
        /// Top-left of the keyboard view, in points.
        let origin: CGPoint
        let width: Double
        let how: String

        func tap(_ id: String, layer: Layer = .letters) {
            let element = app.descendants(matching: .any)[id]
            if element.exists && element.isHittable {
                element.tap()
                return
            }
            let rows = Layouts.rows(layer: layer, shift: .off, showsGlobe: false)
            guard let rect = Metrics.frames(rows: rows, width: width).first(where: { $0.key.id == id })?.rect else {
                XCTFail("no key \(id)")
                return
            }
            let point = CGVector(dx: origin.x + rect.midX, dy: origin.y + rect.midY)
            app.coordinate(withNormalizedOffset: .zero).withOffset(point).tap()
            usleep(250_000)
        }
    }

    /// BooBoard's keyboard if it is showing: by its keys' accessibility names, or else by its lime return key.
    private func findBooBoard() -> Board? {
        let screenWidth = Double(app.frame.width)
        let h = app.descendants(matching: .any)["key-h"]
        if h.exists {
            // Keys are reachable by name; work out the board's origin from the h key for the coordinate fallback.
            let frames = Metrics.frames(rows: Layouts.rows(layer: .letters, shift: .off, showsGlobe: false), width: screenWidth)
            if let rect = frames.first(where: { $0.key.id == "key-h" })?.rect {
                let origin = CGPoint(x: Double(h.frame.minX) - rect.x, y: Double(h.frame.minY) - rect.y)
                return Board(app: app, origin: origin, width: screenWidth, how: "by key names")
            }
        }
        guard let enter = limeBox() else { return nil }
        let frames = Metrics.frames(rows: Layouts.rows(layer: .letters, shift: .off, showsGlobe: false), width: screenWidth)
        guard let rect = frames.first(where: { $0.key.id == "key-enter" })?.rect else { return nil }
        let origin = CGPoint(x: Double(enter.maxX) - rect.maxX, y: Double(enter.minY) - rect.y)
        note("lime return key at \(enter), board origin \(origin)")
        return Board(app: app, origin: origin, width: screenWidth, how: "by the lime return key")
    }

    /// The box around lime pixels in the bottom of the screen (where only the keyboard is), in points.
    private func limeBox() -> CGRect? {
        let image = XCUIScreen.main.screenshot().image
        guard let cg = image.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        let scale = Double(w) / Double(app.frame.width)
        let startY = max(0, h - Int(280 * scale))
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1, count = 0
        for y in stride(from: startY, to: h, by: 2) {
            for x in stride(from: 0, to: w, by: 2) {
                let i = (y * w + x) * 4
                let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
                if abs(r - 0xE3) < 16 && abs(g - 0xF7) < 16 && abs(b - 0x94) < 22 {
                    count += 1
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard count > 150 else { return nil }
        return CGRect(
            x: Double(minX) / scale, y: Double(minY) / scale,
            width: Double(maxX - minX) / scale, height: Double(maxY - minY) / scale
        )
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
