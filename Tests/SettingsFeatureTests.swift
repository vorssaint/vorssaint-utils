// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import VMStatisticsCompat

enum SettingsFeatureTests {
    enum CommandDispatchHost {
        enum CommandLine { static var arguments: [String] = [] }
        enum SettingsBackup {
            static var commands: [SettingsBackupSupport.Command] = []
            static func runCommandAndExit(_ command: SettingsBackupSupport.Command) {
                commands.append(command)
            }
        }
    }

    /// Boundaries of the production command closures and the island view.
    enum SearchCommands {
        static let router = SettingsRouter()

        static func openSettings(at destination: FeatureSettingsDestination, targetFeature: AppFeature?,
                                 sidebarFeature: AppFeature?) {
            router.request(destination, targetFeature: targetFeature, sidebarFeature: sidebarFeature)
        }
    }

    final class IslandSettings {
        let router: SettingsRouter
        var tab = NotchSettingsTab.layout
        var selectedModule = NotchModule.controls

        init(router: SettingsRouter) { self.router = router }
    }

    private static func search(_ suite: TestSuite) {
        let domain = "vorss.tests.settings-search." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.setPersistentDomain([
            DefaultsKey.notchIdleContent: NotchIdleContent.battery.rawValue,
            DefaultsKey.notchLowBatteryTint: true, DefaultsKey.notchLowBatteryEarly: true,
            DefaultsKey.notchLyricsEnabled: true, DefaultsKey.notchShelf: true,
            DefaultsKey.notchClipboardWindow: true, DefaultsKey.monitorAlertDisk: true,
            DefaultsKey.monitorAlertBattery: true, DefaultsKey.monitorAlertBatteryTemperature: true,
            DefaultsKey.monitorAlertHighCharge: true,
        ], forName: domain)

        func state(battery: Bool = true, keyboardLight: Bool = true) -> SettingsSearchState {
            SettingsSearchState(defaults: defaults, hardware: .init(
                battery: battery, notchedDisplay: true, plainDisplay: false,
                keyboardLight: keyboardLight, bluetoothSleep: true, brightnessOSD: true))
        }
        let dockOff = state()
        defaults.set(true, forKey: DefaultsKey.dockPreviewEnabled)
        let dockOn = state()
        defaults.removeObject(forKey: DefaultsKey.dockPreviewEnabled)
        for (language, strings) in LocalizationTests.languages {
            let labels = FeatureStrings.quitProtection(language)
            let queries = [labels.appScope, labels.allApps, labels.selectedOnly, labels.allExceptSelected, labels.exceptions]
            func dockResults(_ state: SettingsSearchState, available: Bool) -> Set<String> {
                let items = SettingsDirectory.searchItems(strings, language: language, state: state)
                    .filter { $0.destination.page == .dock }
                return Set(queries.filter { query in
                    SettingsSearchSupport.groupedMatchingItems(
                        query: query, items: items, isAvailable: { $0 != .dockPreview || available })
                        .flatMap(\.suggestions).contains {
                            $0.title == query && $0.item.feature == .dockPreview
                        }
                })
            }
            suite.expect(dockResults(dockOn, available: true) == Set(queries)
                         && dockResults(dockOff, available: true).isEmpty
                         && dockResults(dockOn, available: false).isEmpty,
                         "Dock app filter search follows feature availability in \(language.rawValue)")
        }
        for (language, strings) in LocalizationTests.languages {
            let mouse = SettingsDirectory.sections(strings, language: language, state: state())
                .flatMap(\.items).first { $0.page == .mouse }!
            let zoomKeywords = mouse.terms.filter { $0.feature == .scrollZoom }.flatMap(\.titles)
            suite.expect(zoomKeywords == [strings.zoomSection,
                                           strings.pinchZoom],
                         "settings discovery includes every Zoom row in \(language.rawValue)")
            for query in [strings.zoomSection, strings.pinchZoom] {
                suite.expect(SettingsSearchSupport.matches(query: query, title: mouse.title, keywords: zoomKeywords),
                             "search finds a localized Zoom option on the Mouse page")
            }
            let sidebar = SettingsSidebarSupport.items(page: .mouse, title: mouse.title, icon: mouse.icon,
                preferredFeatures: mouse.terms.compactMap(\.feature), includePage: false,
                isAvailable: { _ in true }, featureTitle: { $0.rawValue })
            suite.expect(sidebar.prefix(3).map(\.id) == [.feature(.scrollInverter), .feature(.scrollHorizontal), .feature(.scrollZoom)],
                         "the sidebar places Zoom beside scrolling in \(language.rawValue)")
        }
        for (language, strings) in LocalizationTests.languages {
            let captureRows = SettingsSidebarSupport.items(
                page: .screenshot, title: "Screen capture", icon: "camera.viewfinder",
                preferredFeatures: [.screenshot, .screenRecorder, .screenOCR, .colorPicker],
                includePage: false, isAvailable: { _ in true }, featureTitle: { $0.rawValue })
            let rows = SettingsSidebarSupport.screenshotRows(captureRows, language: language)
            let destination = ScreenCaptureTool.scrolling.settingsDestination
            suite.expect(rows.prefix(3).map(\.id)
                    == [.feature(.screenshot), .setting(.screenshotScrolling), .feature(.screenRecorder)]
                    && rows[1].title == FeatureStrings.screenshot(language).scrollingCaptureTitle
                    && SettingsSidebarSupport.selection(for: destination, in: rows)
                        == .setting(.screenshotScrolling),
                         "scrolling screenshot has a localized sidebar row beside Screenshot")
            let hiddenRows = SettingsSidebarSupport.items(
                page: .screenshot, title: "Screen capture", icon: "camera.viewfinder",
                preferredFeatures: [.screenRecorder], includePage: false,
                isAvailable: { $0 == .screenRecorder }, featureTitle: { $0.rawValue })
            suite.expect(!SettingsSidebarSupport.screenshotRows(hiddenRows, language: language)
                .contains { $0.id == .setting(.screenshotScrolling) },
                         "removing Screenshot also hides its scrolling sidebar row")
            let search = SettingsSearchSupport.scrollingScreenshotItem(language: language)
            suite.expect(search.destination == destination && search.destination.hasValidSectionAnchor
                    && SettingsSearchSupport.matches(query: search.title, title: search.title)
                    && SettingsSearchSupport.route(for: search, isAvailable: { _ in false })
                        .targetFeature == .screenshot,
                         "scrolling screenshot search opens its own tool or its installation page")
            suite.expect(GlobalShortcutRole.captureRoles(in:
                GlobalShortcutRole.availableRoles(isAvailable: { $0 == .screenshot }))
                    .contains(.screenshotScrolling)
                    && ScreenCaptureTool.scrolling.settingsTitle(strings, language: language) == search.title,
                         "Keyboard shortcuts includes scrolling screenshot among installed capture tools")
            let qrSearch = SettingsSearchSupport.qrScanItem(strings)
            suite.expect(qrSearch.destination == ScreenCaptureTool.qr.settingsDestination
                    && qrSearch.destination.hasValidSectionAnchor
                    && qrSearch.title == ScreenCaptureTool.qr.settingsTitle(strings, language: language)
                    && SettingsSearchSupport.route(for: qrSearch, isAvailable: { _ in false })
                        .targetFeature == .screenOCR,
                         "QR scan search opens its own tool or the screen text installation page")
            let captureSearchItems = SettingsDirectory.searchItems(strings, language: language,
                                                                   state: state())
            for query in ["OCR", "recognize text", "copy text", strings.ocrShowCopyConfirmationToggle] {
                let opensCopyText = SettingsSearchSupport.groupedMatchingItems(
                    query: query, items: captureSearchItems, isAvailable: { _ in true })
                    .flatMap(\.suggestions)
                    .contains { suggestion in
                        SettingsSearchSupport.route(for: suggestion, isAvailable: { _ in true })
                            .destination == AppFeature.screenOCR.settingsDestination
                    }
                suite.expect(opensCopyText,
                             "searching \"\(query)\" opens Copy text from screen in \(language.rawValue)")
            }
            let hiddenConfirmation = SettingsSearchSupport.groupedMatchingItems(
                query: strings.ocrShowCopyConfirmationToggle, items: captureSearchItems,
                isAvailable: { $0 != .screenOCR })
            suite.expect(hiddenConfirmation.flatMap(\.suggestions).allSatisfy {
                $0.title != strings.ocrShowCopyConfirmationToggle
            }, "the confirmation setting is hidden without screen OCR in \(language.rawValue)")
        }
        let captureRouter = SettingsRouter()
        captureRouter.request(ScreenCaptureTool.screenshot.settingsDestination)
        captureRouter.request(ScreenCaptureTool.scrolling.settingsDestination)
        captureRouter.goBack()
        suite.expect(captureRouter.destination == ScreenCaptureTool.screenshot.settingsDestination,
                     "Back returns from scrolling screenshot to Screenshot")
        captureRouter.goForward()
        suite.expect(captureRouter.destination == ScreenCaptureTool.scrolling.settingsDestination,
                     "Forward restores scrolling screenshot and its sidebar selection")
        func directory(battery: Bool) -> [SettingsSearchItem] {
            SettingsDirectory.searchItems(.enUS, language: .enUS, state: state(battery: battery))
        }
        let alerts = FeatureStrings.monitorAlerts(.enUS)
        for query in ["storage", "low storage", "free space", "warn"] {
            let groups = SettingsSearchSupport.groupedMatchingItems(
                query: query, items: directory(battery: true), isAvailable: { _ in true })
            let monitor = groups.first { $0.id == .monitor }
            suite.expect(monitor?.suggestions.contains {
                [alerts.disk, alerts.diskThreshold, alerts.section].contains($0.title)
            } == true, "searching \"\(query)\" offers the Monitor disk space alert")
        }
        suite.expect(SettingsSearchSupport.groupedMatchingItems(
            query: "storage", items: directory(battery: true), isAvailable: { $0 != .monitorDisk })
            .first { $0.id == .monitor }?.suggestions.contains { $0.title == alerts.disk } != true,
                     "the disk alert is not offered while disk monitoring is off")
        // The pages a search opens when it offers `label`. Another page can
        // show a row of the same name, such as the island's own shortcut.
        func pages(of label: String, query: String? = nil, battery: Bool = true,
                   without missing: Set<AppFeature> = []) -> Set<SettingsPage> {
            let isAvailable = { (feature: AppFeature) in !missing.contains(feature) }
            return Set(SettingsSearchSupport.groupedMatchingItems(
                query: query ?? label, items: directory(battery: battery), isAvailable: isAvailable)
                .flatMap(\.suggestions).filter { $0.title == label }
                .map { SettingsSearchSupport.route(for: $0, isAvailable: isAvailable).destination.page })
        }
        let editor = FeatureStrings.notchEditor(.enUS)
        suite.expect(pages(of: editor.closeOnPointerExit) == [.notch] && pages(of: editor.closeTime).isEmpty,
                     "click mode offers the pointer-exit switch before a close time is selected")
        defaults.set(true, forKey: DefaultsKey.notchCloseOnPointerExit)
        suite.expect(pages(of: editor.closeTime) == [.notch], "enabling pointer-exit closing offers its delay")
        defaults.set(true, forKey: DefaultsKey.notchOpenOnHover)
        suite.expect(pages(of: editor.closeOnPointerExit).isEmpty && pages(of: editor.closeTime).isEmpty,
                     "hover mode hides click-only options even with the preference saved")
        defaults.removeObject(forKey: DefaultsKey.notchCloseOnPointerExit)
        defaults.removeObject(forKey: DefaultsKey.notchOpenOnHover)

        let music = FeatureStrings.notchMusicExtras(.enUS)
        let notch = FeatureStrings.notch(.enUS)
        let lowBattery = NotchLowBatteryStrings.localized(.enUS)
        let captureTools: Set<AppFeature> = [.screenshot, .screenRecorder, .screenOCR, .colorPicker]
        // Each label is offered on its page with the `shownWithout` features
        // off, and hidden once `hiddenWithout` goes too or the Mac has no battery.
        let visibility: [(label: String, page: SettingsPage, shownWithout: Set<AppFeature>,
                          hiddenWithout: Set<AppFeature>?, needsBattery: Bool)] = [
            (FeatureStrings.screenshot(.enUS).scrollingAutoScrollToggle, .screenshot, [], [.screenshot], false),
            (Strings.enUS.uninstallerWatchTrashToggle, .uninstaller, [], [.uninstaller], false),
            (music.enableLyrics, .notch, [.notchLyrics], nil, false),
            (music.enableQueue, .notch, [.notchQueue], nil, false),
            (music.online, .notch, [], [.notchLyrics], false),
            (FeatureStrings.notchClipboardSize(.enUS).entrySize, .notch, [], [.clipboardHistory], false),
            (notch.clipboardActivity, .notch, [], [.clipboardHistory], false),
            (notch.dragReveal, .notch, [], [.shelf], false),
            (FeatureStrings.notchCalendar(.enUS).weekNumbers, .notch, [], [.notchCalendar], false),
            (FeatureStrings.notchActivities(.enUS).hideTimerCountdown, .notch, [], [.notchTimer], false),
            (notch.captureActivity, .notch, captureTools.subtracting([.colorPicker]), captureTools, false),
            (lowBattery.title, .notch, [], [.monitorPower], true),
            (lowBattery.early, .notch, [], [.monitorPower], true),
            (lowBattery.menuBar, .notch, [], [.monitorPower], true),
            (Strings.enUS.globalHotkeySection, .general, [], [.keepAwake], false),
            (Strings.enUS.batteryDisableBelow, .energy, [], [.keepAwake], true),
            (alerts.battery, .monitor, [], [.monitorPower], true),
            (alerts.batteryThreshold, .monitor, [], [.monitorPower], true),
            (alerts.batteryTemperature, .monitor, [], [.monitorPower], true),
            (alerts.highCharge, .monitor, [], [.monitorPower], true),
            (alerts.highChargeThreshold, .monitor, [], [.monitorPower], true),
            // The CPU alert shares this name.
            (alerts.batteryTemperatureThreshold, .monitor, [.monitorCPU], [.monitorPower], true),
        ]
        for row in visibility {
            suite.expect(pages(of: row.label, without: row.shownWithout).contains(row.page),
                         "search offers \"\(row.label)\" on \(row.page) while Settings shows it")
            if let hidden = row.hiddenWithout {
                suite.expect(!pages(of: row.label, without: row.shownWithout.union(hidden)).contains(row.page),
                             "search hides \"\(row.label)\" on \(row.page) without \(hidden.map(\.rawValue).sorted())")
            }
            if row.needsBattery {
                suite.expect(!pages(of: row.label, battery: false, without: row.shownWithout).contains(row.page),
                             "search hides \"\(row.label)\" on \(row.page) on a Mac without a battery")
            }
        }
        suite.expect(pages(of: Strings.enUS.keepAwakeMouseJiggle, query: "jiggle").contains(.energy),
                     "searching \"jiggle\" offers the Keep Awake pointer movement")
        suite.expect(pages(of: Strings.enUS.monitorIntervalLabel, query: "interval").contains(.monitor),
                     "searching \"interval\" offers the Monitor update interval")
        func verify(_ label: String, query: String? = nil, opens destination: FeatureSettingsDestination,
                    commandID: String, shown: Bool = true, without missing: Set<AppFeature> = [],
                    language: AppLanguage = .enUS) {
            let strings = Strings.localized(language)
            let items = SettingsDirectory.searchItems(strings, language: language, state: state())
            let available = { (feature: AppFeature) in !missing.contains(feature) }
            let query = query ?? label
            let suggestions = SettingsSearchSupport.groupedMatchingItems(query: query, items: items, isAvailable: available)
                .flatMap(\.suggestions).filter { $0.title == label }
            let routes = suggestions.map { SettingsSearchSupport.route(for: $0, isAvailable: available).destination }
            suite.expect(routes.contains(destination) == shown, "Settings visibility and route for \(query) (shown: \(shown))")

            var actions = [CommandBarEntry(id: "action.openSettings", title: "Open Settings",
                                           subtitle: "", icon: .symbol("gearshape"), run: { _ in
                SearchCommands.router.request(FeatureSettingsDestination(.general))
            })]
            let entries = SearchCommands.settingsEntries(items, language: language, settingsTitle: strings.settingsTitle,
                                                        actions: &actions, isAvailable: available) + actions
            suite.expect(Set(entries.map(\.id)).count == entries.count, "each settings command has one stable id")
            let command = entries.first {
                $0.id == commandID && CommandBarSearch.matches(title: $0.title, keywords: $0.keywords, query: query)
            }
            suite.expect((command != nil) == shown, "command bar visibility for \(query) (shown: \(shown))")
            if shown, let command {
                SearchCommands.router.request(FeatureSettingsDestination(.about))
                command.run(nil)
                suite.expect(SearchCommands.router.destination == destination, "running \(command.id) opens \(destination)")
                if let location = destination.notchLocation {
                    let island = IslandSettings(router: SearchCommands.router)
                    island.revealDestination()
                    suite.expect(island.tab == location.tab, "the island reveals the requested tab")
                    if case .module(let module) = location {
                        suite.expect(island.selectedModule == module, "the island reveals \(module) inside Content")
                    }
                }
            }
        }

        let monitor = FeatureSettingsDestination(.monitor)
        let displays = FeatureStrings.brightness(.enUS)
        for (enabled, speakers) in [(false, true), (true, false), (true, true)] {
            defaults.set(enabled, forKey: DefaultsKey.brightnessControlEnabled)
            defaults.set(speakers, forKey: DefaultsKey.displayVolumeEnabled)
            verify(displays.volumeToggle, opens: AppFeature.brightness.settingsDestination,
                   commandID: "settings.feature.brightness", shown: enabled)
            verify(displays.volumeKeysToggle, opens: AppFeature.brightness.settingsDestination,
                   commandID: "settings.feature.brightness", shown: enabled && speakers)
        }
        let activity = FeatureSettingsDestination(notch: .activity)
        for key in [DefaultsKey.notchVolume, DefaultsKey.notchBrightness, DefaultsKey.notchKeyboardLight] {
            defaults.set(false, forKey: key)
        }
        verify(notch.levelBelow, opens: activity, commandID: "settings.notch.activity", shown: false)
        defaults.set(true, forKey: DefaultsKey.notchVolume)
        verify(notch.levelBelow, opens: activity, commandID: "settings.notch.activity")
        verify(notch.levelBelow, opens: activity, commandID: "settings.notch.activity", shown: false, without: [.mixer])
        defaults.set(false, forKey: DefaultsKey.notchVolume)
        defaults.set(true, forKey: DefaultsKey.notchBrightness)
        for enabled in [false, true] {
            defaults.set(enabled, forKey: DefaultsKey.brightnessControlEnabled)
            verify(notch.levelBelow, opens: activity, commandID: "settings.notch.activity", shown: enabled)
        }
        verify(notch.levelBelow, opens: activity, commandID: "settings.notch.activity", shown: false, without: [.brightness])
        defaults.set(false, forKey: DefaultsKey.notchBrightness)
        defaults.set(true, forKey: DefaultsKey.notchKeyboardLight)
        for supported in [false, true] {
            let items = SettingsDirectory.searchItems(.enUS, language: .enUS, state: state(keyboardLight: supported))
            let matches = SettingsSearchSupport.groupedMatchingItems(query: notch.levelBelow, items: items, isAvailable: { _ in true })
                .flatMap(\.suggestions).filter { $0.title == notch.levelBelow }
            suite.expect(matches.count == (supported ? 1 : 0), "the keyboard light alone offers level placement only on supported hardware")
        }
        verify(notch.levelBelow, opens: activity, commandID: "settings.notch.activity", shown: false, without: [.brightness])

        let colors = FeatureStrings.menuBarAppearance(.enUS)
        for bars in [false, true, false] {
            defaults.set(bars ? "bars" : "values", forKey: DefaultsKey.menuBarMetricAppearance)
            verify(colors.normalColor, opens: monitor, commandID: "settings.monitor", shown: bars)
            verify(Strings.enUS.monitorCombineTemperatures, opens: monitor, commandID: "settings.monitor", shown: !bars)
        }
        for separate in [false, true, false] {
            defaults.set(separate, forKey: DefaultsKey.menuBarSeparateMetrics)
            verify(Strings.enUS.monitorMenuBarReadingClicks, opens: monitor, commandID: "settings.monitor", shown: !separate)
        }

        let monitorAlerts = FeatureSettingsDestination(.monitor, sectionAnchor: .monitorAlerts)
        let alertID = "settings.setting.monitorAlerts"
        verify(alerts.disk, query: "ssd", opens: monitorAlerts, commandID: alertID)
        verify(alerts.disk, query: "ssd", opens: monitorAlerts, commandID: alertID, shown: false, without: [.monitorDisk])
        verify(alerts.diskThreshold, opens: monitorAlerts, commandID: alertID)
        defaults.set(false, forKey: DefaultsKey.monitorAlertDisk)
        verify(alerts.diskThreshold, opens: monitorAlerts, commandID: alertID, shown: false)
        verify(alerts.disk, opens: monitorAlerts, commandID: alertID)

        for enabled in [false, true, false] {
            defaults.set(enabled, forKey: DefaultsKey.notchRestingGlass)
            for label in [notch.restingGlassTransparency, notch.restingGlassFrost] {
                verify(label, opens: FeatureSettingsDestination(notch: .layout), commandID: "settings.notch.layout", shown: enabled)
            }
        }
        let musicDestination = FeatureSettingsDestination(notch: .module(.music))
        verify(music.online, opens: musicDestination, commandID: "settings.feature.notchLyrics")
        defaults.set(false, forKey: DefaultsKey.notchLyricsEnabled)
        verify(music.online, opens: musicDestination, commandID: "settings.feature.notchLyrics", shown: false)
        verify(music.enableLyrics, opens: musicDestination, commandID: "settings.notch.content.music", without: [.notchLyrics])
        for language in [AppLanguage.ptBR, .enUS] {
            let lead = FeatureStrings.notchCalendar(language).countdownLead
            let destination = FeatureSettingsDestination(notch: .module(.calendar))
            verify(lead, opens: destination, commandID: "settings.feature.notchCalendar", language: language)
            verify(lead, opens: destination, commandID: "settings.feature.notchCalendar", shown: false,
                   without: [.notchCalendar], language: language)
        }
        verify(Strings.enUS.hotkeyToggle, opens: FeatureSettingsDestination(.general), commandID: "action.openSettings")
        verify(Strings.enUS.hotkeyToggle, opens: FeatureSettingsDestination(.general), commandID: "action.openSettings",
               shown: false, without: [.keepAwake])
        suite.expect(pages(of: Strings.enUS.hotkeyToggle) == [.general],
                     "the Keep Awake switch in General does not lead to Shortcuts")
        let speakers = FeatureStrings.brightness(.enUS)
        defaults.set(true, forKey: DefaultsKey.brightnessControlEnabled)
        defaults.set(true, forKey: DefaultsKey.displayVolumeEnabled)
        for enabled in [false, true, false] {
            defaults.set(enabled, forKey: DefaultsKey.displayVolumeKeysEnabled)
            for label in [speakers.speakersStep, speakers.speakersMinimum, speakers.speakersMaximum] {
                suite.expect(pages(of: label).contains(.energy) == enabled,
                             "speaker key settings are searchable while the controls are visible")
            }
        }
        let keys = FeatureStrings.brightness(.enUS).keyboardBrightnessShortcuts
        let keyDestination = FeatureSettingsDestination(.shortcuts, sectionAnchor: .keyboardBrightnessShortcuts)
        verify(keys, opens: keyDestination, commandID: "settings.setting.keyboardBrightnessShortcuts")
        verify(keys, opens: keyDestination, commandID: "settings.setting.keyboardBrightnessShortcuts",
               shown: false, without: [.brightness])
        suite.expect(pages(of: keys, without: [.brightness]).isEmpty,
                     "a missing utility has a Features row but its shortcut control has none")
    }

