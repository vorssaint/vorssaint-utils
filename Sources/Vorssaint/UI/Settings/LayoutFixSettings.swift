// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import SwiftUI

struct LayoutFixSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = LayoutFixService.shared
    @ObservedObject private var secureInput = SecureInputMonitor.shared
    @AppStorage(DefaultsKey.layoutFixEnabled) private var enabled = false
    @AppStorage(DefaultsKey.layoutFixTrigger) private var triggerRaw = LayoutFixTrigger.rightOption.rawValue
    @State private var excluded: [String] = UserDefaults.standard.stringArray(
        forKey: DefaultsKey.layoutFixExcludedLayouts) ?? []

    private var text: LayoutFixStrings { FeatureStrings.layoutFix(l10n.language) }

    /// Every enabled layout, named the way the Input menu names it.
    private var enabledLayouts: [(id: String, name: String)] {
        InputSourceSelection.selectableInputSources().compactMap { source in
            guard InputSourceSelection.inputSourceString(source, property: kTISPropertyInputSourceType)
                    == kTISTypeKeyboardLayout as String,
                  let id = InputSourceSelection.inputSourceString(source, property: kTISPropertyInputSourceID)
            else { return nil }
            return (id, InputSourceSelection.inputSourceString(source, property: kTISPropertyLocalizedName) ?? id)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(text.pageTitle).font(.title2.bold())
                    Text(text.hubDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                mainCard
                if enabled {
                    triggerCard
                    if service.isRunning {
                        tryCard
                    }
                    layoutsCard
                    SettingsCard { MouseExceptionsList(scope: .layoutFix) }
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
        .toggleStyle(.switch)
        .observesSecureInput(isActive: enabled)
    }

    private var mainCard: some View {
        SettingsCard {
            SettingsRow(symbol: AppFeature.layoutFix.symbolName, title: text.enableToggle,
                        caption: text.enableCaption) {
                Toggle(text.enableToggle, isOn: $enabled)
                    .labelsHidden()
                    .onChange(of: enabled) { _, value in
                        LayoutFixService.shared.syncWithPreferences()
                        guard value, !permissions.accessibility else { return }
                        permissions.requestAccessibility()
                        permissions.openAccessibilitySettings()
                    }
            }
            if enabled, service.isRunning {
                Label(text.activeNow, systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .padding(.leading, settingsRowTextInset)
            }
            if enabled, !permissions.accessibility {
                Divider()
                PermissionRow(kind: .accessibility)
            }
            // A browser can keep Secure Input on after its password field is
            // gone, and every fix waits for it without a word.
            if enabled, secureInput.holder != .off {
                Divider()
                SecureInputRow()
            }
        }
    }

    private var triggerCard: some View {
        SettingsCard(title: text.triggerSection) {
            HStack(spacing: 10) {
                ForEach(LayoutFixTrigger.allCases) { trigger in
                    LayoutFixTriggerChoice(trigger: trigger, title: text.triggerLabel(trigger),
                                           selected: triggerBinding.wrappedValue == trigger) {
                        triggerBinding.wrappedValue = trigger
                    }
                }
            }
            Text(text.triggerCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var tryCard: some View {
        SettingsCard(title: text.trySection) {
            LayoutFixTryField(prompt: text.tryPrompt)
        }
    }

    private var layoutsCard: some View {
        SettingsCard(title: text.layoutsSection) {
            ForEach(Array(enabledLayouts.enumerated()), id: \.element.id) { index, layout in
                if index > 0 { Divider() }
                // Layout names come from the system, not from Vorssaint's
                // strings, so the row carries its own label.
                Toggle(isOn: participates(layout.id)) {
                    Label(layout.name, systemImage: "keyboard")
                }
                .toggleStyle(TrailingSwitchToggleStyle())
            }
            Text(text.layoutsCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var triggerBinding: Binding<LayoutFixTrigger> {
        Binding(
            get: { LayoutFixTrigger.sanitized(triggerRaw) },
            set: {
                triggerRaw = $0.rawValue
                LayoutFixService.shared.syncWithPreferences()
            }
        )
    }

    private func participates(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !excluded.contains(id) },
            set: { included in
                excluded.removeAll { $0 == id }
                if !included { excluded.append(id) }
                UserDefaults.standard.set(excluded, forKey: DefaultsKey.layoutFixExcludedLayouts)
            }
        )
    }
}

/// A field to try the fix in. Vorssaint never retypes into its own windows,
/// so a tap while this field has the keys fixes its last word right here,
/// with the same ranking and the same input source switch.
private struct LayoutFixTryField: View {
    let prompt: String
    @State private var text = ""
    @State private var cycle: LayoutFixCycle?
    /// The text right after the last tap: a later tap continues the cycle
    /// only while nothing was typed since.
    @State private var shownText: String?
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt))
            .labelsHidden()
            .textFieldStyle(.plain)
            .font(.title3)
            .focused($focused)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(nsColor: .textBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(focused ? Color.accentColor.opacity(0.7) : Color.secondary.opacity(0.25),
                                  lineWidth: focused ? 1.5 : 1)
            }
            .onReceive(NotificationCenter.default.publisher(for: LayoutFixService.ownWindowTap)) { _ in
                if focused { tap() }
            }
    }

    private func tap() {
        let trailing = String(text.reversed().prefix(while: \.isWhitespace).reversed())
        let body = String(text.dropLast(trailing.count))
        let wordStart = body.lastIndex(where: \.isWhitespace).map(body.index(after:)) ?? body.startIndex
        let prefix = String(body[..<wordStart])
        var current: LayoutFixCycle
        if let cycle, text == shownText {
            current = cycle
        } else if let readings = LayoutFixService.shared.tryReadings(of: String(body[wordStart...])) {
            current = readings
        } else {
            return NSSound.beep()
        }
        let next = current.advance()
        text = prefix + next.text + trailing
        shownText = text
        cycle = current
        LayoutFixService.shared.trySwitchSource(after: next, in: current)
    }
}

/// One trigger as a tile, drawn like the Monitor page's style choices: a
/// small key row with the keys that fire lit.
private struct LayoutFixTriggerChoice: View {
    let trigger: LayoutFixTrigger
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                keys
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selected ? Color.accentColor : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(selected ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.55) : .clear, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The bottom-row keys around the trigger, as they sit on the keyboard.
    @ViewBuilder
    private var keys: some View {
        switch trigger {
        case .rightOption:
            HStack(spacing: 4) { key("⌘", lit: false); key("⌥", lit: true) }
        case .leftOption:
            HStack(spacing: 4) { key("⌥", lit: true); key("⌘", lit: false) }
        case .doubleShift:
            HStack(spacing: 4) { key("⇧", lit: true); key("⇧", lit: true) }
        }
    }

    private func key(_ glyph: String, lit: Bool) -> some View {
        Text(glyph)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(lit ? Color.white : Color.white.opacity(0.45))
            .frame(width: 26, height: 22)
            .background(lit ? Color.accentColor : Color.white.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}
