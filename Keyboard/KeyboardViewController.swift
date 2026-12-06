// SPDX-License-Identifier: GPL-3.0-or-later
import BooKeys
import BooUI
import SwiftUI
import UIKit

/// The keyboard extension. It never asks for Full Access, so iOS gives it no network and no shared storage:
/// it only reads the text around the cursor and types into the field. Learned words and the chosen languages stay
/// in its own storage.
final class KeyboardViewController: UIInputViewController {
    private static let languageKey = "booboard.language"
    private static let secondLanguageKey = "booboard.language2"

    private var language = Language.with(id: UserDefaults.standard.string(forKey: KeyboardViewController.languageKey) ?? "") ?? .english
    /// The second language typed at the same time (blended), if any: same alphabet as [language].
    private lazy var secondLanguage: Language? = language.keepingBlend(
        Language.with(id: UserDefaults.standard.string(forKey: KeyboardViewController.secondLanguageKey) ?? "")
    )
    /// Each language keeps its own learned file.
    private var store: LearnedStore?
    private var secondStore: LearnedStore?
    private lazy var model: KeyboardModel = {
        let predictor = loadPredictor(for: language, second: secondLanguage)
        if predictor?.second == nil { secondLanguage = nil }
        return KeyboardModel(predictor: predictor, language: language, second: secondLanguage)
    }()
    private var host: UIHostingController<KeyboardView>?
    private var saveTimer: Timer?

    /// The language's dictionary (memory-mapped) and the words learned in it, plus the second language's when
    /// blending. Without a dictionary the keyboard still types.
    private func loadPredictor(for language: Language, second: Language?) -> Predictor? {
        store = LearnedStore.standard(language: language.id)
        secondStore = second.flatMap { LearnedStore.standard(language: $0.id) }
        guard let path = Bundle.main.path(forResource: language.id, ofType: "mdict"),
              let dict = try? MDict(path: path) else { return nil }
        var blend: BlendLanguage?
        if let second, let secondPath = Bundle.main.path(forResource: second.id, ofType: "mdict"),
           let secondDict = try? MDict(path: secondPath) {
            blend = BlendLanguage(id: second.id, dict: secondDict, learned: secondStore?.load() ?? LearnedData())
        }
        return Predictor(
            dict: dict, keyboardWidth: Double(UIScreen.main.bounds.width), learned: store?.load() ?? LearnedData(),
            layout: language.layout, second: blend
        )
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.contextBefore = { [weak self] in self?.textDocumentProxy.documentContextBeforeInput }
        model.perform = { [weak self] edits in self?.apply(edits) }
        model.learnedChanged = { [weak self] in self?.scheduleSave() }
        model.languageChosen = { [weak self] language in
            guard let self else { return }
            self.switchTo(language, second: language.keepingBlend(self.secondLanguage))
        }
        model.blendChosen = { [weak self] second in
            guard let self else { return }
            self.switchTo(self.language, second: second)
        }
        PanelWiring.attach(model.panel, proxy: { [weak self] in self?.textDocumentProxy })

        let host = UIHostingController(rootView: KeyboardView(model: model))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        let height = view.heightAnchor.constraint(equalToConstant: CGFloat(Metrics.totalHeight))
        height.priority = UILayoutPriority(999)
        height.isActive = true
        host.didMove(toParent: self)
        self.host = host
        prepareSwipe(for: language, second: secondLanguage)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.panel.close()
        readField()
        model.textChanged()
        model.refreshSwipeWords()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveNow()
        model.panel.saveNow()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if model.showsGlobe != needsInputModeSwitchKey {
            model.showsGlobe = needsInputModeSwitchKey
        }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        readField()
        model.textChanged()
    }

    /// The user picked another language, or added or removed the second one: save what was learned, load the new
    /// dictionaries and learned words, remember the choice.
    private func switchTo(_ next: Language, second: Language?) {
        saveNow()
        let predictor = loadPredictor(for: next, second: second)
        let blended = predictor?.second == nil ? nil : second
        language = next
        secondLanguage = blended
        let defaults = UserDefaults.standard
        defaults.set(next.id, forKey: Self.languageKey)
        if let blended {
            defaults.set(blended.id, forKey: Self.secondLanguageKey)
        } else {
            defaults.removeObject(forKey: Self.secondLanguageKey)
        }
        model.setPredictor(predictor, language: next, second: blended)
        prepareSwipe(for: next, second: blended)
    }

    /// Opens the swipe word paths of the language (and of the second one, on the first one's layout), building them
    /// the first time (a few seconds, in the background; typing works meanwhile). They are kept in the keyboard's own
    /// storage and read from the files.
    private func prepareSwipe(for language: Language, second: Language?) {
        guard let dict = model.engine.predictor?.dict,
              let dictPath = Bundle.main.path(forResource: language.id, ofType: "mdict"),
              let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let cache = dir.appendingPathComponent(SwipeDecoder.cacheFileName(language: language, on: language.layout))
        let dictBytes = fileSize(dictPath)
        let blend: (dict: MDict, bytes: Int, cache: URL)?
        if let second, let secondDict = model.engine.predictor?.second?.dict,
           let secondPath = Bundle.main.path(forResource: second.id, ofType: "mdict") {
            let name = SwipeDecoder.cacheFileName(language: second, on: language.layout)
            blend = (secondDict, fileSize(secondPath), dir.appendingPathComponent(name))
        } else {
            blend = nil
        }
        let layout = language.layout
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let decoder: SwipeDecoder?
            if let blend {
                decoder = SwipeDecoder.openBlended(
                    dict: dict, dictBytes: dictBytes, cacheURL: cache, layout: layout,
                    secondDict: blend.dict, secondBytes: blend.bytes, secondCacheURL: blend.cache
                )
            } else {
                decoder = SwipeDecoder.open(dict: dict, dictBytes: dictBytes, cacheURL: cache, layout: layout)
            }
            DispatchQueue.main.async {
                // A slow build for a language (or pair) the user has since left is dropped.
                guard let self, self.model.language == language, self.model.secondLanguage == second else { return }
                self.model.setSwipeDecoder(decoder)
            }
        }
    }

    private func fileSize(_ path: String) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
    }

    /// Email, web-address and number fields get no suggestions; fields with autocorrect off get no autocorrect and
    /// no learning. (iOS shows its own keyboard in password fields.)
    private func readField() {
        let proxy = textDocumentProxy
        let type = proxy.keyboardType ?? .default
        let plain: Set<UIKeyboardType> = [.emailAddress, .URL, .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad, .namePhonePad]
        let suggestions = !plain.contains(type)
        let autocorrect = suggestions && (proxy.autocorrectionType ?? .default) != .no
        model.setField(suggestions: suggestions, autocorrect: autocorrect, learning: autocorrect)
    }

    private func apply(_ edits: [TextEdit]) {
        for edit in edits {
            switch edit {
            case .insert(let text): textDocumentProxy.insertText(text)
            case .deleteBackward: textDocumentProxy.deleteBackward()
            case .nextKeyboard: advanceToNextInputMode()
            }
        }
    }

    // MARK: - Saving learned words

    private func scheduleSave() {
        guard saveTimer == nil else { return }
        saveTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            self?.saveNow()
        }
    }

    private func saveNow() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard let predictor = model.engine.predictor else { return }
        store?.save(predictor.learned)
        if let second = predictor.second { secondStore?.save(second.learned) }
    }
}
