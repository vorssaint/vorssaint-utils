// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI
import UserNotifications

/// Cleanup history uses the selected app language and the Mac's date and clock conventions.
@MainActor
enum CleanupDateDisplay {
    private static let absolute = makeFormatter(relative: false)
    private static let relative = makeFormatter(relative: true)

    static func formatter(language: AppLanguage, relative usesRelativeDates: Bool) -> DateFormatter {
        let formatter = usesRelativeDates ? relative : absolute
        let locale = language.formattingLocale()
        if formatter.locale != locale { formatter.locale = locale }
        return formatter
    }

    private static func makeFormatter(relative: Bool) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = relative
        return formatter
    }
}

/// A retained popover or Settings window can close without removing its
/// SwiftUI content. Covering it with a dialog is still the same session.
struct CleanupPresentation: ViewModifier {
    let presentations: CleanupPresentations
    let dismissSuccess: () -> Void
    @Environment(\.notchSettingsPreview) private var preview
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .background {
                if !preview {
                    WindowVisibilityReader(includeOccluded: true) { visible in
                        Permissions.shared.setDiskSurface(id, visible: visible)
                        presentations.update(id, visible: visible, dismissSuccess: dismissSuccess)
                    }
                }
            }
            .onDisappear {
                Permissions.shared.setDiskSurface(id, visible: false)
                presentations.update(id, visible: false, dismissSuccess: dismissSuccess)
            }
    }
}

/// One Settings home for the installable Cleaner module. The system cleaner
/// and WhatsApp downloads keep separate controls and schedules, while sharing
/// the module's availability and permission portal entry.
struct CleanerSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var router = SettingsRouter.shared
    @AppStorage(DefaultsKey.whatsAppDownloadsEnabled) private var whatsAppEnabled = false
    @State private var tool = Tool.system

    private enum Tool: String {
        case system, whatsApp
    }

    /// A panel surface can ask for a specific tool; the hint is one-shot.
    private func consumeToolHint() {
        guard let hint = router.cleanerTool else { return }
        router.cleanerTool = nil
        guard whatsAppEnabled, let wanted = Tool(rawValue: hint) else { return }
        tool = wanted
    }

    var body: some View {
        VStack(spacing: 0) {
            if whatsAppEnabled {
                Picker("", selection: $tool) {
                    Label(l10n.s.cleanerName, systemImage: "sparkles")
                        .tag(Tool.system)
                    Label(FeatureStrings.whatsAppDownloads(l10n.language).title,
                          systemImage: "arrow.down.doc")
                        .tag(Tool.whatsApp)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 440)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)

                Divider()
            }

            if whatsAppEnabled, tool == .whatsApp {
                WhatsAppDownloadsSettings()
            } else {
                CleanerView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            if !whatsAppEnabled { tool = .system }
            consumeToolHint()
        }
        .onChange(of: router.cleanerTool) { _, _ in consumeToolHint() }
        .onChange(of: whatsAppEnabled) { _, enabled in
            tool = enabled ? .whatsApp : .system
            WhatsAppDownloadScheduler.shared.syncWithPreferences()
            WhatsAppDownloadOrganizer.shared.syncWithPreferences()
            if !enabled {
                WhatsAppDownloadManager.shared.reset()
                WhatsAppDownloadOrganizer.shared.stop()
            }
        }
    }
}

