// SPDX-License-Identifier: GPL-3.0-or-later

/// The little keyboard under the emoji search: the language's letters, delete, space and a "done" key, drawn a bit
/// lower than the normal board to leave room for a row of results above it.
public enum EmojiSearchLayout {
    /// Height of the row of results at the top of the key area.
    public static let resultsHeight = 44.0

    /// The language's letter rows (no shift, no layer or emoji key), delete after the last letters, and a bottom
    /// row with the space bar and "done".
    public static func rows(layout: LetterLayout) -> [[Key]] {
        let base = Layouts.rows(layer: .letters, shift: .off, showsGlobe: false, layout: layout)
        var rows: [[Key]] = base.prefix(3).map { row in
            row.filter { key in
                switch key.kind {
                case .character, .delete: return true
                default: return false
                }
            }
        }
        rows.append([
            Key(id: "key-space", kind: .space, label: "space", width: 0),
            Key(id: "key-enter", kind: .enter, label: "done", width: 2.25),
        ])
        return rows
    }

    /// Where each key goes on a board [width] points wide: the normal positions squeezed into the room under the
    /// results row.
    public static func frames(rows: [[Key]], width: Double) -> [(key: Key, rect: KeyRect)] {
        let scale = (Metrics.height - resultsHeight) / Metrics.height
        return Metrics.frames(rows: rows, width: width).map { item in
            (item.key, KeyRect(
                x: item.rect.x, y: resultsHeight + item.rect.y * scale,
                width: item.rect.width, height: item.rect.height * scale
            ))
        }
    }
}
