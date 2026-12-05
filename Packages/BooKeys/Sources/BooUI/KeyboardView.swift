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
                        KeyCap(key: item.key, shift: model.state.shift, pressed: model.pressed.contains(item.key.id), model: model)
                            .frame(width: CGFloat(item.rect.width), height: CGFloat(item.rect.height))
                            .position(x: CGFloat(item.rect.midX), y: CGFloat(item.rect.midY))
                    }
                    TrailView(trail: model.trail)
                        .allowsHitTesting(false)
                    // One touch layer over all keys, so a finger can slide across them (swipe) and fast two-thumb
                    // typing keeps its order.
                    TouchSurface { event in model.touch(event, placed: placed, width: width) }
                    // For tests: whether swipe typing is ready (its word paths are built once, in the background).
                    Text(model.swipeReady ? "ready" : "building")
                        .font(.system(size: 1))
                        .opacity(0.02)
                        .frame(width: 2, height: 2)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("swipe-status")
                }
            }
            .frame(height: CGFloat(Metrics.height))
        }
        .background(GlassBoard())
        .frame(height: CGFloat(Metrics.totalHeight))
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
}
#endif
