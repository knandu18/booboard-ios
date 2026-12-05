// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(UIKit)
import BooKeys
import QuartzCore
import SwiftUI

/// Holds the typing engine for the view. The owner (the keyboard extension, or the app's preview) says how to read
/// the text before the cursor, how to make edits and how to save learned words.
public final class KeyboardModel: ObservableObject {
    @Published public private(set) var state = KeyboardState()
    @Published public private(set) var bar: [BarItem?] = [nil, nil, nil]
    /// Show our own globe key. iPhones with a home indicator draw their own, so the extension sets this from iOS.
    @Published public var showsGlobe = false
    /// The suggestion being held: the bar shows the forget strip for it.
    @Published public private(set) var held: BarItem?
    /// "Forget all" was tapped once and waits for a second tap.
    @Published public private(set) var confirmingForgetAll = false

    public let engine: TypingEngine
    public var contextBefore: () -> String? = { nil }
    public var perform: ([TextEdit]) -> Void = { _ in }
    /// Called when learned words changed (the owner saves them a little later).
    public var learnedChanged: () -> Void = {}

    public init(predictor: Predictor? = nil) {
        engine = TypingEngine(predictor: predictor)
    }

    /// A key was tapped at [point] (key-area points) on a board [width] points wide.
    public func tap(_ key: Key, at point: KeyPoint? = nil, width: Double? = nil) {
        closeForgetStrip()
        if let width { engine.predictor?.setKeyboardWidth(width) }
        let edits = engine.press(key, at: point, before: contextBefore(), now: CACurrentMediaTime())
        if !edits.isEmpty { perform(edits) }
        switch key.kind {
        case .shift, .layer, .globe: break
        default: engine.textChanged(before: contextBefore())
        }
        sync()
    }

    /// A suggestion was tapped.
    public func pick(_ item: BarItem) {
        closeForgetStrip()
        perform(engine.pick(item, before: contextBefore()))
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// A suggestion was held: offer to forget it.
    public func hold(_ item: BarItem) {
        held = item
        confirmingForgetAll = false
    }

    public func closeForgetStrip() {
        held = nil
        confirmingForgetAll = false
    }

    /// "Never suggest" the held word.
    public func neverSuggestHeld() {
        guard let held else { return }
        engine.neverSuggest(held.text)
        closeForgetStrip()
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// First tap asks again; the second forgets every learned word.
    public func forgetAllTapped() {
        guard confirmingForgetAll else {
            confirmingForgetAll = true
            return
        }
        engine.forgetAll()
        closeForgetStrip()
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// The host app changed the text (or moved the cursor).
    public func textChanged() {
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// What the text field allows (see [TypingEngine]).
    public func setField(suggestions: Bool, autocorrect: Bool, learning: Bool) {
        engine.suggestionsEnabled = suggestions
        engine.autocorrectEnabled = autocorrect
        engine.learningEnabled = learning
    }

    /// For the app's preview: fixed words in the bar.
    public func showPreviewBar(_ words: [String]) {
        let items = words.prefix(3).map { BarItem($0, role: .prediction) }
        bar = (0..<3).map { $0 < items.count ? items[$0] : nil }
    }

    private func sync() {
        state = engine.state
        bar = engine.bar
        if engine.learnedNeedsSaving { learnedChanged() }
    }
}
#endif
