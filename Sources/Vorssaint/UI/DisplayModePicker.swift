// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The "Use as" choice for an external display: keep its own extended
/// desktop, or mirror the built-in panel. Renders nothing where that choice
/// does not exist: a single display, a closed lid, or the built-in row itself.
struct DisplayModePicker: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var brightness = BrightnessService.shared
    @ObservedObject private var mirroring = DisplayMirroringService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: DisplayModeStrings { DisplayModeStrings.localized(l10n.language) }

    private var currentStates: [DisplayMirroringSupport.Display] {
        brightness.displays.map { item in
            DisplayMirroringSupport.Display(id: item.id, isBuiltIn: item.isBuiltIn,
                                            isActive: item.isActive,
                                            mirrorsDisplayID: mirroring.mirrorSource(of: item.id))
        }
    }

    var body: some View {
        let states = currentStates
        if let state = states.first(where: { $0.id == display.id }),
           !DisplayMirroringSupport.choices(for: state, in: states).isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: compact ? 6 : 10) {
                    Text(strings.useAs)
                        .font(compact ? .system(size: 10.5, weight: .medium) : .body)
                        .foregroundStyle(compact ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    Spacer(minLength: 4)
                    Picker(strings.useAs, selection: selection(for: state, in: states)) {
                        Text(strings.extendedDisplay).tag(DisplayMirroringSupport.Mode.extended)
                        Text(strings.mirrorBuiltInDisplay).tag(DisplayMirroringSupport.Mode.mirrorBuiltIn)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(compact ? .small : .regular)
                    .fixedSize()
                    .disabled(mirroring.isPending(display.id))
                }
                if mirroring.failedDisplayIDs.contains(display.id) {
                    Text(strings.failure)
                        .font(compact ? .system(size: 10) : .caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, compact ? 0 : 38)
        }
    }

    private func selection(for state: DisplayMirroringSupport.Display,
                           in states: [DisplayMirroringSupport.Display]) -> Binding<DisplayMirroringSupport.Mode> {
        Binding(get: { DisplayMirroringSupport.mode(of: state, in: states) },
                set: { mode in mirroring.apply(mode, to: display.id, in: states) })
    }
}
