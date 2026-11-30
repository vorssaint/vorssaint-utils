// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The opt-in switch for reading Mail and chat notices from the system's
/// notification database. Plain English for now, like other newer settings pages.
struct NotchNotificationDatabaseSettings: View {
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.notchNotificationsFromDatabase) private var fromDatabase = false
    @AppStorage(DefaultsKey.notchNotificationsEnabled) private var notificationsEnabled = true

    var body: some View {
        SettingsRow(symbol: "tray.full", title: "Also read the notification database",
                    caption: "Shows Mail and WhatsApp notices even when their banner is off, hidden by a Focus, or gone. Reads macOS's notification database on this Mac, only for Mail, WhatsApp, Gmail and Mimestream, and needs Full Disk Access. English only for now.") {
            Toggle("Also read the notification database", isOn: $fromDatabase).labelsHidden().toggleStyle(.switch)
        }
        if notificationsEnabled, fromDatabase, !permissions.fullDiskAccess {
            HStack {
                Text("Full Disk Access is off.").font(.callout).foregroundStyle(.secondary)
                Button("Open settings") { permissions.openFullDiskAccessSettings() }
            }
        }
    }
}
