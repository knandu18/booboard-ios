// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(UIKit)
import BooKeys
import SwiftUI

/// One emoji in the grid. Its id is also its accessibility id.
struct GridCell: Identifiable {
    let id: String
    let text: String
    let name: String
    let idPrefix: String
}

/// One line of the emoji grid: a section heading, a note, or a row of emoji.
struct GridLine: Identifiable {
    enum Content {
        case header(EmojiCategory)
        case note(String)
        case cells([GridCell])
    }

    let id: String
    let content: Content

    static func headerID(_ category: EmojiCategory) -> String { "header-" + category.rawValue }

    /// [cells] cut into rows of [columns].
    static func rows(of cells: [GridCell], columns: Int, prefix: String) -> [GridLine] {
        let per = max(1, columns)
        return stride(from: 0, to: cells.count, by: per).map { start in
            GridLine(id: "row-\(prefix)-\(start / per)", content: .cells(Array(cells[start..<min(start + per, cells.count)])))
        }
    }
}

/// Where the tone popup goes: above the emoji that was held.
struct TonePopup: Equatable {
    let item: EmojiItem
    /// The emoji's place in the panel, in points.
    let anchor: CGRect
}

/// The state of the emoji and clipboard panel that replaces the keys: which part is open, the emoji data, recent
/// emoji, the search, and BooBoard's own clipboard. The owner (the keyboard extension) gives it the closures it
/// needs and the files to keep things in.
public final class PanelModel: ObservableObject {
    public enum Mode: Equatable {
        case closed, emoji, clipboard, search
    }

    @Published public private(set) var mode: Mode = .closed
    /// The emoji catalogue; nil until it has been read from the bundle (a few milliseconds, in the background).
    @Published public private(set) var catalog: EmojiCatalog?
    @Published public private(set) var recents = EmojiRecents()
    /// The Recent section as it was when the grid opened (it does not move while the user scrolls and taps).
    @Published private(set) var recentSnapshot: [String] = []
    /// The section the grid shows at the top (lights up its tab).
    @Published public var section: EmojiCategory = .smileys
    /// A tab was tapped while the grid was not showing: the grid scrolls here once it is.
    @Published public var pendingSection: EmojiCategory?
    @Published public private(set) var query = ""
    /// What the search found, as the emoji to show (each with the user's chosen skin tone).
    @Published public private(set) var results: [String] = []
    @Published public private(set) var clips: [ClipItem] = []
    /// One line of feedback in the clipboard tab (Copy worked, or why it did not).
    @Published public private(set) var message: String?
    /// "Clear unpinned" was tapped once and waits for a second tap.
    @Published public private(set) var confirmingClear = false
    /// The clip whose Pin / Delete buttons are showing.
    @Published public private(set) var openClip: String?
    @Published private(set) var tonePopup: TonePopup?

    // MARK: Hooks from the owner

    /// Types text into the field (and refreshes suggestions).
    public var insert: (String) -> Void = { _ in }
    /// Deletes one character before the cursor.
    public var deleteBackward: () -> Void = {}
    /// The text selected in the app, if the app shares it.
    public var selectedText: () -> String? = { nil }
    /// False in password, one-time-code and card-number fields: nothing is saved from them.
    public var fieldAllowsClips: () -> Bool = { true }
    /// The keyboard's language id, for the search words.
    public var languageID: () -> String = { "en" }
    /// The newest emoji version (times ten) this iPhone can draw.
    public var maxVersion = 140
    /// Where the emoji files are.
    public var bundle: Bundle = .main
    /// ABC was tapped: the owner shows the letters again.
    public var backToLetters: () -> Void = {}

    // MARK: Private

    /// The emoji each category shows on this iPhone, made once when the catalogue arrives.
    private var sections: [EmojiCategory: [EmojiItem]] = [:]
    private var lineCache: (columns: Int, lines: [GridLine])?
    private var recentsStore: EmojiRecentsStore?
    private var clipStore = ClipStore()
    private var clipFile: ClipFileStore?
    private var search: EmojiSearch?
    private var searchLanguage = ""
    private var saveTimer: Timer?
    private var messageTimer: Timer?
    private var deleteTimer: Timer?
    private let loadQueue = DispatchQueue(label: "booboard.emoji.load", qos: .userInitiated)

    public init() {}

    public var isOpen: Bool { mode != .closed }

    // MARK: - Opening and closing

    /// Gives the panel its files and reads what they hold. Call once, from the extension.
    public func attach(recents: EmojiRecentsStore?, clips: ClipFileStore?) {
        recentsStore = recents
        clipFile = clips
        if let recents { self.recents = recents.load() }
        if let clips { clipStore = clips.load() }
        refreshClips()
    }

    /// The emoji key was tapped.
    public func openEmoji() {
        mode = .emoji
        recentSnapshot = recents.recent
        confirmingClear = false
        openClip = nil
        tonePopup = nil
        loadCatalogIfNeeded()
    }

