// SPDX-License-Identifier: GPL-3.0-or-later
#if canImport(UIKit)
import BooKeys
import SwiftUI

/// BooBoard's colours (the same as the Android app).
public enum BooColors {
    public static let lime = Color(red: 0xE3 / 255, green: 0xF7 / 255, blue: 0x94 / 255)
    public static let ink = Color(red: 0x16 / 255, green: 0x10 / 255, blue: 0x15 / 255)
    public static let paper = Color(red: 0xF6 / 255, green: 0xF5 / 255, blue: 0xEE / 255)
}

/// The dark glass keyboard: ink board with soft lime glows, frosted keys, lime return key.
public struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel

    public init(model: KeyboardModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 0) {
            SuggestionBar(model: model)
                .panelStrip(model.panel)
                .frame(height: CGFloat(Metrics.barHeight))
            GeometryReader { geo in
                let width = Double(geo.size.width)
                let rows = Layouts.rows(
                    layer: model.state.layer, shift: model.state.shift, showsGlobe: model.showsGlobe,
                    layout: model.language.layout, spaceLabel: model.spaceLabel
                )
                let placed = Metrics.frames(rows: rows, width: width).map { PlacedKey(key: $0.key, rect: $0.rect) }
                let letterSize = CGFloat(Metrics.letterFontSize(width: width, columns: Metrics.columns(rows: rows)))
                ZStack(alignment: .topLeading) {
                    ForEach(placed) { item in
                        KeyCap(
                            key: item.key, shift: model.state.shift, pressed: model.pressed.contains(item.key.id), model: model,
                            letterSize: letterSize
                        )
                            .frame(width: CGFloat(item.rect.width), height: CGFloat(item.rect.height))
                            .position(x: CGFloat(item.rect.midX), y: CGFloat(item.rect.midY))
                    }
                    TrailView(trail: model.trail)
                        .allowsHitTesting(false)
                    if let popup = model.accents {
                        AccentPopupView(popup: popup)
                            .allowsHitTesting(false)
                    }
                    // One touch layer over all keys, so a finger can slide across them (swipe) and fast two-thumb
                    // typing keeps its order.
                    TouchSurface { event in model.touch(event, placed: placed, width: width) }
                    if model.showingLanguages {
                        LanguageList(model: model)
                    }
                    // For tests: whether swipe typing is ready (its word paths are built once, in the background).
                    Text(model.swipeReady ? "ready" : "building")
                        .font(.system(size: 1))
                        .opacity(0.02)
                        .frame(width: 2, height: 2)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("swipe-status")
                }
            }
            .panelBody(model.panel, layout: model.language.layout)
            .frame(height: CGFloat(Metrics.height))
        }
        .background(GlassBoard())
        .frame(height: CGFloat(Metrics.totalHeight))
    }
}

/// Accents of a held key, in a row above it; the finger slides to pick one and lifts to type it.
public struct AccentPopup: Equatable {
    let touch: ObjectIdentifier
    /// What each cell types (lower case; shift applies when typed) and what it shows.
    let options: [String]
    let labels: [String]
    let cells: [KeyRect]
    var selected = 0

    init(touch: ObjectIdentifier, options: [String], labels: [String], key: KeyRect, boardWidth: Double) {
        self.touch = touch
        self.options = options
        self.labels = labels
        let w = key.width, total = Double(options.count) * key.width
        var x = key.x
        if x + total > boardWidth - 3 { x = max(3, boardWidth - 3 - total) }
        let y = key.y - key.height - 6
        cells = (0..<options.count).map { KeyRect(x: x + Double($0) * w, y: y, width: w, height: key.height) }
    }

    mutating func select(x: Double) {
        guard let first = cells.first, first.width > 0 else { return }
        selected = min(max(Int((x - first.x) / first.width), 0), options.count - 1)
    }
}

struct AccentPopupView: View {
    let popup: AccentPopup

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let first = popup.cells.first, let last = popup.cells.last {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(red: 0.16, green: 0.13, blue: 0.15))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 6, x: 0, y: 3)
                    .frame(width: CGFloat(last.maxX - first.x + 8), height: CGFloat(first.height + 8))
                    .position(x: CGFloat((first.x + last.maxX) / 2), y: CGFloat(first.midY))
            }
            ForEach(Array(popup.cells.enumerated()), id: \.offset) { i, cell in
                Text(popup.labels[i])
                    .font(.system(size: 22))
                    .foregroundColor(i == popup.selected ? BooColors.ink : .white)
                    .frame(width: CGFloat(cell.width - 2), height: CGFloat(cell.height - 2))
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(i == popup.selected ? BooColors.lime : Color.clear)
                    )
                    .position(x: CGFloat(cell.midX), y: CGFloat(cell.midY))
                    .accessibilityIdentifier("accent-\(popup.options[i])")
            }
        }
    }
}

