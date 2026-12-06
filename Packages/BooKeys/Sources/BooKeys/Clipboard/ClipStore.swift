// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// One saved piece of text.
public struct ClipItem: Equatable, Codable, Identifiable, Sendable {
    public let id: String
    public let text: String
    /// When it was copied, in seconds since 1970.
    public let time: Double
    public var pinned: Bool
}

/// BooBoard's own clipboard. iOS does not let a keyboard without Full Access read the system clipboard, so the
/// keyboard keeps its own list: the Copy button saves the text selected in the app, tapping an item pastes it.
/// The limits are the Android app's defaults: 30 items, an unpinned item is forgotten after an hour, a pinned one
/// stays until it is deleted.
public final class ClipStore {
    public static let maxItems = 30
    /// How long an unpinned item lives, in seconds.
    public static let expiry = 60.0 * 60.0
    /// Longest text kept for one item, in characters.
    public static let maxLength = 2_000

    public enum AddResult: Equatable, Sendable {
        case saved
        /// Saved, but cut to [maxLength] characters.
        case savedShortened
        /// Nothing to save: empty or only blanks.
        case empty
        /// The list is full of pinned items.
        case full
    }

    /// Newest first (pinned or not).
    public private(set) var items: [ClipItem]
    /// Changed since it was last written.
    public var dirty = false

    private let clock: () -> Double
    private var sequence = 0

    public init(items: [ClipItem] = [], clock: @escaping () -> Double = { Date().timeIntervalSince1970 }) {
        self.items = items
        self.clock = clock
    }

    /// What the list shows: pinned items first, then the rest, each newest first.
    public var ordered: [ClipItem] {
        items.filter { $0.pinned } + items.filter { !$0.pinned }
    }

    public var hasUnpinned: Bool { items.contains { !$0.pinned } }

    /// Saves [text]. The same text again moves to the top. When the list is full the oldest unpinned item goes.
    @discardableResult
    public func add(_ text: String) -> AddResult {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        let shortened = text.count > Self.maxLength
        let kept = shortened ? String(text.prefix(Self.maxLength)) : text
        let now = clock()
        prune()
        if let i = items.firstIndex(where: { $0.text == kept }) {
            let old = items.remove(at: i)
            items.insert(ClipItem(id: old.id, text: kept, time: now, pinned: old.pinned), at: 0)
        } else {
            while items.count >= Self.maxItems {
                guard let oldest = items.lastIndex(where: { !$0.pinned }) else { return .full }
                items.remove(at: oldest)
            }
            sequence += 1
            items.insert(ClipItem(id: "\(Int(now * 1000))-\(sequence)", text: kept, time: now, pinned: false), at: 0)
        }
        dirty = true
        return shortened ? .savedShortened : .saved
    }

    public func setPinned(_ id: String, _ pinned: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].pinned != pinned else { return }
        items[i].pinned = pinned
        dirty = true
    }

    public func delete(_ id: String) {
        let before = items.count
        items.removeAll { $0.id == id }
        if items.count != before { dirty = true }
    }

    /// "Clear unpinned": every item that is not pinned goes.
    public func clearUnpinned() {
        let before = items.count
        items.removeAll { !$0.pinned }
        if items.count != before { dirty = true }
    }

    /// Drops unpinned items older than [expiry]. Returns how many went.
    @discardableResult
    public func prune() -> Int {
        let cutoff = clock() - Self.expiry
        let before = items.count
        items.removeAll { !$0.pinned && $0.time < cutoff }
        let removed = before - items.count
        if removed > 0 { dirty = true }
        return removed
    }

    private struct Stored: Codable {
        var v: Int
        var items: [ClipItem]
    }

    public func encode() -> Data {
        (try? JSONEncoder().encode(Stored(v: 1, items: items))) ?? Data()
    }

    /// Reads what [encode] wrote (anything unreadable gives an empty list); expired items are dropped.
    public static func decode(_ data: Data?, clock: @escaping () -> Double = { Date().timeIntervalSince1970 }) -> ClipStore {
        let store = ClipStore(clock: clock)
        guard let data, let stored = try? JSONDecoder().decode(Stored.self, from: data), stored.v == 1 else { return store }
        store.items = stored.items
            .filter { !$0.text.isEmpty && $0.text.count <= maxLength }
            .prefix(maxItems).map { $0 }
        store.prune()
        store.dirty = false
        return store
    }
}

/// Keeps the clipboard in `clipboard.json` in the keyboard's own private storage (the same protection as the learned
/// words: encrypted until the first unlock, left out of backups). Nothing leaves the keyboard.
public final class ClipFileStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static func standard() -> ClipFileStore? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return ClipFileStore(url: dir.appendingPathComponent("clipboard.json"))
    }

    public func load() -> ClipStore {
        ClipStore.decode(try? Data(contentsOf: url))
    }

    /// Writes [store] if it changed (no file at all when it is empty). Returns false when it could not be written.
    @discardableResult
    public func save(_ store: ClipStore) -> Bool {
        guard store.dirty else { return true }
        let ok = store.items.isEmpty ? PrivateFile.remove(url) : PrivateFile.write(store.encode(), to: url)
        if ok { store.dirty = false }
        return ok
    }
}
