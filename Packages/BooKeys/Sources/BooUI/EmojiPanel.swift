// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(UIKit)
import BooKeys
import SwiftUI

// MARK: - Fitting into the keyboard

/// While the panel is open the keys (and the suggestion bar) are taken out of the view, so touches and VoiceOver only
/// meet the panel. Put it before the `.frame(height:)` that sizes the part.
struct HiddenWhilePanelOpen: ViewModifier {
    @ObservedObject var panel: PanelModel

    func body(content: Content) -> some View {
        if panel.isOpen {
            Color.clear
        } else {
            content
        }
    }
}

extension View {
    /// The panel's top strip takes the place of the suggestion bar while the panel is open.
    func panelStrip(_ panel: PanelModel) -> some View {
        modifier(HiddenWhilePanelOpen(panel: panel))
            .overlay(PanelStripHost(panel: panel))
    }

    /// The panel takes the place of the keys while it is open.
    func panelBody(_ panel: PanelModel, layout: LetterLayout) -> some View {
        modifier(HiddenWhilePanelOpen(panel: panel))
            .overlay(PanelBodyHost(panel: panel, layout: layout))
    }
}

struct PanelStripHost: View {
    @ObservedObject var panel: PanelModel

    var body: some View {
        switch panel.mode {
        case .emoji: EmojiStrip(panel: panel)
        case .clipboard: ClipboardStrip(panel: panel)
        case .search: SearchStrip(panel: panel)
        case .closed: EmptyView()
        }
    }
}

struct PanelBodyHost: View {
    @ObservedObject var panel: PanelModel
    let layout: LetterLayout

    var body: some View {
        switch panel.mode {
        case .emoji, .clipboard: PanelPages(panel: panel)
        case .search: SearchBody(panel: panel, layout: layout)
        case .closed: EmptyView()
        }
    }
}

// MARK: - Top strip

/// A frosted rounded pill, like the buttons of the forget strip.
private func pillBackground(_ strong: Bool = false) -> some View {
    Capsule().fill(strong ? BooColors.lime : Color.white.opacity(0.12))
}

/// Emoji grid: a search pill on the left and the name of the section on the right.
struct EmojiStrip: View {
    @ObservedObject var panel: PanelModel

    var body: some View {
        HStack(spacing: 10) {
            Button { panel.openSearch() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium))
                    Text("Search emoji").font(.system(size: 15))
                    Spacer(minLength: 0)
                }
                .foregroundColor(.white.opacity(0.7))
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(pillBackground())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search emoji")
            .accessibilityIdentifier("emoji-search")
            Text(panel.section.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: 140, alignment: .trailing)
                .accessibilityIdentifier("emoji-title")
        }
        .padding(.horizontal, 8)
    }
}

/// Search: the words typed so far, and a button back to the grid.
struct SearchStrip: View {
    @ObservedObject var panel: PanelModel

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white.opacity(0.7))
                Text(panel.query.isEmpty ? "Type a word, like heart" : panel.query)
                    .font(.system(size: 16))
                    .foregroundColor(panel.query.isEmpty ? .white.opacity(0.5) : .white)
                    .lineLimit(1)
                    .accessibilityLabel(panel.query)
                    .accessibilityIdentifier("emoji-query")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(pillBackground())
            Button { panel.closeSearch() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close search")
            .accessibilityIdentifier("emoji-search-close")
        }
        .padding(.horizontal, 8)
    }
}

// MARK: - Grid and tabs

/// The grid or the clipboard, with the tabs under it.
struct PanelPages: View {
    @ObservedObject var panel: PanelModel

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    if panel.mode == .clipboard {
                        ClipboardTab(panel: panel)
                    } else {
                        EmojiGrid(panel: panel)
                    }
                    PanelTabs(panel: panel)
                        .frame(height: 38)
                }
                if let popup = panel.tonePopup {
                    TonePopupView(panel: panel, popup: popup, width: geo.size.width)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .coordinateSpace(name: "panel")
        }
    }
}

/// The bottom strip: ABC, one tab per section, the clipboard tab and a delete key that repeats while held.
struct PanelTabs: View {
    @ObservedObject var panel: PanelModel

