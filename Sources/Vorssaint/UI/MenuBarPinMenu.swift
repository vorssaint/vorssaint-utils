// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// "Pin to Menu Bar" or "Unpin from Menu Bar" for one control.
struct MenuBarPinButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var pins = MenuBarPinStore.shared
    let controlID: String

    var body: some View {
        let strings = FeatureStrings.menuBarPins(l10n.language)
        let isPinned = pins.isPinned(controlID)
        let label = isPinned ? strings.unpin : strings.pin
        Button {
            pins.setPinned(!isPinned, id: controlID)
        } label: {
            Label(label, systemImage: isPinned ? "pin.fill" : "pin")
        }
        .help(label)
    }
}

/// The same command as a small pin next to a control. It draws nothing for a
/// control that cannot be pinned.
struct MenuBarPinIcon: View {
    @ObservedObject private var pins = MenuBarPinStore.shared
    let controlID: String?

    var body: some View {
        if let controlID, MenuBarControlCatalog.shared.control(for: controlID) != nil {
            MenuBarPinButton(controlID: controlID)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(pins.isPinned(controlID) ? Color.accentColor : .secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
    }
}

/// The pin as a settings row with a switch.
struct MenuBarPinRow: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var pins = MenuBarPinStore.shared
    let controlID: String

    var body: some View {
        let strings = FeatureStrings.menuBarPins(l10n.language)
        SettingsRow(symbol: "pin.fill", title: strings.pin, caption: strings.caption) {
            Toggle(strings.pin, isOn: Binding(get: { pins.isPinned(controlID) },
                                              set: { pins.setPinned($0, id: controlID) }))
                .labelsHidden()
        }
    }
}

extension View {
    /// Adds the pin command to a row's context menu. A row whose control cannot
    /// be pinned is left as it is.
    @ViewBuilder
    func menuBarPinMenu(_ controlID: String?) -> some View {
        if let controlID, MenuBarControlCatalog.shared.control(for: controlID) != nil {
            contextMenu { MenuBarPinButton(controlID: controlID) }
        } else {
            self
        }
    }

    /// Lets the view be dragged onto the menu bar, which pins its control.
    func menuBarPinDrag(_ controlID: String) -> some View {
        onDrag {
            MenuBarDropStrip.shared.provider(
                for: .control(controlID),
                label: FeatureStrings.menuBarPins(L10n.shared.language).pin,
                drop: { MenuBarPinStore.shared.setPinned(true, id: controlID) })
        }
    }

    /// Puts a visible pin beside a row while the panel is being edited. A row
    /// without a pin keeps the same space free, so the buttons before it line up.
    func menuBarPinIcon(_ controlID: String?, editing: Bool) -> some View {
        HStack(spacing: 0) {
            self
            if editing {
                ZStack {
                    Color.clear
                    MenuBarPinIcon(controlID: controlID)
                }
                .frame(width: 22, height: 22)
                // The row ends in its own inset. The pin moves into it, and
                // its symbol ends where the row's content would.
                .padding(.leading, -6)
                .padding(.trailing, 4)
            }
        }
    }
}
