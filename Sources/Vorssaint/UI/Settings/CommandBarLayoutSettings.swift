// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// How the bar looks, where it stands and how big it is, on its settings page.
struct CommandBarLayoutSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = CommandBarService.shared
    @AppStorage(DefaultsKey.commandBarLook) private var look = CommandBarLook.automatic.rawValue
    @AppStorage(DefaultsKey.commandBarWidth) private var width = 0.0
    @AppStorage(DefaultsKey.commandBarListHeight) private var listHeight = 0.0

    private var text: CommandBarLayoutStrings { FeatureStrings.commandBarLayout(l10n.language) }

    private var shownWidth: Binding<Double> {
        Binding(get: { width > 0 ? width : Double(CommandBarLayout.defaultWidth) },
                set: { width = $0.rounded() })
    }

    private var shownHeight: Binding<Double> {
        Binding(get: { listHeight > 0 ? listHeight : Double(CommandBarLayout.defaultListHeight) },
                set: { listHeight = $0.rounded() })
    }

    var body: some View {
        if LiquidGlassSupport.isSupported {
            Section {
                Picker(text.look, selection: $look) {
                    Text(text.automatic).tag(CommandBarLook.automatic.rawValue)
                    Text(text.standard).tag(CommandBarLook.standard.rawValue)
                    Text(FeatureStrings.appearance(l10n.language).liquidGlass).tag(CommandBarLook.glass.rawValue)
                }
                .pickerStyle(.segmented)
                caption(text.lookCaption)
            }
        }
        Section {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(text.alignment)
                    Text(service.isFreelyPlaced ? text.free : text.name(of: service.alignment))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                CommandBarPlacePicker(selection: service.isFreelyPlaced ? nil : service.alignment, text: text) {
                    service.setAlignment($0)
                }
            }
            caption(text.alignmentCaption)
        }
        Section {
            LabeledContent(text.width) {
                slider(shownWidth, in: CommandBarLayout.widthRange, value: "\(Int(shownWidth.wrappedValue)) pt",
                       label: text.width)
            }
            LabeledContent(text.listHeight) {
                slider(shownHeight, in: CommandBarLayout.listHeightRange,
                       value: listHeight > 0 ? "\(Int(listHeight)) pt" : text.fitsRows, label: text.listHeight)
            }
            HStack(alignment: .firstTextBaseline) {
                caption(text.sizeCaption)
                Spacer(minLength: 12)
                Button(text.resetSize) { service.resetPanelSize() }
                    .disabled(width <= 0 && listHeight <= 0)
            }
        }
    }

    private func caption(_ words: String) -> some View {
        Text(words)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func slider(_ value: Binding<Double>, in range: ClosedRange<CGFloat>, value shown: String,
                        label: String) -> some View {
        HStack(spacing: 10) {
            Slider(value: value, in: Double(range.lowerBound)...Double(range.upperBound))
                .labelsHidden()
                .accessibilityLabel(label)
                .accessibilityValue(shown)
                .frame(minWidth: 140, maxWidth: 220)
            Text(shown)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .frame(width: 96, alignment: .trailing)
        }
    }
}

/// A small screen with the nine places on it.
private struct CommandBarPlacePicker: View {
    let selection: CommandBarAlignment?
    let text: CommandBarLayoutStrings
    let choose: (CommandBarAlignment) -> Void

    var body: some View {
        VStack(spacing: 4) {
            ForEach(CommandBarAlignment.Vertical.allCases, id: \.self) { vertical in
                HStack(spacing: 4) {
                    ForEach(CommandBarAlignment.Horizontal.allCases, id: \.self) { horizontal in
                        place(CommandBarAlignment(horizontal: horizontal, vertical: vertical))
                    }
                }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }

    private func place(_ place: CommandBarAlignment) -> some View {
        let isChosen = place == selection
        return Button { choose(place) } label: {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(isChosen ? Color.accentColor : Color.primary.opacity(0.08))
                .frame(width: 34, height: 18)
                .overlay(
                    Capsule()
                        .fill(isChosen ? Color.white : Color.primary.opacity(0.35))
                        .frame(width: 14, height: 3))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(text.name(of: place))
        .accessibilityLabel(text.name(of: place))
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
        .animation(.easeOut(duration: 0.15), value: isChosen)
    }
}
