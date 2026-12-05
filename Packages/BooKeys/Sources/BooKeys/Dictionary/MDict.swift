// SPDX-License-Identifier: GPL-3.0-or-later
// Reader for BooBoard's MDICT dictionary (the same file format as the Android app; see its
// lib/src/engine/dictionary/mdict_format.dart). iOS ships the raw "MDCT" payload, memory-mapped, so the
// 6 MB file costs almost nothing of the keyboard's small memory allowance.
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation

public enum MDictError: Error, Equatable {
    case cannotOpen
    case notAnMDict
    case truncated
    case unsupportedVersion(Int)
}

/// Read-only bytes: either a memory-mapped file or an owned buffer (tests).
final class ByteStore {
    let base: UnsafeRawPointer
    let count: Int
    private let release: () -> Void

    init(mapping path: String) throws {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { throw MDictError.cannotOpen }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_size > 0 else { throw MDictError.cannotOpen }
        let size = Int(info.st_size)
        guard let p = mmap(nil, size, PROT_READ, MAP_PRIVATE, fd, 0), p != MAP_FAILED else {
            throw MDictError.cannotOpen
        }
        base = UnsafeRawPointer(p)
        count = size
        release = { munmap(p, size) }
    }

    init(bytes: [UInt8]) {
        let p = UnsafeMutableRawPointer.allocate(byteCount: max(1, bytes.count), alignment: 8)
        bytes.withUnsafeBytes { src in
            if let s = src.baseAddress { p.copyMemory(from: s, byteCount: bytes.count) }
        }
        base = UnsafeRawPointer(p)
        count = bytes.count
        release = { p.deallocate() }
    }

    deinit { release() }

    // Aligned reads (the swipe cache keeps its sections 4-byte aligned; the store's base is page-aligned or 8).
    @inline(__always) func i16(_ o: Int) -> Int16 { base.load(fromByteOffset: o, as: Int16.self) }
    @inline(__always) func i32(_ o: Int) -> Int32 { base.load(fromByteOffset: o, as: Int32.self) }
    @inline(__always) func f32(_ o: Int) -> Float { base.load(fromByteOffset: o, as: Float.self) }

    @inline(__always) func u8(_ o: Int) -> Int { Int(base.load(fromByteOffset: o, as: UInt8.self)) }
    @inline(__always) func u16(_ o: Int) -> Int { u8(o) | (u8(o + 1) << 8) }
    @inline(__always) func u24(_ o: Int) -> Int { u8(o) | (u8(o + 1) << 8) | (u8(o + 2) << 16) }
    @inline(__always) func u32(_ o: Int) -> Int { u24(o) | (u8(o + 3) << 24) }
}

/// A dictionary: a packed trie over folded keys, the display spellings, next-word pairs and fixed corrections.
public final class MDict {
    static let wordIndexStride = 64
    static let nodeTerminal = 1
    static let nodeOffensive = 2

    public let language: String
    public let foldsAccents: Bool
    /// Number of words.
    public let size: Int
    /// Typed (folded) -> replacement, e.g. "dont" -> "don't", "i" -> "I".
    public let corrections: [String: String]

    private let store: ByteStore
    private let trie: Int          // section offsets inside the store
    let rootNode: Int
    private let words: Int
    private let wordIndex: Int
    private let bigramCounts: Int
    private let bigramData: Int
    private let bigramStart: [UInt32]

    /// Opens a raw MDCT file by memory-mapping it.
    public convenience init(path: String) throws {
        try self.init(store: ByteStore(mapping: path))
    }

    /// Reads raw MDCT bytes held in memory.
    public convenience init(bytes: [UInt8]) throws {
        try self.init(store: ByteStore(bytes: bytes))
    }

    init(store s: ByteStore) throws {
        guard s.count >= 37 else { throw MDictError.truncated }
        guard s.u8(0) == 0x4D, s.u8(1) == 0x44, s.u8(2) == 0x43, s.u8(3) == 0x54 else { throw MDictError.notAnMDict }
        guard s.u8(4) == 1 else { throw MDictError.unsupportedVersion(s.u8(4)) }
        let flags = s.u8(5)
        let n = s.u32(8)
        let trieLen = s.u32(12)
        let rootOffset = s.u32(16)
        let wordsLen = s.u32(20)
        let bigramLen = s.u32(28)
        let corrLen = s.u32(32)
        let langLen = s.u8(36)
        guard 37 + langLen <= s.count else { throw MDictError.truncated }
        var lang = ""
        for i in 0..<langLen { lang.append(Character(UnicodeScalar(UInt8(s.u8(37 + i))))) }

        var pos = 37 + langLen
        func take(_ len: Int) throws -> Int {
            guard len >= 0, pos + len <= s.count else { throw MDictError.truncated }
            defer { pos += len }
            return pos
        }
        let trieAt = try take(trieLen)
        let wordsAt = try take(wordsLen)
        let indexAt = try take(4 * ((n + Self.wordIndexStride - 1) / Self.wordIndexStride + 1))
        let countsAt = try take(n)
        let bigramAt = try take(bigramLen)
        let corrAt = try take(corrLen)
        guard rootOffset < trieLen else { throw MDictError.truncated }

        var corr: [String: String] = [:]
        if corrLen > 0 {
            let bytes = UnsafeRawBufferPointer(start: s.base + corrAt, count: corrLen)
            let text = String(decoding: bytes, as: UTF8.self)
            for line in text.split(separator: "\n") {
                if let tab = line.firstIndex(of: "\t") {
                    corr[String(line[..<tab])] = String(line[line.index(after: tab)...])
                }
            }
        }

        var starts = [UInt32](repeating: 0, count: n + 1)
        var total: UInt32 = 0
        for i in 0..<n {
            starts[i] = total
            total += UInt32(s.u8(countsAt + i))
        }
        starts[n] = total
        guard Int(total) * 4 <= bigramLen else { throw MDictError.truncated }

        store = s
        language = lang
        foldsAccents = flags & 1 != 0
        size = n
        corrections = corr
        trie = trieAt
        rootNode = rootOffset
        words = wordsAt
        wordIndex = indexAt
        bigramCounts = countsAt
        bigramData = bigramAt
        bigramStart = starts
    }