    var body: some View {
        HStack(spacing: 2) {
            Button { panel.abcTapped() } label: {
                Text("ABC")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 44, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Letters")
            .accessibilityIdentifier("emoji-abc")

            ForEach(EmojiCategory.allCases, id: \.self) { category in
                tab(
                    symbol: category.symbol, title: category.title, id: "tab-\(category.rawValue)",
                    selected: panel.mode == .emoji && panel.section == category
                ) { panel.select(category) }
            }
            tab(symbol: "doc.on.clipboard", title: "Clipboard", id: "tab-clipboard", selected: panel.mode == .clipboard) {
                panel.openClipboard()
            }

            Image(systemName: "delete.left")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 44, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.1)))
                .contentShape(Rectangle())
                .modifier(HoldRepeat(start: { panel.startDeleting() }, stop: { panel.stopDeleting() }))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("delete")
                .accessibilityIdentifier("emoji-delete")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { panel.deleteBackward() }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    private func tab(symbol: String, title: String, id: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(selected ? BooColors.lime : .white.opacity(0.65))
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? BooColors.lime.opacity(0.16) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// Runs [start] when a finger goes down on the view and [stop] when it lifts (a delete key that repeats).
struct HoldRepeat: ViewModifier {
    let start: () -> Void
    let stop: () -> Void
    @State private var down = false

    func body(content: Content) -> some View {
        content.gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !down {
                        down = true
                        start()
                    }
                }
                .onEnded { _ in
                    down = false
                    stop()
                }
        )
    }
}

/// Where each section's heading is in the scrolled grid, to light up the right tab.
private struct HeaderOffsets: PreferenceKey {
    static var defaultValue: [EmojiCategory: CGFloat] = [:]
    static func reduce(value: inout [EmojiCategory: CGFloat], nextValue: () -> [EmojiCategory: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The emoji, one section per category under a small heading, scrolling up and down. Every line (a heading or a
/// row of emoji) is exactly as tall, so jumping to a section lands exactly even though the lines are made lazily.
struct EmojiGrid: View {
    @ObservedObject var panel: PanelModel
    static let lineHeight: CGFloat = 40

    var body: some View {
        if panel.catalog == nil {
            Text("Loading emoji...")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geo in
                grid(columns: max(5, Int(geo.size.width / 46)))
            }
        }
    }

    private func grid(columns: Int) -> some View {
        let lines = panel.gridLines(columns: columns)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        lineView(line, columns: columns)
                            .frame(height: Self.lineHeight)
                            .id(line.id)
                    }
                }
            }
            .coordinateSpace(name: "emojiScroll")
            .onPreferenceChange(HeaderOffsets.self) { offsets in
                let current = EmojiCategory.allCases.last(where: { (offsets[$0] ?? .infinity) <= 24 })
                    ?? offsets.min(by: { $0.value < $1.value })?.key
                if let current, current != panel.section {
                    DispatchQueue.main.async { panel.section = current }
                }
            }
            .onAppear { jump(proxy) }
            .onChange(of: panel.pendingSection) { _ in jump(proxy) }
        }
    }

    /// A tab was tapped: scroll its section to the top.
    private func jump(_ proxy: ScrollViewProxy) {
        guard let target = panel.pendingSection else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(GridLine.headerID(target), anchor: .top)
            panel.pendingSection = nil
        }
    }

    @ViewBuilder private func lineView(_ line: GridLine, columns: Int) -> some View {
        switch line.content {
        case .header(let category):
            header(category)
        case .note(let text):
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.45))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .cells(let cells):
            HStack(spacing: 0) {
                ForEach(cells) { cell in
                    EmojiCell(panel: panel, text: cell.text, name: cell.name, idPrefix: cell.idPrefix)
                        .frame(maxWidth: .infinity)
                }
                ForEach(0..<max(0, columns - cells.count), id: \.self) { _ in
                    Color.clear.frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func header(_ category: EmojiCategory) -> some View {
        Text(category.title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white.opacity(0.55))
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: HeaderOffsets.self, value: [category: geo.frame(in: .named("emojiScroll")).minY]
                    )
                }
            )
            .accessibilityAddTraits(.isHeader)
    }
}

/// One emoji: tap to type it, hold to pick a skin tone (when it has them).
struct EmojiCell: View {
    let panel: PanelModel
    let text: String
    let name: String
    let idPrefix: String

    var body: some View {
        GeometryReader { geo in
            Text(text)
                .font(.system(size: 30))
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .onTapGesture { panel.tapEmoji(text) }
                .onLongPressGesture(minimumDuration: 0.4) {
                    panel.holdEmoji(text, anchor: geo.frame(in: .named("panel")))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(name)
                .accessibilityIdentifier(idPrefix + text)
                .accessibilityAddTraits(.isButton)
        }
        .frame(height: 40)
    }
}

/// The six forms of a held emoji (the plain one, then light to dark), in a row above it.
struct TonePopupView: View {
    let panel: PanelModel
    let popup: TonePopup
    let width: CGFloat

