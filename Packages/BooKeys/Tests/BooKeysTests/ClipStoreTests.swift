// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest
@testable import BooKeys

/// BooBoard's own clipboard: limits, pins, expiry, the saved file.
final class ClipStoreTests: XCTestCase {
    /// A clock the tests move by hand.
    final class Clock {
        var now = 1_000_000.0
        func read() -> Double { now }
    }

    private func make() -> (ClipStore, Clock) {
        let clock = Clock()
        return (ClipStore(clock: { clock.read() }), clock)
    }

    func testAddAndOrder() {
        let (store, clock) = make()
        XCTAssertEqual(store.add("one"), .saved)
        clock.now += 1
        store.add("two")
        clock.now += 1
        store.add("three")
        XCTAssertEqual(store.ordered.map(\.text), ["three", "two", "one"], "newest first")
        XCTAssertTrue(store.dirty)
    }

    func testSameTextMovesToTheTop() {
        let (store, clock) = make()
        store.add("one"); clock.now += 1
        store.add("two"); clock.now += 1
        let id = store.items.last!.id
        store.setPinned(id, true)
        store.add("one")
        XCTAssertEqual(store.items.map(\.text), ["one", "two"])
        XCTAssertEqual(store.items.count, 2, "no copy")
        XCTAssertTrue(store.items[0].pinned, "the pin stays")
        XCTAssertEqual(store.items[0].id, id)
    }

    func testPinnedItemsComeFirst() {
        let (store, clock) = make()
        for t in ["a", "b", "c", "d"] { store.add(t); clock.now += 1 }
        store.setPinned(store.items.first { $0.text == "a" }!.id, true)
        store.setPinned(store.items.first { $0.text == "c" }!.id, true)
        XCTAssertEqual(store.ordered.map(\.text), ["c", "a", "d", "b"])
        store.setPinned(store.items.first { $0.text == "c" }!.id, false)
        XCTAssertEqual(store.ordered.map(\.text), ["a", "d", "c", "b"])
        XCTAssertTrue(store.hasUnpinned)
    }

    func testBlankTextIsNotSaved() {
        let (store, _) = make()
        XCTAssertEqual(store.add(""), .empty)
        XCTAssertEqual(store.add("  \n\t "), .empty)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.dirty)
        XCTAssertEqual(store.add("  keeps spaces  "), .saved)
        XCTAssertEqual(store.items[0].text, "  keeps spaces  ", "nothing is trimmed")
    }

    func testLongTextIsCut() {
        let (store, _) = make()
        XCTAssertEqual(store.add(String(repeating: "x", count: 2_000)), .saved)
        XCTAssertEqual(store.add(String(repeating: "y", count: 2_001)), .savedShortened)
        XCTAssertEqual(store.items[0].text.count, ClipStore.maxLength)
        XCTAssertEqual(ClipStore.maxLength, 2_000)
        XCTAssertEqual(store.add(String(repeating: "é", count: 5_000)), .savedShortened)
        XCTAssertEqual(store.items[0].text.count, 2_000)
    }

    func testMostItemsAndOldestUnpinnedGoes() {
        let (store, clock) = make()
        for i in 0..<30 { store.add("item \(i)"); clock.now += 1 }
        XCTAssertEqual(store.items.count, ClipStore.maxItems)
        // Pin the oldest: the next one evicts the oldest unpinned instead.
        store.setPinned(store.items.last!.id, true)
        store.add("new")
        XCTAssertEqual(store.items.count, 30)
        XCTAssertTrue(store.items.contains { $0.text == "item 0" }, "pinned stays")
        XCTAssertFalse(store.items.contains { $0.text == "item 1" }, "oldest unpinned went")
        XCTAssertEqual(store.items.first?.text, "new")
    }

    func testFullOfPinnedItems() {
        let (store, clock) = make()
        for i in 0..<30 { store.add("p\(i)"); clock.now += 1 }
        for item in store.items { store.setPinned(item.id, true) }
        XCTAssertEqual(store.add("one more"), .full)
        XCTAssertEqual(store.items.count, 30)
        XCTAssertFalse(store.items.contains { $0.text == "one more" })
    }

    func testUnpinnedItemsExpireAfterAnHour() {
        let (store, clock) = make()
        store.add("old")
        store.add("pinned old")
        store.setPinned(store.items.first { $0.text == "pinned old" }!.id, true)
        clock.now += 30 * 60
        store.add("middle")
        clock.now += 29 * 60
        XCTAssertEqual(store.prune(), 0, "59 minutes: nothing yet")
        clock.now += 2 * 60
        XCTAssertEqual(store.prune(), 1, "old is over an hour now")
        XCTAssertEqual(Set(store.items.map(\.text)), ["pinned old", "middle"])
        clock.now += 24 * 3600
        store.prune()
        XCTAssertEqual(store.items.map(\.text), ["pinned old"], "pinned items never expire")
    }

    func testDeleteAndClearUnpinned() {
        let (store, clock) = make()
        for t in ["a", "b", "c"] { store.add(t); clock.now += 1 }
        store.setPinned(store.items.first { $0.text == "b" }!.id, true)
        store.delete(store.items.first { $0.text == "a" }!.id)
        XCTAssertEqual(store.items.map(\.text), ["c", "b"])
        store.clearUnpinned()
        XCTAssertEqual(store.items.map(\.text), ["b"], "pinned items stay")
        XCTAssertFalse(store.hasUnpinned)
        store.delete("no such id")
        XCTAssertEqual(store.items.count, 1)
    }

    func testJSONRoundTrip() {
        let (store, clock) = make()
        store.add("héllo\nworld 🎉"); clock.now += 5
        store.add("second")
        store.setPinned(store.items.last!.id, true)
        let back = ClipStore.decode(store.encode(), clock: { clock.read() })
        XCTAssertEqual(back.items, store.items)
        XCTAssertFalse(back.dirty)
        XCTAssertTrue(ClipStore.decode(nil).items.isEmpty)
        XCTAssertTrue(ClipStore.decode(Data("garbage".utf8)).items.isEmpty)
        XCTAssertTrue(ClipStore.decode(Data(#"{"v":9,"items":[]}"#.utf8)).items.isEmpty)
    }

    func testDecodeDropsExpiredAndBadItems() {
        let (store, clock) = make()
        store.add("will expire")
        store.add("will stay")
        store.setPinned(store.items.first { $0.text == "will stay" }!.id, true)
        let data = store.encode()
        clock.now += 3 * 3600
        let back = ClipStore.decode(data, clock: { clock.read() })
        XCTAssertEqual(back.items.map(\.text), ["will stay"])
        let bad = Data(#"{"v":1,"items":[{"id":"x","text":"","time":1,"pinned":true}]}"#.utf8)
        XCTAssertTrue(ClipStore.decode(bad).items.isEmpty, "empty text is dropped")
    }

    func testFileRoundTrip() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("booboard-clip-\(ProcessInfo.processInfo.processIdentifier)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = ClipFileStore(url: dir.appendingPathComponent("clipboard.json"))
        let store = file.load()
        XCTAssertTrue(store.items.isEmpty)
        store.add("saved text")
        XCTAssertTrue(file.save(store))
        XCTAssertFalse(store.dirty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.url.path))
        XCTAssertEqual(file.load().items.map(\.text), ["saved text"])
        // Deleting the last item removes the file.
        let again = file.load()
        again.delete(again.items[0].id)
        XCTAssertTrue(file.save(again))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
    }
}
