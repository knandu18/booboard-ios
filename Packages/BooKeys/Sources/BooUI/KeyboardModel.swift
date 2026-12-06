// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(UIKit)
import BooKeys
import QuartzCore
import SwiftUI

/// Holds the typing engine for the view. The owner (the keyboard extension, or the app's preview) says how to read
/// the text before the cursor, how to make edits and how to save learned words.
public final class KeyboardModel: ObservableObject {
    @Published public private(set) var state = KeyboardState()
    @Published public private(set) var bar: [BarItem?] = [nil, nil, nil]
    /// Show our own globe key. iPhones with a home indicator draw their own, so the extension sets this from iOS.
    @Published public var showsGlobe = false
    /// The suggestion being held: the bar shows the forget strip for it.
    @Published public private(set) var held: BarItem?
    /// "Forget all" was tapped once and waits for a second tap.
    @Published public private(set) var confirmingForgetAll = false

    /// Keys under a finger right now (drawn lighter).
    @Published public private(set) var pressed: Set<String> = []
    /// Swipe typing is ready (its word paths are built once, in the background).
    @Published public private(set) var swipeReady = false
    public let trail = SwipeTrail()

    /// The language being typed: its layout, space-bar name, dictionary and swipe paths.
    @Published public private(set) var language: Language = .english
    /// A second language typed at the same time (blended): same alphabet as [language], typed on its layout.
    @Published public private(set) var secondLanguage: Language?
    /// The language list is open (holding the space bar opens it).
    @Published public private(set) var showingLanguages = false
    /// Accents offered by a held letter key.
    @Published public private(set) var accents: AccentPopup?

    public let engine: TypingEngine
    public var contextBefore: () -> String? = { nil }
    public var perform: ([TextEdit]) -> Void = { _ in }
    /// Called when learned words changed (the owner saves them a little later).
    public var learnedChanged: () -> Void = {}
    /// Called when the user picks another language (the owner loads its dictionary and calls [setPredictor]).
    public var languageChosen: (Language) -> Void = { _ in }
    /// Called when the user adds a second language to type in (nil: removes it). The owner loads its dictionary and
    /// calls [setPredictor] with it.
    public var blendChosen: (Language?) -> Void = { _ in }

    public init(predictor: Predictor? = nil, language: Language = .english, second: Language? = nil) {
        engine = TypingEngine(predictor: predictor)
        self.language = language
        secondLanguage = second
        wirePanels()
    }

    /// The owner loaded [language] (and [second], blended with it): its predictor replaces the old one; swipe waits
    /// for its own paths.
    public func setPredictor(_ predictor: Predictor?, language: Language, second: Language? = nil) {
        self.language = language
        secondLanguage = second
        engine.predictor = predictor
        setSwipeDecoder(nil)
        textChanged()
    }

    // MARK: - Languages

    public func openLanguages() {
        closeForgetStrip()
        showingLanguages = true
    }

    public func closeLanguages() {
        showingLanguages = false
    }

    public func chooseLanguage(_ language: Language) {
        showingLanguages = false
        guard language != self.language else { return }
        languageChosen(language)
    }

    /// The + / check button of a language in the list: also type in it, or stop doing that.
    public func toggleBlend(_ other: Language) {
        showingLanguages = false
        guard language.canBlend(with: other) else { return }
        blendChosen(secondLanguage == other ? nil : other)
    }

    /// What the space bar says: the language, or both languages while blending.
    public var spaceLabel: String { Language.spaceLabel(language, secondLanguage) }

    /// The accents a held letter offers: the language's own, plus the second language's while blending.
    private var accentTable: [String: [String]] {
        guard let second = secondLanguage else { return language.layout.accents }
        return language.layout.blendedAccents(with: second.layout)
    }

    /// A key was tapped at [point] (key-area points) on a board [width] points wide.
    public func tap(_ key: Key, at point: KeyPoint? = nil, width: Double? = nil) {
        closeForgetStrip()
        if key.kind == .emoji {
            panel.openEmoji()
            return
        }
        if let width { engine.predictor?.setKeyboardWidth(width) }
        let edits = engine.press(key, at: point, before: contextBefore(), now: CACurrentMediaTime())
        if !edits.isEmpty { perform(edits) }
        switch key.kind {
        case .shift, .layer, .globe, .emoji: break
        default: engine.textChanged(before: contextBefore())
        }
        sync()
    }

