// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The island's notifications on a page of their own: whether they are
/// mirrored, how they look, what happens to the system banner, and which
/// senders of an app get through.
struct NotchNotificationSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.notchNotificationsEnabled) private var enabled = true
    @AppStorage(DefaultsKey.notchDismissNativeNotifications) private var dismissNative = false
    @AppStorage(DefaultsKey.notchNotificationStyle) private var style = NotchNotificationStyle.island.rawValue
    @AppStorage(DefaultsKey.notchNotificationHideOtherSenders) private var hideOtherSenders = false
    @AppStorage(DefaultsKey.notchNotificationSound) private var sound = ""

    private var notifications: NotchNotificationStrings { FeatureStrings.notchNotifications(l10n.language) }
    private var styles: NotchNotificationStyleStrings { FeatureStrings.notchNotificationStyle(l10n.language) }
    private var senders: NotchNotificationSenderStrings { FeatureStrings.notchNotificationSenders(l10n.language) }
    private var sounds: NotchNotificationSoundStrings { FeatureStrings.notchNotificationSound(l10n.language) }
    private var focus: NotchNotificationFocusStrings { FeatureStrings.notchNotificationFocus(l10n.language) }

    /// The apps in the sender lists, named the way Finder names them, or a
    /// plain reminder when there are none yet.
    private var focusApps: some View {
        let apps = NotchNotificationSenderFilter.rules().keys.map { InstalledApps.name(for: $0) }.sorted()
        return Group {
            if apps.isEmpty {
                Text(focus.noApps).font(.callout.weight(.semibold))
            } else {
                HStack(spacing: 6) {
                    ForEach(apps, id: \.self) { name in
                        Text(name).font(.callout.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Color.indigo.opacity(0.25), in: Capsule())
                    }
                }
            }
        }
    }
    /// A value from a newer build reads as the island's own banner.
    private var current: NotchNotificationStyle { NotchNotificationStyle(rawValue: style) ?? .island }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if enabled, !permissions.accessibility { PermissionRow(kind: .accessibility) }
                SettingsCard(title: styles.title) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(NotchNotificationStyle.allCases) { option in
                            NotchNotificationStylePreview(style: option, title: styles.name(option),
                                                          selected: current == option) { style = option.rawValue }
                        }
                    }
                    Text(styles.hint).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SettingsCard {
                    SettingsRow(symbol: "bell.slash", title: notifications.hideSystemBanner,
                                caption: notifications.hideSystemBannerHint) {
                        Toggle(notifications.hideSystemBanner, isOn: $dismissNative).labelsHidden().toggleStyle(.switch)
                    }
                }
                SettingsCard {
                    NotchNotificationSendersList()
                    Divider()
                    SettingsRow(symbol: "person.crop.circle.badge.xmark", title: senders.hideOthers,
                                caption: senders.hideOthersHint) {
                        Toggle(senders.hideOthers, isOn: $hideOtherSenders).labelsHidden().toggleStyle(.switch)
                    }
                    .disabled(!dismissNative)
                }
                SettingsCard(title: sounds.soundTitle) {
                    HStack(spacing: 10) {
                        Image(systemName: sound.isEmpty ? "speaker.slash" : "speaker.wave.2")
                            .foregroundStyle(.secondary).frame(width: 20)
                        Picker(sounds.soundTitle, selection: $sound) {
                            Text(sounds.soundNone).tag("")
                            Divider()
                            ForEach(NotchNotificationSound.available, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 220)
                        Button { NotchNotificationSound.play(sound) } label: { Label(sounds.preview, systemImage: "play.fill") }
                            .disabled(sound.isEmpty)
                        Spacer()
                    }
                    Text(sounds.soundHint).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(focus.soundSteps).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(sounds.appSoundsButton) {
                        Self.openSystemSettings("x-apple.systempreferences:com.apple.Notifications-Settings.extension")
                    }
                }
                SettingsCard {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "moon.fill")
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.indigo, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 10) {
                            Text(sounds.focusTitle).font(.body.weight(.semibold))
                            Text(sounds.focusHint).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(focus.steps.enumerated()), id: \.offset) { index, step in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text("\(index + 1)")
                                            .font(.caption.weight(.bold)).monospacedDigit()
                                            .foregroundStyle(.white)
                                            .frame(width: 18, height: 18)
                                            .background(Color.indigo.opacity(0.8), in: Circle())
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(step).font(.callout).fixedSize(horizontal: false, vertical: true)
                                            if index == 3 { focusApps }
                                        }
                                    }
                                }
                            }
                            Button(sounds.focusButton) {
                                Self.openSystemSettings("x-apple.systempreferences:com.apple.Focus-Settings.extension")
                            }
                            .buttonStyle(.borderedProminent)
                            Text(focus.note).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Label {
                                Text(focus.peopleNote).font(.caption).fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "person.2.slash").foregroundStyle(.orange)
                            }
                        }
                    }
                }
                Text(notifications.privacy).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(22)
        }
        .onChange(of: [String(enabled), String(dismissNative), style, String(hideOtherSenders)]) { _, _ in
            NotchService.shared.syncWithPreferences()
        }
    }

    private static func openSystemSettings(_ address: String) {
        guard let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text(notifications.title).font(.title2.bold())
                Text(styles.pageHint).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle(notifications.title, isOn: $enabled).labelsHidden().toggleStyle(.switch)
                .accessibilityLabel(notifications.title)
        }
    }
}
