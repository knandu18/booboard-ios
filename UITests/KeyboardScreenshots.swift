// SPDX-License-Identifier: GPL-3.0-or-later
import BooKeys
import UIKit
import XCTest

/// Runs on the simulator in CI: opens the app, brings up BooBoard's keyboard, types with it and saves screenshots
/// to ~/booboard-shots on the Mac running the simulator (the workflow uploads that folder).
final class KeyboardScreenshots: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
    }

    func testTypeWithBooBoard() throws {
        app.launch()
        shot("01-app")

        let field = app.textFields["tryField"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "the app's text field did not show")
        field.tap()
        sleep(3)
        shot("02-keyboard-first")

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
        note("keyboard switches: \(switches), BooBoard found: \(board.map { $0.how } ?? "no")")
        shot("03-booboard")
        guard let board else {
            XCTFail("BooBoard's keyboard did not show")
            return
        }

        // A sentence with mistakes: space fixes "dont" and "teh".
        type("i dont like teh", on: board)
        sleep(1)
        shot("04-suggestions")
        note("bar: " + (0..<3).map { app.descendants(matching: .any)["bar-\($0)"].label }.joined(separator: " | "))
        type(" rain ", on: board)
        sleep(1)
        shot("05-corrected")
        let typed = field.value as? String ?? ""
        note("text field: \(typed)")
        XCTAssertEqual(typed, "I don't like the rain ")

        // Next-word suggestions after "thank".
        type("thank ", on: board)
        sleep(1)
        shot("06-next-word")
        note("bar after thank: " + (0..<3).map { app.descendants(matching: .any)["bar-\($0)"].label }.joined(separator: " | "))

        board.tap("key-123")
        sleep(1)
        shot("07-numbers")
        board.tap("key-abc", layer: .numbers)

        // Learning: a made-up word kept twice becomes known and is suggested.
        for _ in 0..<2 {
            type("zorblax ", on: board)
            if !((field.value as? String ?? "").lowercased().hasSuffix("zorblax ")) {
                board.tap("key-delete")   // undo the "fix"
                board.tap("key-space")
            }
        }
        type("zorbl", on: board)
        sleep(1)
        shot("08-learned-word")
        let barNow = barLabels()
        note("bar after zorbl: " + barNow.joined(separator: " | "))
        XCTAssertTrue(barNow.contains("zorblax"), "learned word not suggested")

        // Hold it: never suggest it again.
        if let i = barNow.firstIndex(of: "zorblax") {
            app.descendants(matching: .any)["bar-\(i)"].press(forDuration: 1.0)
            sleep(1)
            shot("09-forget-strip")
            let never = app.descendants(matching: .any)["forget-word"]
            if never.waitForExistence(timeout: 3) {
                never.tap()
                sleep(1)
                note("bar after never suggest: " + barLabels().joined(separator: " | "))
                XCTAssertFalse(barLabels().contains("zorblax"), "word still suggested after Never suggest")
                shot("10-after-never-suggest")
            } else {
                XCTFail("forget strip did not open")
            }
        }

        // Forget everything: asks for a second tap.
        let anySlot = (0..<3).first { !app.descendants(matching: .any)["bar-\($0)"].label.isEmpty }
        if let anySlot {
            app.descendants(matching: .any)["bar-\(anySlot)"].press(forDuration: 1.0)
            let all = app.descendants(matching: .any)["forget-all"]
            if all.waitForExistence(timeout: 3) {
                all.tap()
                sleep(1)
                shot("11-forget-all-confirm")
                all.tap()
                sleep(1)
                shot("12-forgot-all")
            }
        }

        // Swipe typing: wait until the word paths are built (first use), then swipe a few short words.
        let status = app.descendants(matching: .any)["swipe-status"]
        // Slow GitHub Macs have needed several minutes for the first build.
        let deadline = Date().addingTimeInterval(420)
        while status.label != "ready" && Date() < deadline { sleep(2) }
        note("swipe status: \(status.label)")
        board.tap("key-space")
        for (from, to) in [("t", "o"), ("i", "t"), ("g", "o")] {
            let a = app.descendants(matching: .any)["key-\(from)"]
            let b = app.descendants(matching: .any)["key-\(to)"]
            a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
            sleep(1)
        }
        shot("13-swiped")
        let swiped = field.value as? String ?? ""
        note("after swipes: \(swiped)")
        note("bar after swipes: " + barLabels().joined(separator: " | "))
        XCTAssertTrue(swiped.hasSuffix("to it go "), "swiped words")

        // A slow swipe that holds at the end, while the workflow takes screenshots from outside (a test cannot take
        // its own screenshot in the middle of a drag): they show the trail and the live preview.
        note("before slow swipe: [\(field.value as? String ?? "")]")
        marker(".swipe-now")
        sleep(8)   // the workflow starts a screen recording (its start-up time varies)
        let k = app.descendants(matching: .any)["key-t"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let o = app.descendants(matching: .any)["key-o"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        k.press(forDuration: 0.1, thenDragTo: o, withVelocity: XCUIGestureVelocity(60), thenHoldForDuration: 3)
        sleep(2)
        marker(".swipe-done")
        note("after slow swipe: [\(field.value as? String ?? "")]")
        sleep(3)   // let the recording finish

        // Languages: hold the space bar, pick Spanish.
        let any = app.descendants(matching: .any)
        any["key-space"].press(forDuration: 1.0)
        let spanish = any["lang-es"]
        XCTAssertTrue(spanish.waitForExistence(timeout: 5), "language list did not open")
        shot("15-languages")
        spanish.tap()
        sleep(2)
        shot("16-spanish")
        note("space bar in Spanish: \(any["key-space"].label)")
        XCTAssertTrue(any[Layouts.id(for: "ñ")].exists, "Spanish layout has an ñ key")

        // Spanish suggestions: "manana" offers "mañana".
        type("manana", on: board)
        sleep(1)
        let spanishBar = barLabels()
        note("bar after manana: " + spanishBar.joined(separator: " | "))
        if let i = spanishBar.firstIndex(of: "mañana") { any["bar-\(i)"].tap() }
        sleep(1)

        // Hold e, slide to the second accent cell (é), lift.
        let e = any["key-e"]
        let start = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let accent = start.withOffset(CGVector(dx: e.frame.width, dy: -(e.frame.height + 6)))
        start.press(forDuration: 0.8, thenDragTo: accent)
        sleep(1)
        let spanishText = field.value as? String ?? ""
        note("after Spanish: [\(spanishText)]")
        XCTAssertTrue(spanishText.contains("mañana"), "mañana from the bar")
        XCTAssertTrue(spanishText.hasSuffix("é"), "é from the accent popup")
        shot("17-spanish-typed")

        // French: AZERTY.
        any["key-space"].press(forDuration: 1.0)
        if any["lang-fr"].waitForExistence(timeout: 5) { any["lang-fr"].tap() }
        sleep(2)
        shot("18-french")
        note("first French keys: " + ["key-a", "key-z", "key-e"].map { any[$0].frame.minX.description }.joined(separator: ", "))
        XCTAssertLessThan(any["key-a"].frame.minX, any["key-z"].frame.minX, "AZERTY starts with a z")
        XCTAssertLessThan(any["key-z"].frame.minX, any["key-e"].frame.minX)

        // Back to English for the next run.
        any["key-space"].press(forDuration: 1.0)
        if any["lang-en"].waitForExistence(timeout: 5) { any["lang-en"].tap() }
    }

    private func marker(_ name: String) {
        guard let dir = outDir else { return }
        try? Data().write(to: dir.appendingPathComponent(name))
    }

    private func barLabels() -> [String] {
        (0..<3).map { app.descendants(matching: .any)["bar-\($0)"].label }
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
