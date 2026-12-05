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
                .frame(height: CGFloat(Metrics.barHeight))
            GeometryReader { geo in
                let width = Double(geo.size.width)
                let rows = Layouts.rows(layer: model.state.layer, shift: model.state.shift, showsGlobe: model.showsGlobe)
                let placed = Metrics.frames(rows: rows, width: width).map { PlacedKey(key: $0.key, rect: $0.rect) }
                ZStack(alignment: .topLeading) {
                    ForEach(placed) { item in
                        KeyCap(key: item.key, rect: item.rect, boardWidth: width, shift: model.state.shift, model: model)
                            .frame(width: CGFloat(item.rect.width), height: CGFloat(item.rect.height))
                            .position(x: CGFloat(item.rect.midX), y: CGFloat(item.rect.midY))
                    }
                }
            }
            .frame(height: CGFloat(Metrics.height))
        }
        .background(GlassBoard())
        .frame(height: CGFloat(Metrics.totalHeight))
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

/// One key: draws itself, and handles its touch. Delete repeats while held.
struct KeyCap: View {
    let key: Key
    /// Where the key sits on the board, to turn a touch into a board point for the typo model.
    let rect: KeyRect
    let boardWidth: Double
    let shift: Shift
    @ObservedObject var model: KeyboardModel

    @State private var pressed = false
    @State private var repeatTimer: Timer?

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
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed else { return }
                    pressed = true
                    if key.kind == .delete { startDeleting() }
                }
                .onEnded { value in
                    pressed = false
                    stopDeleting()
                    if key.kind != .delete {
                        let point = KeyPoint(x: rect.x + Double(value.location.x), y: rect.y + Double(value.location.y))
                        model.tap(key, at: point, width: boardWidth)
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(key.spokenName)
        .accessibilityIdentifier(key.id)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.tap(key) }
        .onDisappear { stopDeleting() }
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
                .font(.system(size: 23, weight: .regular))
                .foregroundColor(.white)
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
        case .enter:
            Text(key.label)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(BooColors.ink)
        case .space, .layer:
            Text(key.label)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
        }
    }

    private func startDeleting() {
        model.tap(key)
        stopDeleting()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                self.model.tap(self.key)
            }
        }
    }

    private func stopDeleting() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}
#endif
