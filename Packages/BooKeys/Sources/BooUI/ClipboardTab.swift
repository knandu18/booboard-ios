// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(UIKit)
import BooKeys
import SwiftUI

/// Clipboard tab, top strip: the title and the Copy button (saves the text selected in the app).
struct ClipboardStrip: View {
    @ObservedObject var panel: PanelModel

    var body: some View {
        HStack(spacing: 10) {
            Text("Clipboard")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white.opacity(0.85))
            Spacer(minLength: 0)
            Button { panel.copySelected() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.doc").font(.system(size: 13, weight: .semibold))
                    Text("Copy selected text").font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(BooColors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14)
                .frame(minHeight: 32)
                .background(Capsule().fill(BooColors.lime))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copy selected text")
            .accessibilityIdentifier("clip-copy")
        }
        .padding(.horizontal, 10)
    }
}

/// BooBoard's own clipboard: what the Copy button saved. Tap to paste; pinned items stay on top.
struct ClipboardTab: View {
    @ObservedObject var panel: PanelModel

    var body: some View {
        VStack(spacing: 0) {
            if let message = panel.message {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundColor(BooColors.lime.opacity(0.9))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 3)
                    .accessibilityIdentifier("clip-message")
            }
            if panel.clips.isEmpty {
                emptyState
            } else {
                list
                footer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 26))
                .foregroundColor(.white.opacity(0.35))
                .accessibilityHidden(true)
            Text("BooBoard keeps its own private clipboard. Select text in any app, tap Copy, and it shows up here to paste. It never leaves this keyboard.")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .accessibilityIdentifier("clip-empty")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(Array(panel.clips.enumerated()), id: \.element.id) { index, clip in
                    ClipRow(panel: panel, clip: clip, index: index, open: panel.openClip == clip.id)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var footer: some View {
        if panel.hasUnpinnedClips {
            HStack {
                Spacer()
                Button { panel.clearUnpinnedTapped() } label: {
                    Text(panel.confirmingClear ? "Tap again to clear" : "Clear unpinned")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(panel.confirmingClear ? BooColors.ink : .white.opacity(0.8))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 26)
                        .background(Capsule().fill(panel.confirmingClear ? BooColors.lime : Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("clip-clear")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
        }
    }
}

/// One saved item: its text (tap to paste), a pin mark, and a "..." button that opens Pin and Delete.
struct ClipRow: View {
    let panel: PanelModel
    let clip: ClipItem
    let index: Int
    let open: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                textPart
                Button { panel.toggleActions(clip) } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white.opacity(0.7))
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More")
                .accessibilityIdentifier("clip-more-\(index)")
            }
            if open { actions }
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.1)))
        .padding(.horizontal, 6)
    }

    private var textPart: some View {
        HStack(spacing: 6) {
            if clip.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 12))
                    .foregroundColor(BooColors.lime)
            }
            Text(clip.text)
                .font(.system(size: 15))
                .foregroundColor(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 32)
        .contentShape(Rectangle())
        .onTapGesture { panel.paste(clip) }
        .onLongPressGesture(minimumDuration: 0.5) { panel.toggleActions(clip) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(clip.text)
        .accessibilityIdentifier("clip-item-\(index)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: pinName) { panel.togglePin(clip) }
        .accessibilityAction(named: "Delete") { panel.delete(clip) }
    }

    private var pinName: String { clip.pinned ? "Unpin" : "Pin" }

    private var actions: some View {
        HStack(spacing: 8) {
            actionPill(clip.pinned ? "Unpin" : "Pin", icon: clip.pinned ? "pin.slash" : "pin", id: "clip-pin") {
                panel.togglePin(clip)
            }
            actionPill("Delete", icon: "trash", id: "clip-delete") { panel.delete(clip) }
        }
    }

    private func actionPill(_ title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 14, weight: .medium))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(Capsule().fill(Color.white.opacity(0.16)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
#endif
