// SPDX-License-Identifier: GPL-3.0-or-later
import BooKeys
import BooUI
import SwiftUI
import UIKit

/// The keyboard extension. It never asks for Full Access, so iOS gives it no network and no shared storage:
/// it only reads the text around the cursor and types into the field.
final class KeyboardViewController: UIInputViewController {
    private let model = KeyboardModel()
    private var host: UIHostingController<KeyboardView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        model.contextBefore = { [weak self] in self?.textDocumentProxy.documentContextBeforeInput }
        model.perform = { [weak self] edits in self?.apply(edits) }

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
        let height = view.heightAnchor.constraint(equalToConstant: CGFloat(Metrics.height))
        height.priority = UILayoutPriority(999)
        height.isActive = true
        host.didMove(toParent: self)
        self.host = host
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if model.showsGlobe != needsInputModeSwitchKey {
            model.showsGlobe = needsInputModeSwitchKey
        }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        model.textChanged()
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
}
