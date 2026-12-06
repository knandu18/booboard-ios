// SPDX-License-Identifier: GPL-3.0-or-later
// The swipe decoder (a port of the Android app's gesture_engine.dart): SHARK2-style template matching
// (Kristensson & Zhai, UIST 2004). The swipe and each word's path are resampled to 64 points and compared on
// location (distance in key widths) and shape (position- and size-free), as Gaussian log-likelihoods, plus a
// weighted language-model term.
import Foundation

public final class SwipeDecoder {
    struct Tuning {
        var sigmaLocation = 0.3
        var sigmaShape = 0.4
        var lambda = 0.3
        var endpointRadius = 1.2
        var minLengthRatio = 0.5
        var maxLengthRatio = 2.2
        var boundsTolerance = 1.6
        var maxMeanLocation = 1.8
        var endWeight = 6.0
        var sigmaEnd = 0.6
        /// Preview scans only this many of the most frequent words per (first key, last key).
        var previewBucketCap = 90
        var previewEndpointRadius = 1.0
    }

    public struct Candidate: Equatable {
        public let word: String
        /// Dictionary word id, or -1 for the user's own words.
        public let id: Int
        /// Gaussian log-likelihood of the geometry, <= 0.
        public let geo: Double
        public let logProb: Double
        public let learned: Bool
        /// Which dictionary [id] belongs to: 0 for the first language, 1 for the second language of a blend.
        public var slot = 0
    }

    /// How many of the most frequent words get a path.
    public static let wordLimit = 60_000

    let keys: SwipeKeys
    let tuning = Tuning()
    private let dict: MDict
    private let base: SwipeTemplates
    private var extras: SwipeTemplates?
    private var extraWords: [String] = []
    /// The second language of a blend: its dictionary and its words' paths on this decoder's (the first language's)
    /// layout. Set once, before the decoder is shared.
    private var second: (dict: MDict, templates: SwipeTemplates)?
    private let weights: [Double]

    init(dict: MDict, keys: SwipeKeys, base: SwipeTemplates) {
        self.dict = dict
        self.keys = keys
        self.base = base
        var w = [Double](repeating: 0, count: SwipeKeys.pointCount)
        var sum = 0.0
        for i in 0..<w.count {
            let fromEnd = Double(min(i, w.count - 1 - i))
            w[i] = 1 + tuning.endWeight * exp(-fromEnd / 6)
            sum += w[i]
        }
        weights = w.map { $0 / sum }
    }

    public var templateCount: Int { base.count + (second?.templates.count ?? 0) + (extras?.count ?? 0) }

    // MARK: - Building

    /// The most frequent words of [dict], best first, as template entries.
    static func dictionaryEntries(_ dict: MDict, limit: Int) -> [SwipeTemplates.Entry] {
        // Counting sort by quantised cost (lower = more frequent), stable by id.
        var byQ = [[Int32]](repeating: [], count: 256)
        for id in 0..<dict.size { byQ[dict.qOfId(id)].append(Int32(id)) }
        var out: [SwipeTemplates.Entry] = []
        out.reserveCapacity(limit)
        for (q, ids) in byQ.enumerated() {
            for id in ids {
                if out.count >= limit { return out }
                if dict.isOffensiveId(Int(id)) { continue }
                out.append(SwipeTemplates.Entry(ref: id, word: dict.wordOf(Int(id)), logProb: Float(MDict.dequantize(q))))
            }
        }
        return out
    }

    /// Opens the cached paths at [cacheURL], building the file first when it is missing or was made from another
    /// dictionary. Slow the first time (seconds): call it off the main thread.
    public static func open(dict: MDict, dictBytes: Int, cacheURL: URL, layout: LetterLayout = .qwerty) -> SwipeDecoder? {
        let keys = SwipeKeys(layout: layout)
        guard let t = templates(dict: dict, dictBytes: dictBytes, cacheURL: cacheURL, keys: keys, layout: layout) else { return nil }
        return SwipeDecoder(dict: dict, keys: keys, base: t)
    }

    /// Like [open], and the second language's words too: their paths are made on [layout] (the first language's
    /// keys; letters without a key there, like ñ, fold to their base key) and kept in their own file.
    public static func openBlended(
        dict: MDict, dictBytes: Int, cacheURL: URL, layout: LetterLayout = .qwerty,
        secondDict: MDict, secondBytes: Int, secondCacheURL: URL
    ) -> SwipeDecoder? {
        guard let decoder = open(dict: dict, dictBytes: dictBytes, cacheURL: cacheURL, layout: layout) else { return nil }
        if let t = templates(dict: secondDict, dictBytes: secondBytes, cacheURL: secondCacheURL, keys: decoder.keys, layout: layout) {
            decoder.second = (secondDict, t)
        }
        return decoder
    }