    /// The ABC key: close the panel and show the letters.
    func abcTapped() {
        close()
        backToLetters()
    }

    /// Back to the keys.
    public func close() {
        mode = .closed
        query = ""
        results = []
        tonePopup = nil
        openClip = nil
        confirmingClear = false
        message = nil
        stopDeleting()
        saveNow()
    }

    /// A category tab: show the emoji grid at that section.
    public func select(_ category: EmojiCategory) {
        if mode != .emoji { mode = .emoji }
        tonePopup = nil
        section = category
        if category == .recent { recentSnapshot = recents.recent }
        pendingSection = category
    }

    public func openClipboard() {
        mode = .clipboard
        tonePopup = nil
        confirmingClear = false
        openClip = nil
        clipStore.prune()
        refreshClips()
    }

    // MARK: - Emoji

    private func loadCatalogIfNeeded() {
        guard catalog == nil else { return }
        guard let path = bundle.path(forResource: "emoji_items", ofType: "tsv") else { return }
        loadQueue.async { [weak self] in
            let parsed = (try? String(contentsOfFile: path, encoding: .utf8)).flatMap { EmojiCatalog.parse($0) }
            DispatchQueue.main.async { self?.catalogLoaded(parsed) }
        }
    }

    private func catalogLoaded(_ parsed: EmojiCatalog?) {
        guard let parsed else { return }
        var made: [EmojiCategory: [EmojiItem]] = [:]
        for category in EmojiCategory.allCases {
            made[category] = parsed.items(in: category, maxVersion: maxVersion)
        }
        sections = made
        lineCache = nil
        catalog = parsed
    }

    /// The grid as lines: a heading, then rows of [columns] emoji, for every category. The Recent section is made
    /// from the snapshot; the others are kept until a skin tone changes.
    func gridLines(columns: Int) -> [GridLine] {
        let recent = visibleRecents
        var lines = [GridLine(id: GridLine.headerID(.recent), content: .header(.recent))]
        if recent.isEmpty {
            lines.append(GridLine(id: "note-recent", content: .note("Emoji you use show up here.")))
        } else {
            let cells = recent.map { GridCell(id: "recent-" + $0, text: $0, name: "recent emoji", idPrefix: "recent-") }
            lines += GridLine.rows(of: cells, columns: columns, prefix: "recent")
        }
        if lineCache?.columns != columns {
            var rest: [GridLine] = []
            for category in EmojiCategory.allCases where category != .recent {
                rest.append(GridLine(id: GridLine.headerID(category), content: .header(category)))
                let cells = (sections[category] ?? []).map {
                    GridCell(id: "emoji-" + $0.text, text: shown($0), name: $0.name, idPrefix: "emoji-")
                }
                rest += GridLine.rows(of: cells, columns: columns, prefix: category.rawValue)
            }
            lineCache = (columns, rest)
        }
        return lines + (lineCache?.lines ?? [])
    }

    /// What to show for [item]: its form in the tone the user chose for it.
    func shown(_ item: EmojiItem) -> String {
        let tone = recents.tone(forBase: item.text)
        return item.hasTones && tone >= 1 && tone <= 5 ? item.tones[tone - 1] : item.text
    }

    /// The recent emoji that this iPhone can draw (the list may come from a newer iOS).
    var visibleRecents: [String] {
        guard let catalog else { return recentSnapshot }
        return recentSnapshot.filter { (catalog.item(for: $0)?.version ?? 0) <= maxVersion }
    }

    /// An emoji was tapped: type it and remember it.
    public func tapEmoji(_ text: String) {
        tonePopup = nil
        insert(text)
        recents.use(text)
        scheduleSave()
    }

    /// An emoji was held: if it takes skin tones, show the six choices above it.
    func holdEmoji(_ text: String, anchor: CGRect) {
        guard let item = catalog?.item(for: text), item.hasTones else { return }
        tonePopup = TonePopup(item: item, anchor: anchor)
    }

    /// A tone was picked in the popup (0 is the base form): type it, and show this emoji in that tone from now on.
    func chooseTone(_ index: Int) {
        guard let popup = tonePopup, popup.item.choices.indices.contains(index) else { return }
        recents.setTone(index, forBase: popup.item.text)
        lineCache = nil
        tapEmoji(popup.item.choices[index])
    }

    func dismissTonePopup() { tonePopup = nil }

    // MARK: - Delete (repeats while held)

    /// The panel's delete key went down: delete once, then repeat while it stays down.
    func startDeleting() {
        startRepeating { [weak self] in self?.deleteBackward() }
    }

    /// The search keyboard's delete key: the same, on the search words.
    func startSearchDeleting() {
        startRepeating { [weak self] in self?.searchKey(Key(id: "key-delete", kind: .delete, label: "", width: 1.5)) }
    }