/// The junk cleaner, built for one glance: a safe section that is fully
/// selected and ready for a single click, and an optional section that
/// starts unchecked and collapsed for whoever wants to dig. Every group has
/// a plain language explanation; the file by file detail lives one chevron
/// away instead of in your face. Hosted by the menu bar panel and the quick
/// panel.
struct CleanerView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var cleaner = JunkCleaner.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.cleanerScheduleFrequency) private var scheduleFrequencyRaw = "off"
    @AppStorage(DefaultsKey.cleanerScheduleHour) private var scheduleHour = 9
    @AppStorage(DefaultsKey.cleanerScheduleMinute) private var scheduleMinute = 0
    @AppStorage(DefaultsKey.cleanerScheduleWeekday) private var scheduleWeekday = 2
    @AppStorage(DefaultsKey.cleanerLastAutoRun) private var lastAutoRun = 0.0
    @AppStorage(DefaultsKey.cleanerLastAutoFreed) private var lastAutoFreed = 0
    @AppStorage(DefaultsKey.cleanerLastAutoFailed) private var lastAutoFailed = 0
    @AppStorage(DefaultsKey.cleanerScheduleNotify) private var scheduleNotify = true
    @AppStorage(DefaultsKey.cleanerScreenshotAgeDays)
    private var screenshotAgeDays = CleanerPolicy.defaultScreenshotAgeDays
    @ObservedObject private var scheduler = CleanerScheduler.shared
    @ObservedObject private var whatsAppScheduler = WhatsAppDownloadScheduler.shared
    @AppStorage(DefaultsKey.whatsAppDownloadsEnabled) private var whatsAppEnabled = false
    @AppStorage(DefaultsKey.whatsAppDownloadsAutomaticEnabled) private var whatsAppAutomatic = false
    @AppStorage(DefaultsKey.whatsAppDownloadsLastCleanup) private var whatsAppLastCleanup = 0.0
    @AppStorage(DefaultsKey.whatsAppDownloadsLastCleanupCount) private var whatsAppLastCount = 0
    @AppStorage(DefaultsKey.whatsAppDownloadsLastCleanupBytes) private var whatsAppLastBytes = 0
    @AppStorage(DefaultsKey.whatsAppDownloadsLastCleanupFailed) private var whatsAppLastFailed = 0
    @State private var notificationsDenied = false
    /// The panel hosted card starts folded; the Settings page shows it open.
    @State private var scheduleExpanded = false
    @State private var whatsAppExpanded = false
    /// The groups open in the results, and how many pages of rows past the
    /// first each one was asked for. A new scan starts folded again.
    @State private var expandedGroups: Set<DisplayGroup> = []
    @State private var extraRowPages: [DisplayGroup: Int] = [:]
    /// Tightens paddings for the panel and launcher.
    var compact = false
    var scanHost: UUID?

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .modifier(CleanupPresentation(presentations: cleaner.presentations,
                                          dismissSuccess: cleaner.endHostedSession))
            .onChange(of: cleaner.phase) { _, _ in
                expandedGroups = []
                extraRowPages = [:]
            }
    }

    @ViewBuilder
    private var content: some View {
        switch cleaner.phase {
        case .idle: settingsScrolling(idleState)
        case .scanning: settingsScrolling(busyState(l10n.s.cleanerScanning, detail: scanningDetail))
        case .results: resultsState
        case .cleaning: settingsScrolling(busyState(l10n.s.cleanerCleaning, detail: nil))
        case let .done(freed, failed): settingsScrolling(doneState(freed: freed, failed: failed))
        }
    }

    /// On the Settings page every detail must host a scroll container: the
    /// split view's sidebar loses its title bar safe area otherwise (macOS 27
    /// beta) and its rows draw under the toolbar or vanish. Every other page
    /// is a Form and gets this for free; the cleaner's List state scrolls on
    /// its own, and these centered states scroll here — the minHeight keeps
    /// them vertically centered exactly as before. The panel keeps the plain
    /// layout: it never sits inside the split view.
    @ViewBuilder
    private func settingsScrolling(_ view: some View) -> some View {
        if compact {
            view
        } else {
            GeometryReader { proxy in
                ScrollView {
                    view.frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
            }
        }
    }

    /// The cleaner's waiting face: the sparkles glyph twinkling layer by
    /// layer through the system symbol effect. Simple, native, and still
    /// while nothing is happening.
    private struct SparkleGlyph: View {
        var animating = false
        var size: CGFloat = 44

        var body: some View {
            Image(systemName: "sparkles")
                .font(.system(size: size, weight: .light))
                .foregroundStyle(.secondary)
                .symbolEffect(.variableColor.iterative.reversing,
                              options: .repeating, isActive: animating)
        }
    }

    private var scanningDetail: String? {
        cleaner.scanningCategory.flatMap { category in
            DisplayGroup.allCases.first { $0.categories.contains(category) }
        }.map(title(for:))
    }

    // MARK: Display groups

    /// How the raw finds are presented: safe groups first, fully selected;
    /// judgment calls under optional, unchecked and collapsed.
    private enum DisplayGroup: Int, CaseIterable, Identifiable {
        case loginItems, safeCaches, logs, developer
        case leftovers, otherCaches, optionalDeveloper, deviceBackups, screenshots, trash

        var id: Int { rawValue }

        var isSafe: Bool {
            switch self {
            case .loginItems, .safeCaches, .logs, .developer: return true
            case .leftovers, .otherCaches, .optionalDeveloper, .deviceBackups, .screenshots, .trash: return false
            }
        }

        var categories: [CleanerSupport.Category] {
            switch self {
            case .loginItems: return [.loginItems]
            case .safeCaches, .otherCaches: return [.caches]
            case .logs: return [.logs]
            case .developer, .optionalDeveloper: return [.developer]
            case .leftovers: return [.leftovers]
            case .deviceBackups: return [.deviceBackups]
            case .screenshots: return [.screenshots]
            case .trash: return [.trash]
            }
        }

        var icon: String {
            switch self {
            case .loginItems: return "power"
            case .safeCaches: return "archivebox"
            case .logs: return "doc.text"
            case .developer, .optionalDeveloper: return "hammer"
            case .leftovers: return "puzzlepiece"
            case .otherCaches: return "internaldrive"
            case .deviceBackups: return "iphone"
            case .screenshots: return "camera.viewfinder"
            case .trash: return "trash"
            }
        }
    }

    private func items(for group: DisplayGroup) -> [JunkCleaner.Item] {
        switch group {
        case .safeCaches: return cleaner.items.filter { $0.category == .caches && $0.recommended }
        case .otherCaches: return cleaner.items.filter { $0.category == .caches && !$0.recommended }
        case .developer, .optionalDeveloper:
            return cleaner.items.filter { $0.category == .developer && $0.recommended == group.isSafe }
        default: return cleaner.items.filter { group.categories.contains($0.category) }
        }
    }

    private func title(for group: DisplayGroup) -> String {
        switch group {
        case .loginItems: return l10n.s.cleanerCatLoginItems
        case .safeCaches: return l10n.s.cleanerCatCaches
        case .logs: return l10n.s.cleanerCatLogs
        case .developer, .optionalDeveloper: return l10n.s.cleanerCatDeveloper
        case .leftovers: return l10n.s.cleanerCatLeftovers
        case .otherCaches: return l10n.s.cleanerCatOtherCaches
        case .deviceBackups: return l10n.s.cleanerCatDeviceBackups
        case .screenshots: return l10n.s.cleanerCatScreenshots
        case .trash: return l10n.s.cleanerCatTrash
        }
    }

    private func caption(for group: DisplayGroup) -> String {
        switch group {
        case .loginItems: return l10n.s.cleanerLoginItemsCaption
        case .safeCaches: return l10n.s.cleanerCachesCaption
        case .logs: return l10n.s.cleanerLogsCaption
        case .developer: return l10n.s.cleanerDeveloperCaption
        case .optionalDeveloper: return items(for: group).map(\.name).joined(separator: ", ")
        case .leftovers: return l10n.s.cleanerLeftoversCaption
        case .otherCaches: return l10n.s.cleanerOtherCachesCaption
        case .deviceBackups: return l10n.s.cleanerDeviceBackupsCaption
        case .screenshots:
            return String(format: l10n.s.cleanerScreenshotsCaptionFormat,
                          CleanerPolicy.sanitizedScreenshotAgeDays(screenshotAgeDays))
        case .trash: return l10n.s.cleanerTrashNote
        }
    }

    // MARK: Idle

    private var idleState: some View {
        VStack(spacing: compact ? 12 : 18) {
            if !compact { Spacer() }
            SparkleGlyph(size: compact ? 34 : 46)
            Text(l10n.s.cleanerIntroTitle)
                .font(.system(size: compact ? 15 : 17, weight: .semibold))
            Text(l10n.s.cleanerIntroCaption)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
            Button(l10n.s.cleanerScan) { cleaner.scan(attended: true, host: scanHost) }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
            scheduleCard
            screenshotsCard
            if !compact, !whatsAppEnabled { whatsAppOptInCard }
            // The Settings page has its own full tool for these downloads;
            // the panel gets this one-line home so the feature is findable
            // without opening Settings.
            if compact, whatsAppEnabled { whatsAppCard }
            if !permissions.fullDiskAccess, !permissions.diskAccessIsUnknown {
                FullDiskAccessNote(compact: compact).frame(maxWidth: 380)
            }
            if !compact { Spacer() }
        }
        .padding(compact ? 14 : 28)
        .frame(maxWidth: .infinity)
    }

    // MARK: Forgotten screenshots

    /// Off plus the offered ages, and the stored value when it came from
    /// elsewhere (a restored backup) and is not one of them.
    private var screenshotAgeChoices: [Int] {
        var choices = CleanerPolicy.screenshotAgeChoices
        let current = CleanerPolicy.sanitizedScreenshotAgeDays(screenshotAgeDays)
        if current > 0, !choices.contains(current) {
            choices.append(current)
            choices.sort()
        }
        return [0] + choices
    }

    /// How old an untouched screenshot must be to be listed, or off. The
    /// Settings page explains it; the panel keeps it to one line.
    private var screenshotsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "camera.viewfinder").foregroundStyle(.secondary)
                Text(l10n.s.cleanerCatScreenshots)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Picker("", selection: $screenshotAgeDays) {
                    ForEach(screenshotAgeChoices, id: \.self) { days in
                        Text(days == 0
                             ? l10n.s.cleanerScheduleOff
                             : String(format: l10n.s.cleanerScreenshotsAfterFormat, days))
                            .tag(days)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            if !compact {
                Text(l10n.s.cleanerScreenshotsSettingCaption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .frame(maxWidth: 380)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    // MARK: WhatsApp downloads (panel surface)

    private var whatsAppStrings: WhatsAppDownloadStrings {
        FeatureStrings.whatsAppDownloads(l10n.language)
    }

    private var whatsAppOptInCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(whatsAppStrings.title, isOn: $whatsAppEnabled)
                .font(.system(size: 12, weight: .medium))
            Text(whatsAppStrings.hubDescription)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: 380, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    /// Collapsed summary: Off until the automation is armed, then the next
    /// pass, so the row answers "is it working?" without being opened.
    private var whatsAppSummary: String {
        guard whatsAppAutomatic else { return l10n.s.cleanerScheduleOff }
        if let next = whatsAppScheduler.nextFire {
            return Self.nextRunFormatter.string(from: next)
        }
        return whatsAppStrings.automatic
    }

    /// The cleanup's one-line home in the panel: state at a glance, the last
    /// and next pass when expanded, and a jump straight into its settings.
    private var whatsAppCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    whatsAppExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: whatsAppExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 9)
                    Image(systemName: "arrow.down.doc").foregroundStyle(.secondary)
                    Text(whatsAppStrings.title)
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(whatsAppSummary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if whatsAppExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    if whatsAppLastCleanup > 0 {
                        Text(String(format: whatsAppStrings.lastRunFormat,
                                    Self.nextRunFormatter.string(
                                        from: Date(timeIntervalSince1970: whatsAppLastCleanup)),
                                    whatsAppLastCount,
                                    Self.byteString(Int64(whatsAppLastBytes)),
                                    whatsAppLastFailed))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(whatsAppStrings.neverRun)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if whatsAppAutomatic, let next = whatsAppScheduler.nextFire {
                        Text(String(format: whatsAppStrings.nextRunFormat,
                                    Self.nextRunFormatter.string(from: next)))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Button(whatsAppStrings.manageButton) {
                        SettingsRouter.shared.cleanerTool = "whatsApp"
                        SettingsRouter.shared.request(FeatureSettingsDestination(.cleaner))
                        appDelegate()?.openSettingsWindow()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 11)
                .padding(.top, 5)
                .padding(.bottom, 11)
            }
        }
        .frame(maxWidth: 380)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    // MARK: Automatic cleanup

    private var scheduleFrequency: CleanerSchedule.Frequency {
        CleanerSchedule.Frequency.sanitized(scheduleFrequencyRaw)
    }

    /// Whether the user's clock runs on twelve hours (6 PM) or twenty four
    /// (18:00); the pickers follow whatever the Mac is set to.
    private static let uses12HourClock: Bool = {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0,
                                              locale: Locale.current) ?? ""
        return format.contains("a")
    }()

    private var dayPeriodSymbols: (am: String, pm: String) {
        let formatter = Self.nextRunFormatter
        return (formatter.amSymbol ?? "AM", formatter.pmSymbol ?? "PM")
    }

    private var weekdayNames: [String] {
        let locale = l10n.language.formattingLocale()
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar.standaloneWeekdaySymbols.map { $0.capitalized(with: locale) }
    }

    /// The stored hour split for the twelve hour pickers: hour, then
    /// minutes, then AM or PM.
    private var scheduleHour12Binding: Binding<Int> {
        Binding(
            get: { CleanerSchedule.hour12Components(fromHour24: scheduleHour).hour12 },
            set: { newValue in
                let isPM = CleanerSchedule.hour12Components(fromHour24: scheduleHour).isPM
                scheduleHour = CleanerSchedule.hour24(hour12: newValue, isPM: isPM)
            }
        )
    }

    private var schedulePMBinding: Binding<Bool> {
        Binding(
            get: { CleanerSchedule.hour12Components(fromHour24: scheduleHour).isPM },
            set: { isPM in
                let hour12 = CleanerSchedule.hour12Components(fromHour24: scheduleHour).hour12
                scheduleHour = CleanerSchedule.hour24(hour12: hour12, isPM: isPM)
            }
        )
    }

    /// Five minute steps, plus the stored value when it falls off the grid.
    private var minuteChoices: [Int] {
        var minutes = Array(stride(from: 0, through: 55, by: 5))
        if !minutes.contains(scheduleMinute), (0...59).contains(scheduleMinute) {
            minutes.append(scheduleMinute)
            minutes.sort()
        }
        return minutes
    }

    private static var nextRunFormatter: DateFormatter {
        CleanupDateDisplay.formatter(language: L10n.shared.language, relative: true)
    }

    private var scheduleSummary: String {
        switch scheduleFrequency {
        case .off: return l10n.s.cleanerScheduleOff
        case .daily: return l10n.s.cleanerScheduleDaily
        case .weekly: return l10n.s.cleanerScheduleWeekly
        }
    }

    private var frequencyPicker: some View {
        Picker("", selection: $scheduleFrequencyRaw) {
            Text(l10n.s.cleanerScheduleOff).tag(CleanerSchedule.Frequency.off.rawValue)
            Text(l10n.s.cleanerScheduleDaily).tag(CleanerSchedule.Frequency.daily.rawValue)
            Text(l10n.s.cleanerScheduleWeekly).tag(CleanerSchedule.Frequency.weekly.rawValue)
        }
        .labelsHidden()
        .fixedSize()
    }

    /// The schedule in one small card: a frequency and, once it is on, the
    /// weekday and time as plain menus, a live "next cleanup" line proving
    /// the schedule armed, and the notification choice with its permission
    /// state in the open. Hosted in the panels the card folds to one quiet
    /// line with the current state; the Settings page shows it whole.
    @ViewBuilder
    private var scheduleCard: some View {
        if compact {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        scheduleExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: scheduleExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 9)
                        Image(systemName: "clock").foregroundStyle(.secondary)
                        Text(l10n.s.cleanerScheduleTitle)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text(scheduleSummary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if scheduleExpanded {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { frequencyPicker; Spacer() }
                        scheduleDetails
                        Text(l10n.s.cleanerScheduleCaption)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 11)
                    .padding(.top, 5)
                    .padding(.bottom, 11)
                }
            }
            .frame(maxWidth: 380)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
            .modifier(ScheduleChangeSync(notify: $scheduleNotify,
                                         frequency: $scheduleFrequencyRaw,
                                         hour: $scheduleHour,
                                         minute: $scheduleMinute,
                                         weekday: $scheduleWeekday,
                                         refresh: refreshNotificationStatus))
        } else {
            fullScheduleCard
        }
    }

    private var fullScheduleCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "clock").foregroundStyle(.secondary)
                Text(l10n.s.cleanerScheduleTitle)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                frequencyPicker
            }
            scheduleDetails
            Text(l10n.s.cleanerScheduleCaption)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: 380)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
        .modifier(ScheduleChangeSync(notify: $scheduleNotify,
                                     frequency: $scheduleFrequencyRaw,
                                     hour: $scheduleHour,
                                     minute: $scheduleMinute,
                                     weekday: $scheduleWeekday,
                                     refresh: refreshNotificationStatus))
    }

    @ViewBuilder
    private var scheduleDetails: some View {
        if scheduleFrequency != .off {
                // The menu panel is too narrow for the weekday beside the time
                // in most languages, and a row wider than the panel shifts all
                // of its content past the left edge, so the weekday then takes
                // its own row.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        weekdayPicker
                        timePickers
                        Spacer()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        weekdayPicker
                        HStack(spacing: 6) {
                            timePickers
                            Spacer()
                        }
                    }
                }
                Toggle(l10n.s.cleanerScheduleNotifyToggle, isOn: $scheduleNotify)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                if scheduleNotify, notificationsDenied {
                    Text(l10n.s.cleanerNotifDenied)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(l10n.s.cleanerNotifOpenSettings) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
                if let next = scheduler.nextFire {
                    Text(String(format: l10n.s.cleanerScheduleNextFormat,
                                Self.nextRunFormatter.string(from: next)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if lastAutoRun > 0 {
                    Text(lastRunLine)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
        }
    }

    @ViewBuilder
    private var weekdayPicker: some View {
        if scheduleFrequency == .weekly {
            let names = weekdayNames
            Picker("", selection: $scheduleWeekday) {
                ForEach(1...7, id: \.self) { day in
                    Text(names[day - 1])
                        .tag(day)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    /// The hour, the minutes and, on a twelve hour clock, AM or PM.
    @ViewBuilder
    private var timePickers: some View {
        if Self.uses12HourClock {
            Picker("", selection: scheduleHour12Binding) {
                ForEach(1...12, id: \.self) { hour in
                    Text(String(hour)).tag(hour)
                }
            }
            .labelsHidden()
            .fixedSize()
        } else {
            Picker("", selection: $scheduleHour) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(String(hour)).tag(hour)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
        Picker("", selection: $scheduleMinute) {
            ForEach(minuteChoices, id: \.self) { minute in
                Text(String(format: ":%02d", minute)).tag(minute)
            }
        }
        .labelsHidden()
        .fixedSize()
        if Self.uses12HourClock {
            let symbols = dayPeriodSymbols
            Picker("", selection: schedulePMBinding) {
                Text(symbols.am).tag(false)
                Text(symbols.pm).tag(true)
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    /// The schedule card's reactions, shared by the folded and full forms:
    /// keep the scheduler armed with the latest picks, ask for notification
    /// permission on opt in, and re-read the permission whenever the app
    /// becomes active again (coming back from System Settings included).
    private struct ScheduleChangeSync: ViewModifier {
        @Binding var notify: Bool
        @Binding var frequency: String
        @Binding var hour: Int
        @Binding var minute: Int
        @Binding var weekday: Int
        let refresh: () -> Void

        func body(content: Content) -> some View {
            content
                .onAppear { refresh() }
                .onReceive(NotificationCenter.default.publisher(
                    for: NSApplication.didBecomeActiveNotification)) { _ in
                    refresh()
                }
                .onChange(of: frequency) { _, _ in CleanerScheduler.shared.syncWithPreferences() }
                .onChange(of: hour) { _, _ in CleanerScheduler.shared.syncWithPreferences() }
                .onChange(of: minute) { _, _ in CleanerScheduler.shared.syncWithPreferences() }
                .onChange(of: weekday) { _, _ in CleanerScheduler.shared.syncWithPreferences() }
                .onChange(of: notify) { _, wanted in
                    if wanted { Notifier.requestPermission() }
                    refresh()
                }
        }
    }

    private var lastRunLine: String {
        let ranAt = Self.nextRunFormatter.string(from: Date(timeIntervalSince1970: lastAutoRun))
        let line = lastAutoFreed > 0
            ? String(format: l10n.s.cleanerScheduleLastFormat, Self.byteString(Int64(lastAutoFreed)))
            : String(format: l10n.s.cleanerScheduleRanFormat, ranAt)
        // A pass that moved nothing still reads as a normal run unless what it left is said.
        return lastAutoFailed > 0 ? line + " " + l10n.s.uninstallerSomeFailed : line
    }

    /// Checked slightly delayed so a just fired authorization prompt has a
    /// chance to be answered before the warning appears. The notification
    /// center only exists for real app bundles (bare test binaries have
    /// none and would throw).
    private func refreshNotificationStatus() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                DispatchQueue.main.async {
                    notificationsDenied = settings.authorizationStatus == .denied
                }
            }
        }
    }

    // MARK: Busy

    private func busyState(_ message: String, detail: String?) -> some View {
        VStack(spacing: 16) {
            Spacer(minLength: compact ? 24 : 0)
            SparkleGlyph(animating: true, size: compact ? 40 : 54)
            Text(message).foregroundStyle(.secondary)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.tertiary)
            }
            if cleaner.phase == .scanning {
                Button(l10n.s.uninstallerCancel) { cleaner.reset() }
                    .controlSize(compact ? .small : .large)
            }
            Spacer(minLength: compact ? 24 : 0)
        }
        .frame(maxWidth: .infinity, minHeight: compact ? 0 : 320)
    }

    // MARK: Results

    private var resultsState: some View {
        VStack(spacing: 0) {
            resultsHeader
            Divider()
            if cleaner.items.isEmpty {
                VStack(spacing: 10) {
                    Spacer(minLength: 24)
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.green)
                    Text(l10n.s.cleanerNothingFound)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 24)
                }
                .frame(maxWidth: .infinity)
            } else {
                if compact {
                    // The island, menu panel and launcher already scroll.
                    // Keep the rows and Clean button in that same scroll area.
                    VStack(alignment: .leading, spacing: 16) {
                        resultsGroups
                    }
                    .padding(12)
                } else {
                    List { resultsGroups }
                        .listStyle(.inset)
                }
                Divider()
                resultsFooter
            }
        }
    }

    @ViewBuilder
    private var resultsGroups: some View {
        section(l10n.s.cleanerSafeSection, groups: DisplayGroup.allCases.filter(\.isSafe))
        section(l10n.s.cleanerOptionalSection, groups: DisplayGroup.allCases.filter { !$0.isSafe })
    }

    private var resultsHeader: some View {
        HStack(spacing: 12) {
            SparkleGlyph(size: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.s.cleanerName).font(.system(size: 15, weight: .semibold))
                Text("\(Self.byteString(cleaner.totalSize)) \(l10n.s.uninstallerFoundTitle)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { cleaner.reset() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(compact ? 12 : 16)
    }

    @ViewBuilder
    private func section(_ header: String, groups: [DisplayGroup]) -> some View {
        let visible = groups.filter { !items(for: $0).isEmpty }
        if !visible.isEmpty {
            if compact {
                VStack(alignment: .leading, spacing: 8) {
                    Text(header).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(visible) { group in
                        groupRow(group)
                        Divider()
                    }
                }
            } else {
                Section(header) {
                    ForEach(visible) { group in groupRow(group) }
                }
            }
        }
    }

    /// An open group draws its finds a page at a time, largest first. The
    /// panels size themselves to their whole content, so every row drawn is
    /// a live view that is measured again on each update: the thousands of
    /// leftovers an old Mac collects froze the app when drawn at once. The
    /// group's checkbox and size still cover every find, drawn or not.
    private func groupRow(_ group: DisplayGroup) -> some View {
        let group_items = items(for: group)
        let shown = Array(group_items.prefix(
            CleanerPolicy.resultRowLimit(extraPages: extraRowPages[group, default: 0])))
        return DisclosureGroup(isExpanded: expansionBinding(group)) {
            if group == .leftovers {
                Text(l10n.s.cleanerLeftoversNote)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            if group == .loginItems {
                Text(l10n.s.cleanerLoginItemsNote)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ForEach(shown) { item in itemRow(item) }
            if shown.count < group_items.count {
                Button { showMoreRows(in: group) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                        Text(String(format: l10n.s.uninstallerFailedMoreFormat,
                                    group_items.count - shown.count))
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(Color.accentColor)
                    .padding(.leading, 8)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } label: {
            HStack(spacing: 10) {
                Toggle("", sources: groupMarks(group), isOn: \.self)
                    .labelsHidden().toggleStyle(.checkbox)
                Image(systemName: group.icon)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title(for: group)).font(.system(size: 13, weight: .medium))
                    Text(caption(for: group))
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text(Self.byteString(group_items.reduce(0) { $0 + $1.size }))
                    .font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.vertical, 3)
        }
    }

    private func showMoreRows(in group: DisplayGroup) {
        extraRowPages[group, default: 0] += 1
    }

    /// Folding a group also forgets its extra pages, so it opens light again.
    private func expansionBinding(_ group: DisplayGroup) -> Binding<Bool> {
        Binding(
            get: { expandedGroups.contains(group) },
            set: { expanded in
                if expanded {
                    expandedGroups.insert(group)
                } else {
                    expandedGroups.remove(group)
                    extraRowPages[group] = nil
                }
            }
        )
    }

    private func itemRow(_ item: JunkCleaner.Item) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: includeBinding(item)).labelsHidden().toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Text(prettyPath(item.url))
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.head)
            }
            Spacer()
            Text(Self.byteString(item.size))
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.leading, 8)
        .padding(.vertical, 1)
        .contextMenu {
            Button(l10n.s.cleanerRevealInFinder) {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
        }
    }

    private var resultsFooter: some View {
        HStack {
            Text(String(format: l10n.s.uninstallerSelectedFormat,
                        cleaner.selectedCount, cleaner.items.count))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            Button(l10n.s.uninstallerCancel) { cleaner.reset() }
            Button(String(format: l10n.s.cleanerCleanSizeFormat,
                          Self.byteString(cleaner.selectedSize))) {
                cleaner.cleanSelected(escalate: true)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(cleaner.selectedCount == 0)
        }
        .padding(compact ? 12 : 16)
    }

    // MARK: Done

    private func doneState(freed: Int64, failed: Int) -> some View {
        VStack(spacing: 16) {
            Spacer(minLength: compact ? 20 : 0)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: compact ? 40 : 54))
                .foregroundStyle(.green)
            Text(l10n.s.uninstallerDoneTitle).font(.system(size: compact ? 17 : 20, weight: .bold))
            Text(String(format: l10n.s.uninstallerFreedFormat, Self.byteString(freed)))
                .font(.system(size: 13)).foregroundStyle(.secondary)
            Text(l10n.s.cleanerDoneNote)
                .font(.caption).foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if failed > 0 {
                Text(l10n.s.uninstallerSomeFailed)
                    .font(.caption).foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            Button(l10n.s.cleanerAgain) { cleaner.reset() }
                .controlSize(.large)
                .padding(.top, 6)
            Spacer(minLength: compact ? 20 : 0)
        }
        .padding(compact ? 14 : 28)
        .frame(maxWidth: .infinity, minHeight: compact ? 0 : 320)
    }

    // MARK: Helpers

    private func includeBinding(_ item: JunkCleaner.Item) -> Binding<Bool> {
        Binding(
            get: { cleaner.items.first(where: { $0.id == item.id })?.include ?? false },
            set: { cleaner.setInclude($0, for: item.id) }
        )
    }

    private func groupBinding(_ group: DisplayGroup) -> Binding<Bool> {
        Binding(
            get: {
                let group_items = items(for: group)
                return !group_items.isEmpty && group_items.allSatisfy(\.include)
            },
            set: { include in
                cleaner.setInclude(include, forItems: Set(items(for: group).map(\.id)))
            }
        )
    }

    /// The group's checkbox with three states: checked with every find
    /// selected, empty with none, mixed with part of them. A group can hold
    /// selected finds past the rows it draws, and an empty box would hide
    /// them. The system toggle draws two sources that disagree as mixed:
    /// the first is the whole group, the second only tells part from none.
    /// A click on the mixed mark selects the whole group.
    private func groupMarks(_ group: DisplayGroup) -> [Binding<Bool>] {
        let whole = groupBinding(group)
        let hasSelection = { items(for: group).contains(where: \.include) }
        return [
            Binding(get: { whole.wrappedValue },
                    set: { include in
                        whole.wrappedValue = include || (hasSelection() && !whole.wrappedValue)
                    }),
            Binding(get: hasSelection, set: { _ in }),
        ]
    }

    private func prettyPath(_ url: URL) -> String {
        url.deletingLastPathComponent().path
            .replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private static func byteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// The cleaner hosted inside the menu panel or the quick panel, with the
/// shared header and close affordance of the other hosted utilities.
struct PanelCleanerView: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var scanHost = UUID()
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkle")
                    .font(.system(size: 13, weight: .semibold))
                Text(l10n.s.cleanerName)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    JunkCleaner.shared.cancelHostedScan(from: scanHost)
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.s.menuClose)
            }
            CleanerView(compact: true, scanHost: scanHost)
        }
        .padding(2)
        .onAppear { PanelInteractionState.shared.viewKeepsPopoverOpen = true }
        .onDisappear { PanelInteractionState.shared.viewKeepsPopoverOpen = false }
    }
}
