// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import EventKit
import SwiftUI

struct NotchRemindersPermissionView: View {
    var buttonStyle = false
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        let text = FeatureStrings.notchReminders(l10n.language)
        VStack(alignment: .leading, spacing: 8) {
            Text(text.permission).font(.callout).foregroundStyle(.secondary)
            if permissions.canRequestReminders {
                if permissions.remindersRequestFailed {
                    Text(text.requestFailed).font(.caption).foregroundStyle(.orange)
                }
                if buttonStyle {
                    NotchPillButton(title: text.allow, prominent: true, action: permissions.requestReminders)
                        .disabled(permissions.requestingReminders)
                } else {
                    Button(text.allow, action: permissions.requestReminders).disabled(permissions.requestingReminders)
                }
            } else {
                Label(l10n.s.permissionMissing, systemImage: "lock.fill").font(.caption)
                if buttonStyle {
                    NotchPillButton(title: text.settings, prominent: true, action: permissions.openRemindersSettings)
                } else {
                    Button(text.settings, action: permissions.openRemindersSettings)
                }
            }
        }
    }
}

struct NotchRemindersSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.notchRemindersLists) private var preference = Data()
    @State private var lists: [NotchReminderList]?
    @State private var revision = 0
    @State private var failed = false

    private var selected: Set<String> { NotchReminderListFilter.decode(preference) }

    var body: some View {
        let text = FeatureStrings.notchReminders(l10n.language)
        Group {
            if permissions.remindersAccess == .fullAccess {
                Label(l10n.s.permissionGranted, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Divider()
                Toggle(text.allLists, isOn: Binding(
                    get: { selected.isEmpty },
                    set: { all in
                        if all { save([]) }
                        else if let lists, !lists.isEmpty { save(Set(lists.map(\.id))) }
                    }))
                    .disabled(lists?.isEmpty != false && selected.isEmpty)
                if let lists {
                    let missing = NotchReminderListFilter.missing(selected, in: lists)
                    if !missing.isEmpty {
                        Text(text.missingLists).font(.caption).foregroundStyle(.orange)
                        Button(text.removeMissing) { save(selected.subtracting(missing)) }
                            .disabled(selected.isSubset(of: missing))
                    }
                    ForEach(lists) { list in
                        Toggle(list.title, isOn: Binding(
                            get: { selected.isEmpty || selected.contains(list.id) },
                            set: { shown in
                                var ids = selected.isEmpty ? Set(lists.map(\.id)) : selected
                                if shown { ids.insert(list.id) } else { ids.remove(list.id) }
                                save(ids)
                            }))
                            .toggleStyle(.checkbox)
                            .disabled((selected.count == 1 && selected.contains(list.id))
                                      || (selected.isEmpty && lists.count == 1))
                    }
                } else if failed {
                    Button(text.retry) { revision &+= 1 }.help(text.readFailed)
                } else {
                    ProgressView().controlSize(.small)
                }
            } else {
                NotchRemindersPermissionView()
            }
        }
        .task(id: revision) { await reload() }
        .onChange(of: permissions.remindersAccess) { _, _ in lists = nil; revision &+= 1 }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)) { _ in
                Permissions.shared.refreshRemindersAccess()
                revision &+= 1
            }
    }

    private func reload() async {
        Permissions.shared.refreshRemindersAccess()
        guard permissions.remindersAccess == .fullAccess else { lists = nil; return }
        do {
            let result = try await NotchRemindersService.shared.availableLists()
            guard !Task.isCancelled, permissions.remindersAccess == .fullAccess else { return }
            lists = result
            failed = false
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func save(_ ids: Set<String>) { preference = NotchReminderListFilter.encode(ids) }
}
