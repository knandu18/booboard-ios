// SPDX-License-Identifier: GPL-3.0-or-later
import BooUI
import SwiftUI
import UIKit

@main
struct BooBoardApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView()
        }
    }
}

/// The app only explains how to turn the keyboard on, gives a place to try it, and shows its look.
struct HomeView: View {
    @State private var text = ""
    @StateObject private var preview = KeyboardModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("BooBoard")
                        .font(.system(size: 40, weight: .regular, design: .serif))
                    Text("A private keyboard. It works offline and sends nothing anywhere.")
                        .font(.system(size: 17))
                }
                .foregroundColor(BooColors.ink)
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(BooColors.lime, in: RoundedRectangle(cornerRadius: 28, style: .continuous))

                TextField("Try it here", text: $text)
                    .accessibilityIdentifier("tryField")
                    .padding(14)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Turn it on").font(.system(size: 20, weight: .semibold))
                    Text("1. Open Settings, then General, Keyboard, Keyboards.")
                    Text("2. Tap Add New Keyboard and pick BooBoard.")
                    Text("BooBoard never asks for Full Access, so iOS keeps it off the internet.")
                        .foregroundColor(.secondary)
                    Text("It learns the words you use and keeps them only inside the keyboard on this phone. Hold a suggestion to never see it again or to forget everything it learned. Deleting BooBoard deletes them too.")
                        .foregroundColor(.secondary)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .padding(.top, 4)
                    .tint(BooColors.ink)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                Text("The look").font(.system(size: 20, weight: .semibold))
                KeyboardView(model: preview)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onAppear { preview.showPreviewBar(["Thanks", "I", "The"]) }
            }
            .padding(20)
        }
        .background(BooColors.paper.ignoresSafeArea())
        .foregroundColor(BooColors.ink)
    }
}
