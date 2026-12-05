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
        GeometryReader { geo in
            let rows = Layouts.rows(layer: model.state.layer, shift: model.state.shift, showsGlobe: model.showsGlobe)
            let placed = Metrics.frames(rows: rows, width: Double(geo.size.width)).map { PlacedKey(key: $0.key, rect: $0.rect) }
            ZStack(alignment: .topLeading) {
                GlassBoard()
                ForEach(placed) { item in
                    KeyCap(key: item.key, shift: model.state.shift, model: model)
                        .frame(width: CGFloat(item.rect.width), height: CGFloat(item.rect.height))
                        .position(x: CGFloat(item.rect.midX), y: CGFloat(item.rect.midY))
                }
            }
        }
        .frame(height: CGFloat(Metrics.height))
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
                .onEnded { _ in
                    pressed = false
                    stopDeleting()
                    if key.kind != .delete { model.tap(key) }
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
