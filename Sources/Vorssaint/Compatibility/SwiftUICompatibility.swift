// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

// macOS 13 stand-ins for SwiftUI additions in macOS 14 and 15. Wherever the
// system has its own version, that one runs. Purely decorative motion is
// dropped on macOS 13 rather than imitated.

// MARK: - onChange

extension View {
    /// The optional `initial` keeps these apart from SwiftUI's own, which are
    /// the better match wherever they exist.
    func onChange<Value: Equatable>(of value: Value, initial: Bool? = nil,
                                    _ action: @escaping (Value, Value) -> Void) -> some View {
        modifier(ValueChangeAction(value: value, initial: initial ?? false, action: action))
    }

    func onChange<Value: Equatable>(of value: Value, initial: Bool? = nil,
                                    _ action: @escaping () -> Void) -> some View {
        modifier(ValueChangeAction(value: value, initial: initial ?? false) { _, _ in action() })
    }
}

private struct ValueChangeAction<Value: Equatable>: ViewModifier {
    /// The older `onChange` runs the closure of the view as it was before the
    /// change. Keeping the newest one here gives actions current values, as
    /// the newer `onChange` does.
    final class Latest {
        var value: Value?
        var action: ((Value, Value) -> Void)?
    }

    let value: Value
    let initial: Bool
    let action: (Value, Value) -> Void
    @State private var latest = Latest()

    func body(content: Content) -> some View {
        if #available(macOS 14, *) {
            content.onChange(of: value, initial: initial, action)
        } else {
            older(content)
        }
    }

    private func older(_ content: Content) -> some View {
        latest.action = action
        if latest.value == nil { latest.value = value }
        let latest = latest
        return content.onChange(of: value) { new in
            let old = latest.value ?? new
            latest.value = new
            latest.action?(old, new)
        }
        .onAppear { if initial { action(value, value) } }
    }
}

// MARK: - Geometry

#if compiler(<6.0)
extension View {
    /// Xcode 16 brings this call, which also runs on macOS 13.
    func onGeometryChange<Value: Equatable>(for type: Value.Type,
                                            of transform: @escaping (GeometryProxy) -> Value,
                                            action: @escaping (Value) -> Void) -> some View {
        background {
            GeometryReader { proxy in
                let value = transform(proxy)
                Color.clear
                    .onAppear { action(value) }
                    .onChange(of: value) { _, new in action(new) }
            }
        }
    }
}
#endif

extension GeometryProxy {
    /// The height a named scroll area leaves visible, where the system tells.
    func visibleHeight(in space: String) -> CGFloat? {
        if #available(macOS 14, *) { return bounds(of: .named(space))?.height }
        return nil
    }
}

// MARK: - Symbols and transitions

extension View {
    @ViewBuilder func symbolReplaceTransition() -> some View {
        if #available(macOS 14, *) {
            contentTransition(.symbolEffect(.replace))
        } else {
            contentTransition(.opacity)
        }
    }

    @ViewBuilder func symbolBounce<Value: Equatable>(speed: Double = 1, value: Value) -> some View {
        if #available(macOS 14, *) {
            symbolEffect(.bounce, options: .speed(speed), value: value)
        } else {
            self
        }
    }

    @ViewBuilder func symbolVariableColor(reversing: Bool = false, isActive: Bool) -> some View {
        if #available(macOS 14, *) {
            if reversing {
                symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: isActive)
            } else {
                symbolEffect(.variableColor.iterative, options: .repeating, isActive: isActive)
            }
        } else {
            self
        }
    }

    @ViewBuilder func valueTransaction<Value: Equatable>(
        _ value: Value, _ transform: @escaping (inout Transaction) -> Void) -> some View {
        if #available(macOS 14, *) {
            transaction(value: value, transform)
        } else {
            self
        }
    }
}

extension AnyTransition {
    static var blurReplaceOrFade: AnyTransition {
        if #available(macOS 14, *) { return AnyTransition(.blurReplace) }
        return .opacity
    }
}

/// `withAnimation` that reports when it is through. `duration` is only used
/// where SwiftUI does not say so itself.
func withAnimation(_ animation: Animation?, duration: TimeInterval,
                   _ body: () -> Void, completion: @escaping () -> Void) {
    if #available(macOS 14, *) {
        withAnimation(animation, completionCriteria: .logicallyComplete, body, completion: completion)
    } else {
        withAnimation(animation, body)
        DispatchQueue.main.asyncAfter(deadline: .now() + (animation == nil ? 0 : duration), execute: completion)
    }
}

/// Moves a view 8 points along `direction` and lets it settle back.
struct NudgeEffect: ViewModifier {
    let trigger: Int
    let displacement: CGFloat
    @State private var travel: CGFloat = 0

    func body(content: Content) -> some View {
        if #available(macOS 14, *) {
            content.keyframeAnimator(initialValue: CGFloat.zero, trigger: trigger) { view, travel in
                view.offset(x: displacement * travel)
            } keyframes: { _ in
                CubicKeyframe(8, duration: 0.09)
                SpringKeyframe(0, duration: 0.25, spring: .smooth)
            }
        } else {
            content
                .offset(x: displacement * travel)
                .onChange(of: trigger) { _, _ in
                    withAnimation(.easeOut(duration: 0.09)) { travel = 8 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                        withAnimation(.smooth(duration: 0.25)) { travel = 0 }
                    }
                }
        }
    }
}

// MARK: - Focus and keys

extension View {
    @ViewBuilder func hidesFocusRing(_ hidden: Bool = true) -> some View {
        if #available(macOS 14, *) {
            focusEffectDisabled(hidden)
        } else {
            self
        }
    }

    /// Space on a focused checkbox. Before macOS 14 the control answers it itself.
    @ViewBuilder func onSpaceKey(_ action: @escaping () -> Void) -> some View {
        if #available(macOS 14, *) {
            focusable(interactions: .edit)
                .onKeyPress(.space) { action(); return .handled }
        } else {
            self
        }
    }

    /// Up and down arrows while the view has the focus.
    @ViewBuilder func onVerticalArrowKeys(up: @escaping () -> Void, down: @escaping () -> Void) -> some View {
        if #available(macOS 14, *) {
            onKeyPress(.upArrow) { up(); return .handled }
                .onKeyPress(.downArrow) { down(); return .handled }
        } else {
            onMoveCommand { direction in
                switch direction {
                case .up: up()
                case .down: down()
                default: break
                }
            }
        }
    }
}

// MARK: - Layout and controls

extension View {
    @ViewBuilder func withoutSidebarToggle() -> some View {
        if #available(macOS 14, *) {
            toolbar(removing: .sidebarToggle)
        } else {
            self
        }
    }

    @ViewBuilder func capsuleButtonBorder() -> some View {
        if #available(macOS 14, *) {
            buttonBorderShape(.capsule)
        } else {
            buttonBorderShape(.roundedRectangle)
        }
    }
}

extension ShapeStyle where Self == AnyShapeStyle {
    static var secondaryBackground: AnyShapeStyle {
        if #available(macOS 14, *) { return AnyShapeStyle(.background.secondary) }
        return AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
    }
}

/// A sidebar section the reader can open and close.
struct CollapsibleSection<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 14, *) {
            Section(isExpanded: $isExpanded, content: content) { Text(title) }
        } else {
            Section { DisclosureGroup(title, isExpanded: $isExpanded, content: content) }
        }
    }
}

/// A list with nothing in it yet.
struct EmptyListNotice: View {
    let title: String
    let systemImage: String

    var body: some View {
        if #available(macOS 14, *) {
            ContentUnavailableView(title, systemImage: systemImage)
        } else {
            VStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