    // MARK: - Trie

    @inline(__always) func isTerminal(_ node: Int) -> Bool { store.u8(trie + node) & Self.nodeTerminal != 0 }
    @inline(__always) func childCount(_ node: Int) -> Int { store.u8(trie + node + 1) }
    /// Lowest quantised cost of any word below (and at) [node].
    @inline(__always) func bestQ(_ node: Int) -> Int { store.u8(trie + node + 2) }
    @inline(__always) func wordIdOf(_ node: Int) -> Int { store.u24(trie + node + 3) }
    @inline(__always) func qOfNode(_ node: Int) -> Int { store.u8(trie + node + 6) }

    @inline(__always) private func entriesStart(_ node: Int) -> Int {
        node + 3 + (isTerminal(node) ? 4 : 0)
    }

    @inline(__always) func childChar(_ node: Int, _ index: Int) -> Int { store.u16(trie + entriesStart(node) + index * 5) }
    @inline(__always) func childNode(_ node: Int, _ index: Int) -> Int { store.u24(trie + entriesStart(node) + index * 5 + 2) }

    /// The child of [node] for UTF-16 unit [char], or -1.
    func findChild(_ node: Int, _ char: Int) -> Int {
        let count = childCount(node)
        if count == 0 { return -1 }
        let start = trie + entriesStart(node)
        var lo = 0
        var hi = count - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let o = start + mid * 5
            let c = store.u16(o)
            if c == char { return store.u24(o + 2) }
            if c < char { lo = mid + 1 } else { hi = mid - 1 }
        }
        return -1
    }

    func nodeForKey(_ key: [UInt16]) -> Int {
        var node = rootNode
        for unit in key {
            node = findChild(node, Int(unit))
            if node < 0 { return -1 }
        }
        return node
    }

    /// Folds [word] the way this dictionary's keys are folded.
    public func fold(_ word: String) -> String { TextFold.key(word, stripAccents: foldsAccents) }

    /// Word id of [word] (any case or accents), or -1.
    public func idOf(_ word: String) -> Int {
        let node = nodeForKey(Array(fold(word).utf16))
        return node >= 0 && isTerminal(node) ? wordIdOf(node) : -1
    }

    // MARK: - Words

    private func recordOffset(_ id: Int) -> Int {
        var o = words + store.u32(wordIndex + (id / Self.wordIndexStride) * 4)
        var i = id - id % Self.wordIndexStride
        while i < id {
            o += 3 + store.u8(o)
            i += 1
        }
        return o
    }

    /// Display spelling of word [id].
    public func wordOf(_ id: Int) -> String {
        let o = recordOffset(id)
        let len = store.u8(o)
        return String(decoding: UnsafeRawBufferPointer(start: store.base + o + 3, count: len), as: UTF8.self)
    }

    func qOfId(_ id: Int) -> Int { store.u8(recordOffset(id) + 1) }

    /// Ids of the [n] most frequent words, most frequent first.
    func mostFrequent(_ n: Int) -> [Int] {
        var byQ = [[Int]](repeating: [], count: 256)
        var o = words
        for id in 0..<size {
            byQ[store.u8(o + 1)].append(id)
            o += 3 + store.u8(o)
        }
        return Array(byQ.joined().prefix(n))
    }
    func isOffensiveId(_ id: Int) -> Bool { store.u8(recordOffset(id) + 2) & 1 != 0 }

    /// Log probability of [word] on its own, or nil when unknown.
    public func logProb(_ word: String) -> Double? {
        let node = nodeForKey(Array(fold(word).utf16))
        guard node >= 0, isTerminal(node) else { return nil }
        return Self.dequantize(qOfNode(node))
    }

    // MARK: - Next words

    /// Words that often follow word [id], as (id, log probability).
    func successors(_ id: Int) -> [(id: Int, logProb: Double)] {
        guard id >= 0, id < size else { return [] }
        let start = Int(bigramStart[id]), end = Int(bigramStart[id + 1])
        var out: [(id: Int, logProb: Double)] = []
        out.reserveCapacity(end - start)
        for i in start..<end {
            let o = bigramData + i * 4
            out.append((store.u24(o), Self.dequantize(store.u8(o + 3))))
        }
        return out
    }

    /// P(next | previous) when the pair is in the dictionary.
    func bigramBetween(_ previousId: Int, _ nextId: Int) -> Double? {
        guard previousId >= 0, previousId < size, nextId >= 0 else { return nil }
        var lo = Int(bigramStart[previousId])
        var hi = Int(bigramStart[previousId + 1]) - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let o = bigramData + mid * 4
            let id = store.u24(o)
            if id == nextId { return Self.dequantize(store.u8(o + 3)) }
            if id < nextId { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }

    static func dequantize(_ q: Int) -> Double { -Double(q) * 0.1 }
}
