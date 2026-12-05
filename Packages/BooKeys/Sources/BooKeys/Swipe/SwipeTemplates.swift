// SPDX-License-Identifier: GPL-3.0-or-later
// Word paths ("templates") for swipe typing: every word becomes the path through its keys' centres, resampled to
// 64 points, stored compactly and indexed by (first key, last key). A port of the Android app's
// template_index.dart, written to a file once and then read memory-mapped, so the 60,000 paths cost almost
// nothing of the keyboard's memory.
//
// File layout (little-endian; m templates, k keys):
//   points      m * 64 * 2 Int16   (coordinate * 16)
//   length      m Float32          path length
//   centroidX   m Float32
//   centroidY   m Float32
//   diag        m Float32          bounding-box diagonal
//   bounds      m * 4 Float32      minX, minY, maxX, maxY
//   logProb     m Float32
//   ref         m Int32            dictionary word id (or index into a word list)
//   bucketStart (k * k + 1) Int32  templates of bucket first*k+last are bucketItems[start[b] ..< start[b+1]]
//   bucketItems m Int32            most frequent first
//   trailer     64 bytes           "BOOSWIP1", version, m, k, identity
import Foundation

/// What a template file was made from; a file made from anything else is rebuilt.
public struct SwipeIdentity: Equatable {
    public var version: UInt32 = 1
    public var dictWords: UInt32
    public var dictBytes: UInt32
    public var wordLimit: UInt32
    public var referenceWidthMilli = UInt32(SwipeKeys.referenceWidth * 1000)
    /// [LetterLayout.code] of the layout the paths were made on.
    public var layoutCode: UInt32 = 0

    public init(dictWords: Int, dictBytes: Int, wordLimit: Int) {
        self.dictWords = UInt32(truncatingIfNeeded: dictWords)
        self.dictBytes = UInt32(truncatingIfNeeded: dictBytes)
        self.wordLimit = UInt32(truncatingIfNeeded: wordLimit)
    }
}

final class SwipeTemplates {
    static let quant = 16.0
    static let trailerSize = 64
    static let magic: [UInt8] = Array("BOOSWIP1".utf8)

    let store: ByteStore
    let count: Int
    let keyCount: Int
    let identity: SwipeIdentity

    private let pointsAt = 0
    private let lengthAt: Int, cxAt: Int, cyAt: Int, diagAt: Int, boundsAt: Int, logProbAt: Int, refAt: Int
    private let bucketStartAt: Int, bucketItemsAt: Int

    static func expectedSize(count m: Int, keys k: Int) -> Int {
        m * SwipeKeys.pointCount * 4 + m * 4 * 7 + m * 16 + (k * k + 1) * 4 + trailerSize
    }

    init?(store: ByteStore) {
        guard store.count >= Self.trailerSize else { return nil }
        let t = store.count - Self.trailerSize
        for (i, b) in Self.magic.enumerated() where store.u8(t + i) != Int(b) { return nil }
        let m = store.u32(t + 12), k = store.u32(t + 16)
        guard store.u32(t + 8) == 1, k > 0, k <= 64, Self.expectedSize(count: m, keys: k) == store.count else { return nil }
        var id = SwipeIdentity(dictWords: store.u32(t + 20), dictBytes: store.u32(t + 24), wordLimit: store.u32(t + 28))
        id.referenceWidthMilli = UInt32(store.u32(t + 32))
        id.layoutCode = UInt32(truncatingIfNeeded: store.u32(t + 36))
        self.store = store
        count = m
        keyCount = k
        identity = id
        var at = m * SwipeKeys.pointCount * 4
        func next(_ bytes: Int) -> Int { defer { at += bytes }; return at }
        lengthAt = next(m * 4)
        cxAt = next(m * 4)
        cyAt = next(m * 4)
        diagAt = next(m * 4)
        boundsAt = next(m * 16)
        logProbAt = next(m * 4)
        refAt = next(m * 4)
        bucketStartAt = next((k * k + 1) * 4)
        bucketItemsAt = next(m * 4)
    }

