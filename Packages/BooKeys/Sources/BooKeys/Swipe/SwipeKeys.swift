// SPDX-License-Identifier: GPL-3.0-or-later
// The letter keys a swipe passes over, and the geometry shared by the templates and the decoder (a port of the
// Android app's gesture_math.dart and the key part of template_index.dart).
//
// Templates are made once on a reference board 390 points wide. A swipe on a board of another width is mapped onto
// the reference board first: on BooBoard's layout every letter key's centre is x = pad + unit/2 + k * (unit + gap)
// for a fixed k per key, so the mapping is exact for key centres and stretches the path between them evenly.
// The unit comes from [Metrics] (10 columns, or 11 for Russian and Ukrainian), like every other place keys sit.

import Foundation

public final class SwipeKeys {
    public static let referenceWidth = 390.0
    /// Every swipe and every word path is resampled to this many points.
    public static let pointCount = 64

    /// The letter keys of the layout, by index.
    let letters: [Character]
    let centerX: [Double]
    let centerY: [Double]
    /// Width of one letter key on the reference board.
    let keyWidth: Double
    /// Key units across the board (10, or 11 for Russian and Ukrainian).
    public let columns: Double
    var count: Int { letters.count }
    private let indexOf: [Character: Int]

    public let layout: LetterLayout

    public init(layout: LetterLayout = .qwerty) {
        self.layout = layout
        let rows = Layouts.rows(layer: .letters, shift: .off, showsGlobe: false, layout: layout)
        var letters: [Character] = [], xs: [Double] = [], ys: [Double] = []
        let cols = Metrics.columns(rows: rows)
        for placed in Metrics.frames(rows: rows, width: Self.referenceWidth) {
            guard case .character(let c) = placed.key.kind, let ch = c.first, ch.isLetter else { continue }
            letters.append(ch)
            xs.append(placed.rect.midX)
            ys.append(placed.rect.midY)
        }
        self.letters = letters
        centerX = xs
        centerY = ys
        columns = cols
        keyWidth = Self.unit(Self.referenceWidth, columns: cols)
        var map: [Character: Int] = [:]
        for (i, ch) in letters.enumerated() { map[ch] = i }
        indexOf = map
    }

    static func unit(_ width: Double, columns: Double = 10) -> Double {
        Metrics.unitWidth(width: width, columns: columns)
    }

    /// Width of one letter key on a board [width] points wide with [columns] key units across.
    public static func unitWidth(_ width: Double, columns: Double = 10) -> Double { unit(width, columns: columns) }

    /// A point on a board [width] points wide, moved onto the reference board.
    public static func toReference(_ p: KeyPoint, width: Double, columns: Double = 10) -> KeyPoint {
        guard width > 0, abs(width - referenceWidth) > 0.01 else { return p }
        let pad = Metrics.sidePadding, gap = Metrics.keyGap
        let u = unit(width, columns: columns), uRef = unit(referenceWidth, columns: columns)
        let k = (p.x - pad - u / 2) / (u + gap)
        return KeyPoint(x: pad + uRef / 2 + k * (uRef + gap), y: p.y)
    }

    /// Index of the key whose centre is nearest.
    func nearest(_ x: Double, _ y: Double) -> Int {
        var best = 0, bestD = Double.infinity
        for i in 0..<count {
            let dx = centerX[i] - x, dy = centerY[i] - y
            let d = dx * dx + dy * dy
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    /// Keys whose centre is within [radius] (always at least the nearest).
    func neighbours(_ x: Double, _ y: Double, _ radius: Double) -> [Int] {
        let r2 = radius * radius
        var out: [Int] = []
        for i in 0..<count {
            let dx = centerX[i] - x, dy = centerY[i] - y
            if dx * dx + dy * dy <= r2 { out.append(i) }
        }
        return out.isEmpty ? [nearest(x, y)] : out
    }

    private static let ignorable: Set<Character> = ["'", "’", "‘", "ʼ", "`", "-", "‐", "‑", "."]

    /// Cyrillic letters that sit under a neighbour's key (held for): ё under е, ъ under ь, ґ under г, ї under і.
    private static let cyrillicBase: [Character: Character] = ["ё": "е", "ъ": "ь", "ґ": "г", "ї": "і"]

    /// The keys a swipe for [word] passes over: lower case, accents folded unless the letter has its own key,
    /// apostrophes and hyphens skipped, repeated keys collapsed ("hello" -> h e l o). Nil when a letter has no key.
    func path(for word: String) -> [Int]? {
        var out: [Int] = []
        func add(_ i: Int) { if out.last != i { out.append(i) } }
        for ch in word.precomposedStringWithCanonicalMapping.lowercased() {
            if Self.ignorable.contains(ch) { continue }
            // A letter with its own key (ñ on the Spanish layout) uses it; others fold to their base (é -> e).
            if let i = indexOf[ch] {
                add(i)
                continue
            }
            if let base = Self.cyrillicBase[ch], let i = indexOf[base] {
                add(i)
                continue
            }
            for base in TextFold.key(String(ch)) {
                if Self.ignorable.contains(base) { continue }
                guard let i = indexOf[base] else { return nil }
                add(i)
            }
        }
        return out
    }

    /// Resamples the polyline into [count] points equally spaced along its length; returns its length.
    static func resample(_ xs: [Double], _ ys: [Double], count: Int, outX: inout [Double], outY: inout [Double]) -> Double {
        let n = xs.count
        if outX.count != count { outX = [Double](repeating: 0, count: count) }
        if outY.count != count { outY = [Double](repeating: 0, count: count) }
        guard n > 0 else { return 0 }
        var total = 0.0
        for i in 1..<max(1, n) {
            let dx = xs[i] - xs[i - 1], dy = ys[i] - ys[i - 1]
            total += (dx * dx + dy * dy).squareRoot()
        }
        if n == 1 || total <= 1e-9 {
            for k in 0..<count { outX[k] = xs[0]; outY[k] = ys[0] }
            return 0
        }
        let step = total / Double(count - 1)
        outX[0] = xs[0]
        outY[0] = ys[0]
        var seg = 0
        var segStart = 0.0
        var segLen = ((xs[1] - xs[0]) * (xs[1] - xs[0]) + (ys[1] - ys[0]) * (ys[1] - ys[0])).squareRoot()
        for k in 1..<(count - 1) {
            let target = step * Double(k)
            while seg < n - 2 && segStart + segLen < target {
                segStart += segLen
                seg += 1
                let dx = xs[seg + 1] - xs[seg], dy = ys[seg + 1] - ys[seg]
                segLen = (dx * dx + dy * dy).squareRoot()
            }
            var t = segLen > 0 ? (target - segStart) / segLen : 0
            t = min(1, max(0, t))
            outX[k] = xs[seg] + (xs[seg + 1] - xs[seg]) * t
            outY[k] = ys[seg] + (ys[seg + 1] - ys[seg]) * t
        }
        outX[count - 1] = xs[n - 1]
        outY[count - 1] = ys[n - 1]
        return total
    }
}