    var body: some View {
        let choices = popup.item.choices
        let cell: CGFloat = 42
        let total = CGFloat(choices.count) * cell + 12
        let x = min(max(popup.anchor.midX, total / 2 + 4), width - total / 2 - 4)
        let y = popup.anchor.minY >= 56 ? popup.anchor.minY - 30 : popup.anchor.maxY + 30
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { panel.dismissTonePopup() }
            HStack(spacing: 0) {
                ForEach(Array(choices.enumerated()), id: \.offset) { index, text in
                    Text(text)
                        .font(.system(size: 28))
                        .frame(width: cell, height: 44)
                        .contentShape(Rectangle())
                        .onTapGesture { panel.chooseTone(index) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(index == 0 ? "default skin tone" : "skin tone \(index)")
                        .accessibilityIdentifier("tone-\(index)")
                        .accessibilityAddTraits(.isButton)
                }
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(red: 0.16, green: 0.13, blue: 0.15))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 6, x: 0, y: 3)
            )
            .position(x: x, y: y)
        }
    }
}

// MARK: - Search

/// The search: a row of matches over a small keyboard. Typing goes into the search words, never into the app.
struct SearchBody: View {
    @ObservedObject var panel: PanelModel
    let layout: LetterLayout

    var body: some View {
        GeometryReader { geo in
            let width = Double(geo.size.width)
            let placed = EmojiSearchLayout.frames(rows: EmojiSearchLayout.rows(layout: layout), width: width)
                .map { PlacedKey(key: $0.key, rect: $0.rect) }
            ZStack(alignment: .topLeading) {
                ResultsRow(panel: panel)
                    .frame(width: geo.size.width, height: CGFloat(EmojiSearchLayout.resultsHeight))
                ForEach(placed) { item in
                    SearchKeyCap(key: item.key, panel: panel)
                        .frame(width: CGFloat(item.rect.width), height: CGFloat(item.rect.height))
                        .position(x: CGFloat(item.rect.midX), y: CGFloat(item.rect.midY))
                }
            }
        }
    }
}

/// The emoji that match the search words; tap one to type it.
struct ResultsRow: View {
    @ObservedObject var panel: PanelModel

    var body: some View {
        ZStack {
            if panel.results.isEmpty {
                Text(panel.query.isEmpty ? "Matches show up here." : "No emoji found.")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.5))
                    .accessibilityIdentifier("emoji-no-results")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(panel.results, id: \.self) { text in
                            Text(text)
                                .font(.system(size: 30))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                .onTapGesture { panel.tapEmoji(text) }
                                .accessibilityIdentifier("emoji-" + text)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A key of the search keyboard: drawn like the board's keys, tapped through SwiftUI (no swiping or accents here).
struct SearchKeyCap: View {
    let key: Key
    let panel: PanelModel

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(key.kind == .enter ? 0 : 0.14), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.35), radius: 0.5, x: 0, y: 1)
            content
        }
        .contentShape(Rectangle())
        .modifier(SearchKeyAction(key: key, panel: panel))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(key.spokenName)
        .accessibilityIdentifier("search-" + key.id)
        .accessibilityAddTraits(.isButton)
    }

    private var fill: AnyShapeStyle {
        if key.kind == .enter { return AnyShapeStyle(BooColors.lime) }
        let top = key.isFunction ? 0.09 : 0.17
        let bottom = key.isFunction ? 0.05 : 0.11
        return AnyShapeStyle(
            LinearGradient(
                colors: [Color.white.opacity(top), Color.white.opacity(bottom)], startPoint: .top, endPoint: .bottom
            )
        )
    }

    @ViewBuilder private var content: some View {
        switch key.kind {
        case .character:
            Text(key.label).font(.system(size: 21)).foregroundColor(.white)
        case .delete:
            Image(systemName: "delete.left").font(.system(size: 17, weight: .medium)).foregroundColor(.white)
        case .enter:
            Text(key.label).font(.system(size: 15, weight: .semibold)).foregroundColor(BooColors.ink)
        default:
            Text(key.label).font(.system(size: 15, weight: .medium)).foregroundColor(.white.opacity(0.9))
        }
    }
}

/// Delete repeats while held; every other key types on a tap.
struct SearchKeyAction: ViewModifier {
    let key: Key
    let panel: PanelModel

    func body(content: Content) -> some View {
        if key.kind == .delete {
            content.modifier(HoldRepeat(start: { panel.startSearchDeleting() }, stop: { panel.stopDeleting() }))
        } else {
            content.onTapGesture { panel.searchKey(key) }
        }
    }
}
#endif