    /// The cache file of [language]'s word paths on [layout]: swipe_<id>.bin on its own layout, and
    /// swipe_<id>@<layout code>.bin on another language's layout (a blend).
    public static func cacheFileName(language: Language, on layout: LetterLayout) -> String {
        if layout == language.layout { return "swipe_\(language.id).bin" }
        return "swipe_\(language.id)@\(String(layout.code, radix: 16)).bin"
    }

    /// The word paths of [dict] on [keys], read from [cacheURL] (memory-mapped) or built into it first.
    private static func templates(dict: MDict, dictBytes: Int, cacheURL: URL, keys: SwipeKeys, layout: LetterLayout) -> SwipeTemplates? {
        var identity = SwipeIdentity(dictWords: dict.size, dictBytes: dictBytes, wordLimit: wordLimit)
        identity.layoutCode = layout.code
        if let store = try? ByteStore(mapping: cacheURL.path), let t = SwipeTemplates(store: store), t.identity == identity, t.count > 0 {
            return t
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temp = cacheURL.appendingPathExtension("part")
        try? fm.removeItem(at: temp)
        guard fm.createFile(atPath: temp.path, contents: nil), let handle = try? FileHandle(forWritingTo: temp) else { return nil }
        SwipeTemplates.write(entries: dictionaryEntries(dict, limit: wordLimit), keys: keys, identity: identity) { handle.write($0) }
        try? handle.close()
        try? fm.removeItem(at: cacheURL)
        guard (try? fm.moveItem(at: temp, to: cacheURL)) != nil else { return nil }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = cacheURL
        try? url.setResourceValues(values)
        guard let store = try? ByteStore(mapping: cacheURL.path) else { return nil }
        return SwipeTemplates(store: store)
    }

    /// The user's own known words, swipeable too (small: built in memory).
    public func setLearnedWords(_ words: [(word: String, logProb: Double)]) {
        extraWords = words.map(\.word)
        let entries = words.enumerated().map { SwipeTemplates.Entry(ref: Int32($0.offset), word: $0.element.word, logProb: Float($0.element.logProb)) }
        extras = entries.isEmpty ? nil : SwipeTemplates.inMemory(entries: entries, keys: keys, identity: SwipeIdentity(dictWords: 0, dictBytes: 0, wordLimit: 0))
    }

    // MARK: - Decoding

    /// Best candidates for a swipe given in key-area points on a board [width] points wide. Empty for taps and
    /// tiny wobbles. With [preview] (while the finger is still moving) it only looks at the most frequent words
    /// for the start and end keys and returns the best one, for speed.
    public func decode(_ path: [KeyPoint], width: Double, maxResults: Int = 16, preview: Bool = false) -> [Candidate] {
        let kw = keys.keyWidth
        // Onto the reference board; drop points closer than half a point to the previous one.
        var xs: [Double] = [], ys: [Double] = []
        for p in path {
            let r = SwipeKeys.toReference(p, width: width, columns: keys.columns)
            if let lx = xs.last, let ly = ys.last, (r.x - lx) * (r.x - lx) + (r.y - ly) * (r.y - ly) < 0.25 { continue }
            xs.append(r.x)
            ys.append(r.y)
        }
        guard xs.count >= 2 else { return [] }
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let startKey = keys.nearest(xs[0], ys[0])
        let endKey = keys.nearest(xs[xs.count - 1], ys[ys.count - 1])
        let bboxDiag = ((maxX - minX) * (maxX - minX) + (maxY - minY) * (maxY - minY)).squareRoot()
        var rx: [Double] = [], ry: [Double] = []
        let gLen = SwipeKeys.resample(xs, ys, count: SwipeKeys.pointCount, outX: &rx, outY: &ry)
        // A one-key movement is a tap or a wobble, not a swipe.
        if gLen < kw || bboxDiag < 0.9 * kw { return [] }
        if startKey == endKey && bboxDiag < 1.4 * kw { return [] }

        // Normalised shape of the swipe.
        let n = SwipeKeys.pointCount
        let cx = rx.reduce(0, +) / Double(n), cy = ry.reduce(0, +) / Double(n)
        let gd = max(1.0, bboxDiag)
        let gnx = rx.map { ($0 - cx) / gd }, gny = ry.map { ($0 - cy) / gd }

        let radius = (preview ? tuning.previewEndpointRadius : tuning.endpointRadius) * kw
        let startKeys = keys.neighbours(rx[0], ry[0], radius)
        let endKeys = keys.neighbours(rx[n - 1], ry[n - 1], radius)

        var top = TopK(preview ? 1 : maxResults)
        let cap = preview ? tuning.previewBucketCap : Int.max
        let g = Gesture(rx: rx, ry: ry, gnx: gnx, gny: gny, length: gLen, minX: minX, minY: minY, maxX: maxX, maxY: maxY)
        // The user's own words, the first language, and the second language of a blend.
        let sets: [(set: SwipeTemplates?, learned: Bool, source: MDict, slot: Int)] = [
            (extras, true, dict, 0), (base, false, dict, 0), (second?.templates, false, second?.dict ?? dict, 1),
        ]
        for item in sets {
            guard let set = item.set else { continue }
            for a in startKeys {
                for b in endKeys {
                    scan(set, learned: item.learned, source: item.source, slot: item.slot, bucket: a * keys.count + b, cap: cap, g, kw, &top)
                }
            }
        }
        return top.items
    }

    private struct Gesture {
        let rx: [Double], ry: [Double], gnx: [Double], gny: [Double]
        let length: Double, minX: Double, minY: Double, maxX: Double, maxY: Double
    }

    private func scan(
        _ set: SwipeTemplates, learned: Bool, source: MDict, slot: Int, bucket: Int, cap: Int, _ g: Gesture, _ kw: Double,
        _ top: inout TopK
    ) {
        let n = SwipeKeys.pointCount
        let from = set.bucketStart(bucket)
        let to = min(set.bucketStart(bucket + 1), from + min(cap, Int.max - from))
        let tol = tuning.boundsTolerance * kw
        let invSigL2 = 1 / (2 * tuning.sigmaLocation * tuning.sigmaLocation)
        let invSigS2 = 1 / (2 * tuning.sigmaShape * tuning.sigmaShape)
        let invSigE2 = 1 / (2 * tuning.sigmaEnd * tuning.sigmaEnd)
        let invKw = 1 / kw
        let maxLocSum = tuning.maxMeanLocation * kw
        guard from < to else { return }
        for it in from..<to {
            let t = set.bucketItem(it)
            let ratio = g.length / set.length(t)
            if ratio < tuning.minLengthRatio || ratio > tuning.maxLengthRatio { continue }
            if abs(set.bound(t, 0) - g.minX) > tol || abs(set.bound(t, 1) - g.minY) > tol
                || abs(set.bound(t, 2) - g.maxX) > tol || abs(set.bound(t, 3) - g.maxY) > tol { continue }
            let lp = set.logProb(t)
            let lpTerm = tuning.lambda * lp
            let thresh = top.threshold
            let tcx = set.centroidX(t), tcy = set.centroidY(t), td = set.diag(t)
            let invTd = 1 / td
            var locSum = 0.0, shapeSum = 0.0
            var pruned = false
            for i in 0..<n {
                let tx = set.pointX(t, i), ty = set.pointY(t, i)
                let dx = g.rx[i] - tx, dy = g.ry[i] - ty
                locSum += weights[i] * (dx * dx + dy * dy).squareRoot()
                let sx = (tx - tcx) * invTd - g.gnx[i]
                let sy = (ty - tcy) * invTd - g.gny[i]
                shapeSum += (sx * sx + sy * sy).squareRoot()
                if i == 20 || i == 40 {
                    // The final mean location can only be >= this partial sum.
                    let lm = locSum * invKw
                    if locSum > maxLocSum || lpTerm - lm * lm * invSigL2 < thresh {
                        pruned = true
                        break
                    }
                }
            }
            if pruned { continue }
            let loc = locSum * invKw
            if loc > tuning.maxMeanLocation { continue }
            let shape = shapeSum / Double(n) * td * invKw
            // The finger lands on the first and lifts on the last key precisely: score both ends on their own.
            let e0x = (g.rx[0] - set.pointX(t, 0)) * invKw, e0y = (g.ry[0] - set.pointY(t, 0)) * invKw
            let e1x = (g.rx[n - 1] - set.pointX(t, n - 1)) * invKw, e1y = (g.ry[n - 1] - set.pointY(t, n - 1)) * invKw
            let endTerm = (e0x * e0x + e0y * e0y + e1x * e1x + e1y * e1y) * invSigE2
            let geo = -(loc * loc * invSigL2 + shape * shape * invSigS2 + endTerm)
            let score = geo + lpTerm
            if score > top.threshold {
                let ref = set.ref(t)
                let word = learned ? (ref < extraWords.count ? extraWords[ref] : "") : source.wordOf(ref)
                if !word.isEmpty {
                    top.offer(Candidate(word: word, id: learned ? -1 : ref, geo: geo, logProb: lp, learned: learned, slot: slot), score: score)
                }
            }
        }
    }

    /// Best-first list of fixed size, one entry per word.
    private struct TopK {
        let k: Int
        private(set) var items: [Candidate] = []
        private var scores: [Double] = []

        init(_ k: Int) { self.k = k }

        var threshold: Double { items.count < k ? -Double.infinity : scores[scores.count - 1] }

        mutating func offer(_ c: Candidate, score: Double) {
            if let i = items.firstIndex(where: { $0.word == c.word }) {
                if score <= scores[i] { return }
                items.remove(at: i)
                scores.remove(at: i)
            }
            var at = items.count
            while at > 0 && scores[at - 1] < score { at -= 1 }
            items.insert(c, at: at)
            scores.insert(score, at: at)
            if items.count > k {
                items.removeLast()
                scores.removeLast()
            }
        }
    }
}