    @inline(__always) func pointX(_ t: Int, _ i: Int) -> Double {
        Double(store.i16(pointsAt + (t * SwipeKeys.pointCount + i) * 4)) / Self.quant
    }
    @inline(__always) func pointY(_ t: Int, _ i: Int) -> Double {
        Double(store.i16(pointsAt + (t * SwipeKeys.pointCount + i) * 4 + 2)) / Self.quant
    }
    @inline(__always) func length(_ t: Int) -> Double { Double(store.f32(lengthAt + t * 4)) }
    @inline(__always) func centroidX(_ t: Int) -> Double { Double(store.f32(cxAt + t * 4)) }
    @inline(__always) func centroidY(_ t: Int) -> Double { Double(store.f32(cyAt + t * 4)) }
    @inline(__always) func diag(_ t: Int) -> Double { Double(store.f32(diagAt + t * 4)) }
    @inline(__always) func bound(_ t: Int, _ j: Int) -> Double { Double(store.f32(boundsAt + t * 16 + j * 4)) }
    @inline(__always) func logProb(_ t: Int) -> Double { Double(store.f32(logProbAt + t * 4)) }
    @inline(__always) func ref(_ t: Int) -> Int { Int(store.i32(refAt + t * 4)) }
    @inline(__always) func bucketStart(_ b: Int) -> Int { Int(store.i32(bucketStartAt + b * 4)) }
    @inline(__always) func bucketItem(_ i: Int) -> Int { Int(store.i32(bucketItemsAt + i * 4)) }

    // MARK: - Writing

    struct Entry {
        let ref: Int32
        let word: String
        let logProb: Float
    }

    /// Writes templates for [entries] (most frequent first) through [sink]. Words without a path are skipped.
    static func write(entries: [Entry], keys: SwipeKeys, identity: SwipeIdentity, to sink: (Data) -> Void) {
        let n = SwipeKeys.pointCount
        var length: [Float] = [], cx: [Float] = [], cy: [Float] = [], diag: [Float] = []
        var bounds: [Float] = [], logProb: [Float] = [], refs: [Int32] = [], bucketOf: [Int] = []
        var chunk = Data()
        chunk.reserveCapacity(1 << 16)
        var rx: [Double] = [], ry: [Double] = []
        var seen = Set<String>()
        for e in entries {
            guard e.word.count <= 40, seen.insert(e.word.lowercased()).inserted, let path = keys.path(for: e.word), path.count >= 2 else { continue }
            let len = SwipeKeys.resample(path.map { keys.centerX[$0] }, path.map { keys.centerY[$0] }, count: n, outX: &rx, outY: &ry)
            var sx = 0.0, sy = 0.0
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for k in 0..<n {
                let x = rx[k], y = ry[k]
                sx += x; sy += y
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                var qx = Int16(clamping: Int((x * quant).rounded()))
                var qy = Int16(clamping: Int((y * quant).rounded()))
                withUnsafeBytes(of: &qx) { chunk.append(contentsOf: $0) }
                withUnsafeBytes(of: &qy) { chunk.append(contentsOf: $0) }
            }
            if chunk.count >= 1 << 16 {
                sink(chunk)
                chunk.removeAll(keepingCapacity: true)
            }
            length.append(Float(len))
            cx.append(Float(sx / Double(n)))
            cy.append(Float(sy / Double(n)))
            let dx = maxX - minX, dy = maxY - minY
            diag.append(Float(max(1.0, (dx * dx + dy * dy).squareRoot())))
            bounds.append(contentsOf: [Float(minX), Float(minY), Float(maxX), Float(maxY)])
            logProb.append(e.logProb)
            refs.append(e.ref)
            bucketOf.append(path[0] * keys.count + path[path.count - 1])
        }
        if !chunk.isEmpty { sink(chunk) }

        let m = refs.count, k = keys.count
        var bucketStart = [Int32](repeating: 0, count: k * k + 1)
        for b in bucketOf { bucketStart[b + 1] += 1 }
        for b in 0..<(k * k) { bucketStart[b + 1] += bucketStart[b] }
        var fill = bucketStart
        var items = [Int32](repeating: 0, count: m)
        for (i, b) in bucketOf.enumerated() {
            items[Int(fill[b])] = Int32(i)
            fill[b] += 1
        }

        func put<T>(_ array: [T]) { array.withUnsafeBytes { sink(Data($0)) } }
        put(length); put(cx); put(cy); put(diag); put(bounds); put(logProb); put(refs); put(bucketStart); put(items)

        var trailer = Data(magic)
        // Offsets 8: version, 12: m, 16: k, 20: dictionary words, 24: dictionary bytes, 28: word limit, 32: width,
        // 36: layout.
        for v in [UInt32(1), UInt32(m), UInt32(k), identity.dictWords, identity.dictBytes, identity.wordLimit, identity.referenceWidthMilli, identity.layoutCode] {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { trailer.append(contentsOf: $0) }
        }
        trailer.append(Data(count: trailerSize - trailer.count))
        sink(trailer)
    }

    /// Builds templates in memory (small sets, e.g. the user's own words).
    static func inMemory(entries: [Entry], keys: SwipeKeys, identity: SwipeIdentity) -> SwipeTemplates? {
        var bytes = [UInt8]()
        write(entries: entries, keys: keys, identity: identity) { bytes.append(contentsOf: $0) }
        return SwipeTemplates(store: ByteStore(bytes: bytes))
    }
}
