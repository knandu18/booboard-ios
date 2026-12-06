// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(UIKit)
import BooKeys
import SwiftUI

/// The small + / check circle at the right of a language in the list: also type in that language (blend it with the
/// one on the keys), or stop doing that.
struct BlendButton: View {
    @ObservedObject var model: KeyboardModel
    let language: Language

    private var isSecond: Bool { model.secondLanguage == language }

    var body: some View {
        Button { model.toggleBlend(language) } label: {
            Image(systemName: isSecond ? "checkmark" : "plus")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(isSecond ? BooColors.ink : .white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(isSecond ? BooColors.lime : Color.white.opacity(0.14)))
                .overlay(Circle().strokeBorder(Color.white.opacity(isSecond ? 0 : 0.4), lineWidth: 1))
                .frame(width: 34, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 4)
        .accessibilityLabel("Also type in \(language.name)")
        .accessibilityValue(isSecond ? "on" : "off")
        .accessibilityIdentifier("blend-\(language.id)")
    }

    /// The row's fill: lime for the language on the keys, a light lime for the second one, frosted otherwise.
    static func rowFill(primary: Bool, second: Bool) -> Color {
        if primary { return BooColors.lime }
        return second ? BooColors.lime.opacity(0.22) : Color.white.opacity(0.12)
    }
}
#endif
