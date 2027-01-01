// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Controls macOS-wide status item spacing (`NSStatusItemSpacing` /
/// `NSStatusItemSelectionPadding`) so all menu bar apps can sit closer together.
struct SystemMenuBarSpacingControl: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var savedSpacing: Int? = SystemMenuBarSpacingManager.shared.currentSpacing()
    @State private var draftValue: Double = Double(
        SystemMenuBarSpacingManager.shared.currentSpacing() ?? SystemMenuBarSpacingSupport.defaultSpacing
    )
    @State private var applying = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    private var strings: SystemMenuBarSpacingStrings {
        SystemMenuBarSpacingStrings.localized(l10n.language)
    }

    private var draftInt: Int {
        SystemMenuBarSpacingSupport.sanitized(Int(draftValue.rounded()))
    }

    private var savedEffectiveInt: Int {
        savedSpacing ?? SystemMenuBarSpacingSupport.defaultSpacing
    }

    private var hasPendingChange: Bool {
        draftInt != savedEffectiveInt
    }

    private var needsSelfRelaunch: Bool {
        savedSpacing != SystemMenuBarSpacingManager.shared.launchedSpacing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsRow(symbol: "arrow.left.and.right.square",
                        title: strings.rowTitle,
                        caption: strings.rowCaption) {
                Text(valueLabel(for: draftInt))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.08), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 10) {
                previewStrip

                HStack(spacing: 6) {
                    presetChip(2, title: strings.presetTight)
                    presetChip(6, title: strings.presetCompact)
                    presetChip(10, title: strings.presetCozy)
                    presetChip(SystemMenuBarSpacingSupport.defaultSpacing, title: strings.presetDefault)
                }

                HStack(spacing: 10) {
                    Text("0 pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Slider(value: $draftValue,
                           in: Double(SystemMenuBarSpacingSupport.range.lowerBound)...Double(SystemMenuBarSpacingSupport.range.upperBound),
                           step: 1)
                    Text("\(SystemMenuBarSpacingSupport.defaultSpacing) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    if hasPendingChange {
                        Button(strings.applyButton) { applySpacing(draftInt) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(applying)
                    } else {
                        Button(strings.applyButton) { applySpacing(draftInt) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(applying)
                    }

                    Button(strings.resetButton) { applySpacing(nil) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(applying || (savedSpacing == nil && draftInt == SystemMenuBarSpacingSupport.defaultSpacing))

                    if needsSelfRelaunch {
                        Button(strings.relaunchSelfButton) {
                            SystemMenuBarSpacingManager.relaunchCurrentApp()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(applying)
                    }

                    if applying {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(statusIsError ? .red : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, settingsRowTextInset)
        }
        .onAppear { reloadFromSystem() }
    }

    private var previewStrip: some View {
        HStack(spacing: CGFloat(max(2, draftInt))) {
            Spacer(minLength: 0)
            Image(systemName: "wifi")
            Image(systemName: "battery.75")
            Image(systemName: "magnifyingglass")
            Image(systemName: "switch.2")
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(.white.opacity(0.88))
        .padding(.horizontal, 12)
        .frame(height: 26)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func presetChip(_ value: Int, title: String) -> some View {
        let selected = draftInt == value
        return Button {
            draftValue = Double(value)
        } label: {
            Text(value == SystemMenuBarSpacingSupport.defaultSpacing ? title : "\(title) \(value)")
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(selected ? Color.accentColor : .primary)
                .padding(.horizontal, 10)
                .frame(height: 25)
                .background(selected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor.opacity(0.7) : .clear, lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func valueLabel(for value: Int) -> String {
        if value >= SystemMenuBarSpacingSupport.defaultSpacing {
            return strings.systemDefaultLabel
        }
        return "\(value) pt"
    }

    private func reloadFromSystem() {
        let current = SystemMenuBarSpacingManager.shared.currentSpacing()
        savedSpacing = current
        draftValue = Double(current ?? SystemMenuBarSpacingSupport.defaultSpacing)
    }

    private func applySpacing(_ target: Int?) {
        applying = true
        statusMessage = nil
        statusIsError = false
        let normalized = SystemMenuBarSpacingSupport.storedValue(for: target)
        let currentStrings = strings
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = SystemMenuBarSpacingManager.shared.apply(normalized)
            let readBack = SystemMenuBarSpacingManager.shared.currentSpacing()
            DispatchQueue.main.async {
                applying = false
                if ok {
                    savedSpacing = readBack
                    draftValue = Double(readBack ?? SystemMenuBarSpacingSupport.defaultSpacing)
                    statusIsError = false
                    if let readBack {
                        statusMessage = String(format: currentStrings.appliedCustomFormat, readBack)
                    } else {
                        statusMessage = currentStrings.appliedDefaultMessage
                    }
                } else {
                    statusIsError = true
                    statusMessage = currentStrings.applyFailedMessage
                }
            }
        }
    }
}
