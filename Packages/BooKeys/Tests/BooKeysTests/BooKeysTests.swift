// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import BooKeys

final class KeyboardStateTests: XCTestCase {
    /// Types [keys] into a pretend text field and returns its text, applying edits like the extension does.
    private func type(_ kinds: [KeyKind], gap: Double = 1, state: inout KeyboardState) -> String {
        var text = ""
        var clock = 10.0
        for kind in kinds {
            for edit in state.press(kind, before: text, at: clock) {
                switch edit {
                case .insert(let s): text += s
                case .deleteBackward: if !text.isEmpty { text.removeLast() }
                case .nextKeyboard: break
                }
            }
            switch kind {
            case .shift, .layer: break
            default: state.textChanged(before: text)
            }
            clock += gap
        }
        return text
    }

    private func chars(_ s: String) -> [KeyKind] {
        s.map { $0 == " " ? KeyKind.space : KeyKind.character(String($0)) }
    }

    func testFirstLetterIsCapitalThenLowerCase() {
        var state = KeyboardState()
        XCTAssertEqual(type(chars("hello there"), state: &state), "Hello there")
        XCTAssertEqual(state.shift, .off)
    }

    func testCapitalAfterFullStop() {
        var state = KeyboardState()
        XCTAssertEqual(type(chars("hi. how are you? fine"), state: &state), "Hi. How are you? Fine")
    }

    func testDoubleSpaceTypesFullStop() {
        var state = KeyboardState()
        let text = type(chars("ok") + [.space, .space] + chars("next"), gap: 0.1, state: &state)
        XCTAssertEqual(text, "Ok. Next")
    }

    func testSlowSpacesStaySpaces() {
        var state = KeyboardState()
        XCTAssertEqual(type(chars("ok") + [.space, .space], gap: 1, state: &state), "Ok  ")
    }

    func testShiftTapAndCapsLock() {
        var state = KeyboardState()
        _ = type(chars("a "), state: &state)            // "A " -> shift off
        state.textChanged(before: "A b")
        XCTAssertEqual(state.shift, .off)
        _ = state.press(.shift, before: "A b", at: 100)
        XCTAssertEqual(state.shift, .on)
        _ = state.press(.shift, before: "A b", at: 100.1)
        XCTAssertEqual(state.shift, .locked)
        XCTAssertEqual(state.press(.character("x"), before: "A b", at: 101), [.insert("X")])
        XCTAssertEqual(state.shift, .locked)
        state.textChanged(before: "A bX")
        XCTAssertEqual(state.shift, .locked)
        _ = state.press(.shift, before: "A bX", at: 102)
        XCTAssertEqual(state.shift, .off)
    }

    func testDelete() {
        var state = KeyboardState()
        XCTAssertEqual(type(chars("abc") + [.delete], state: &state), "Ab")
    }

    func testNumbersLayerGoesBackAfterSpace() {
        var state = KeyboardState()
        let text = type([.character("a"), .layer(.numbers), .character("1"), .space, .character("b")], state: &state)
        XCTAssertEqual(text, "A1 b")
        XCTAssertEqual(state.layer, .letters)
    }

    func testApostropheGoesBackToLetters() {
        var state = KeyboardState()
        _ = type([.character("i"), .layer(.numbers), .character("'")], state: &state)
        XCTAssertEqual(state.layer, .letters)
    }

    func testStartsSentence() {
        XCTAssertTrue(KeyboardState.startsSentence(nil))
        XCTAssertTrue(KeyboardState.startsSentence(""))
        XCTAssertTrue(KeyboardState.startsSentence("Hi.\n"))
        XCTAssertTrue(KeyboardState.startsSentence("Hi. "))
        XCTAssertFalse(KeyboardState.startsSentence("Hi."))
        XCTAssertFalse(KeyboardState.startsSentence("Hi "))
    }
}

final class LayoutTests: XCTestCase {
    func testLetterRows() {
        let rows = Layouts.rows(layer: .letters, shift: .off, showsGlobe: false)
        XCTAssertEqual(rows.map(\.count), [10, 9, 9, 4])
        XCTAssertEqual(rows[0].first?.id, "key-q")
        XCTAssertEqual(rows[3].map(\.id), ["key-123", "key-emoji", "key-space", "key-enter"])
    }

    func testShiftShowsCapitals() {
        let rows = Layouts.rows(layer: .letters, shift: .on, showsGlobe: true)
        XCTAssertEqual(rows[0][0].label, "Q")
        XCTAssertEqual(rows[0][0].id, "key-q")
        XCTAssertEqual(rows[3].map(\.id), ["key-123", "key-emoji", "key-globe", "key-space", "key-enter"])
    }

    func testIds() {
        XCTAssertEqual(Layouts.id(for: "a"), "key-a")
        XCTAssertEqual(Layouts.id(for: "7"), "key-7")
        XCTAssertEqual(Layouts.id(for: "."), "key-u2E")
    }

    func testFramesFitTheWidth() {
        for layer in [Layer.letters, .numbers, .symbols] {
            for globe in [false, true] {
                let frames = Metrics.frames(rows: Layouts.rows(layer: layer, shift: .off, showsGlobe: globe), width: 390)
                for f in frames {
                    XCTAssertGreaterThanOrEqual(f.rect.x, Metrics.sidePadding - 0.001, f.key.id)
                    XCTAssertLessThanOrEqual(f.rect.maxX, 390 - Metrics.sidePadding + 0.001, f.key.id)
                    XCTAssertGreaterThan(f.rect.width, 20, f.key.id)
                }
                XCTAssertLessThanOrEqual(frames.map { $0.rect.maxY }.max() ?? 0, Metrics.height)
            }
        }
    }

    func testEnterSitsBottomRight() {
        let frames = Metrics.frames(rows: Layouts.rows(layer: .letters, shift: .off, showsGlobe: false), width: 390)
        let enter = frames.first { $0.key.id == "key-enter" }!.rect
        XCTAssertEqual(enter.maxX, 390 - Metrics.sidePadding, accuracy: 0.001)
        XCTAssertEqual(enter.maxY, Metrics.height - Metrics.bottomPadding, accuracy: 0.001)
    }
}
