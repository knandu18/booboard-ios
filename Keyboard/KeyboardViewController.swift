// SPDX-License-Identifier: GPL-3.0-or-later
import BooKeys
import BooUI
import SwiftUI
import UIKit

/// The keyboard extension. It never asks for Full Access, so iOS gives it no network and no shared storage:
/// it only reads the text around the cursor and types into the field. Learned words stay in its own file.
final class KeyboardViewController: UIInputViewController {
    private let store = LearnedStore.standard()
    private lazy var model = KeyboardModel(predictor: loadPredictor())
    private var host: UIHostingController<KeyboardView>?
    private var saveTimer: Timer?

    /// The English dictionary inside the keyboard (memory-mapped) and the words this keyboard learned.
    /// Without the dictionary the keyboard still types.
    private func loadPredictor() -> Predictor? {
        guard let path = Bundle.main.path(forResource: "en", ofType: "mdict"),
              let dict = try? MDict(path: path) else { return nil }
        return Predictor(dict: dict, keyboardWidth: Double(UIScreen.main.bounds.width), learned: store?.load() ?? LearnedData())
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.contextBefore = { [weak self] in self?.textDocumentProxy.documentContextBeforeInput }
        model.perform = { [weak self] edits in self?.apply(edits) }
        model.learnedChanged = { [weak self] in self?.scheduleSave() }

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
        prepareSwipe()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        readField()
        model.textChanged()
        model.refreshSwipeWords()
    }

    /// Opens the swipe word paths, building them the first time (a few seconds, in the background; typing works
    /// meanwhile). They are kept in the keyboard's own storage and read from the file.
    private func prepareSwipe() {
        guard let dict = model.engine.predictor?.dict,
              let dictPath = Bundle.main.path(forResource: "en", ofType: "mdict"),
              let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let dictBytes = (try? FileManager.default.attributesOfItem(atPath: dictPath)[.size] as? Int) ?? 0
        let cache = dir.appendingPathComponent("swipe_en.bin")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let decoder = SwipeDecoder.open(dict: dict, dictBytes: dictBytes, cacheURL: cache)
            DispatchQueue.main.async { self?.model.setSwipeDecoder(decoder) }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveNow()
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
        guard let learned = model.engine.predictor?.learned else { return }
        store?.save(learned)
    }
}