/// The languages to type in, over the keys (holding the space bar opens it).
struct LanguageList: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Language")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Button { model.closeLanguages() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white.opacity(0.8))
                        .frame(width: 32, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("lang-close")
            }
            Text("Tap to switch \u{00B7} + to also type in it")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.55))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("lang-hint")
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(Language.all) { language in
                        let current = language == model.language
                        let blendable = model.language.canBlend(with: language)
                        Button { model.chooseLanguage(language) } label: {
                            HStack(spacing: 6) {
                                Text(language.name)
                                    .font(.system(size: 15, weight: current ? .semibold : .regular))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Spacer(minLength: 0)
                                if current { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                            }
                            .foregroundColor(current ? BooColors.ink : .white)
                            .padding(.leading, 12)
                            .padding(.trailing, blendable ? 42 : 12)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(BlendButton.rowFill(primary: current, second: model.secondLanguage == language))
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("lang-\(language.id)")
                        .overlay(alignment: .trailing) {
                            if blendable { BlendButton(model: model, language: language) }
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.1, green: 0.08, blue: 0.09).opacity(0.97))
        )
        .padding(4)
    }
}

/// The lime line a swipe leaves behind the finger, and a pill above the fingertip with the word so far.
struct TrailView: View {
    @ObservedObject var trail: SwipeTrail

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Path { p in
                    guard let first = trail.points.first else { return }
                    p.move(to: first)
                    for q in trail.points.dropFirst() { p.addLine(to: q) }
                }
                .stroke(BooColors.lime.opacity(0.85), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))

                if let word = trail.preview, !word.isEmpty, let head = trail.points.last {
                    let w = min(geo.size.width - 8, max(56, CGFloat(word.count) * 11 + 32))
                    let h: CGFloat = 36
                    Text(word)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(BooColors.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: w, height: h)
                        .background(Capsule().fill(BooColors.lime))
                        .shadow(color: .black.opacity(0.3), radius: 3, x: 0, y: 2)
                        // Above the fingertip, kept inside the keyboard: for the top row it rises over the
                        // suggestion bar, which has nothing to offer mid-swipe.
                        .position(
                            x: min(max(head.x, w / 2 + 4), geo.size.width - w / 2 - 4),
                            y: max(h / 2 + 3 - CGFloat(Metrics.barHeight), head.y - 56 - h / 2)
                        )
                        .accessibilityIdentifier("swipe-preview")
                }
            }
        }
    }
}

/// The swipe in progress: its points and the word it is making (its own object, so the keys are not redrawn on
/// every finger move).
public final class SwipeTrail: ObservableObject {
    @Published public var points: [CGPoint] = []
    @Published public var preview: String?
}

/// A touch on the key area.
struct TouchEvent {
    enum Phase { case began, moved, ended, cancelled }
    let id: ObjectIdentifier
    let phase: Phase
    let point: CGPoint
}

