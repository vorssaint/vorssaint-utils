// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The actions for the chosen entry, in the window's bottom right corner: the
/// lines, and a search field that has the keyboard from the moment it opens.
struct ClipboardActionsPanel: View {
    let title: String
    let glass: Bool

    @ObservedObject private var history = ClipboardHistoryService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var searching: Bool

    private static let width: CGFloat = 360
    private static let rowHeight: CGFloat = 35
    private static let ruleHeight: CGFloat = 9
    private static let listLimit: CGFloat = 345

    private var detailText: ClipboardDetailStrings { FeatureStrings.clipboardDetail(l10n.language) }

    var body: some View {
        let actions = history.visibleQuickActions
        ZStack(alignment: .bottomTrailing) {
            // A click anywhere else in the window closes the panel.
            Color.black.opacity(0.001)
                .onTapGesture { history.closeQuickActions() }
            VStack(spacing: 0) {
                Text(title.isEmpty ? detailText.actionsShortcut : title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 11)
                    .padding(.bottom, 4)
                list(actions)
                Divider().opacity(0.6)
                TextField(detailText.searchActions, text: $history.quickActionQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($searching)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
            }
            .frame(width: Self.width)
            .background(backdrop)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
            .padding(8)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
        .onAppear { DispatchQueue.main.async { searching = true } }
    }

    private func list(_ actions: [ClipboardQuickAction]) -> some View {
        let rules = zip(actions, actions.dropFirst()).filter { $0.section != $1.section }.count
        let height = CGFloat(actions.count) * Self.rowHeight + CGFloat(rules) * Self.ruleHeight + 8
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                        if index > 0, actions[index - 1].section != action.section {
                            Divider().opacity(0.6)
                                .padding(.horizontal, 8)
                                .frame(height: Self.ruleHeight)
                        }
                        row(action, index: index)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
            }
            .frame(maxHeight: min(height, Self.listLimit))
            .onChange(of: history.quickActionIndex) { _, index in
                if actions.indices.contains(index) { proxy.scrollTo(actions[index].id) }
            }
        }
    }

    private func row(_ action: ClipboardQuickAction, index: Int) -> some View {
        let chosen = index == history.quickActionIndex
        return Button {
            history.runQuickAction(at: index)
        } label: {
            HStack(spacing: 11) {
                Group {
                    if let icon = action.icon {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: action.symbol).font(.system(size: 14))
                    }
                }
                .frame(width: 19, height: 19)
                Text(action.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    ForEach(action.key?.caps ?? [], id: \.self) { cap in
                        keyCap(cap)
                    }
                }
            }
            .foregroundStyle(action.destructive ? Self.destructiveColor : Color.primary)
            .padding(.horizontal, 10)
            .frame(height: Self.rowHeight)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(chosen && action.isEnabled ? 0.12 : 0)))
            .contentShape(Rectangle())
            .opacity(action.isEnabled ? 1 : 0.38)
        }
        .buttonStyle(.plain)
        .disabled(!action.isEnabled)
        .onHover { if $0 { history.selectQuickAction(index) } }
        .id(action.id)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// The coral the system uses for removing, lighter than pure red.
    private static let destructiveColor = Color(nsColor: .systemRed).opacity(0.92)

    private func keyCap(_ cap: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Text(cap)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.secondary)
            .frame(minWidth: 21, minHeight: 21)
            .background(shape.fill(Color.primary.opacity(0.05)))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.17), lineWidth: 1))
    }

    @ViewBuilder private var backdrop: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
#if compiler(>=6.2)
        if #available(macOS 26.0, *), glass {
            // Denser than the window, so the list behind it does not read through.
            shape.fill(Color.clear)
                .glassEffect(.regular, in: shape)
                .overlay(shape.fill(colorScheme == .dark ? Color.black : Color.white).opacity(0.55))
        } else {
            shape.fill(.thickMaterial)
        }
#else
        shape.fill(.thickMaterial)
#endif
    }
}

private struct ClipboardGlassKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether the history window is drawn in Liquid Glass.
    var clipboardGlass: Bool {
        get { self[ClipboardGlassKey.self] }
        set { self[ClipboardGlassKey.self] = newValue }
    }
}

struct ClipboardGlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(Color.primary.opacity(0.08), in: Capsule())
        }
#else
        content.background(Color.primary.opacity(0.08), in: Capsule())
#endif
    }
}

/// Lifts the preview off a glass window as a soft card of its own. A plain
/// fill, since glass laid on glass reads as mud.
struct ClipboardGlassCard: ViewModifier {
    let glass: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if glass {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            content
                .background(shape.fill(Color.primary.opacity(0.055)))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.8))
                .clipShape(shape)
                .padding(.vertical, 8)
                .padding(.trailing, 8)
        } else {
            content
        }
    }
}

/// The preview's buttons: glass capsules on a glass window, the usual
/// bordered ones otherwise.
struct ClipboardButtonStyle: ViewModifier {
    var prominent = false
    @Environment(\.clipboardGlass) private var glass

    @ViewBuilder func body(content: Content) -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), glass {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else {
            classic(content)
        }
#else
        classic(content)
#endif
    }

    @ViewBuilder private func classic(_ content: Content) -> some View {
        if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}
