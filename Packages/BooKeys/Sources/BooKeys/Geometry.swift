// SPDX-License-Identifier: GPL-3.0-or-later

/// A rectangle in points, measured from the keyboard's top-left corner.
public struct KeyRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

/// Sizes of the board. The view and the UI tests both place keys with [frames], so a tap lands where a key is drawn.
public enum Metrics {
    /// Height of the key area, in points.
    public static let height = 232.0
    /// Height of the suggestion bar above the keys.
    public static let barHeight = 42.0
    /// Height of the whole keyboard view: bar plus keys.
    public static var totalHeight: Double { barHeight + height }
    public static let sidePadding = 3.0
    public static let topPadding = 8.0
    public static let bottomPadding = 4.0
    public static let keyGap = 6.0
    public static let rowGap = 11.0

    public static var keyHeight: Double {
        (height - topPadding - bottomPadding - 3 * rowGap) / 4
    }

    /// Where each key goes on a board [width] points wide. Rows narrower than the board are centred.
    public static func frames(rows: [[Key]], width: Double) -> [(key: Key, rect: KeyRect)] {
        let room = max(0, width - 2 * sidePadding)
        let unit = max(0, (room - 9 * keyGap) / 10)
        func fixedWidth(_ units: Double) -> Double { units * unit + max(0, units - 1) * keyGap }

        var out: [(key: Key, rect: KeyRect)] = []
        for (rowIndex, row) in rows.enumerated() {
            let gaps = Double(max(0, row.count - 1)) * keyGap
            let fixed = row.filter { $0.width > 0 }.reduce(0.0) { $0 + fixedWidth($1.width) }
            let flexCount = Double(row.filter { $0.width <= 0 }.count)
            let flex = flexCount > 0 ? max(0, (room - fixed - gaps) / flexCount) : 0
            let total = fixed + flex * flexCount + gaps
            var x = sidePadding + max(0, (room - total) / 2)
            let y = topPadding + Double(rowIndex) * (keyHeight + rowGap)
            for key in row {
                let w = key.width > 0 ? fixedWidth(key.width) : flex
                out.append((key, KeyRect(x: x, y: y, width: w, height: keyHeight)))
                x += w + keyGap
            }
        }
        return out
    }
}