/// A plain UIKit view that reports every touch (several at once) with its position.
struct TouchSurface: UIViewRepresentable {
    let onEvent: (TouchEvent) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.onEvent = onEvent
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onEvent = onEvent
    }

    final class TouchView: UIView {
        var onEvent: (TouchEvent) -> Void = { _ in }

        private func send(_ touches: Set<UITouch>, _ phase: TouchEvent.Phase) {
            for t in touches { onEvent(TouchEvent(id: ObjectIdentifier(t), phase: phase, point: t.location(in: self))) }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { send(touches, .began) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { send(touches, .moved) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { send(touches, .ended) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { send(touches, .cancelled) }
    }
}

/// Three suggestions above the keys: the middle one is the best. A bold one is what space will put in;
/// a word in quotes keeps what you typed. Holding a suggestion shows the forget strip instead.
struct SuggestionBar: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        if let held = model.held {
            ForgetStrip(model: model, word: held.text)
        } else {
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    slot(i)
                    if i < 2 {
                        Rectangle()
                            .fill(Color.white.opacity(0.14))
                            .frame(width: 1, height: 20)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder private func slot(_ i: Int) -> some View {
        let item = i < model.bar.count ? model.bar[i] : nil
        Text(item.map(Self.display) ?? "")
            .font(.system(size: 17, weight: item?.role == .correction ? .semibold : .regular))
            .foregroundColor(item?.role == .correction ? BooColors.lime : .white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            // Hold first; a quick tap (the hold failed) picks the word.
            .gesture(
                LongPressGesture(minimumDuration: 0.5)
                    .exclusively(before: TapGesture())
                    .onEnded { value in
                        guard let item else { return }
                        switch value {
                        case .first: model.hold(item)
                        case .second: model.pick(item)
                        }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("bar-\(i)")
            .accessibilityLabel(item?.text ?? "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if let item { model.pick(item) } }
            .accessibilityAction(named: "Never suggest") { if let item { model.hold(item) } }
    }

    static func display(_ item: BarItem) -> String {
        item.role == .keep ? "\u{201C}\(item.text)\u{201D}" : item.text
    }
}

/// In place of the bar while a suggestion is held: never suggest that word, forget everything learned, or close.
struct ForgetStrip: View {
    @ObservedObject var model: KeyboardModel
    let word: String

    var body: some View {
        HStack(spacing: 8) {
            pill("Never suggest \u{201C}\(word)\u{201D}", id: "forget-word") { model.neverSuggestHeld() }
            pill(model.confirmingForgetAll ? "Tap again to forget all" : "Forget all learned", id: "forget-all",
                 warning: model.confirmingForgetAll) { model.forgetAllTapped() }
            Button { model.closeForgetStrip() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("forget-close")
        }
        .padding(.horizontal, 8)
    }

    private func pill(_ title: String, id: String, warning: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(warning ? BooColors.ink : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(
                    Capsule().fill(warning ? BooColors.lime : Color.white.opacity(0.14))
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// A key and where it goes.
struct PlacedKey: Identifiable {
    let key: Key
    let rect: KeyRect
    var id: String { key.id }
}

/// The board behind the keys.
struct GlassBoard: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.09, blue: 0.11), Color(red: 0.07, green: 0.05, blue: 0.07)],
                startPoint: .top, endPoint: .bottom
            )
            RadialGradient(colors: [BooColors.lime.opacity(0.13), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
            RadialGradient(colors: [BooColors.lime.opacity(0.08), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 220)
        }
    }
}

/// One key: draws itself. Touches come through the board's touch layer ([TouchSurface]); VoiceOver uses the action.
struct KeyCap: View {
    let key: Key
    let shift: Shift
    let pressed: Bool
    let model: KeyboardModel
    /// Font size of letters (smaller on boards with 11 keys in a row).
    var letterSize: CGFloat = 23

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(isEnter ? 0 : 0.14), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.35), radius: 0.5, x: 0, y: 1)
            content
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(key.spokenName)
        // The space bar names the language (or the two languages being blended).
        .accessibilityValue(key.kind == .space ? key.label : "")
        .accessibilityIdentifier(key.id)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.tap(key) }
    }

    private var isEnter: Bool { key.kind == .enter }

    private var fill: AnyShapeStyle {
        if isEnter {
            return AnyShapeStyle(pressed ? BooColors.lime.opacity(0.75) : BooColors.lime)
        }
        if key.kind == .shift && shift != .off {
            return AnyShapeStyle(Color.white.opacity(pressed ? 0.75 : 0.92))
        }
        let top = key.isFunction ? 0.09 : 0.17
        let bottom = key.isFunction ? 0.05 : 0.11
        let lift = pressed ? 0.14 : 0
        return AnyShapeStyle(
            LinearGradient(
                colors: [Color.white.opacity(top + lift), Color.white.opacity(bottom + lift)],
                startPoint: .top, endPoint: .bottom
            )
        )
    }

    @ViewBuilder private var content: some View {
        switch key.kind {
        case .character:
            Text(key.label)
                .font(.system(size: letterSize, weight: .regular))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        case .shift:
            Image(systemName: shift == .off ? "shift" : (shift == .on ? "shift.fill" : "capslock.fill"))
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(shift == .off ? .white : BooColors.ink)
        case .delete:
            Image(systemName: "delete.left")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.white)
        case .globe:
            Image(systemName: "globe")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.white)
        case .emoji:
            Image(systemName: "face.smiling")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.white)
        case .enter:
            Text(key.label)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(BooColors.ink)
        case .space, .layer:
            Text(key.label)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 6)
        }
    }
}
#endif
