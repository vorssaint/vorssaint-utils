// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The apps whose notifications reach the island only from the senders named
/// for them, such as a few chats of a messenger. Each row shows its names and
/// edits them in a popover, one per line, as they appear in the banner.
struct NotchNotificationSendersList: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var rules: [String: String] = Self.savedRules
    @State private var editing: String?
    @State private var sounds: [String: String] = Self.savedSounds

    private var text: NotchNotificationSenderStrings {
        FeatureStrings.notchNotificationSenders(l10n.language)
    }

    var body: some View {
        AppBundleList(title: text.listTitle,
                      caption: text.caption,
                      addTitle: text.addButton,
                      removeLabel: text.removeButton,
                      bundleIDs: Array(rules.keys),
                      reachesEveryApp: true,
                      onAdd: { bundleID in
                          var updated = rules
                          updated[bundleID] = updated[bundleID] ?? ""
                          save(updated)
                          editing = bundleID
                      },
                      onRemove: { bundleID in
                          var updated = rules
                          updated.removeValue(forKey: bundleID)
                          save(updated)
                          setSound(nil, for: bundleID)
                      }) { bundleID in
            soundMenu(for: bundleID)
            Button {
                editing = bundleID
            } label: {
                HStack(spacing: 4) {
                    Text(summary(for: bundleID))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "pencil")
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 200, alignment: .trailing)
            .help(text.editorTitle)
            .accessibilityLabel(text.editorTitle)
            .popover(isPresented: presented(bundleID), arrowEdge: .bottom) {
                editor(for: bundleID)
            }
        }
        // A restored backup changes the list behind this page.
        .onAppear { rules = Self.savedRules; sounds = Self.savedSounds }
    }

    private func editor(for bundleID: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text.editorTitle).font(.headline)
            TextEditor(text: names(for: bundleID))
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .frame(height: 140)
            Text(text.editorHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 280)
    }

    private func summary(for bundleID: String) -> String {
        let names = NotchNotificationSenderFilter.names(from: rules[bundleID] ?? "")
        return names.isEmpty ? text.noSenders : names.joined(separator: ", ")
    }

    private func presented(_ bundleID: String) -> Binding<Bool> {
        Binding(get: { editing == bundleID },
                set: { shown in if !shown, editing == bundleID { editing = nil } })
    }

    /// Kept as typed, so a line being written is not trimmed away; the
    /// filter reads it the same way the summary does.
    private func names(for bundleID: String) -> Binding<String> {
        Binding(get: { rules[bundleID] ?? "" },
                set: { value in
                    var updated = rules
                    updated[bundleID] = String(value.prefix(NotchNotificationSenderFilter.maximumStoredLength))
                    save(updated)
                })
    }

    /// Its own sound, silence, or the general one when it has none.
    private func soundMenu(for bundleID: String) -> some View {
        let text = FeatureStrings.notchNotificationSound(l10n.language)
        let current = sounds[bundleID]
        return Menu {
            Button(text.soundDefault) { setSound(nil, for: bundleID) }
            Button(text.soundNone) { setSound("", for: bundleID) }
            Divider()
            ForEach(NotchNotificationSound.available, id: \.self) { name in
                Button(name) { setSound(name, for: bundleID); NotchNotificationSound.play(name) }
            }
            Divider()
            // The app's own sound belongs to macOS; its page there turns it off.
            Button(FeatureStrings.notchNotificationFocus(l10n.language).muteInMacOS) {
                let address = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + bundleID
                if let url = URL(string: address) { NSWorkspace.shared.open(url) }
            }
        } label: {
            Image(systemName: current == nil ? "speaker.wave.2" : (current == "" ? "speaker.slash" : "speaker.wave.2.fill"))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(current.map { $0.isEmpty ? text.soundNone : $0 } ?? text.soundDefault)
        .accessibilityLabel(text.soundTitle)
    }

    private func setSound(_ name: String?, for bundleID: String) {
        var updated = sounds
        updated[bundleID] = name
        UserDefaults.standard.set(updated, forKey: DefaultsKey.notchNotificationAppSounds)
        sounds = updated
    }

    private static var savedSounds: [String: String] {
        (UserDefaults.standard.dictionary(forKey: DefaultsKey.notchNotificationAppSounds) ?? [:]).compactMapValues { $0 as? String }
    }

    private static var savedRules: [String: String] {
        let stored = UserDefaults.standard.dictionary(forKey: DefaultsKey.notchNotificationSenders) ?? [:]
        let valid = NotchNotificationSenderFilter.rules(storedValue: stored)
        return stored.compactMapValues { $0 as? String }.filter { valid[$0.key] != nil }
    }

    private func save(_ updated: [String: String]) {
        UserDefaults.standard.set(updated, forKey: DefaultsKey.notchNotificationSenders)
        rules = updated
    }
}
