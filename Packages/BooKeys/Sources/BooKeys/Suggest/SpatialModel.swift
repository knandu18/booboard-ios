// SPDX-License-Identifier: GPL-3.0-or-later
// How likely a finger that landed at a point meant each key: a 2-D Gaussian around every key centre,
// sigma = 0.45 of the key's size (same as the Android app's spatial_model.dart).

/// A tap position in keyboard points (the key area's top-left is 0, 0).
public struct KeyPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Possible intended characters for one typed position. Always contains the typed character itself.
struct PositionCandidates {
    var chars: [Int]
    var costs: [Double]
    /// Cost of the typed character itself here.
    var ownCost: Double
}

final class SpatialModel {
    static let sigma = 0.45
    static let twoSigmaSq = 2 * sigma * sigma
    /// Keys costing more than this are not considered as the intended key.
    static let neighbourCostLimit = 6.0

    private struct KeyShape {
        let char: Int
        let cx: Double, cy: Double, w: Double, h: Double

        func cost(from p: KeyPoint) -> Double {
            let dx = (p.x - cx) / w
            let dy = (p.y - cy) / h
            return (dx * dx + dy * dy) / SpatialModel.twoSigmaSq
        }
    }

    private var keys: [Int: KeyShape] = [:]
    let width: Double
    let layout: LetterLayout

    /// The letter keys of [layout] on a board [width] points wide.
    init(width: Double, layout: LetterLayout = .qwerty) {
        self.width = width
        self.layout = layout
        let rows = Layouts.rows(layer: .letters, shift: .off, showsGlobe: false, layout: layout)
        for placed in Metrics.frames(rows: rows, width: width) {
            guard case .character(let c) = placed.key.kind, let unit = c.utf16.first, c.utf16.count == 1 else { continue }
            let r = placed.rect
            keys[Int(unit)] = KeyShape(char: Int(unit), cx: r.midX, cy: r.midY, w: r.width, h: r.height)
        }
    }

    /// Candidate intended keys for each typed UTF-16 unit. [taps] holds a point per unit when known.
    func positions(_ typed: [Int], taps: [KeyPoint?]) -> [PositionCandidates] {
        var out: [PositionCandidates] = []
        out.reserveCapacity(typed.count)
        for (i, c) in typed.enumerated() {
            guard let own = keys[c] else {
                // Off-layout character (digit, symbol, accent): exact only.
                out.append(PositionCandidates(chars: [c], costs: [0], ownCost: 0))
                continue
            }
            let origin = (i < taps.count ? taps[i] : nil) ?? KeyPoint(x: own.cx, y: own.cy)
            var chars: [Int] = []
            var costs: [Double] = []
            let ownCost = own.cost(from: origin)
            for key in keys.values {
                let cost = key.char == own.char ? ownCost : key.cost(from: origin)
                if key.char == own.char || cost <= Self.neighbourCostLimit {
                    chars.append(key.char)
                    costs.append(cost)
                }
            }
            out.append(PositionCandidates(chars: chars, costs: costs, ownCost: max(0, ownCost)))
        }
        return out
    }
}