    static func run(_ suite: TestSuite) {
        search(suite)
        let isCodeLine: (String) -> Bool = {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }
        let profileOptions = MediaImageOptions(
            quality: 0.8,
            maxDimension: 1400,
            format: .png,
            stripMetadata: false,
            resizeMode: .exact(width: 900, height: 600, mode: .fit),
            watermark: MediaImageWatermark(kind: .text, text: "Sample", opacity: 0.5),
            renamePattern: MediaImageRenamePattern("{name}-{index}"))
        // MARK: Settings backup

        suite.expect(SettingsBackupSupport.command(in: ["Vorssaint", "--export-settings", "out.plist"])
                == .export(path: "out.plist")
                && SettingsBackupSupport.command(in: ["Vorssaint", "--import-settings", "./-in.plist"])
                == .import(path: "./-in.plist"),
               "the backup flags take the file that follows them")
        suite.expect(SettingsBackupSupport.command(in: ["Vorssaint", "--import-settings"])
                == .missingFile(flag: "--import-settings")
                && SettingsBackupSupport.command(in: ["Vorssaint", "--export-settings", "--selftest"])
                == .missingFile(flag: "--export-settings"),
               "a backup flag without a file is reported rather than treated as one")
        suite.expect(SettingsBackupSupport.command(in: ["Vorssaint"]) == nil
                && SettingsBackupSupport.command(in: ["Vorssaint", "--selftest"]) == nil,
               "a normal launch is not a backup command")

        for flags in [
            ["--import-settings", "--export-settings", "backup.plist"],
            ["--export-settings", "--import-settings", "backup.plist"],
            ["--export-settings", "one.plist", "--export-settings", "two.plist"],
        ] {
            suite.expect(SettingsBackupSupport.command(in: ["Vorssaint"] + flags) == .conflictingFlags,
                         "conflicting or repeated backup flags cannot choose an operation")
        }
        for arguments in [
            ["Vorssaint", "--export-settings", "--uninstall"],
            ["Vorssaint", "--export-settings", "--mouse-acceleration-cleanup"],
            ["Vorssaint", "--export-settings", "--super-key-mapping-cleanup", "capsLock"],
            ["Vorssaint", "--selftest", "--import-settings"],
            ["Vorssaint", "--import-settings", "--export-settings", "backup.plist"],
            ["Vorssaint", "--export-settings", "backup.plist"],
        ] {
            CommandDispatchHost.CommandLine.arguments = arguments
            CommandDispatchHost.SettingsBackup.commands = []
            CommandDispatchHost.run()
            suite.expect(CommandDispatchHost.SettingsBackup.commands
                         == [SettingsBackupSupport.command(in: arguments)!],
                         "the production entry point dispatches backup mode before other modes")
        }
        CommandDispatchHost.CommandLine.arguments = ["Vorssaint", "--super-key-mapping-cleanup", "capsLock"]
        CommandDispatchHost.SettingsBackup.commands = []
        CommandDispatchHost.run()
        suite.expect(CommandDispatchHost.SettingsBackup.commands.isEmpty,
                     "a real cleanup invocation remains on its normal startup path")
        let startup = (try? String(contentsOfFile: "Sources/Vorssaint/main.swift", encoding: .utf8)) ?? ""
        let backupDispatch = startup.range(of: "if let command = SettingsBackupSupport.command(")
        if let migrate = startup.range(of: "Defaults.register()"),
           let overlay = startup.range(of: "SettingsBackup.applyConfigFileAtLaunch()") {
            suite.expect(migrate.lowerBound < overlay.lowerBound,
                         "local preferences migrate before applying a partial startup declaration")
        } else { suite.expect(false, "startup runs local migrations and declarative settings") }
        suite.expect(backupDispatch != nil && ["SuperKeyMappingGuard.", "Defaults.register()",
                     "MouseAccelerationGuard.", "MouseAccelerationService.", "SelfTest.", "Uninstaller."]
            .allSatisfy { name in
                guard let handler = startup.range(of: name), let backupDispatch else { return false }
                return backupDispatch.lowerBound < handler.lowerBound
            }, "backup dispatch precedes every startup handler with side effects")

        let backupKeys = SettingsBackupSupport.exportKeys()
        for reserved in [false, true] {
            let backup = SettingsBackupSupport.payload(appVersion: "test") { key in
                key == DefaultsKey.windowReserveStageManagerSpace ? reserved : nil
            }
            suite.expect(SettingsBackupSupport.sanitizedSettings(from: backup)?[
                DefaultsKey.windowReserveStageManagerSpace] as? Bool == reserved,
                "Stage Manager reservation survives a settings backup round trip")
        }
        let marginBackup = SettingsBackupSupport.payload(appVersion: "test") { key in
            key == DefaultsKey.windowLayoutMarginPercent ? 12.0 : nil
        }
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: marginBackup)?[
            DefaultsKey.windowLayoutMarginPercent] as? Double == 12,
            "custom maximize margin survives a settings backup round trip")
        suite.expect(backupKeys.contains(DefaultsKey.switcherEnabled)
                && backupKeys.contains(DefaultsKey.menuBarCPU)
                && backupKeys.contains(DefaultsKey.language)
                && backupKeys.contains(DefaultsKey.appVolumes)
                && !backupKeys.contains(DefaultsKey.mixerUniversalOutputDevice)
                && backupKeys.contains(DefaultsKey.mixerShowFinder)
                && backupKeys.contains(DefaultsKey.mixerHideInactiveApps)
                && backupKeys.contains(DefaultsKey.keepAwakeActiveIcon)
                && backupKeys.contains(AppFeature.dockPreview.availabilityKey),
               "backup carries preferences, menu bar pins, Keep Awake appearance, language and hub availability, never a session's all-apps output")
        suite.expect(backupKeys.contains(DefaultsKey.launchAtLoginWanted),
               "the launch at login choice travels with the settings backup")
        let islandKeys: Set<String> = [
            DefaultsKey.notchEnabled,
            DefaultsKey.notchShowPlayingMusic,
            DefaultsKey.notchQuickAccessSide,
            DefaultsKey.panelControlNotch,
            AppFeature.notch.availabilityKey,
            AppFeature.notchCalendar.availabilityKey,
        ]
        suite.expect(islandKeys.isSubset(of: backupKeys),
               "island preferences and availability are eligible for export")
        let islandBackup = SettingsBackupSupport.payload(appVersion: "3.4.0-beta.5") { key in
            switch key {
            case DefaultsKey.notchEnabled: return true
            case DefaultsKey.notchShowPlayingMusic: return false
            case DefaultsKey.notchQuickAccessSide: return "controls"
            case DefaultsKey.panelControlNotch: return false
            case AppFeature.notch.availabilityKey: return true
            case AppFeature.notchCalendar.availabilityKey: return false
            default: return nil
            }
        }
        var islandSettings: [String: Any]?
        if let data = try? PropertyListSerialization.data(fromPropertyList: islandBackup,
                                                          format: .xml, options: 0),
           let parsed = try? PropertyListSerialization.propertyList(from: data,
                                                                     options: [], format: nil) as? [String: Any] {
            islandSettings = SettingsBackupSupport.sanitizedSettings(from: parsed)
        }
        suite.expect(islandSettings?[DefaultsKey.notchEnabled] as? Bool == true
                && islandSettings?[DefaultsKey.notchShowPlayingMusic] as? Bool == false
                && islandSettings?[DefaultsKey.notchQuickAccessSide] as? String == "controls"
                && islandSettings?[DefaultsKey.panelControlNotch] as? Bool == false
                && islandSettings?[AppFeature.notch.availabilityKey] as? Bool == true
                && islandSettings?[AppFeature.notchCalendar.availabilityKey] as? Bool == false,
               "a current backup round-trips island settings")
        suite.expect(!SettingsBackupSupport.omitsDynamicIslandSettings(islandSettings ?? [:])
                && islandKeys.isSubset(of: SettingsBackupSupport.keysToClear(
                    whenImporting: islandSettings ?? [:])),
            "a current backup replaces existing island settings")
        let preIslandBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.appVersionKey: "3.3.5",
            SettingsBackupSupport.settingsKey: [DefaultsKey.switcherEnabled: true],
        ]
        let preIslandSettings = SettingsBackupSupport.sanitizedSettings(from: preIslandBackup) ?? [:]
        let oldKeysToClear = SettingsBackupSupport.keysToClear(whenImporting: preIslandSettings)
        suite.expect(SettingsBackupSupport.omitsDynamicIslandSettings(preIslandSettings)
                && islandKeys.isDisjoint(with: oldKeysToClear)
                && oldKeysToClear.contains(DefaultsKey.switcherEnabled),
               "a pre-island backup leaves local island settings intact while importing other preferences")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.musicBlockPlayReplacement] as? Bool == true
                && backupKeys.contains(DefaultsKey.musicBlockPlayReplacement),
               "replacement playback keeps the current default and its opt-out travels with settings backup")
        let replacementOptOut = SettingsBackupSupport.payload(appVersion: "test") { key in
            key == DefaultsKey.musicBlockPlayReplacement ? false : nil
        }
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: replacementOptOut)?[
                    DefaultsKey.musicBlockPlayReplacement] as? Bool == false,
               "restoring a backup preserves the choice to open the replacement without playing")
        let retiredDisplayBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [DefaultsKey.notchDisplay: "chosen"],
        ]
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: retiredDisplayBackup)?[DefaultsKey.notchDisplay] as? String
                    == NotchDisplay.automatic.rawValue,
               "a backup with a display mode this version does not offer restores the automatic choice")
        let mainDisplayBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [DefaultsKey.notchDisplay: NotchDisplay.main.rawValue],
        ]
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: mainDisplayBackup)?[DefaultsKey.notchDisplay] as? String
                    == NotchDisplay.main.rawValue,
               "a backup keeps the main display choice")
        let pointerDisplayBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [DefaultsKey.notchDisplay: NotchDisplay.pointer.rawValue],
        ]
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: pointerDisplayBackup)?[DefaultsKey.notchDisplay] as? String
                    == NotchDisplay.pointer.rawValue,
               "a backup keeps the choice to follow the pointer, which belongs to no single Mac")
        let allDisplaysBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [DefaultsKey.notchDisplay: NotchDisplay.all.rawValue],
        ]
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: allDisplaysBackup)?[DefaultsKey.notchDisplay] as? String
                    == NotchDisplay.all.rawValue,
               "a backup keeps the choice of every display")
        suite.expect(backupKeys.contains(DefaultsKey.cleaningModeKeepScreenVisible),
               "the cleaning mode keep screen visible choice travels with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.appearance),
               "the light or dark choice travels with the settings backup")
        suite.expect(Set([
            DefaultsKey.mediaImageResizeKind,
            DefaultsKey.mediaImageResizeWidth,
            DefaultsKey.mediaImageResizeHeight,
            DefaultsKey.mediaImageExactResizeMode,
            DefaultsKey.mediaImageWatermarkKind,
            DefaultsKey.mediaImageWatermarkText,
            DefaultsKey.mediaImageWatermarkPosition,
            DefaultsKey.mediaImageWatermarkOpacity,
            DefaultsKey.mediaImageWatermarkMargin,
            DefaultsKey.mediaImageWatermarkScale,
            DefaultsKey.mediaImageRenamePattern,
            DefaultsKey.mediaImageBackground,
            DefaultsKey.mediaImagePreserveModificationDate,
            DefaultsKey.mediaImageSaveInSubfolder,
            DefaultsKey.mediaImageProfiles,
            DefaultsKey.mediaImageSelectedProfileID,
        ]).isSubset(of: backupKeys),
               "image converter choices and profiles travel with the settings backup")
        suite.expect(!backupKeys.contains(DefaultsKey.mediaImageWatermarkLogoPath),
               "a local watermark file path never travels in a settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.dockClickHide)
                && backupKeys.contains(DefaultsKey.panelControlDockClickHide),
               "Dock hiding and its panel visibility travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.finderRenameEnabled)
                && backupKeys.contains(DefaultsKey.finderRenameShortcut),
               "the Finder rename choice and shortcut travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.finderNewFileEnabled)
                     && backupKeys.contains(DefaultsKey.finderNewFileKinds)
                     && backupKeys.contains(DefaultsKey.finderNewFileCustomItems)
                     && backupKeys.contains(DefaultsKey.finderNewFileItems)
                     && backupKeys.contains(AppFeature.finderNewFile.availabilityKey),
                     "new file choices and availability travel with settings backup")
        let newFileItem = FinderNewFileItem(title: "Report", filename: "Monthly", suffix: "docx",
            template: .init(id: UUID(), name: "source.docx"), enabled: false)
        let newFileItems = FinderNewFileItem.encode([newFileItem] + FinderNewFileItem.defaults(nil))
        let newFileBackup = SettingsBackupSupport.payload(appVersion: "test") { key in
            switch key {
            case DefaultsKey.finderNewFileItems: return newFileItems
            case DefaultsKey.finderNewFileEnabled, AppFeature.finderNewFile.availabilityKey: return true
            default: return nil
            }
        }
        let newFileRestored = SettingsBackupSupport.sanitizedSettings(from: newFileBackup) ?? [:]
        suite.expect(newFileRestored[DefaultsKey.finderNewFileEnabled] as? Bool == true
                     && newFileRestored[AppFeature.finderNewFile.availabilityKey] as? Bool == true
                     && FinderNewFileItem.items(newFileRestored[DefaultsKey.finderNewFileItems] as? String ?? "").first == newFileItem,
                     "new file backup round trips ordered metadata, visibility, and template references")
        suite.expect(backupKeys.contains(DefaultsKey.textSnippets)
                && backupKeys.contains(DefaultsKey.textSnippetsEnabled),
               "snippets travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.windowGestureEnabled)
                && backupKeys.contains(DefaultsKey.windowEdgeSnapEnabled)
                && backupKeys.contains(DefaultsKey.windowEdgeSnapDisabledZones)
                && backupKeys.contains(DefaultsKey.windowEdgeSnapZoneActions)
                && backupKeys.contains(DefaultsKey.windowGestureModifiers)
                && backupKeys.contains(DefaultsKey.windowGestureRaiseWindow)
                && backupKeys.contains(DefaultsKey.windowLayoutShortcutPreviousDisplay)
                && backupKeys.contains(DefaultsKey.windowLayoutShortcutMarginMaximize),
               "window layout choices travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.screenshotScrollingAutoScroll)
                && Defaults.registeredDefaults[DefaultsKey.screenshotScrollingAutoScroll] as? Bool == false,
               "automatic scrolling is optional and travels with the screenshot settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.screenshotFreeze)
                && backupKeys.contains(DefaultsKey.screenshotFullScreenShortcutEnabled)
                && backupKeys.contains(DefaultsKey.screenshotFullScreenShortcut)
                && backupKeys.contains(DefaultsKey.screenshotShowLastRegion)
                && backupKeys.contains(DefaultsKey.screenshotHighlightWindows)
                && backupKeys.contains(DefaultsKey.screenshotToolOrder)
                && backupKeys.contains(DefaultsKey.screenshotToolShortcutsEnabled)
                && backupKeys.contains(DefaultsKey.screenshotLastCaptureShortcutEnabled)
                && backupKeys.contains(DefaultsKey.screenshotLastCaptureShortcut)
                && backupKeys.contains(DefaultsKey.recentCapturesShortcutEnabled)
                && backupKeys.contains(DefaultsKey.recentCapturesShortcut)
                && backupKeys.contains(DefaultsKey.screenshotClipboardShortcutEnabled)
                && backupKeys.contains(DefaultsKey.screenshotClipboardShortcut)
                && backupKeys.contains(DefaultsKey.screenshotPreviewPosition)
                && backupKeys.contains(DefaultsKey.screenshotPreviewTakesFocus)
                && backupKeys.contains(DefaultsKey.screenshotLoupeRememberZoom)
                && backupKeys.contains(DefaultsKey.screenshotLoupeDefaultZoom)
                && backupKeys.contains(DefaultsKey.screenshotLoupeSteppedZoomByDefault)
                && backupKeys.contains(DefaultsKey.panelUtilityScreenshot),
               "screenshot preferences travel with the settings backup")
        suite.expect(!backupKeys.contains(DefaultsKey.screenshotSaveFolder),
               "the chosen screenshot save folder does not travel with the settings backup, being authority on one Mac")
        suite.expect(!backupKeys.contains(DefaultsKey.screenshotLoupeLastZoom),
               "the magnifier's last session zoom stays on its own Mac")
        suite.expect(backupKeys.contains(DefaultsKey.whatsAppDownloadsEnabled)
                && backupKeys.contains(DefaultsKey.whatsAppDownloadsAutomaticEnabled)
                && backupKeys.contains(DefaultsKey.whatsAppDownloadsCategories)
                && backupKeys.contains(DefaultsKey.whatsAppDownloadsRetentionDays)
                && backupKeys.contains(DefaultsKey.whatsAppDownloadsNotify),
               "portable WhatsApp cleanup choices travel with settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.whatsAppOrganizerEnabled)
                && backupKeys.contains(DefaultsKey.whatsAppOrganizerDelayMinutes)
                && backupKeys.contains(DefaultsKey.whatsAppOrganizerCategories)
                && backupKeys.contains(DefaultsKey.whatsAppOrganizerLayout)
                && backupKeys.contains(DefaultsKey.whatsAppOrganizerDuplicateAction),
               "portable WhatsApp organizer choices travel with settings backup")
        suite.expect(!backupKeys.contains(DefaultsKey.whatsAppDownloadsAutomaticStartDate)
                && !backupKeys.contains(DefaultsKey.whatsAppDownloadsLastCleanup)
                && !backupKeys.contains(DefaultsKey.whatsAppDownloadsExclusions)
                && !backupKeys.contains(DefaultsKey.whatsAppDownloadsAccessConfirmed),
               "machine-specific WhatsApp cleanup state never travels")
        suite.expect(!backupKeys.contains(DefaultsKey.whatsAppOrganizerDestinationPath)
                && !backupKeys.contains(DefaultsKey.whatsAppOrganizerRecords)
                && !backupKeys.contains(DefaultsKey.whatsAppOrganizerUndoTransaction)
                && !backupKeys.contains(DefaultsKey.whatsAppOrganizerLastRun),
               "organizer paths, digests and activity never travel to another Mac")
        suite.expect(backupKeys.contains(DefaultsKey.cameraPreviewShortcut)
                && backupKeys.contains(DefaultsKey.cameraPreviewShortcutEnabled)
                && backupKeys.contains(DefaultsKey.panelUtilityCameraPreview),
               "camera preview preferences travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.scratchpadShortcut)
                && backupKeys.contains(DefaultsKey.scratchpadShortcutEnabled)
                && backupKeys.contains(DefaultsKey.scratchpadRetention)
                && backupKeys.contains(DefaultsKey.scratchpadCloseOnClickOutside)
                && backupKeys.contains(DefaultsKey.scratchpadBackgroundOpacity)
                && backupKeys.contains(DefaultsKey.panelUtilityScratchpad)
                // The pad's own text is the user's material, kept in the app's
                // private container instead (issue #1197).
                && !backupKeys.contains(DefaultsKey.scratchpadDocument),
               "scratchpad preferences travel with the settings backup, its text does not")
        suite.expect(backupKeys.contains(DefaultsKey.radialMenuEnabled)
                && backupKeys.contains(DefaultsKey.radialMenuShortcut)
                && backupKeys.contains(DefaultsKey.radialMenuAtPointer)
                && backupKeys.contains(DefaultsKey.radialMenuMouseButton)
                && backupKeys.contains(DefaultsKey.radialMenuActivationMode)
                && backupKeys.contains(DefaultsKey.radialMenuItems)
                && backupKeys.contains(DefaultsKey.panelControlRadialMenu),
               "the radial menu wheel and choices travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.mouseButtonShortcutsEnabled)
                && backupKeys.contains(DefaultsKey.mouseButtonShortcuts)
                && backupKeys.contains(DefaultsKey.mouseSpacesGestureEnabled)
                && backupKeys.contains(DefaultsKey.mouseSpacesGestureButton)
                && backupKeys.contains(DefaultsKey.mouseSpacesGestureFollowsDrag)
                && backupKeys.contains(DefaultsKey.panelControlMouseButtonShortcuts),
               "mouse button shortcuts and the Spaces drag binding travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.mouseClickDebounceEnabled)
                && backupKeys.contains(DefaultsKey.mouseClickDebounceWindowMs)
                && backupKeys.contains(DefaultsKey.panelControlMouseClickDebounce),
               "mouse click debounce preferences travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.mouseAccelerationDisabled)
                && backupKeys.contains(DefaultsKey.panelControlMouseAcceleration),
               "mouse acceleration preferences travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.spacesOrderEnabled)
                && backupKeys.contains(DefaultsKey.panelControlSpacesOrder)
                && !backupKeys.contains(DefaultsKey.spacesOrderRestore)
                && !backupKeys.contains(DefaultsKey.spacesOrderRestartPending),
               "fixed Space order preferences travel with the settings backup, but never the restore state")
        suite.expect(backupKeys.contains(DefaultsKey.linearScrollEnabled)
                && backupKeys.contains(DefaultsKey.linearScrollLines)
                && backupKeys.contains(DefaultsKey.panelControlLinearScroll),
               "linear scrolling preferences travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.scrollSpeedEnabled)
                && backupKeys.contains(DefaultsKey.scrollSpeedModifier)
                && backupKeys.contains(DefaultsKey.scrollSpeedMultiplier),
               "modifier-held scroll speed preferences travel with the settings backup")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.panelControlSmoothScroll] as? Bool == true
                && backupKeys.contains(DefaultsKey.smoothScrollEnabled)
                && backupKeys.contains(DefaultsKey.panelControlSmoothScroll),
               "smooth scrolling is visible when installed and its panel visibility travels with settings backups")
        suite.expect(MouseExceptionScope.allCases.allSatisfy { backupKeys.contains($0.defaultsKey) },
               "the apps each mouse feature leaves alone travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.clipboardHistoryIgnoredApps),
               "the apps the clipboard history skips travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.clipboardHistoryShowSourceAppIcons),
               "the clipboard list source app icons preference travels with the settings backup")
        for value in [false, true] {
            let backup = SettingsBackupSupport.payload(appVersion: "test") { key in
                key == DefaultsKey.clipboardHistoryShowSourceAppIcons ? value : nil
            }
            suite.expect(SettingsBackupSupport.sanitizedSettings(from: backup)?[
                DefaultsKey.clipboardHistoryShowSourceAppIcons] as? Bool == value,
                "the list source app icons choice survives a settings backup round trip: \(value)")
        }
        suite.expect(backupKeys.contains(DefaultsKey.clipboardHistoryLayout),
               "the clipboard history layout travels with the settings backup")
        suite.expect(!backupKeys.contains(DefaultsKey.clipboardHistoryWindowWidth)
                && !backupKeys.contains(DefaultsKey.clipboardHistoryWindowHeight)
                && !backupKeys.contains(DefaultsKey.clipboardHistoryWindowX)
                && !backupKeys.contains(DefaultsKey.clipboardHistoryWindowY),
               "the clipboard window geometry stays on the display where it was chosen")
        suite.expect(backupKeys.contains(DefaultsKey.windowLayoutIgnoredApps),
               "the apps that pause window layout travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.monitorAlertHighCharge)
                && backupKeys.contains(DefaultsKey.monitorAlertHighChargePercent),
               "the high-charge enable and threshold preferences travel with settings backups")
        let portableHighCharge = SettingsBackupSupport.payload(appVersion: "integration") { key in
            switch key {
            case DefaultsKey.monitorAlertHighCharge: return true
            case DefaultsKey.monitorAlertHighChargePercent: return 90
            default: return nil
            }
        }
        var restoredHighCharge: [String: Any]?
        if let data = try? PropertyListSerialization.data(fromPropertyList: portableHighCharge,
                                                          format: .xml, options: 0),
           let parsed = try? PropertyListSerialization.propertyList(from: data,
                                                                     options: [], format: nil) as? [String: Any] {
            restoredHighCharge = SettingsBackupSupport.sanitizedSettings(from: parsed)
        }
        suite.expect(restoredHighCharge?[DefaultsKey.monitorAlertHighCharge] as? Bool == true
                && restoredHighCharge?[DefaultsKey.monitorAlertHighChargePercent] as? Int == 90,
               "a concrete portable backup round-trips an enabled 90-percent high-charge reminder")
        let oldAlertBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [DefaultsKey.monitorAlertBattery: true],
        ]
        let oldAlertSettings = SettingsBackupSupport.sanitizedSettings(from: oldAlertBackup) ?? [:]
        suite.expect(oldAlertSettings[DefaultsKey.monitorAlertHighCharge] == nil
                && oldAlertSettings[DefaultsKey.monitorAlertHighChargePercent] == nil
                && Defaults.registeredDefaults[DefaultsKey.monitorAlertHighCharge] as? Bool == false
                && Defaults.registeredDefaults[DefaultsKey.monitorAlertHighChargePercent] as? Int == 80,
               "a backup from before the reminder restores through its off and 80-percent defaults")
        let highChargeBackupKeys = backupKeys.filter { $0.localizedCaseInsensitiveContains("highcharge") }
        suite.expect(Set(highChargeBackupKeys) == Set([DefaultsKey.monitorAlertHighCharge,
                                                      DefaultsKey.monitorAlertHighChargePercent]),
               "only the reminder preference and threshold travel, never gate sessions or delivery attempts")

        let monitorAlertsSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/MonitorAlertsControls.swift",
            encoding: .utf8)) ?? ""
        let monitorAlertServiceSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/SystemMonitor/MonitorAlertService.swift",
            encoding: .utf8)) ?? ""
        let highChargeToken = monitorAlertsSource.range(of: "alertToken(text.highCharge")
        let tokenGroupEnd = monitorAlertsSource.range(of: ".monitorTokenGroup()")
        let firstTestAction = monitorAlertsSource.range(of: "Button(text.sendTest)")
        let testOutsideTokenOptions: Bool
        if let highChargeToken, let tokenGroupEnd, let firstTestAction {
            testOutsideTokenOptions = highChargeToken.lowerBound < tokenGroupEnd.lowerBound
                && tokenGroupEnd.lowerBound < firstTestAction.lowerBound
        } else {
            testOutsideTokenOptions = false
        }
        suite.expect(monitorAlertsSource.contains("alertToken(text.highCharge")
                && monitorAlertsSource.contains("Toggle(text.highCharge")
                && monitorAlertsSource.components(separatedBy: "Button(text.sendTest)").count == 3
                && testOutsideTokenOptions
                && monitorAlertsSource.contains("private func sendHighChargeTest()")
                && monitorAlertsSource.contains("testAuthorizationUnavailable = result == .authorizationUnavailable")
                && monitorAlertsSource.contains("testAuthorizationUnavailable || (notificationsDenied && anyAlertEnabled)"),
               "both monitor alert surfaces offer high-charge controls and an independent test action")
        let testAction = monitorAlertServiceSource
            .components(separatedBy: "static func sendHighChargeTest").dropFirst().first?
            .components(separatedBy: "private func send(").first ?? ""
        suite.expect(testAction.contains("Notifier.requestPermission { _ in")
                && testAction.contains("Notifier.postIfAuthorized("),
               "the test alert reads the real post-prompt authorization outcome")
        suite.expect(testAction.contains("completion: completion")
                && !testAction.contains("UserDefaults")
                && !testAction.contains("highChargeDelivery"),
               "the test alert reports denial without touching defaults or the real session gate")
        suite.expect(backupKeys.contains(DefaultsKey.switcherAppRules),
               "per-app switcher rules travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.autoQuitDockApps)
                && Defaults.registeredDefaults[DefaultsKey.autoQuitDockApps] as? [String] == [],
               "menu bar quit opt-ins are portable and start empty")
        let englishAutoQuitDockApps = FeatureStrings.autoQuitDockApps(.enUS)
        for language in AppLanguage.allCases {
            let text = FeatureStrings.autoQuitDockApps(language)
            suite.expect([text.listTitle, text.caption, text.addButton, text.removeButton, text.emptyNote]
                .allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
                   "every menu bar quit choice has complete labels in \(language.rawValue)")
            if language != .enUS {
                suite.expect(text.listTitle != englishAutoQuitDockApps.listTitle
                        && text.caption != englishAutoQuitDockApps.caption
                        && text.emptyNote != englishAutoQuitDockApps.emptyNote,
                       "menu bar quit instructions do not fall back to English in \(language.rawValue)")
            }
        }
        suite.expect(Defaults.registeredDefaults[DefaultsKey.finderPasteImageAsFile] as? Bool == false
                && backupKeys.contains(DefaultsKey.finderPasteImageAsFile),
               "pasting copied images as files is opt-in and travels with settings backup")
        suite.expect(Defaults.registeredDefaults[
            DefaultsKey.diskImageInstallerUseUserApplications] as? Bool == false
                && backupKeys.contains(DefaultsKey.diskImageInstallerUseUserApplications),
               "installing disk-image apps for the current user is opt-in and travels with settings backup")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.finderCutPasteShowHUD] as? Bool == true
                && backupKeys.contains(DefaultsKey.finderCutPasteShowHUD),
               "the Finder cut and paste floating panel default is on and travels with settings backup")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.diskImageInstallerTrashesDownload] as? Bool == true
                && Defaults.registeredDefaults[DefaultsKey.diskImageInstallerRevealsApp] as? Bool == false
                && backupKeys.contains(DefaultsKey.diskImageInstallerTrashesDownload)
                && backupKeys.contains(DefaultsKey.diskImageInstallerRevealsApp),
               "the disk image installer keeps trashing downloads by default, reveals apps only on request and both choices travel with settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.windowPreviewExcludedApps)
                && (Defaults.registeredDefaults[DefaultsKey.windowPreviewExcludedApps] as? [String]) == [],
               "the window preview exclusion list starts empty and travels with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.windowMaximizeExcludedApps)
                && (Defaults.registeredDefaults[DefaultsKey.windowMaximizeExcludedApps] as? [String]) == [],
               "the green button exception list starts empty and travels with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.switcherPreviewExcludedApps)
                && (Defaults.registeredDefaults[DefaultsKey.switcherPreviewExcludedApps] as? [String]) == [],
               "the switcher's own paused apps start empty and travel with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.panelShowToggles)
                && backupKeys.contains(DefaultsKey.panelToggleOrder)
                && backupKeys.contains(DefaultsKey.panelToggleDarkMode)
                && backupKeys.contains(DefaultsKey.panelToggleKeyboardLight)
                && backupKeys.contains(DefaultsKey.panelToggleMicMute),
               "the quick toggles layout travels with the settings backup")
        suite.expect(backupKeys.contains(DefaultsKey.panelShowFanControl)
                && backupKeys.contains(DefaultsKey.fanControlMode)
                && backupKeys.contains(DefaultsKey.fanControlCoolingLevel)
                && backupKeys.contains(DefaultsKey.fanControlCurves)
                && backupKeys.contains(DefaultsKey.menuBarFanSpeed)
                && backupKeys.contains(DefaultsKey.fanControlResume)
                && !backupKeys.contains(DefaultsKey.fanControlRecoveryNeeded)
                && !backupKeys.contains(DefaultsKey.fanControlUnregisterPending)
                && !backupKeys.contains(DefaultsKey.fanControlHelperVersion)
                && !backupKeys.contains(DefaultsKey.fanControlResumeConfiguration),
               "fan display and cooling preferences travel while helper recovery state stays on one Mac")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.fanControlResume] as? Bool == false,
               "resuming fan control after a restart or sleep is opt-in")
        suite.expect(backupKeys.contains(DefaultsKey.screenshotSharingEnabled),
               "the temporary screenshot links preference travels with settings backup")
        suite.expect(!backupKeys.contains(DefaultsKey.clipboardHistoryEntries)
                && !backupKeys.contains(DefaultsKey.shelfItems)
                && !backupKeys.contains(DefaultsKey.sleepDisabledFlag)
                && !backupKeys.contains(DefaultsKey.keepAwakeSessionEnd)
                && !backupKeys.contains(DefaultsKey.micMuteActive)
                && !backupKeys.contains(DefaultsKey.micMuteReleasePending)
                && SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.micMuteReleasedUIDs)
                && !backupKeys.contains(DefaultsKey.micMuteReleasedUIDs)
                && !backupKeys.contains(DefaultsKey.micMuteSavedVolumes)
                && !backupKeys.contains(DefaultsKey.micMuteSavedChannelVolumes)
                && !backupKeys.contains(DefaultsKey.micMutePendingLegacyControls)
                && SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.micMuteMixerHandoffUID)
                && !backupKeys.contains(DefaultsKey.micMuteMixerHandoffUID)
                && !backupKeys.contains(DefaultsKey.micMuteManualCheckNeeded)
                && !backupKeys.contains(DefaultsKey.micMuteSavedControls)
                && !backupKeys.contains(DefaultsKey.micMuteProtectedChannels)
                && !backupKeys.contains(DefaultsKey.micMuteMutedDevices)
                && !backupKeys.contains(DefaultsKey.cleanerLastAutoRun)
                && !backupKeys.contains(DefaultsKey.statusItemPlacementGeneration)
                && !backupKeys.contains(DefaultsKey.displaysSwitchedOff)
                && !backupKeys.contains(DefaultsKey.displaysSwitchedOffFingerprints)
                && !backupKeys.contains(DefaultsKey.screenshotSharingDeveloperEndpoint),
               "backup never carries private content, live state or machine markers")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.displaysSwitchedOff] == nil,
               "a display switched off is a repair note for this machine, not a setting")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.displaysSwitchedOffFingerprints] == nil,
               "saved display identities stay in machine recovery state, not registered preferences")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.startupDidNotFinish] == nil,
               "a start that did not finish is a note for this machine, not a setting")

        // A stored shortcut is text on disk and can arrive edited or through
        // an imported settings file, so the number is checked before it ever
        // reaches an API that takes a narrower type.
        suite.expect(GlobalShortcut(storageValue: "command:-1") == nil,
               "a negative key code never becomes a shortcut")
        suite.expect(GlobalShortcut(storageValue: "command:99999999") == nil,
               "a key code past the end of the range never becomes a shortcut")
        suite.expect(GlobalShortcut(storageValue: "command:\(Int64.min)") == nil,
               "the smallest possible number never becomes a shortcut")
        suite.expect(!GlobalShortcut(keyCode: -1, modifiers: [.command]).isValid
                && !GlobalShortcut(keyCode: 70000, modifiers: [.command]).isValid,
               "a shortcut built with a number out of range is not valid")
        suite.expect(GlobalShortcut(keyCode: -1, modifiers: [.command]).carbonKeyCode == 0,
               "a number out of range converts to nothing instead of trapping")
        suite.expect(GlobalShortcut(storageValue: "control+option+command:40") != nil,
               "an ordinary stored shortcut still reads back")
        suite.expect(!backupKeys.contains(DefaultsKey.startupDidNotFinish),
               "the backup never carries a note about a start that did not finish")
        suite.expect(backupKeys.contains(DefaultsKey.hasOnboarded)
                && backupKeys.contains(DefaultsKey.featuresOnboardingVersion)
                && backupKeys.contains(DefaultsKey.lastUpdateIntroVersion)
                && backupKeys.contains(DefaultsKey.brightnessUpdatePromptState),
               "a restored Mac does not replay onboarding or the intros already seen")
        let backupPayload = SettingsBackupSupport.payload(appVersion: "test") { key in
            key == DefaultsKey.switcherEnabled ? true : nil
        }
        suite.expect(backupPayload[SettingsBackupSupport.formatVersionKey] as? Int
                == SettingsBackupSupport.formatVersion,
               "backup envelope carries the format version")
        let roundTrip = SettingsBackupSupport.sanitizedSettings(from: backupPayload)
        suite.expect(roundTrip?[DefaultsKey.switcherEnabled] as? Bool == true,
               "a backup round-trips its settings")
        let autoQuitBackup = SettingsBackupSupport.payload(appVersion: "test") { key in
            switch key {
            case DefaultsKey.autoQuitEnabled: return true
            case DefaultsKey.autoQuitExceptions: return ["com.example.keep-running"]
            case DefaultsKey.autoQuitDockApps: return ["com.example.menu-bar"]
            default: return nil
            }
        }
        var restoredAutoQuitSettings: [String: Any]?
        if let data = try? PropertyListSerialization.data(fromPropertyList: autoQuitBackup,
                                                          format: .xml, options: 0),
           let parsed = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let payload = parsed as? [String: Any] {
            restoredAutoQuitSettings = SettingsBackupSupport.sanitizedSettings(from: payload)
        }
        suite.expect(restoredAutoQuitSettings?[DefaultsKey.autoQuitEnabled] as? Bool == true
                && restoredAutoQuitSettings?[DefaultsKey.autoQuitExceptions] as? [String]
                    == ["com.example.keep-running"]
                && restoredAutoQuitSettings?[DefaultsKey.autoQuitDockApps] as? [String]
                    == ["com.example.menu-bar"],
               "the exported plist preserves explicit menu bar opt-ins independently of keep-running exceptions")
        let oldAutoQuitBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.appVersionKey: "3.4.2",
            SettingsBackupSupport.settingsKey: [
                DefaultsKey.autoQuitEnabled: true,
                DefaultsKey.autoQuitExceptions: ["com.example.keep-running"],
            ] as [String: Any],
        ]
        let oldAutoQuitSettings = SettingsBackupSupport.sanitizedSettings(from: oldAutoQuitBackup)
        suite.expect(oldAutoQuitSettings != nil
                && oldAutoQuitSettings?[DefaultsKey.autoQuitDockApps] == nil
                && SettingsBackupSupport.keysToClear(whenImporting: oldAutoQuitSettings ?? [:])
                    .contains(DefaultsKey.autoQuitDockApps)
                && Defaults.registeredDefaults[DefaultsKey.autoQuitDockApps] as? [String] == [],
               "restoring an older backup clears prior menu bar opt-ins and falls back to an empty list")
        suite.expect(oldAutoQuitSettings?[DefaultsKey.autoQuitExceptions] as? [String]
                == ["com.example.keep-running"],
               "restoring an older backup does not reinterpret keep-running exceptions as quit opt-ins")
        let malformedDockAppLists: [Any] = ["com.example.menu-bar", [1], ["com.example.menu-bar": true]]
        for malformedDockApps in malformedDockAppLists {
            let malformed = SettingsBackupSupport.sanitizedSettings(from: [
                SettingsBackupSupport.formatVersionKey: 1,
                SettingsBackupSupport.settingsKey: [DefaultsKey.autoQuitDockApps: malformedDockApps],
            ])
            suite.expect(malformed?[DefaultsKey.autoQuitDockApps] == nil,
                   "a menu bar opt-in list with the wrong shape is dropped on import")
        }
        var logoProfileOptions = profileOptions
        logoProfileOptions.watermark = MediaImageWatermark(kind: .textAndLogo,
                                                           text: "Portable",
                                                           logoPath: "/Users/private/Brand.png")
        let logoProfilesRaw = String(data: try! JSONEncoder().encode([
            MediaImageProfile(id: "logo", name: "Logo", options: logoProfileOptions),
        ]), encoding: .utf8)!
        let portableMediaBackup = SettingsBackupSupport.payload(appVersion: "test") { key in
            switch key {
            case DefaultsKey.mediaImageWatermarkLogoPath: return "/Users/private/Brand.png"
            case DefaultsKey.mediaImageWatermarkKind: return MediaImageWatermarkKind.textAndLogo.rawValue
            case DefaultsKey.mediaImageWatermarkText: return "Portable"
            case DefaultsKey.mediaImageProfiles: return logoProfilesRaw
            default: return nil
            }
        }
        let portableMediaSettings = SettingsBackupSupport.sanitizedSettings(from: portableMediaBackup)
        let portableProfiles = (portableMediaSettings?[DefaultsKey.mediaImageProfiles] as? String)
            .flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode([MediaImageProfile].self, from: $0) }
        suite.expect(portableMediaSettings?[DefaultsKey.mediaImageWatermarkLogoPath] == nil
               && portableMediaSettings?[DefaultsKey.mediaImageWatermarkKind] as? String
                    == MediaImageWatermarkKind.text.rawValue
               && portableProfiles?.first?.options.watermark.logoPath.isEmpty == true
               && portableProfiles?.first?.options.watermark.kind == .text,
               "media backups remove local logo paths while preserving portable watermark text")
        // A mouse exception list holds bundle ids and, since issue #1009, the
        // resolved path of a program that has none. The path carries the short
        // username and names nothing on another Mac, and `valueLooksRight`
        // cannot see it: ["com.apple.Safari", "/Users/.../java"] is a perfectly
        // good [String]. Driven from allCases, so a scope that renames its key
        // or two scopes that come to share one stay covered.
        let localJavaPath = "/Users/tester/Library/Application Support/RuntimeLauncher"
            + "/java/jre-legacy/zulu-8.jre/Contents/Home/bin/java"
        let exceptionKeys = Set(MouseExceptionScope.allCases.map(\.defaultsKey))
        let windowLayoutKey = DefaultsKey.windowLayoutIgnoredApps
        for apps in [["com.apple.Safari", localJavaPath], [localJavaPath],
                     ["com.apple.Safari", "com.apple.Terminal"], []] {
            let expected = apps.filter { $0 != localJavaPath }
            let backup = SettingsBackupSupport.payload(appVersion: "test") { key in
                key == windowLayoutKey ? apps : nil
            }
            suite.expect((backup[SettingsBackupSupport.settingsKey] as? [String: Any])?[
                        windowLayoutKey] as? [String] == expected,
                   "window layout exports bundle IDs only, keeping an emptied list")
            let imported = SettingsBackupSupport.sanitizedSettings(from: [
                SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
                SettingsBackupSupport.settingsKey: [windowLayoutKey: apps],
            ])
            suite.expect(imported?[windowLayoutKey] as? [String] == expected,
                   "window layout rejects executable paths from incoming backups")
        }
        for restoredApps: [String]? in [["com.apple.Safari"], [], nil] {
            let restored = SettingsBackupSupport.restoredExceptionList(
                restored: restoredApps ?? [], carried: [localJavaPath])
            suite.expect(restored == (restoredApps ?? []) + [localJavaPath],
                   "window layout preserves local paths for populated, empty and missing backup lists")
            suite.expect(SettingsBackupSupport.restoredExceptionList(
                restored: restored, carried: [localJavaPath]) == restored,
                   "repeated window layout restores do not duplicate local paths")
        }
        suite.expect(Set(SettingsBackupSupport.thumbnailPauseListKeys)
                == [DefaultsKey.windowPreviewExcludedApps, DefaultsKey.switcherPreviewExcludedApps],
               "both thumbnail pause lists are treated as holding machine-local paths")
        for key in SettingsBackupSupport.thumbnailPauseListKeys {
            let backup = SettingsBackupSupport.payload(appVersion: "test") { requested in
                requested == key ? ["com.apple.Safari", localJavaPath] : nil
            }
            let imported = SettingsBackupSupport.sanitizedSettings(from: [
                SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
                SettingsBackupSupport.settingsKey: [key: ["com.apple.Safari", localJavaPath]],
            ])
            suite.expect((backup[SettingsBackupSupport.settingsKey] as? [String: Any])?[key] as? [String]
                    == ["com.apple.Safari"] && imported?[key] as? [String] == ["com.apple.Safari"],
                   "\(key) exports and imports bundle IDs only, never this Mac's paths")
        }
        let mixedExceptionBackup = SettingsBackupSupport.payload(appVersion: "test") { key in
            exceptionKeys.contains(key) ? ["com.apple.Safari", localJavaPath] : nil
        }
        let exportedExceptions = mixedExceptionBackup[SettingsBackupSupport.settingsKey] as? [String: Any]
        suite.expect(!exceptionKeys.isEmpty
                && exceptionKeys.allSatisfy { exportedExceptions?[$0] as? [String] == ["com.apple.Safari"] },
               "every mouse exception list exports its bundle ids and drops the machine-local paths")
        let handEditedExceptions = SettingsBackupSupport.sanitizedSettings(from: [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: Dictionary(uniqueKeysWithValues:
                exceptionKeys.map { ($0, ["com.apple.Safari", localJavaPath] as Any) }),
        ])
        suite.expect(exceptionKeys.allSatisfy {
                    handEditedExceptions?[$0] as? [String] == ["com.apple.Safari"]
               },
               "a hand-edited backup cannot restore a machine-local path into an exception list")
        // The complement, so the filter cannot be mutated into dropping the
        // whole list and stay green.
        let bundleOnlyBackup = SettingsBackupSupport.payload(appVersion: "test") { key in
            key == MouseExceptionScope.smoothScroll.defaultsKey
                ? ["com.apple.Safari", "com.apple.Terminal"] : nil
        }
        suite.expect((bundleOnlyBackup[SettingsBackupSupport.settingsKey] as? [String: Any])?[
                    MouseExceptionScope.smoothScroll.defaultsKey] as? [String]
                    == ["com.apple.Safari", "com.apple.Terminal"],
               "an exception list of only bundle ids survives a backup unchanged")
        // Filtering the export is only half the job: applying a backup clears
        // every exported key before writing the file's values, and the file no
        // longer carries the path half -- so a restore would delete those
        // entries, including on the Mac the backup came from. The two halves
        // of carrying them across are pure, so they are asserted directly.
        suite.expect(SettingsBackupSupport.pathIdentities(
                    in: ["com.apple.Safari", localJavaPath, "com.apple.Terminal"]) == [localJavaPath],
               "only the machine-local paths are carried across a settings restore")
        suite.expect(SettingsBackupSupport.restoredExceptionList(
                    restored: ["com.apple.Safari"], carried: [localJavaPath])
                    == ["com.apple.Safari", localJavaPath],
               "a restore puts the machine-local entries back beside the restored bundle ids")
        suite.expect(SettingsBackupSupport.restoredExceptionList(
                    restored: ["com.apple.Safari", localJavaPath], carried: [localJavaPath])
                    == ["com.apple.Safari", localJavaPath],
               "applying the same backup twice does not double a carried path")
        // SettingsBackup.swift is not in the test binary, and the fix is an
        // ORDER: capture before the clear, put back after the write. Either
        // one moved leaves the code present and the entries still deleted.
        // Strip comments before asserting: "X appears before Y" would otherwise
        // be satisfied by a doc comment mentioning either.
        let backupServiceLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/SettingsBackup.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        let captureAt = backupServiceLines.firstIndex {
            isCodeLine($0) && $0.contains("SettingsBackupSupport.pathIdentities(")
        }
        let clearAt = backupServiceLines.firstIndex {
            isCodeLine($0) && $0.contains("defaults.removeObject(forKey: key)")
        }
        let windowLayoutCaptureAt = backupServiceLines.firstIndex {
            isCodeLine($0) && $0.contains("let windowLayoutPaths = SettingsBackupSupport.pathIdentities(")
        }
        let windowLayoutPutBackAt = backupServiceLines.firstIndex {
            isCodeLine($0) && $0.contains("carried: windowLayoutPaths), forKey: DefaultsKey.windowLayoutIgnoredApps)")
        }
        let putBackAt = backupServiceLines.firstIndex {
            isCodeLine($0) && $0.contains("SettingsBackupSupport.restoredExceptionList(")
        }
        let writeAt = backupServiceLines.firstIndex {
            isCodeLine($0) && $0.contains("defaults.set(value, forKey: key)")
        }
        suite.expect(windowLayoutCaptureAt != nil && windowLayoutPutBackAt != nil
                && clearAt != nil && writeAt != nil
                && windowLayoutCaptureAt! < clearAt! && writeAt! < windowLayoutPutBackAt!,
               "window layout paths are captured before clearing and restored after backup values")
        suite.expect([captureAt, clearAt, putBackAt, writeAt].allSatisfy { $0 != nil }
                && captureAt! < clearAt! && writeAt! < putBackAt!,
               "a settings restore reads the machine-local entries before clearing "
                   + "and writes them back after the file's values")
        let thumbnailCaptureAt = backupServiceLines.firstIndex {
            isCodeLine($0) && $0.contains("SettingsBackupSupport.thumbnailPauseListKeys")
        }
        suite.expect(thumbnailCaptureAt != nil && clearAt != nil && thumbnailCaptureAt! < clearAt!,
               "the thumbnail pause lists' machine-local entries are read before a restore clears them")
        suite.expect(SettingsBackupSupport.sharedSwitcherPauseList(in: [
                    DefaultsKey.windowPreviewExcludedApps: ["com.apple.Safari"]]) == ["com.apple.Safari"]
                && SettingsBackupSupport.sharedSwitcherPauseList(in: [
                    DefaultsKey.windowPreviewExcludedApps: ["com.apple.Safari"],
                    DefaultsKey.switcherPreviewExcludedApps: [String]()]) == nil,
               "a backup from before the switcher kept its own paused apps gives it Dock Preview's list")
        let sharedPauseAt = backupServiceLines.firstIndex {
            isCodeLine($0) && $0.contains("SettingsBackupSupport.sharedSwitcherPauseList(")
        }
        suite.expect([sharedPauseAt, writeAt, putBackAt].allSatisfy { $0 != nil }
                && writeAt! < sharedPauseAt! && sharedPauseAt! < putBackAt!,
               "a restore copies an old backup's shared paused apps before this Mac's paths go back")
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: [SettingsBackupSupport.settingsKey: [String: Any]()]) == nil,
               "a file without the version envelope is rejected")
        let tampered: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.settingsKey: ["evilKey": "x", DefaultsKey.autoQuitEnabled: true,
                                                DefaultsKey.micMuteMixerHandoffUID: "another-microphone",
                                                DefaultsKey.micMuteReleasedUIDs: ["another-microphone"],
                                                DefaultsKey.keepAwakeSessionEnd: ["end": 0.0, "minutes": 0]] as [String: Any],
        ]
        let filteredImport = SettingsBackupSupport.sanitizedSettings(from: tampered)
        suite.expect(filteredImport?["evilKey"] == nil
                && filteredImport?[DefaultsKey.micMuteMixerHandoffUID] == nil
                && filteredImport?[DefaultsKey.micMuteReleasedUIDs] == nil
                && filteredImport?[DefaultsKey.keepAwakeSessionEnd] == nil
                && filteredImport?[DefaultsKey.autoQuitEnabled] as? Bool == true,
               "unknown keys, microphone recovery state and live Keep Awake sessions are dropped on import")
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: [
            SettingsBackupSupport.formatVersionKey: 99,
            SettingsBackupSupport.settingsKey: [String: Any](),
        ]) == nil, "a future format version is rejected")
        suite.expect(SettingsBackupSupport.formatVersion(from: [SettingsBackupSupport.formatVersionKey: 1]) == 1
                && SettingsBackupSupport.formatVersion(from: [SettingsBackupSupport.formatVersionKey: NSNumber(value: 1)]) == 1
                && SettingsBackupSupport.formatVersion(from: [SettingsBackupSupport.formatVersionKey: "1"]) == 1
                && SettingsBackupSupport.formatVersion(from: [SettingsBackupSupport.formatVersionKey: " 1 \n"]) == 1
                && SettingsBackupSupport.formatVersion(from: [SettingsBackupSupport.formatVersionKey: "invalid"]) == nil,
               "backup format version accepts integer, NSNumber and string representations")
        let stringVersionBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: "1",
            SettingsBackupSupport.settingsKey: [
                DefaultsKey.smoothScrollStep: 60,
            ] as [String: Any],
        ]
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: stringVersionBackup)?[DefaultsKey.smoothScrollStep] as? Int == 60,
               "a backup with a string-encoded format version restores correctly")

        // MARK: Settings file (issue #497)
        SettingsFileTests.run(suite)
        let configHome = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
        let configPath: ([String: String], Bool) -> String = {
            SettingsBackupSupport.configFileURL(environment: $0, home: configHome, isDeveloperBuild: $1).path
        }
        suite.expect(configPath([:], false) == "/Users/someone/.config/vorssaint/settings.plist",
               "without XDG_CONFIG_HOME the settings file lives in ~/.config")
        suite.expect(configPath(["XDG_CONFIG_HOME": "/Users/someone/dotfiles"], false)
                == "/Users/someone/dotfiles/vorssaint/settings.plist",
               "an absolute XDG_CONFIG_HOME holds the settings file")
        suite.expect(configPath(["XDG_CONFIG_HOME": ""], false) == configPath([:], false)
                && configPath(["XDG_CONFIG_HOME": "dotfiles"], false) == configPath([:], false),
               "an empty or relative XDG_CONFIG_HOME is ignored, as the XDG spec asks")
        suite.expect(configPath([:], true) == "/Users/someone/.config/vorssaint-dev/settings.plist",
               "the Developer build never reads the official app's settings file")
        let binary = "/Applications/Vorssaint.app/Contents/MacOS/Vorssaint"
        suite.expect(SettingsBackupSupport.appliesConfigFile(arguments: [binary])
                && SettingsBackupSupport.appliesConfigFile(arguments: [binary, "-NSDocumentRevisionsDebugMode", "YES"]),
               "a plain launch applies the settings file")
        suite.expect(["--uninstall", "--selftest", "--mouse-acceleration-cleanup",
                      SuperKeyMappingGuard.cleanupArgument, SettingsBackupSupport.importFlag].allSatisfy {
                    !SettingsBackupSupport.appliesConfigFile(arguments: [binary, $0])
                }, "cleanup, diagnostic and backup modes never apply the settings file")
        let localLogo: [String: Any] = [
            DefaultsKey.mediaImageWatermarkKind: MediaImageWatermarkKind.logo.rawValue,
        ]
        suite.expect(SettingsBackupSupport.keepingLocalMediaLogos(
                    [DefaultsKey.mediaImageWatermarkKind: MediaImageWatermarkKind.off.rawValue],
                    local: localLogo)[DefaultsKey.mediaImageWatermarkKind] as? String
                == MediaImageWatermarkKind.logo.rawValue,
               "a file exported on this Mac keeps its local logo watermark")
        suite.expect(SettingsBackupSupport.keepingLocalMediaLogos(
                    [DefaultsKey.mediaImageWatermarkKind: MediaImageWatermarkKind.text.rawValue],
                    local: localLogo)[DefaultsKey.mediaImageWatermarkKind] as? String
                == MediaImageWatermarkKind.text.rawValue,
               "a watermark the file chose itself still wins over the local logo")
        // A backup file can be edited by hand, and a value of the wrong shape
        // would reach code that trusts its own settings.
        let wrongShapes: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.settingsKey: [
                DefaultsKey.smoothScrollEnabled: "yes please",
                DefaultsKey.monitorInterval: "soon",
                DefaultsKey.smoothScrollStep: 60,
                DefaultsKey.switcherAppRules: "not a rule dictionary",
            ] as [String: Any],
        ]
        let shapeChecked = SettingsBackupSupport.sanitizedSettings(from: wrongShapes)
        suite.expect(shapeChecked?[DefaultsKey.smoothScrollEnabled] == nil,
               "text where a switch belongs is dropped on import")
        suite.expect(shapeChecked?[DefaultsKey.monitorInterval] == nil,
               "text where a number belongs is dropped on import")
        suite.expect(shapeChecked?[DefaultsKey.switcherAppRules] == nil,
               "text where a per-app rule dictionary belongs is dropped on import")
        suite.expect(shapeChecked?[DefaultsKey.smoothScrollStep] as? Int == 60,
               "a value of the right shape still restores")
        let bridgedInput: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.settingsKey: [
                DefaultsKey.switcherEnabled: 1,
                DefaultsKey.monitorInterval: true,
                DefaultsKey.dockPreviewBackgroundOpacity: true,
                DefaultsKey.smoothScrollStep: 60,
                DefaultsKey.scratchpadBackgroundOpacity: 0.5,
                DefaultsKey.smoothScrollExceptions: [1],
                DefaultsKey.autoQuitExceptions: ["com.example.editor"],
                DefaultsKey.switcherAppRules: ["com.example.editor": 1],
                DefaultsKey.mouseButtonShortcuts: ["4": "command:0"],
            ] as [String: Any],
        ]
        var bridgedSettings: [String: Any]?
        if let data = try? PropertyListSerialization.data(fromPropertyList: bridgedInput,
                                                          format: .binary,
                                                          options: 0),
           let parsed = try? PropertyListSerialization.propertyList(from: data,
                                                                     options: [],
                                                                     format: nil),
           let payload = parsed as? [String: Any] {
            bridgedSettings = SettingsBackupSupport.sanitizedSettings(from: payload)
        }
        suite.expect(bridgedSettings?[DefaultsKey.switcherEnabled] == nil
                && bridgedSettings?[DefaultsKey.monitorInterval] == nil
                && bridgedSettings?[DefaultsKey.dockPreviewBackgroundOpacity] == nil,
               "property-list numbers and booleans do not cross scalar setting types")
        suite.expect(bridgedSettings?[DefaultsKey.smoothScrollExceptions] == nil
                && bridgedSettings?[DefaultsKey.switcherAppRules] == nil,
               "wrong collection element types are dropped on import")
        suite.expect(bridgedSettings?[DefaultsKey.smoothScrollStep] as? Int == 60
                && bridgedSettings?[DefaultsKey.scratchpadBackgroundOpacity] as? Double == 0.5
                && bridgedSettings?[DefaultsKey.autoQuitExceptions] as? [String]
                    == ["com.example.editor"]
                && bridgedSettings?[DefaultsKey.mouseButtonShortcuts] as? [String: String]
                    == ["4": "command:0"],
               "property-list values of the declared scalar and collection types still restore")
        let switcherRulesBackup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.settingsKey: [
                DefaultsKey.switcherAppRules: [
                    "com.example.editor": SwitcherAppRule.windowsOnly.rawValue,
                ] as [String: Any],
            ] as [String: Any],
        ]
        let restoredSwitcherRules = SettingsBackupSupport.sanitizedSettings(from: switcherRulesBackup)?[
            DefaultsKey.switcherAppRules
        ] as? [String: Any]
        suite.expect(restoredSwitcherRules?["com.example.editor"] as? String
                == SwitcherAppRule.windowsOnly.rawValue,
               "per-app Switcher rules keep their bundle identity and behavior through backup import")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.preciseVolumeRollerEnabled] as? Bool == false,
               "precise volume roller is opt-in")

    }
}
