// SPDX-License-Identifier: GPL-3.0-or-later

/// The key rows for each layer, like the iPhone's own keyboard; the letters come from the language's layout.
public enum Layouts {
    public static func rows(
        layer: Layer, shift: Shift, showsGlobe: Bool, layout: LetterLayout = .qwerty, spaceLabel: String = "space"
    ) -> [[Key]] {
        switch layer {
        case .letters:
            let upper = shift != .off
            // Shift and delete take 1.5 units, or less when the layout has wider rows (11 letters: 1 unit each).
            let side = min(1.5, (layout.columns - Double(layout.rows[2].count)) / 2)
            let shiftKey = Key(id: "key-shift", kind: .shift, label: "", width: side)
            let backspaceKey = Key(id: "key-delete", kind: .delete, label: "", width: side)
            return [
                letters(layout.rows[0], upper: upper),
                letters(layout.rows[1], upper: upper),
                [shiftKey] + letters(layout.rows[2], upper: upper) + [backspaceKey],
                bottomRow(layerKey: Key(id: "key-123", kind: .layer(.numbers), label: "123", width: 1.25), showsGlobe: showsGlobe, spaceLabel: spaceLabel),
            ]
        case .numbers:
            return [
                characters(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]),
                characters(["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]),
                [Key(id: "key-symbols", kind: .layer(.symbols), label: "#+=", width: 1.5)]
                    + characters([".", ",", "?", "!", "'"], width: 1.4)
                    + [deleteKey],
                bottomRow(layerKey: abcKey, showsGlobe: showsGlobe, spaceLabel: spaceLabel),
            ]
        case .symbols:
            return [
                characters(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]),
                characters(["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]),
                [Key(id: "key-numbers", kind: .layer(.numbers), label: "123", width: 1.5)]
                    + characters([".", ",", "?", "!", "'"], width: 1.4)
                    + [deleteKey],
                bottomRow(layerKey: abcKey, showsGlobe: showsGlobe, spaceLabel: spaceLabel),
            ]
        }
    }

    /// The id a character key gets: ASCII letters and digits keep their name, other characters use their code
    /// ("ñ" -> "key-uF1", "." -> "key-u2E").
    public static func id(for character: String) -> String {
        if character.count == 1, let c = character.first, c.isASCII, c.isLetter || c.isNumber {
            return "key-" + character.lowercased()
        }
        return "key-u" + character.unicodeScalars.map { String($0.value, radix: 16, uppercase: true) }.joined(separator: "-")
    }

    // MARK: - Pieces

    private static let deleteKey = Key(id: "key-delete", kind: .delete, label: "", width: 1.5)
    private static let emojiKey = Key(id: "key-emoji", kind: .emoji, label: "", width: 1.25)
    private static let abcKey = Key(id: "key-abc", kind: .layer(.letters), label: "ABC", width: 1.25)

    private static func letters(_ row: [String], upper: Bool) -> [Key] {
        row.map { s in
            Key(id: id(for: s), kind: .character(s), label: upper ? s.uppercased() : s, width: 1)
        }
    }

    private static func characters(_ row: [String], width: Double = 1) -> [Key] {
        row.map { Key(id: id(for: $0), kind: .character($0), label: $0, width: width) }
    }

    private static func bottomRow(layerKey: Key, showsGlobe: Bool, spaceLabel: String) -> [Key] {
        var row = [layerKey, emojiKey]
        if showsGlobe { row.append(Key(id: "key-globe", kind: .globe, label: "", width: 1.25)) }
        row.append(Key(id: "key-space", kind: .space, label: spaceLabel, width: 0))
        row.append(Key(id: "key-enter", kind: .enter, label: "return", width: 2.25))
        return row
    }
}
