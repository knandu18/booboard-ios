// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(UIKit)
import BooKeys
import QuartzCore
import SwiftUI

/// Holds the keyboard state for the view. The owner (the keyboard extension, or the app's preview) says how to read
/// the text before the cursor and how to make edits.
public final class KeyboardModel: ObservableObject {
    @Published public private(set) var state = KeyboardState()
    /// Show our own globe key. iPhones with a home indicator draw their own, so the extension sets this from iOS.
    @Published public var showsGlobe = false

    public var contextBefore: () -> String? = { nil }
    public var perform: ([TextEdit]) -> Void = { _ in }

    public init() {}

    public func tap(_ key: Key) {
        let edits = state.press(key.kind, before: contextBefore(), at: CACurrentMediaTime())
        if !edits.isEmpty { perform(edits) }
        switch key.kind {
        case .shift, .layer, .globe: break
        default: state.textChanged(before: contextBefore())
        }
    }

    /// The host app changed the text (or moved the cursor).
    public func textChanged() {
        state.textChanged(before: contextBefore())
    }
}
#endif
