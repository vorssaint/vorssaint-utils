// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The panel and Settings share playback state. Only panel rows are editable.
struct BackgroundSoundsRow: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var failed = false
    @ObservedObject var sounds: BackgroundSounds
    var editing = false
    var visibility: Binding<Bool>?

    private var strings: QuickToggleFeatureStrings { FeatureStrings.quickToggles(l10n.language) }
    private var selected: String {
        sounds.choices.first { $0.id == sounds.state?.selection }?.title(in: l10n.language.rawValue)
            ?? strings.backgroundSoundsTitle
    }

    private var enabled: Binding<Bool> {
        Binding(get: { sounds.state?.enabled ?? false }, set: { value in
            apply { sounds.setEnabled(value) }
        })
    }

    var body: some View {
        Group {
            if let visibility {
                VStack(spacing: 0) {
                    PanelToggleRow(title: strings.backgroundSoundsTitle,
                                   caption: failed ? strings.actionFailed : selected,
                                   systemImage: "waveform",
                                   isOn: enabled,
                                   isEditing: editing,
                                   showsDragHandle: true,
                                   visibility: visibility,
                                   needsAttention: failed)
                    if !editing {
                        controls.controlSize(.small).panelSubRowInsets()
                    }
                }
            } else {
                Toggle(isOn: enabled) {
                    Label(strings.backgroundSoundsTitle, systemImage: "waveform")
                }
                controls
                if failed {
                    Text(strings.actionFailed).font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .menuPanelWillShow)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(sounds.choices) { choice in
                    Button {
                        apply { sounds.play(choice.id) }
                    } label: {
                        let title = choice.title(in: l10n.language.rawValue)
                        if choice.id == sounds.state?.selection {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            } label: {
                Text(selected).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: 90, alignment: .leading)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .frame(width: 110, alignment: .leading)
            .accessibilityLabel(strings.backgroundSoundsTitle)
            .accessibilityValue(selected)
            Slider(value: Binding(get: { sounds.state?.volume ?? 0 }, set: { value in
                apply { sounds.setVolume(value) }
            }), in: 0...1)
            .accessibilityLabel(FeatureStrings.notch(l10n.language).volume)
            Text(sounds.state?.volume ?? 0, format: .percent.precision(.fractionLength(0)))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 34, alignment: .trailing)
        }
    }

    private func refresh() {
        failed = sounds.refresh() == nil
    }

    private func apply(_ change: () -> Bool) {
        guard AppFeature.quickToggles.isAvailable else { return }
        failed = !change()
    }
}
