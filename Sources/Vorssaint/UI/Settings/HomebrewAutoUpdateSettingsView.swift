// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct HomebrewAutoUpdateSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var homebrew = HomebrewManager.shared
    @ObservedObject private var scheduler = HomebrewAutoUpdateScheduler.shared
    @AppStorage(DefaultsKey.homebrewAutoOnlyUnflagged) private var onlyUnflagged = true
    @AppStorage(DefaultsKey.homebrewAutoEnabled) private var enabled = false
    @AppStorage(DefaultsKey.homebrewAutoHours) private var hours = 24
    @AppStorage(DefaultsKey.homebrewAutoFrequency) private var frequency = HomebrewSchedule.Frequency.interval
    @AppStorage(DefaultsKey.homebrewAutoTime) private var minutes = 180
    @AppStorage(DefaultsKey.homebrewAutoWeekday) private var weekday = 1
    @AppStorage(DefaultsKey.homebrewAutoDays) private var days = 62
    @AppStorage(DefaultsKey.homebrewAutoCatchUp) private var catchUp = true
    @AppStorage(DefaultsKey.homebrewAutoACOnly) private var acOnly = false
    @AppStorage(DefaultsKey.homebrewAutoMode) private var mode = HomebrewAutoUpdateMode.formulaeOnly
    @AppStorage(DefaultsKey.homebrewAutoCleanup) private var cleanup = false
    @AppStorage(DefaultsKey.homebrewAutoNotify) private var notify = false
    @State private var selected = HomebrewAutoUpdateSettings(defaults: .standard).selectedIDs
    @State private var query = ""
    @State private var confirmRun = false
    @State private var showLog = false
    @State private var warning: HomebrewPackage?
    @State private var needsPower = false

    private var text: HomebrewAutoUpdateStrings { FeatureStrings.homebrewAutoUpdate(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(text.title, isOn: $enabled)
                .toggleStyle(.switch)
                .font(.headline)
            scheduleControls
            Toggle(text.catchUp, isOn: $catchUp)
            Toggle(text.acOnly, isOn: $acOnly)
            Toggle(text.cleanup, isOn: $cleanup)
            Toggle(l10n.s.cleanerScheduleNotifyToggle, isOn: Binding(get: { notify }, set: {
                notify = $0
                if $0 && Bundle.main.bundleIdentifier != nil { Notifier.requestPermission() }
            }))
            Divider()
            Picker(l10n.s.homebrewInstalled, selection: $mode) {
                ForEach(HomebrewAutoUpdateMode.allCases, id: \.self) { mode in
                    Text(text.modeTitle(mode, l10n.s)).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            if mode != .formulaeOnly {
                Toggle(text.onlyUnflagged, isOn: $onlyUnflagged)
                Label(onlyUnflagged ? text.skipped : text.installer, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            if mode == .customSelection { packageSelector }
            Divider()
            HStack {
                runHistory
                Spacer()
                if homebrew.operationStatus?.isAutomatic == true && homebrew.operation != nil {
                    ProgressView().controlSize(.small)
                    Button(l10n.s.homebrewCancelOperation) { homebrew.cancelAutomaticUpdate() }
                } else {
                    Button(text.runNow) {
                        if scheduler.powerAllowsRun { confirmRun = true } else { needsPower = true }
                    }
                        .alert(text.acOnly, isPresented: $needsPower) {}
                        .disabled(!canRun)
                        .confirmationDialog(text.confirmRun, isPresented: $confirmRun, titleVisibility: .visible) {
                            Button(text.runNow) {
                                if !scheduler.runNow() && !scheduler.powerAllowsRun { needsPower = true }
                            }
                            Button(l10n.s.uninstallerCancel, role: .cancel) {}
                        }
                }
                Button(l10n.s.supportIntroDoneButton) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 590)
        .sheet(isPresented: $showLog) {
            VStack(alignment: .leading) {
                Text(l10n.s.homebrewLastLogView).font(.headline)
                HomebrewLogView(log: homebrew.automaticLog, font: .system(.caption, design: .monospaced))
                Button(l10n.s.supportIntroDoneButton) { showLog = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            .frame(width: 560, height: 360)
        }
        .alert(item: $warning) { package in
            Alert(title: Text(package.displayName), message: Text(warningDetail(package)))
        }
        .onChange(of: selected) { _, ids in
            UserDefaults.standard.set(ids.sorted(), forKey: DefaultsKey.homebrewAutoSelection)
        }
    }

    private var canRun: Bool {
        guard enabled, scheduler.nextRun != nil, homebrew.brewPath != nil,
              homebrew.canStartAutomaticUpdate else { return false }
        return mode != .customSelection || homebrew.installed.contains {
            selected.contains($0.id) && packageFilter.canSelect($0)
        }
    }

    private var packageFilter: HomebrewAutoUpdateFilter {
        HomebrewAutoUpdateFilter(onlyUnflagged: onlyUnflagged, manualIDs: homebrew.adminUpdateIDs)
    }

    private func dateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.day().month().year().hour().minute().locale(l10n.language.formattingLocale()))
    }

    private var runHistory: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let last = scheduler.lastRun {
                HStack(spacing: 4) {
                    resultIcon(last.result)
                    Text(String(format: text.lastRunFormat, dateLabel(last.date)))
                }
                if let summary = last.summary {
                    Text(summary.counts(text))
                }
                if !homebrew.automaticLog.isEmpty {
                    Button(l10n.s.homebrewLastLogView) { showLog = true }.buttonStyle(.link)
                }
            } else {
                Text(String(format: text.lastRunFormat, "—"))
            }
            if let next = scheduler.nextRun {
                Text(String(format: text.nextRunFormat, dateLabel(next)))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func resultIcon(_ result: HomebrewOperationResult) -> some View {
        let label = text.resultTitle(result, l10n.s)
        let icon: String
        let color: Color
        switch result {
        case .succeeded: (icon, color) = ("checkmark.circle.fill", .green)
        case .partial: (icon, color) = ("exclamationmark.circle.fill", .orange)
        case .cancelled: (icon, color) = ("xmark.circle", .secondary)
        default: (icon, color) = ("exclamationmark.triangle.fill", .orange)
        }
        return Image(systemName: icon).foregroundStyle(color).help(label).accessibilityLabel(label)
    }

    private var packageSelector: some View {
        VStack(spacing: 8) {
            HStack {
                TextField(l10n.s.homebrewSearchPlaceholder, text: $query)
                    .textFieldStyle(.roundedBorder)
                Button { homebrew.refreshInstalled() } label: { Image(systemName: "arrow.clockwise") }
                    .help(l10n.s.homebrewRefresh)
                    .disabled(homebrew.isBusy)
            }
            ScrollView {
                let matches = filtered
                LazyVStack(alignment: .leading, spacing: 8) {
                    if homebrew.isLoadingInstalled {
                        ProgressView().controlSize(.small)
                    } else if matches.isEmpty {
                        Text(homebrew.brewPath == nil ? l10n.s.homebrewMissingTitle : l10n.s.homebrewNoPackages)
                            .foregroundStyle(.secondary)
                    } else {
                        group(matches.filter { $0.kind == .formula }, label: l10n.s.homebrewFormulas)
                        group(matches.filter { $0.kind == .cask }, label: l10n.s.homebrewCasks)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            .frame(height: 154)
        }
    }

    private func intervalLabel(_ hours: Int) -> String {
        Duration.seconds(hours * 3600).formatted(
            .units(allowed: [.hours], width: .wide).locale(l10n.language.formattingLocale())
        )
    }

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = l10n.language.formattingLocale()
        return calendar
    }

    private var localTime: Binding<Date> {
        Binding(get: {
            calendar.date(from: DateComponents(year: 2001, month: 1, day: 15,
                                               hour: minutes / 60, minute: minutes % 60)) ?? Date()
        }, set: {
            minutes = calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
        })
    }

    private var orderedDays: [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
    }

    @ViewBuilder
    private var scheduleControls: some View {
        HStack {
            Picker(text.title, selection: $frequency) {
                Text(text.interval).tag(HomebrewSchedule.Frequency.interval)
                Text(l10n.s.cleanerScheduleDaily).tag(HomebrewSchedule.Frequency.daily)
                Text(l10n.s.cleanerScheduleWeekly).tag(HomebrewSchedule.Frequency.weekly)
                Text(text.weekdays).tag(HomebrewSchedule.Frequency.custom)
            }
            .labelsHidden()
            .fixedSize()
            if frequency == .interval {
                Picker(text.interval, selection: $hours) {
                    ForEach(1...24, id: \.self) { hour in
                        Text(intervalLabel(hour)).tag(hour)
                    }
                    if hours == 168 { Text(intervalLabel(168)).tag(168) }
                }
                .labelsHidden()
                .fixedSize()
            } else {
                if frequency == .weekly {
                    Picker(text.weekdays, selection: $weekday) {
                        ForEach(orderedDays, id: \.self) { day in
                            Text(calendar.weekdaySymbols[day]).tag(day + 1)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                DatePicker(text.title, selection: localTime, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .environment(\.locale, l10n.language.formattingLocale())
            }
        }
        if frequency == .custom {
            HStack {
                ForEach(orderedDays, id: \.self) { day in
                    let bit = 1 << day
                    Toggle(calendar.shortWeekdaySymbols[day], isOn: Binding(get: {
                        days & bit != 0
                    }, set: { checked in
                        let mask = checked ? days | bit : days & ~bit
                        if mask != 0 { days = mask }
                    }))
                    .toggleStyle(.button)
                    .accessibilityLabel(calendar.weekdaySymbols[day])
                    .disabled(days == bit)
                }
            }
        }
    }

    private func warningDetail(_ package: HomebrewPackage) -> String {
        var lines = [String]()
        if package.isPinnedForAutoUpdate { lines.append(text.pinned) }
        if package.hasInstaller {
            lines.append(text.installer)
        } else if package.mayRequireAdmin || homebrew.adminUpdateIDs.contains(package.id) {
            lines.append(homebrew.adminUpdateIDs.contains(package.id) ? text.manual : text.adminWarning)
            if !package.isPinnedForAutoUpdate {
                lines.append(packageFilter.excludes(package) ? text.skipped : text.attempted)
            }
        }
        if package.selfUpdating { lines.append(text.selfUpdating) }
        return lines.joined(separator: "\n\n")
    }

    private var filtered: [HomebrewPackage] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return homebrew.installed.filter {
            term.isEmpty || $0.name.localizedCaseInsensitiveContains(term)
                || $0.displayName.localizedCaseInsensitiveContains(term)
        }
    }

    @ViewBuilder
    private func group(_ packages: [HomebrewPackage], label: String) -> some View {
        if !packages.isEmpty {
            let selectable = packageFilter.selectableIDs(in: packages)
            HStack {
                Text(label).font(.headline)
                Spacer()
                Button(l10n.s.menuSelectAll) { selected.formUnion(selectable) }
                    .disabled(selectable.isSubset(of: selected))
                Button(l10n.s.actionClear) { selected.subtract(selectable) }
                    .disabled(selected.isDisjoint(with: selectable))
            }
            .controlSize(.small)
            ForEach(packages) { package in
                HStack {
                    let allowed = selectable.contains(package.id)
                    // Mask saved choices without mutating them when the filter changes.
                    Toggle(package.displayName, isOn: allowed ? selection(package) : .constant(false))
                        .disabled(!allowed)
                        .lineLimit(1)
                        .help(package.name)
                    Spacer()
                    let manual = homebrew.adminUpdateIDs.contains(package.id)
                    if package.isPinnedForAutoUpdate || package.mayRequireAdmin || manual || package.selfUpdating {
                        Button { warning = package } label: {
                            HStack(spacing: 5) {
                                if package.isPinnedForAutoUpdate { Image(systemName: "pin.fill") }
                                if package.selfUpdating { Image(systemName: "info.circle") }
                                HomebrewAdminWarning(package: package, manual: manual, language: l10n.language)
                            }
                            .frame(minWidth: 24, minHeight: 20)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(warningDetail(package))
                        .accessibilityLabel(warningDetail(package))
                    }
                }
            }
        }
    }

    private func selection(_ package: HomebrewPackage) -> Binding<Bool> {
        Binding(get: {
            selected.contains(package.id)
        }, set: { value in
            if value { selected.insert(package.id) } else { selected.remove(package.id) }
        })
    }
}

struct HomebrewAdminWarning: View {
    let package: HomebrewPackage
    let manual: Bool
    let language: AppLanguage

    var body: some View {
        if manual || package.mayRequireAdmin {
            let text = FeatureStrings.homebrewAutoUpdate(language)
            let message = manual ? text.manual : (package.hasInstaller ? text.installer : text.adminWarning)
            Image(systemName: manual ? "lock.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help(message)
                .accessibilityLabel(message)
        }
    }
}
