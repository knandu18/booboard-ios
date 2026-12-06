// SPDX-License-Identifier: GPL-3.0-or-later

/// Which set of keys is showing.
public enum Layer: Equatable, Hashable, Sendable {
    case letters, numbers, symbols
}

/// Shift: off, on for the next letter, or locked (caps lock).
public enum Shift: Equatable, Sendable {
    case off, on, locked
}

/// What a key does.
public enum KeyKind: Equatable, Hashable, Sendable {
    /// Types this text. Letters are stored in lower case; shift decides the case.
    case character(String)
    case shift, delete, space, enter, globe
    /// Opens the emoji and clipboard panel.
    case emoji
    /// Shows another set of keys.
    case layer(Layer)
}

/// One key on the board.
public struct Key: Equatable, Hashable, Identifiable, Sendable {
    /// Stable name, also used by the UI tests: "key-q", "key-shift", "key-u2E" for ".".
    public let id: String
    public let kind: KeyKind
    /// The text drawn on the key (function keys with an icon have none).
    public let label: String
    /// Width in key units. 0 means "takes the room that is left" (the space bar).
    public let width: Double

    public init(id: String, kind: KeyKind, label: String, width: Double) {
        self.id = id
        self.kind = kind
        self.label = label
        self.width = width
    }

    /// Function keys get the darker cap.
    public var isFunction: Bool {
        switch kind {
        case .character, .space, .enter: return false
        default: return true
        }
    }

    /// The name VoiceOver reads.
    public var spokenName: String {
        switch kind {
        case .character: return label
        case .shift: return "shift"
        case .delete: return "delete"
        case .space: return "space"
        case .enter: return "return"
        case .globe: return "next keyboard"
        case .emoji: return "emoji"
        case .layer: return label
        }
    }
}

/// A change to make to the text field.
public enum TextEdit: Equatable, Sendable {
    case insert(String)
    case deleteBackward
    case nextKeyboard
}
