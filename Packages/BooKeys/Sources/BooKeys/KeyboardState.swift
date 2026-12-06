// SPDX-License-Identifier: GPL-3.0-or-later

/// What the keyboard remembers between taps: the layer, shift, and the last shift and space taps (for double taps).
/// Pure logic: it is told the text before the cursor and returns the edits to make.
public struct KeyboardState: Equatable, Sendable {
    public private(set) var layer: Layer = .letters
    public private(set) var shift: Shift = .on

    private var lastShiftTap = -1.0
    private var lastSpaceTap = -1.0

    /// Two taps closer than this count as a double tap, in seconds.
    public static let doubleTap = 0.35

    public init() {}

    /// Handles a key. [before] is the text before the cursor, [now] a clock in seconds.
    public mutating func press(_ kind: KeyKind, before: String?, at now: Double) -> [TextEdit] {
        switch kind {
        case .character(let c):
            let text = (layer == .letters && shift != .off) ? c.uppercased() : c
            if shift == .on { shift = .off }
            // Like the iPhone: an apostrophe goes back to the letters.
            if layer != .letters && c == "'" { layer = .letters }
            lastSpaceTap = -1
            return [.insert(text)]

        case .space:
            if layer != .letters { layer = .letters }
            if now - lastSpaceTap < Self.doubleTap, Self.endsWithWordAndSpace(before) {
                lastSpaceTap = -1
                return [.deleteBackward, .insert(". ")]
            }
            lastSpaceTap = now
            return [.insert(" ")]

        case .delete:
            lastSpaceTap = -1
            return [.deleteBackward]

        case .enter:
            lastSpaceTap = -1
            return [.insert("\n")]

        case .globe:
            return [.nextKeyboard]

        case .emoji:
            return []   // the panel opens in the view; nothing is typed

        case .shift:
            if shift == .locked {
                shift = .off
            } else if shift == .on && now - lastShiftTap < Self.doubleTap {
                shift = .locked
            } else {
                shift = shift == .off ? .on : .off
            }
            lastShiftTap = now
            return []

        case .layer(let l):
            layer = l
            return []
        }
    }

    /// Call after the text changed: a capital letter at the start of a sentence. Caps lock stays.
    public mutating func textChanged(before: String?) {
        guard shift != .locked, layer == .letters else { return }
        shift = Self.startsSentence(before) ? .on : .off
    }

    /// True at the start of the text, after a new line, or after ". ", "! " or "? ".
    public static func startsSentence(_ before: String?) -> Bool {
        guard let before, !before.isEmpty else { return true }
        if before.last == "\n" { return true }
        var trimmed = Substring(before)
        while trimmed.last == " " { trimmed = trimmed.dropLast() }
        if trimmed.count == before.count { return false }   // no space after the last word yet
        guard let last = trimmed.last else { return true }   // only spaces so far
        if last == "\n" { return true }
        return ".!?".contains(last)
    }

    /// True when the text ends with a letter or digit followed by one space ("word ").
    static func endsWithWordAndSpace(_ before: String?) -> Bool {
        guard let before, before.last == " " else { return false }
        let rest = before.dropLast()
        guard let c = rest.last else { return false }
        return c.isLetter || c.isNumber
    }
}
