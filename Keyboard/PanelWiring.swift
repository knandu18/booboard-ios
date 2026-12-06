// SPDX-License-Identifier: GPL-3.0-or-later
import BooKeys
import BooUI
import UIKit

/// Connects the emoji and clipboard panel to the text field and to the keyboard's own storage. Nothing here needs
/// Full Access: the panel reads the selected text through the text document proxy and keeps its lists in this
/// extension's private files.
enum PanelWiring {
    /// Fields that hold secrets: nothing is saved from them.
    private static let secretTypes: [UITextContentType] = [.password, .newPassword, .oneTimeCode, .creditCardNumber]

    static func attach(_ panel: PanelModel, proxy: @escaping () -> UITextDocumentProxy?) {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        panel.maxVersion = EmojiCatalog.maxVersion(iOSMajor: os.majorVersion, minor: os.minorVersion)
        panel.selectedText = { proxy()?.selectedText }
        panel.fieldAllowsClips = { allowsClips(proxy()) }
        panel.attach(recents: EmojiRecentsStore.standard(), clips: ClipFileStore.standard())
    }

    /// False in password, new password, one-time code and card number fields.
    static func allowsClips(_ proxy: UITextDocumentProxy?) -> Bool {
        guard let proxy else { return true }
        if proxy.isSecureTextEntry ?? false { return false }
        let type: UITextContentType? = proxy.textContentType ?? nil
        if let type, secretTypes.contains(type) { return false }
        return true
    }
}
