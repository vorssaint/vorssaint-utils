// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import EventKit
import SwiftUI

struct NotchRemindersView: View {
    @ObservedObject var notch: NotchService
    @ObservedObject private var reminders = NotchRemindersService.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.notchSettingsPreview) private var preview
    @AppStorage(DefaultsKey.notchRemindersLists) private var listPreference = Data()
    @FocusState private var titleFocused: Bool
    @FocusState private var editFocused: Bool
    @State private var rowEdit: RowEdit?
    @State private var savingEdit = false
    @State private var page = UUID()
    @State private var pickingDate = false
    @State private var pickingRowDate = false
    @State private var pickerDate = Date()

    private struct RowEdit {
        let id: String
        let original: String
        var value: String
        var date: NotchReminderDateEdit = .unchanged
        var failed = false

        var trimmed: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private var datePickerOpen: Bool { pickingDate || pickingRowDate }

    private let tint = Color(red: 0.49, green: 0.75, blue: 1)

    private var text: NotchRemindersStrings { FeatureStrings.notchReminders(l10n.language) }

    var body: some View {
        Group {
            if preview {
                previewContent
            } else if permissions.remindersAccess == .fullAccess {
                VStack(alignment: .leading, spacing: 8) {
                    composer
                    if let lists = reminders.lists, !lists.isEmpty {
                        listRail(lists, selection: selectedLists) { id in
                            listPreference = NotchReminderListFilter.encode(id.map { [$0] } ?? [])
                        }
                        .disabled(rowEdit != nil)
                    }
                    if let failure = reminders.writeFailure {
                        Text(message(for: failure)).font(.caption).foregroundStyle(.orange)
                    }
                    if let lists = reminders.lists,
                       !NotchReminderListFilter.missing(selectedLists, in: lists).isEmpty {
                        HStack {
                            Text(text.missingLists).font(.caption)
                            Button(l10n.s.menuSettings) { notch.openSettings(showing: .reminders) }
                        }
                    }
                    if reminders.readFailed {
                        HStack {
                            Text(text.readFailed).font(.caption)
                            Button(text.retry) { reminders.refresh() }
                        }
                    }
                    TimelineView(.everyMinute) { context in
                        agenda(now: context.date)
                    }
                }
                .onAppear { focusTitle() }
            } else {
                NotchRemindersPermissionView(buttonStyle: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.locale, l10n.language.formattingLocale())
        .onAppear { if !preview { reminders.show(page) } }
        .onDisappear {
            if !preview {
                rowEdit = nil
                reminders.hide(page)
                notch.remindersDatePickerOpen = false
                notch.setPageLayer(.reminders, close: nil)
            }
        }
        .onChange(of: notch.remindersFocusRequest) { _, _ in if !preview { focusTitle() } }
        .onChange(of: permissions.remindersAccess) { _, access in
            if access != .fullAccess {
                pickingDate = false
                pickingRowDate = false
                rowEdit = nil
            }
        }
        .onChange(of: reminders.reminders.map(\.id)) { _, ids in
            if let id = rowEdit?.id, !ids.contains(id) {
                pickingRowDate = false
                rowEdit = nil
            }
        }
        .onChange(of: rowEdit?.id) { _, _ in if !preview { updatePageLayer() } }
        .onChange(of: reminders.added) { _, _ in if !preview { focusTitle(force: true) } }
        .onChange(of: datePickerOpen) { _, open in
            guard !preview else { return }
            notch.remindersDatePickerOpen = open
            updatePageLayer()
            if !open, rowEdit != nil {
                if !savingEdit { editFocused = true }
            } else if !open {
                focusTitle(force: true)
            }
        }
    }

    private var selectedLists: Set<String> { NotchReminderListFilter.decode(listPreference) }

    private var composer: some View {
        composerCard(focused: titleFocused) {
            Button {
                if reminders.draft.trimmedTitle.isEmpty { titleFocused = true }
                else { reminders.add() }
            } label: {
                addGlyph
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 10))
            .help(text.add)
            .accessibilityLabel(text.add)
            TextField(text.newTitle, text: Binding(
                get: { reminders.draft.title }, set: { reminders.draft.title = $0 }))
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .focused($titleFocused)
                .frame(maxWidth: .infinity)
                .onSubmit {
                    if !notch.isComposingText && !pickingDate { reminders.add() }
                }
            NotchIconButton(symbol: reminders.draft.date == nil ? "calendar" : "calendar.badge.checkmark",
                            title: dateLabel, selected: reminders.draft.date != nil) {
                pickerDate = reminders.draft.date ?? Date()
                pickingDate = true
            }
            .popover(isPresented: $pickingDate, arrowEdge: .bottom) {
                datePicker {
                    reminders.draft.date = $0
                    pickingDate = false
                }
            }
            if let lists = reminders.lists, lists.contains(where: \.writable) || reminders.draft.listID != nil {
                targetMenu(lists)
            }
        }
        .disabled(reminders.writing || rowEdit != nil)
    }

    private var addGlyph: some View {
        Image(systemName: "plus")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 26, height: 26)
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
    }

    private func composerCard<Content: View>(focused: Bool = false,
                                             @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 7, content: content)
            .padding(.horizontal, 8)
            .frame(height: 42)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(focused ? tint.opacity(0.5) : .white.opacity(0.06))
                    .allowsHitTesting(false)
            }
    }

    private func targetMenu(_ lists: [NotchReminderList]) -> some View {
        Menu {
            Button(text.defaultList) { reminders.draft.listID = nil }
            ForEach(lists.filter(\.writable)) { list in
                Button {
                    reminders.draft.listID = list.id
                } label: {
                    if reminders.draft.listID == list.id { Label(list.title, systemImage: "checkmark") }
                    else { Text(list.title) }
                }
            }
        } label: {
            Image(systemName: reminders.draft.listID == nil ? "list.bullet" : "list.bullet.circle.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(reminders.draft.listID == nil ? .white.opacity(0.55) : tint)
                .frame(width: 28, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(targetLabel(lists))
        .accessibilityLabel(targetLabel(lists))
    }

    private func listRail(_ lists: [NotchReminderList], selection: Set<String>,
                          select: @escaping (String?) -> Void) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                listChip(text.allLists, selected: selection.isEmpty) { select(nil) }
                ForEach(lists) { list in
                    listChip(list.title, selected: selection.contains(list.id)) { select(list.id) }
                }
            }
        }
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func listChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(height: 27)
                .foregroundStyle(selected ? tint : .white.opacity(0.7))
                .background(selected ? tint.opacity(0.15) : .white.opacity(0.07), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(selected ? tint.opacity(0.38) : .clear)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 14))
        .help(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var dateLabel: String {
        guard let date = reminders.draft.date else { return text.dueDate }
        return "\(text.dueDate) · \(date.formatted(.dateTime.month().day().year().locale(l10n.language.formattingLocale())))"
    }

    private func targetLabel(_ lists: [NotchReminderList]) -> String {
        guard let id = reminders.draft.listID else { return text.defaultList }
        return lists.first { $0.id == id }?.title ?? text.invalidTarget
    }

    private func datePicker(apply: @escaping (Date?) -> Void) -> some View {
        VStack(spacing: 8) {
            DatePicker(text.dueDate, selection: $pickerDate, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            HStack {
                Button(text.noDate) { apply(nil) }
                Spacer()
                Button(text.applyDate) { apply(pickerDate) }
            }
        }
        .frame(width: 260)
        .padding(12)
    }

    private func agenda(now: Date) -> some View {
        let calendar = Calendar.autoupdatingCurrent
        let visible = NotchReminder.visible(reminders.reminders, selectedLists: selectedLists, calendar: calendar)
        let groups = Dictionary(grouping: visible) { $0.group(at: now, calendar: calendar) }
        return Group {
            if visible.isEmpty {
                if reminders.loading { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                else if !reminders.readFailed && reminders.lists != nil {
                    Text(text.empty).font(.callout).foregroundStyle(.secondary)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(NotchReminder.Group.allCases, id: \.self) { group in
                            if let rows = groups[group] {
                                if group != .undated || groups.count > 1 {
                                    Text(text.label(group))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(group == .overdue ? Color.orange : Color.secondary)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                ForEach(rows) { item in row(item, calendar: calendar) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func row(_ item: NotchReminder, calendar: Calendar) -> some View {
        let editing = rowEdit?.id == item.id
        return HStack(alignment: editing ? .top : .center, spacing: 9) {
            Button { reminders.complete(item) } label: {
                completionGlyph
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 8))
            .disabled(!item.list.writable || reminders.writing || rowEdit != nil)
            .accessibilityLabel("\(text.complete) · \(item.title)")
            VStack(alignment: .leading, spacing: editing ? 5 : 2) {
                rowTitle(item)
                if editing, let edit = rowEdit {
                    rowDateButton(item, edit: edit, calendar: calendar)
                    if edit.failed {
                        Text(text.editSaveFailed).font(.caption).foregroundStyle(.orange)
                    }
                } else {
                    Text(item.list.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !editing, let date = item.dueDate(calendar: calendar) {
                let locale = l10n.language.formattingLocale()
                Text(date, format: displayStyle(for: item, calendar: calendar, locale: locale))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(minHeight: 46)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func rowTitle(_ item: NotchReminder) -> some View {
        let label = item.title.isEmpty ? text.untitled : item.title
        let heading = Text(label).font(.system(size: 14, weight: .semibold)).lineLimit(2)
        if let edit = rowEdit, edit.id == item.id {
            TextField(text.editTitle, text: Binding(
                get: { rowEdit?.value ?? "" },
                set: {
                    rowEdit?.value = $0
                    rowEdit?.failed = false
                }))
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .semibold))
                .focused($editFocused)
                .disabled(savingEdit)
                .task {
                    editFocused = true
                    await Task.yield()
                    guard editFocused, rowEdit?.id == item.id, rowEdit?.value == edit.value else { return }
                    notch.moveRemindersCaretToEnd(of: edit.value)
                }
                .onSubmit { saveEdit(for: item) }
        } else if item.list.writable {
            Button {
                titleFocused = false
                rowEdit = RowEdit(id: item.id, original: item.title, value: item.title)
                notch.open(.reminders)
            } label: {
                heading.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(rowEdit != nil || reminders.writing || pickingDate)
            .help(text.editTitle)
            .accessibilityLabel("\(text.editTitle) · \(label)")
        } else {
            heading
        }
    }

    private func rowDateButton(_ item: NotchReminder, edit: RowEdit, calendar: Calendar) -> some View {
        let due = edit.date.applying(to: item.due)
        let displayed = NotchReminder(id: item.id, title: item.title, list: item.list, due: due)
        let date = displayed.dueDate(calendar: calendar)
        let zone = due?.timeZone ?? calendar.timeZone
        let label = date?.formatted(displayStyle(for: displayed, calendar: calendar,
                                                locale: l10n.language.formattingLocale())) ?? text.addDate
        return Button {
            pickerDate = date ?? Date()
            pickingRowDate = true
        } label: {
            Label(label, systemImage: "calendar")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 12))
        .accessibilityLabel(date == nil ? text.addDate : "\(text.dueDate) · \(label)")
        .disabled(savingEdit)
        .popover(isPresented: $pickingRowDate, arrowEdge: .bottom) {
            datePicker { day in
                rowEdit?.date = day.map { .day(NotchReminder.captureDate($0, timeZone: zone)) } ?? .remove
                pickingRowDate = false
                saveEdit(for: item)
            }
            .environment(\.timeZone, zone)
        }
    }

    private func saveEdit(for item: NotchReminder) {
        guard let edit = rowEdit, edit.id == item.id, !savingEdit, !pickingRowDate,
              !notch.isComposingText else { return }
        let title = edit.value == edit.original ? nil : edit.trimmed
        guard title != "" else {
            editFocused = true
            return
        }
        if title == nil || title == item.title, case .unchanged = edit.date {
            cancelRowEdit()
            return
        }
        savingEdit = true
        Task {
            let saved = await reminders.edit(item, title: title, date: edit.date)
            savingEdit = false
            guard rowEdit?.id == item.id else { return }
            if saved { cancelRowEdit() }
            else {
                rowEdit?.failed = true
                editFocused = true
            }
        }
    }

    private func cancelRowEdit() {
        guard !savingEdit else { return }
        editFocused = false
        rowEdit = nil
    }

    private func updatePageLayer() {
        if pickingRowDate {
            notch.setPageLayer(.reminders, close: { pickingRowDate = false })
        } else if pickingDate {
            notch.setPageLayer(.reminders, close: { pickingDate = false })
        } else if rowEdit != nil {
            notch.setPageLayer(.reminders, close: cancelRowEdit)
        } else {
            notch.setPageLayer(.reminders, close: nil)
        }
    }

    private var completionGlyph: some View {
        Image(systemName: "circle")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
    }

    private func displayStyle(for item: NotchReminder, calendar: Calendar, locale: Locale) -> Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day().year().locale(locale)
        style.timeZone = item.due?.timeZone ?? calendar.timeZone
        return item.hasTime ? style.hour().minute() : style
    }

    private var previewContent: some View {
        let list = NotchReminderList(id: "sample", title: text.defaultList, writable: false)
        return VStack(alignment: .leading, spacing: 8) {
            composerCard {
                addGlyph
                Text(text.newTitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            listRail([list], selection: [list.id]) { _ in }
            row(NotchReminder(id: "sample", title: "", list: list, due: nil), calendar: .current)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func message(for failure: NotchRemindersService.WriteFailure) -> String {
        switch failure {
        case .noDefaultList: return text.noDefaultList
        case .invalidTarget: return text.invalidTarget
        case .add: return text.addFailed
        case .complete: return text.completeFailed
        }
    }

    private func focusTitle(force: Bool = false) {
        guard notch.remindersWantsFocus || force else { return }
        Task { @MainActor in
            await Task.yield()
            if notch.showsRemindersPage, !pickingDate, rowEdit == nil,
               permissions.remindersAccess == .fullAccess {
                titleFocused = true
            }
        }
    }
}
