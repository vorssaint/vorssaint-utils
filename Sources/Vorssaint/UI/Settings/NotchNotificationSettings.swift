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

    private var notifications: NotchNotificationStrings { FeatureStrings.notchNotifications(l10n.language) }
    private var styles: NotchNotificationStyleStrings { FeatureStrings.notchNotificationStyle(l10n.language) }
    private var senders: NotchNotificationSenderStrings { FeatureStrings.notchNotificationSenders(l10n.language) }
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
                Text(notifications.privacy).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(22)
        }
        .onChange(of: [String(enabled), String(dismissNative), style, String(hideOtherSenders)]) { _, _ in
            NotchService.shared.syncWithPreferences()
        }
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