    private func startRepeating(_ action: @escaping () -> Void) {
        stopDeleting()
        action()
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in action() }
        }
    }

    func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    // MARK: - Search

    /// The search pill was tapped: letters again, typed into the search.
    public func openSearch() {
        mode = .search
        query = ""
        results = []
        tonePopup = nil
        loadSearchIfNeeded()
    }

    /// Back from the search to the grid.
    public func closeSearch() {
        mode = .emoji
        query = ""
        results = []
    }

    /// A key of the search keyboard.
    func searchKey(_ key: Key) {
        switch key.kind {
        case .character(let c):
            query += c.lowercased()
        case .space:
            if !query.isEmpty && !query.hasSuffix(" ") { query += " " }
        case .delete:
            if !query.isEmpty { query.removeLast() }
        case .enter:
            closeSearch()
            return
        default:
            break
        }
        updateResults()
    }

    /// Reads the keyword tables for the typing language and English (once per language).
    private func loadSearchIfNeeded() {
        loadCatalogIfNeeded()
        let code = EmojiKeywords.code(forLanguage: languageID())
        guard search == nil || searchLanguage != code else { return }
        let codes = code == "en" ? ["en"] : [code, "en"]
        let bundle = bundle
        let known = catalog
        loadQueue.async { [weak self] in
            guard let self else { return }
            // The catalogue may still be loading: read it here too, it is small.
            let catalog = known ?? self.catalogForSearch(bundle)
            let tables = codes.compactMap { c -> EmojiKeywords? in
                guard let path = bundle.path(forResource: "emoji_keywords_\(c)", ofType: "txt"),
                      let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
                return EmojiKeywords.parse(text, language: c)
            }
            DispatchQueue.main.async {
                guard let catalog else { return }
                self.search = EmojiSearch(catalog: catalog, tables: tables)
                self.searchLanguage = code
                self.updateResults()
            }
        }
    }

    private func catalogForSearch(_ bundle: Bundle) -> EmojiCatalog? {
        guard let path = bundle.path(forResource: "emoji_items", ofType: "tsv"),
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return EmojiCatalog.parse(text)
    }

    private func updateResults() {
        guard let search, !query.isEmpty else {
            results = []
            return
        }
        results = search.search(query, maxVersion: maxVersion).map { shown(search.catalog.items[$0]) }
    }

    // MARK: - Clipboard

    private func refreshClips() {
        clips = clipStore.ordered
    }

    /// The Copy button: saves the text selected in the app.
    public func copySelected() {
        guard fieldAllowsClips() else {
            say("BooBoard does not save text from password or code fields.")
            return
        }
        guard let text = selectedText(), !text.isEmpty else {
            say("Select some text first, then tap Copy. Some apps do not share the selection with keyboards.")
            return
        }
        switch clipStore.add(text) {
        case .saved: say("Saved to BooBoard's clipboard.")
        case .savedShortened: say("Saved (shortened to \(ClipStore.maxLength) characters).")
        case .empty: say("Select some text first, not just blanks.")
        case .full: say("The clipboard is full of pinned items. Unpin or delete one first.")
        }
        refreshClips()
        scheduleSave()
    }

    /// An item was tapped: paste it.
    func paste(_ clip: ClipItem) {
        openClip = nil
        insert(clip.text)
    }

    /// Opens or closes the Pin / Delete buttons of an item.
    func toggleActions(_ clip: ClipItem) {
        openClip = openClip == clip.id ? nil : clip.id
        confirmingClear = false
    }

    func togglePin(_ clip: ClipItem) {
        clipStore.setPinned(clip.id, !clip.pinned)
        openClip = nil
        refreshClips()
        scheduleSave()
    }

    func delete(_ clip: ClipItem) {
        clipStore.delete(clip.id)
        openClip = nil
        refreshClips()
        scheduleSave()
    }

    var hasUnpinnedClips: Bool { clips.contains { !$0.pinned } }

    /// First tap asks again; the second removes every unpinned item.
    func clearUnpinnedTapped() {
        guard confirmingClear else {
            confirmingClear = true
            openClip = nil
            return
        }
        confirmingClear = false
        clipStore.clearUnpinned()
        refreshClips()
        scheduleSave()
    }

    /// Wipes the clipboard (pinned items too). For tests and "start clean".
    public func clearAllClips() {
        for clip in clipStore.items { clipStore.delete(clip.id) }
        refreshClips()
        saveNow()
    }

    private func say(_ text: String) {
        message = text
        messageTimer?.invalidate()
        messageTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            self?.message = nil
        }
    }

    // MARK: - Saving

    private func scheduleSave() {
        guard saveTimer == nil else { return }
        saveTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            self?.saveNow()
        }
    }

    /// Writes recent emoji and the clipboard now (the extension calls this when the keyboard goes away).
    public func saveNow() {
        saveTimer?.invalidate()
        saveTimer = nil
        recentsStore?.save(&recents)
        if let clipFile { clipFile.save(clipStore) }
    }
}
#endif