    /// A suggestion was tapped.
    public func pick(_ item: BarItem) {
        closeForgetStrip()
        perform(engine.pick(item, before: contextBefore()))
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// A suggestion was held: offer to forget it.
    public func hold(_ item: BarItem) {
        held = item
        confirmingForgetAll = false
    }

    public func closeForgetStrip() {
        held = nil
        confirmingForgetAll = false
    }

    /// "Never suggest" the held word.
    public func neverSuggestHeld() {
        guard let held else { return }
        engine.neverSuggest(held.text)
        closeForgetStrip()
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// First tap asks again; the second forgets every learned word.
    public func forgetAllTapped() {
        guard confirmingForgetAll else {
            confirmingForgetAll = true
            return
        }
        engine.forgetAll()
        closeForgetStrip()
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// The host app changed the text (or moved the cursor).
    public func textChanged() {
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// What the text field allows (see [TypingEngine]).
    public func setField(suggestions: Bool, autocorrect: Bool, learning: Bool) {
        engine.suggestionsEnabled = suggestions
        engine.autocorrectEnabled = autocorrect
        engine.learningEnabled = learning
    }

    // MARK: - Swipe

    public func setSwipeDecoder(_ decoder: SwipeDecoder?) {
        engine.swipeDecoder = decoder
        swipeReady = decoder != nil
        refreshSwipeWords()
    }

    /// The user's own words become swipeable too.
    public func refreshSwipeWords() {
        guard let predictor = engine.predictor, let decoder = engine.swipeDecoder else { return }
        decoder.setLearnedWords(predictor.swipeLearnedWords())
    }

    // MARK: - Touches

    private struct Touch {
        let key: Key
        var path: [KeyPoint]
        var length: Double
        var swiping = false
        var done = false
    }

    private var touches: [ObjectIdentifier: Touch] = [:]
    private var deleteTimer: Timer?
    /// Holding space opens the language list; holding a letter with accents opens its popup.
    private var holdTimers: [ObjectIdentifier: Timer] = [:]

    private func cancelHold(_ id: ObjectIdentifier) {
        holdTimers.removeValue(forKey: id)?.invalidate()
    }

    /// The key under [p]: the one it is on, or the nearest one within a few points (taps in the gaps count).
    private func key(at p: CGPoint, in placed: [PlacedKey]) -> PlacedKey? {
        var best: PlacedKey?
        var bestD = 12.0
        for item in placed {
            let r = item.rect
            let dx = max(r.x - Double(p.x), 0, Double(p.x) - r.maxX)
            let dy = max(r.y - Double(p.y), 0, Double(p.y) - r.maxY)
            let d = (dx * dx + dy * dy).squareRoot()
            if d == 0 { return item }
            if d < bestD { bestD = d; best = item }
        }
        return best
    }

    func touch(_ event: TouchEvent, placed: [PlacedKey], width: Double) {
        let point = KeyPoint(x: Double(event.point.x), y: Double(event.point.y))
        switch event.phase {
        case .began:
            // A second finger: the first one's tap goes in now, so fast typing keeps its order.
            for (id, t) in touches where !t.swiping && !t.done && t.key.kind != .delete {
                finishTap(t, at: t.path.last ?? point, placed: placed, width: width)
                touches[id]?.done = true
            }
            guard let hit = key(at: event.point, in: placed) else { return }
            touches[event.id] = Touch(key: hit.key, path: [point], length: 0)
            pressed.insert(hit.key.id)
            if hit.key.kind == .delete { startDeleting(hit.key) }
            startHold(event.id, hit, width: width)

        case .moved:
            guard var t = touches[event.id] else { return }
            if let last = t.path.last {
                let dx = point.x - last.x, dy = point.y - last.y
                t.length += (dx * dx + dy * dy).squareRoot()
            }
            t.path.append(point)
            if var popup = accents, popup.touch == event.id {
                popup.select(x: point.x)
                accents = popup
                touches[event.id] = t
                return
            }
            let keyWidth = SwipeKeys.unitWidth(width, columns: language.layout.columns)
            let othersSwiping = touches.contains { $0.key != event.id && $0.value.swiping }
            if t.length > 0.4 * keyWidth { cancelHold(event.id) }
            if !t.swiping && !t.done && !othersSwiping && t.length > 0.6 * keyWidth && engine.canSwipe && isLetter(t.key) {
                t.swiping = true
                pressed.remove(t.key.id)
                closeForgetStrip()
            }
            if t.swiping {
                trail.points = t.path.map { CGPoint(x: $0.x, y: $0.y) }
                maybePreview(event.id, t.path, width: width)
            }
            touches[event.id] = t

        case .ended:
            cancelHold(event.id)
            guard let t = touches.removeValue(forKey: event.id) else { return }
            pressed.remove(t.key.id)
            if let popup = accents, popup.touch == event.id {
                accents = nil
                let choice = popup.options[popup.selected]
                tap(Key(id: Layouts.id(for: choice), kind: .character(choice), label: choice, width: 1))
            } else if t.key.kind == .delete {
                stopDeleting()
            } else if t.swiping {
                trail.points = []
                trail.preview = nil
                closeForgetStrip()
                let edits = engine.swipe(t.path, width: width, before: contextBefore())
                if !edits.isEmpty { perform(edits) }
                engine.textChanged(before: contextBefore())
                sync()
            } else if !t.done {
                finishTap(t, at: point, placed: placed, width: width)
            }

        case .cancelled:
            cancelHold(event.id)
            if accents?.touch == event.id { accents = nil }
            if let t = touches.removeValue(forKey: event.id) {
                pressed.remove(t.key.id)
                if t.key.kind == .delete { stopDeleting() }
                if t.swiping {
                    trail.points = []
                    trail.preview = nil
                }
            }
        }
    }

    // MARK: - Live preview

    private static let previewQueue = DispatchQueue(label: "booboard.swipe.preview", qos: .userInteractive)
    private var previewBusy = false
    private var lastPreview = 0.0

    /// The word the swipe is making so far, shown above the finger. At most every 50 ms and one at a time, off the
    /// main thread; a result for a swipe that has ended is dropped.
    private func maybePreview(_ id: ObjectIdentifier, _ path: [KeyPoint], width: Double) {
        let now = CACurrentMediaTime()
        guard !previewBusy, now - lastPreview >= 0.05, let decoder = engine.swipeDecoder else { return }
        previewBusy = true
        lastPreview = now
        let shift = engine.state.shift
        Self.previewQueue.async { [weak self] in
            let word = decoder.decode(path, width: width, preview: true).first?.word
            DispatchQueue.main.async {
                guard let self else { return }
                self.previewBusy = false
                guard self.touches[id]?.swiping == true else { return }
                self.trail.preview = word.map { w -> String in
                    switch shift {
                    case .on: return w.prefix(1).uppercased() + w.dropFirst()
                    case .locked: return w.uppercased()
                    case .off: return w
                    }
                }
            }
        }
    }

    /// Space held: the language list. A letter with accents held: its popup, the finger then slides to pick.
    private func startHold(_ id: ObjectIdentifier, _ hit: PlacedKey, width: Double) {
        cancelHold(id)
        let options: [String]
        switch hit.key.kind {
        case .space:
            options = []
        case .character(let c) where state.layer == .letters:
            guard let extra = accentTable[c], !extra.isEmpty else { return }
            options = [c] + extra
        default:
            return
        }
        let delay = hit.key.kind == .space ? 0.5 : 0.4
        holdTimers[id] = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self, var t = self.touches[id], !t.swiping, !t.done else { return }
            self.holdTimers[id] = nil
            t.done = true   // the lift no longer types the key
            self.touches[id] = t
            self.pressed.remove(hit.key.id)
            if options.isEmpty {
                self.openLanguages()
            } else {
                let shown = self.state.shift == .off ? options : options.map { $0.uppercased() }
                self.accents = AccentPopup(touch: id, options: options, labels: shown, key: hit.rect, boardWidth: width)
            }
        }
    }

    /// A tap: the key under where the finger lifted (or where it landed, if it lifted off the keys).
    private func finishTap(_ t: Touch, at point: KeyPoint, placed: [PlacedKey], width: Double) {
        let lifted = key(at: CGPoint(x: point.x, y: point.y), in: placed)?.key ?? t.key
        tap(lifted, at: point, width: width)
    }

    private func isLetter(_ key: Key) -> Bool {
        if case .character(let c) = key.kind, let ch = c.first, ch.isLetter { return true }
        return false
    }

    private func startDeleting(_ key: Key) {
        tap(key)
        stopDeleting()
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                self?.tap(key)
            }
        }
    }

    private func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    // MARK: - Panels

    /// The emoji and clipboard panel that replaces the keys (see PanelModel). The owner gives it its files and the
    /// closures that read the selected text and the kind of field.
    public let panel = PanelModel()

    private func wirePanels() {
        panel.insert = { [weak self] text in self?.insertFromPanel(text) }
        panel.deleteBackward = { [weak self] in
            self?.tap(Key(id: "key-delete", kind: .delete, label: "", width: 1.5))
        }
        panel.languageID = { [weak self] in self?.language.id ?? "en" }
        panel.backToLetters = { [weak self] in
            self?.tap(Key(id: "key-abc", kind: .layer(.letters), label: "ABC", width: 1.25))
            self?.textChanged()
        }
    }

    /// Text from the panel (an emoji or a pasted clip) goes into the field. It is not a typed word, so nothing is
    /// learned from it, but shift and suggestions are refreshed.
    private func insertFromPanel(_ text: String) {
        closeForgetStrip()
        perform([.insert(text)])
        engine.textChanged(before: contextBefore())
        sync()
    }

    /// For the app's preview: fixed words in the bar.
    public func showPreviewBar(_ words: [String]) {
        let items = words.prefix(3).map { BarItem($0, role: .prediction) }
        bar = (0..<3).map { $0 < items.count ? items[$0] : nil }
    }

    private func sync() {
        state = engine.state
        bar = engine.bar
        if engine.learnedNeedsSaving { learnedChanged() }
    }
}
#endif
