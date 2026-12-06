// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The emoji the user used last (newest first) and the skin tone chosen for each emoji.
public struct EmojiRecents: Equatable, Sendable {
    /// Most emoji kept in the Recent section.
    public static let maxRecent = 32

    /// What was inserted, newest first (a toned emoji is kept with its tone).
    public private(set) var recent: [String] = []
    /// The tone (1 light ... 5 dark) chosen for an emoji, by its base form. A missing entry means the base form.
    public private(set) var tones: [String: Int] = [:]
    /// Changed since it was last written.
    public var dirty = false

    public init() {}

    /// [emoji] was inserted: it goes to the front, once, and the list stays at [maxRecent].
    public mutating func use(_ emoji: String) {
        guard !emoji.isEmpty else { return }
        recent.removeAll { $0 == emoji }
        recent.insert(emoji, at: 0)
        if recent.count > Self.maxRecent { recent.removeLast(recent.count - Self.maxRecent) }
        dirty = true
    }

    /// The tone for the emoji whose base form is [base]: 0 for the base form itself.
    public func tone(forBase base: String) -> Int { tones[base] ?? 0 }

    /// Remembers [tone] (0...5) for the emoji whose base form is [base].
    public mutating func setTone(_ tone: Int, forBase base: String) {
        let t = min(max(tone, 0), 5)
        if t == 0 { tones[base] = nil } else { tones[base] = t }
        dirty = true
    }

    private struct Stored: Codable {
        var v: Int
        var recent: [String]
        var tones: [String: Int]
    }

    public func encode() -> Data {
        (try? JSONEncoder().encode(Stored(v: 1, recent: recent, tones: tones))) ?? Data()
    }

    /// Reads what [encode] wrote; anything unreadable gives an empty list.
    public static func decode(_ data: Data?) -> EmojiRecents {
        var out = EmojiRecents()
        guard let data, let stored = try? JSONDecoder().decode(Stored.self, from: data), stored.v == 1 else { return out }
        out.recent = Array(stored.recent.filter { !$0.isEmpty }.prefix(maxRecent))
        out.tones = stored.tones.filter { (1...5).contains($0.value) }
        return out
    }

    public var isEmpty: Bool { recent.isEmpty && tones.isEmpty }
}

/// Keeps [EmojiRecents] in `emoji_recent.json` in the keyboard's own private storage (the same protection as the
/// learned words: encrypted until the first unlock, left out of backups).
public final class EmojiRecentsStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static func standard() -> EmojiRecentsStore? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return EmojiRecentsStore(url: dir.appendingPathComponent("emoji_recent.json"))
    }

    public func load() -> EmojiRecents {
        EmojiRecents.decode(try? Data(contentsOf: url))
    }

    /// Writes [recents] if it changed. Returns false when it could not be written (it stays changed).
    @discardableResult
    public func save(_ recents: inout EmojiRecents) -> Bool {
        guard recents.dirty else { return true }
        let ok = recents.isEmpty ? PrivateFile.remove(url) : PrivateFile.write(recents.encode(), to: url)
        if ok { recents.dirty = false }
        return ok
    }
}
