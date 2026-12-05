// SPDX-License-Identifier: GPL-3.0-or-later
// What BooBoard has learned from the user's typing: word and word-pair counts that fade over time, plus the
// "never suggest" list. Same rules and the same JSON shape as the Android app's learned_data.dart.
import Foundation

public final class LearnedData {
    /// Counts lose half their weight every this many days.
    public static let halfLifeDays = 90.0
    public static let maxWords = 6000
    public static let maxBigrams = 12000
    /// A word becomes "known" after this many uses.
    public static let commitsToKnow = 2
    static let formatVersion = 1

    public struct Word: Equatable {
        public var surface: String
        /// Total uses (not faded): decides when a new word becomes known.
        public var commits: Int
        /// Faded usage score as of [day].
        public var score: Double
        public var day: Int
        /// Not in the dictionary when first seen.
        public var novel: Bool

        public func scoreAt(_ today: Int) -> Double { score * LearnedData.decay(today - day) }
    }

    public struct Pair: Equatable {
        public var score: Double
        public var day: Int

        public func scoreAt(_ today: Int) -> Double { score * LearnedData.decay(today - day) }
    }

    /// folded word -> usage.
    public private(set) var words: [String: Word] = [:]
    /// folded previous word -> folded next word -> usage.
    public private(set) var bigrams: [String: [String: Pair]] = [:]
    /// Folded words that must never be suggested.
    public var blocked: Set<String> = [] {
        didSet { dirty = true }
    }

    private var bigramCount = 0
    /// Changed since the last save.
    public var dirty = false

    public init() {}

    public var isEmpty: Bool { words.isEmpty && bigrams.isEmpty && blocked.isEmpty }

    static func decay(_ ageDays: Int) -> Double { ageDays <= 0 ? 1 : pow(0.5, Double(ageDays) / halfLifeDays) }

    public func isConfirmed(_ key: String) -> Bool { (words[key]?.commits ?? 0) >= Self.commitsToKnow }

    public func bigramScore(_ previous: String, _ key: String, _ today: Int) -> Double {
        bigrams[previous]?[key]?.scoreAt(today) ?? 0
    }

    public func commitWord(_ key: String, surface: String, today: Int, novel: Bool) {
        if var w = words[key] {
            w.score = w.scoreAt(today) + 1
            w.day = today
            w.commits += 1
            // Prefer the lower-case spelling: capitals at the start of a sentence are noise.
            if w.surface != w.surface.lowercased() && surface == surface.lowercased() { w.surface = surface }
            words[key] = w
        } else {
            words[key] = Word(surface: surface, commits: 1, score: 1, day: today, novel: novel)
        }
        dirty = true
        if words.count > Self.maxWords + Self.maxWords / 10 { pruneWords(today) }
    }

    public func commitBigram(_ previous: String, _ key: String, today: Int) {
        var inner = bigrams[previous] ?? [:]
        if var b = inner[key] {
            b.score = b.scoreAt(today) + 1
            b.day = today
            inner[key] = b
        } else {
            inner[key] = Pair(score: 1, day: today)
            bigramCount += 1
        }
        bigrams[previous] = inner
        dirty = true
        if bigramCount > Self.maxBigrams + Self.maxBigrams / 10 { pruneBigrams(today) }
    }

    /// Forgets a word and every pair it is part of.
    public func removeWord(_ key: String) {
        var changed = words.removeValue(forKey: key) != nil
        if let removed = bigrams.removeValue(forKey: key) {
            bigramCount -= removed.count
            changed = true
        }
        for (outer, var inner) in bigrams where inner[key] != nil {
            inner.removeValue(forKey: key)
            bigramCount -= 1
            bigrams[outer] = inner.isEmpty ? nil : inner
            changed = true
        }
        if changed { dirty = true }
    }

    public func clear() {
        words.removeAll()
        bigrams.removeAll()
        blocked.removeAll()
        bigramCount = 0
        dirty = true
    }

    private func pruneWords(_ today: Int) {
        let sorted = words.sorted { $0.value.scoreAt(today) < $1.value.scoreAt(today) }
        for entry in sorted.prefix(max(0, words.count - Self.maxWords)) { words.removeValue(forKey: entry.key) }
    }

    private func pruneBigrams(_ today: Int) {
        var all: [(String, String, Double)] = []
        for (outer, inner) in bigrams {
            for (key, pair) in inner { all.append((outer, key, pair.scoreAt(today))) }
        }
        all.sort { $0.2 < $1.2 }
        for item in all.prefix(max(0, all.count - Self.maxBigrams)) {
            bigrams[item.0]?.removeValue(forKey: item.1)
            if bigrams[item.0]?.isEmpty == true { bigrams[item.0] = nil }
        }
        bigramCount = bigrams.values.reduce(0) { $0 + $1.count }
    }

    // MARK: - Saving

    /// JSON: {"v":1,"w":[[key,surface,commits,score,day,novel]],"b":[[previous,key,score,day]],"x":[blocked]}.
    public func encode() -> Data {
        func round3(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
        let json: [String: Any] = [
            "v": Self.formatVersion,
            "w": words.map { [$0.key, $0.value.surface, $0.value.commits, round3($0.value.score), $0.value.day, $0.value.novel ? 1 : 0] as [Any] },
            "b": bigrams.flatMap { outer in outer.value.map { [outer.key, $0.key, round3($0.value.score), $0.value.day] as [Any] } },
            "x": Array(blocked),
        ]
        return (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
    }

    /// Reads saved bytes; corrupt or unknown data gives empty data.
    public static func decode(_ data: Data?) -> LearnedData {
        let out = LearnedData()
        guard let data, !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["v"] as? Int) == formatVersion else { return out }
        for row in json["w"] as? [[Any]] ?? [] {
            guard row.count >= 6, let key = row[0] as? String, let surface = row[1] as? String,
                  let commits = (row[2] as? NSNumber)?.intValue, let score = (row[3] as? NSNumber)?.doubleValue,
                  let day = (row[4] as? NSNumber)?.intValue else { return LearnedData() }
            out.words[key] = Word(surface: surface, commits: commits, score: score, day: day, novel: (row[5] as? NSNumber)?.intValue == 1)
        }
        for row in json["b"] as? [[Any]] ?? [] {
            guard row.count >= 4, let previous = row[0] as? String, let key = row[1] as? String,
                  let score = (row[2] as? NSNumber)?.doubleValue, let day = (row[3] as? NSNumber)?.intValue else { return LearnedData() }
            out.bigrams[previous, default: [:]][key] = Pair(score: score, day: day)
            out.bigramCount += 1
        }
        out.blocked = Set(json["x"] as? [String] ?? [])
        out.dirty = false
        return out
    }
}

/// Keeps learned data in one file in the keyboard's own private storage. iOS encrypts it with the phone's passcode;
/// it is left out of iCloud and computer backups, so it never leaves the phone.
public final class LearnedStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// learned_en.json in the keyboard's own Application Support folder.
    public static func standard(language: String = "en") -> LearnedStore? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return LearnedStore(url: dir.appendingPathComponent("learned_\(language).json"))
    }

    public func load() -> LearnedData {
        LearnedData.decode(try? Data(contentsOf: url))
    }

    /// Writes [data] if it changed. Returns false when it could not be written (it stays dirty).
    @discardableResult
    public func save(_ data: LearnedData) -> Bool {
        guard data.dirty else { return true }
        do {
            if data.isEmpty {
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            } else {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                #if os(iOS)
                try data.encode().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                #else
                try data.encode().write(to: url, options: [.atomic])
                #endif
                var copy = url
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? copy.setResourceValues(values)
            }
            data.dirty = false
            return true
        } catch {
            return false
        }
    }
}
