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

enum PreferencesFeatureTests {
    static func run(_ suite: TestSuite) {
        // MARK: Registered defaults

        let registeredDefaults = Defaults.registeredDefaults
        suite.expect(registeredDefaults[DefaultsKey.monitorMemoryMetric] as? String == "used",
               "monitor memory metric defaults to memory used")
        suite.expect(Defaults.sanitizedMonitorMemoryMetric("app") == "app",
               "app is an allowed memory metric")
        suite.expect(Defaults.sanitizedMonitorMemoryMetric("bogus") == "used",
               "unknown memory metric values fall back to used")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.monitorMemoryMetric),
               "monitor memory metric is included in settings backups")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.recorderSaveFolder),
               "a chosen recording save folder is authority on one Mac and must not travel in a settings backup")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.screenshotSaveFolder),
               "a chosen screenshot save folder is authority on one Mac and must not travel in a settings backup")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.musicBlockReplacementPath),
               "a chosen replacement app bundle path is authority on one Mac and must not travel in a settings backup")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.screenshotSaveSubfolder),
               "a screenshot subfolder name is a pattern rather than a path, so it still follows settings backups")
        let ocrConfirmationKey = DefaultsKey.screenOCRShowCopyConfirmation
        suite.expect(registeredDefaults[ocrConfirmationKey] as? Bool == true,
               "screen text copies show a confirmation by default")
        let ocrBackup = SettingsBackupSupport.payload(appVersion: "test") { $0 == ocrConfirmationKey ? false : nil }
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: ocrBackup)?[ocrConfirmationKey] as? Bool == false,
               "settings backups preserve a disabled screen text copy confirmation")
        let invalidOCRBackup = SettingsBackupSupport.payload(appVersion: "test") { $0 == ocrConfirmationKey ? "false" : nil }
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: invalidOCRBackup)?[ocrConfirmationKey] == nil,
               "a malformed confirmation preference cannot disable the default")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarFileScopes)
            && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.whatsAppOrganizerDestinationPath)
            && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchDownloadsFolderBookmark)
            && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.wallpaperOwnBookmarks)
            && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.mediaImageWatermarkLogoPath),
               "every chosen folder already excluded from backups stays excluded")
        suite.expect(!SettingsBackupSupport.keysToClear(whenImporting: [:]).contains(DefaultsKey.recorderSaveFolder)
            && !SettingsBackupSupport.keysToClear(whenImporting: [:]).contains(DefaultsKey.screenshotSaveFolder)
            && !SettingsBackupSupport.keysToClear(whenImporting: [:]).contains(DefaultsKey.musicBlockReplacementPath),
               "importing a backup never clears the Mac's own chosen save folders, because the clear set follows the export set")
        suite.expect(registeredDefaults[DefaultsKey.appearance] as? String == AppAppearance.system.rawValue,
               "the app follows the system appearance until the user picks a side")
        suite.expect(registeredDefaults[DefaultsKey.liquidGlassEnabled] as? Bool == false,
               "liquid glass in other windows is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.notchLiquidGlassEnabled] as? Bool == false,
               "liquid glass in Dynamic Island is opt-in")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.liquidGlassEnabled),
               "liquid glass in other windows follows settings backups")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchLiquidGlassEnabled),
               "liquid glass in Dynamic Island follows settings backups")
        suite.expect(SettingsBackupSupport.keysToClear(whenImporting: [
            DefaultsKey.notchEnabled: true
        ]).contains(DefaultsKey.notchLiquidGlassEnabled)
            && !SettingsBackupSupport.keysToClear(whenImporting: [:])
                .contains(DefaultsKey.notchLiquidGlassEnabled),
               "old backups with island settings can migrate their glass choice, while older backups keep the local choice")
        let glassDomain = "vorss.tests.glass-migration.\(UUID().uuidString)"
        let glassDefaults = UserDefaults(suiteName: glassDomain)!
        defer { glassDefaults.removePersistentDomain(forName: glassDomain) }
        Defaults.migrateLiquidGlassIsland(in: glassDefaults, domainName: glassDomain)
        suite.expect(glassDefaults.persistentDomain(forName: glassDomain)?[
            DefaultsKey.notchLiquidGlassEnabled] as? Bool == false,
               "a new installation saves the island glass choice as off")
        glassDefaults.set(true, forKey: DefaultsKey.liquidGlassEnabled)
        Defaults.migrateLiquidGlassIsland(in: glassDefaults, domainName: glassDomain)
        suite.expect(!glassDefaults.bool(forKey: DefaultsKey.notchLiquidGlassEnabled),
               "turning on glass for other windows after the first launch leaves the island off")
        glassDefaults.removeObject(forKey: DefaultsKey.notchLiquidGlassEnabled)
        Defaults.migrateLiquidGlassIsland(in: glassDefaults, domainName: glassDomain)
        suite.expect(glassDefaults.bool(forKey: DefaultsKey.notchLiquidGlassEnabled),
               "an existing glass preference is copied to Dynamic Island")
        glassDefaults.set(false, forKey: DefaultsKey.liquidGlassEnabled)
        Defaults.migrateLiquidGlassIsland(in: glassDefaults, domainName: glassDomain)
        suite.expect(glassDefaults.bool(forKey: DefaultsKey.notchLiquidGlassEnabled),
               "changing other windows does not change an already migrated island")
        glassDefaults.set(false, forKey: DefaultsKey.notchLiquidGlassEnabled)
        glassDefaults.set(true, forKey: DefaultsKey.liquidGlassEnabled)
        Defaults.migrateLiquidGlassIsland(in: glassDefaults, domainName: glassDomain)
        suite.expect(!glassDefaults.bool(forKey: DefaultsKey.notchLiquidGlassEnabled),
               "an explicit island choice survives later launches")
        let companionDomain = "vorss.tests.companion-beta.\(UUID().uuidString)"
        let companionDefaults = UserDefaults(suiteName: companionDomain)!
        defer { companionDefaults.removePersistentDomain(forName: companionDomain) }
        // Setup writes every feature's availability, the companion's as off.
        companionDefaults.set(true, forKey: AppFeature.commandBar.availabilityKey)
        companionDefaults.set(false, forKey: AppFeature.notchMascot.availabilityKey)
        companionDefaults.set(false, forKey: AppFeature.notch.availabilityKey)
        Defaults.installCompanionForBetaCommandBar(in: companionDefaults, isBeta: true)
        let waitsForSetup = !companionDefaults.bool(forKey: AppFeature.notchMascot.availabilityKey)
        companionDefaults.set(true, forKey: DefaultsKey.hasOnboarded)
        Defaults.installCompanionForBetaCommandBar(in: companionDefaults, isBeta: false)
        let stableUntouched = !companionDefaults.bool(forKey: AppFeature.notchMascot.availabilityKey)
        Defaults.installCompanionForBetaCommandBar(in: companionDefaults, isBeta: true)
        let noIsland = !companionDefaults.bool(forKey: AppFeature.notchMascot.availabilityKey)
            && !companionDefaults.bool(forKey: DefaultsKey.notchMascotBetaInstalled)
        companionDefaults.set(true, forKey: AppFeature.notch.availabilityKey)
        Defaults.installCompanionForBetaCommandBar(in: companionDefaults, isBeta: true)
        let installed = companionDefaults.bool(forKey: AppFeature.notchMascot.availabilityKey)
            && companionDefaults.bool(forKey: DefaultsKey.notchMascotEnabled)
        companionDefaults.set(false, forKey: AppFeature.notchMascot.availabilityKey)
        Defaults.installCompanionForBetaCommandBar(in: companionDefaults, isBeta: true)
        let keptOut = !companionDefaults.bool(forKey: AppFeature.notchMascot.availabilityKey)
        companionDefaults.removeObject(forKey: DefaultsKey.notchMascotBetaInstalled)
        companionDefaults.set(false, forKey: AppFeature.commandBar.availabilityKey)
        let noCommandBar = !Defaults.installsCompanionForBeta(in: companionDefaults, isBeta: true)
        suite.expect(waitsForSetup && stableUntouched && noIsland && installed && keptOut && noCommandBar,
                     "a beta installs the companion once for Command Bar users with the island after setup, even over setup's off, and leaves it out once uninstalled")
        suite.expect(AppAppearance.sanitized(nil) == .system
                && AppAppearance.sanitized("nonsense") == .system,
               "an unknown stored appearance falls back to the system one")
        suite.expect(AppAppearance.sanitized("dark") == .dark && AppAppearance.sanitized("light") == .light,
               "stored appearance values survive a relaunch")
        suite.expect(AppAppearance.allCases.map(\.rawValue) == ["system", "light", "dark"],
               "appearance raw values are persisted keys and their order is the picker order")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeAutoStart] as? Bool == false,
               "Keep Awake launch restore is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeRightClickToggle] as? Bool == false,
               "right-click Keep Awake toggle is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeAllowDisplaySleep] as? Bool == false,
               "Keep Awake keeps the display on by default")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.keepAwakeRightClickToggle),
               "right-click Keep Awake preference follows settings backups")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.keepAwakeAllowDisplaySleep),
               "display sleep preference follows settings backups")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeExternalDisplay] as? Bool == false,
               "external-display Keep Awake is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeConnectedToPower] as? Bool == false,
               "power-connected Keep Awake is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakePowerDisconnectDelay] as? Int == 0,
               "power-connected Keep Awake ends without delay by default")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.keepAwakePowerDisconnectDelay),
               "the power disconnect delay follows settings backups")
        suite.expect(Defaults.sanitizedKeepAwakePowerDisconnectDelay(15) == 15
                && Defaults.sanitizedKeepAwakePowerDisconnectDelay(60) == 60
                && Defaults.sanitizedKeepAwakePowerDisconnectDelay(-5) == 0
                && Defaults.sanitizedKeepAwakePowerDisconnectDelay(7) == 0
                && Defaults.sanitizedKeepAwakePowerDisconnectDelay(65) == 0,
               "the power disconnect delay accepts only the offered five-second steps")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeRunningApps] as? Bool == false,
               "running-apps Keep Awake is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeRunningAppBundleIDs] as? [String] == [],
               "running-apps Keep Awake starts with an empty app list")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeAutomationRequireAll] as? Bool == false,
               "matching every selected automation condition is opt-in")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.keepAwakeAutomationRequireAll),
               "the automation match mode follows settings backups")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.keepAwakeRunningApps),
               "running-apps Keep Awake preference follows settings backups")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.keepAwakeRunningAppBundleIDs),
               "running-apps Keep Awake app list follows settings backups")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakePauseWhenLocked] as? Bool == false,
               "pausing Keep Awake on screen lock is opt-in")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.keepAwakePauseWhenLocked),
               "the Keep Awake screen-lock preference follows settings backups")
        suite.expect(registeredDefaults[DefaultsKey.hotkeyEnabled] as? Bool == true,
               "global hotkey is on for clean installs")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeShortcut] as? String == "control+option+command:40",
               "keep awake shortcut defaults to Ctrl+Opt+Cmd+K")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeIconTint] as? String == KeepAwakeIconTint.orange.rawValue,
               "keep-awake active icon tint defaults to orange")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeActiveIcon] as? String == KeepAwakeActiveIcon.vorssaint.rawValue,
               "keep-awake active icon defaults to the Vorssaint glyph")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeMouseJiggleEnabled] as? Bool == false,
               "Keep Awake mouse movement is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.keepAwakeMouseJiggleInterval] as? Int == 5,
               "Keep Awake mouse movement defaults to five minutes")
        suite.expect(Defaults.sanitizedKeepAwakeMouseJiggleInterval(10) == 10,
               "valid Keep Awake mouse movement interval is preserved")
        suite.expect(Defaults.sanitizedKeepAwakeMouseJiggleInterval(3) == 5,
               "invalid Keep Awake mouse movement interval falls back to five minutes")
        suite.expect(Defaults.sanitizedKeepAwakeIconTint("pink") == .pink,
               "valid keep-awake active icon tint is preserved")
        suite.expect(Defaults.sanitizedKeepAwakeIconTint("bad") == .orange,
               "invalid keep-awake active icon tint falls back to orange")
        suite.expect(Defaults.sanitizedKeepAwakeActiveIcon("coffee") == .coffee,
               "valid keep-awake active icon is preserved")
        suite.expect(Defaults.sanitizedKeepAwakeActiveIcon("bad") == .vorssaint,
               "invalid keep-awake active icon falls back to the Vorssaint glyph")
        suite.expect(KeepAwakeActiveIcon.eye.systemSymbolName == "eye.fill",
               "keep-awake eye option maps to its menu bar symbol")
        suite.expect(registeredDefaults[DefaultsKey.menuBarIconSymbol] as? String == "",
               "the menu bar shows the Vorssaint glyph until a symbol is chosen")
        suite.expect(Defaults.sanitizedMenuBarIconSymbol("  bolt.fill\n") == "bolt.fill"
                     && Defaults.sanitizedMenuBarIconSymbol(" ") == ""
                     && Defaults.sanitizedMenuBarIconSymbol(nil) == "",
               "a typed menu bar symbol name loses its surrounding spaces, and blank keeps the glyph")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.menuBarIconSymbol),
               "the chosen menu bar symbol follows settings backups")
        let symbolExists: (String) -> Bool = { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil }
        suite.expect(Defaults.menuBarIconSymbolToSave(typed: " bolt.fill ", opening: "", exists: symbolExists) == "bolt.fill"
                     && Defaults.menuBarIconSymbolToSave(typed: "bolt.fil", opening: "star.fill", exists: symbolExists) == "star.fill"
                     && Defaults.menuBarIconSymbolToSave(typed: "  ", opening: "star.fill", exists: symbolExists) == "",
               "a typed menu bar symbol applies when this Mac has it, blank brings back the glyph, anything else keeps the opening icon")
        let gallery = Defaults.menuBarIconGallery
        suite.expect(gallery.count >= 30 && Set(gallery).count == gallery.count
                     && gallery.allSatisfy { !$0.isEmpty && Defaults.sanitizedMenuBarIconSymbol($0) == $0 },
               "the menu bar icon gallery offers many distinct symbol names")
        suite.expect(gallery.allSatisfy(symbolExists),
               "every symbol in the menu bar icon gallery exists on this Mac")
        suite.expect(KeepAwakeActiveIcon.allCases.compactMap(\.systemSymbolName).allSatisfy { !gallery.contains($0) },
               "the menu bar icon gallery leaves out Keep Awake's symbols, so an active session still stands out")
        suite.expect(!KeepAwakeAutomationSupport.hasExternalDisplay(builtInFlags: []),
               "no online display does not count as an external display")
        suite.expect(!KeepAwakeAutomationSupport.hasExternalDisplay(builtInFlags: [true]),
               "the built-in screen does not count as an external display")
        suite.expect(KeepAwakeAutomationSupport.hasExternalDisplay(builtInFlags: [true, false]),
               "an online non-built-in screen counts as an external display")
        suite.expect(!KeepAwakeAutomationSupport.selectedAppsAreRunning(
            selectedBundleIDs: [],
            runningBundleIDs: ["com.example.app"]
        ), "an empty selected-app list never matches a running app")
        suite.expect(!KeepAwakeAutomationSupport.selectedAppsAreRunning(
            selectedBundleIDs: ["com.example.app"],
            runningBundleIDs: ["com.other.app"]
        ), "a selected app that is not running does not match")
        suite.expect(KeepAwakeAutomationSupport.selectedAppsAreRunning(
            selectedBundleIDs: ["com.example.app", "com.other.app"],
            runningBundleIDs: ["com.helper", "com.example.app"]
        ), "any selected app that is running matches, focused or not")
        let armed = Date(timeIntervalSinceReferenceDate: 0)
        let pastGrace = armed.addingTimeInterval(KeepAwakeAutomationSupport.agentsQuietGrace)
        suite.expect(KeepAwakeAutomationSupport.agentWait(quietSince: armed, loaded: true, working: false,
                                                          now: pastGrace).finished,
               "an agents session ends once nothing has worked for the grace")
        suite.expect(!KeepAwakeAutomationSupport.agentWait(quietSince: armed, loaded: true, working: false,
                                                           now: pastGrace.addingTimeInterval(-1)).finished,
               "an agents session waits out the whole grace")
        let busy = KeepAwakeAutomationSupport.agentWait(quietSince: armed, loaded: true, working: true, now: pastGrace)
        suite.expect(!busy.finished && busy.quietSince == pastGrace,
               "a working agent restarts the grace")
        suite.expect(!KeepAwakeAutomationSupport.agentWait(quietSince: armed, loaded: false, working: false,
                                                           now: pastGrace).finished,
               "readings that never loaded never end an agents session or shut the Mac down")
        suite.expect(KeepAwakeAutomationSupport.agentsWorking(live: ["a"], quiet: [], following: nil)
                     && !KeepAwakeAutomationSupport.agentsWorking(live: [], quiet: [], following: nil),
               "an agents session that follows no task waits on any agent")
        suite.expect(!KeepAwakeAutomationSupport.agentsWorking(live: ["b"], quiet: [], following: "a")
                     && KeepAwakeAutomationSupport.agentsWorking(live: ["b", "a"], quiet: [], following: "a"),
               "an agents session that follows a task waits on that task alone")
        suite.expect(KeepAwakeAutomationSupport.agentsWorking(live: [], quiet: ["a"], following: nil)
                     && KeepAwakeAutomationSupport.agentsWorking(live: [], quiet: ["a"], following: "a")
                     && !KeepAwakeAutomationSupport.agentsWorking(live: [], quiet: ["b"], following: "a"),
               "a turn the island dropped after a silent stretch still counts as working, for any agent and a followed task")
        suite.expect(!KeepAwakeAutomationSupport.agentsMonitored([.codex], following: .claude)
                     && KeepAwakeAutomationSupport.agentsMonitored([.claude], following: .claude)
                     && !KeepAwakeAutomationSupport.agentsMonitored([], following: nil)
                     && KeepAwakeAutomationSupport.agentsMonitored([.codex], following: nil),
               "a followed provider that is no longer read, or no provider at all, never ends the session")
        let unread = KeepAwakeAutomationSupport.agentWait(
            quietSince: armed, loaded: KeepAwakeAutomationSupport.agentsMonitored([.codex], following: .claude),
            working: false, now: pastGrace)
        suite.expect(!unread.finished, "an agents session never shuts down for a provider that is no longer read")
        let seenAll = KeepAwakeAutomationSupport.agentsSeen(["a"], live: ["b"], quiet: ["c"], following: nil)
        suite.expect(seenAll == ["a", "b", "c"]
                     && KeepAwakeAutomationSupport.agentsSeen([], live: ["b"], quiet: [], following: "a") == ["a"],
               "an agents session remembers every turn it saw at work, or only the followed task")
        suite.expect(KeepAwakeAutomationSupport.agentsUnproven(seen: seenAll, unproven: ["c": armed, "z": armed]) == ["c": armed],
               "a turn that ran out its wait unended counts only if the session saw it at work")
        let day = armed.addingTimeInterval(KeepAwakeAutomationSupport.unprovenWait)
        let expired = KeepAwakeAutomationSupport.agentsAwaited(["a": armed], now: day.addingTimeInterval(-1))
        suite.expect(KeepAwakeAutomationSupport.agentsWorking(live: [], quiet: expired, following: "a"),
               "a followed command silent past the store's wait still keeps the session waiting")
        suite.expect(KeepAwakeAutomationSupport.agentsAwaited(["a": armed], now: day).isEmpty
                     && !KeepAwakeAutomationSupport.agentsUnproven(seen: ["a"], unproven: ["a": armed]).isEmpty,
               "after a day it no longer keeps the Mac awake, and still never counts as finished")
        let combinedKeepAwakeConditions = KeepAwakeAutomationSupport.matchingConditions(
            externalDisplayEnabled: true,
            externalDisplayConnected: true,
            powerEnabled: true,
            connectedToPower: true,
            runningAppsEnabled: true,
            selectedAppsRunning: true
        )
        suite.expect(combinedKeepAwakeConditions == [.externalDisplay, .power, .runningApps],
               "enabled Keep Awake conditions combine with OR behavior")
        suite.expect(KeepAwakeAutomationSupport.matchingConditions(
            externalDisplayEnabled: false,
            externalDisplayConnected: false,
            powerEnabled: false,
            connectedToPower: false,
            runningAppsEnabled: true,
            selectedAppsRunning: true
        ) == [.runningApps], "a running selected app matches the running-apps condition")
        suite.expect(KeepAwakeAutomationSupport.matchingConditions(
            externalDisplayEnabled: false,
            externalDisplayConnected: false,
            powerEnabled: false,
            connectedToPower: false,
            runningAppsEnabled: true,
            selectedAppsRunning: false
        ).isEmpty, "running-apps stays off when none of the selected apps are open")
        suite.expect(KeepAwakeAutomationSupport.action(
            featureAvailable: true,
            matchingConditions: [.externalDisplay],
            sessionActive: false,
            automaticSessionActive: false
        ) == .activate, "an external display starts the automatic session")
        suite.expect(KeepAwakeAutomationSupport.action(
            featureAvailable: true,
            matchingConditions: [],
            sessionActive: true,
            automaticSessionActive: true
        ) == .deactivate, "clearing every matching condition ends the automatic session")
        suite.expect(KeepAwakeAutomationSupport.action(
            featureAvailable: true,
            matchingConditions: [],
            sessionActive: true,
            automaticSessionActive: false
        ) == .none, "clearing automatic conditions does not end a manual session")
        let bothDockConditions = KeepAwakeAutomationSupport.enabledConditions(
            externalDisplayEnabled: true, powerEnabled: true, runningAppsEnabled: false)
        suite.expect(bothDockConditions == [.externalDisplay, .power],
               "enabled conditions are collected whether or not they hold")
        suite.expect(KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: [.externalDisplay], enabled: bothDockConditions, requireAll: false
        ), "Any keeps today's behavior: one matching condition is enough")
        suite.expect(!KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: [.externalDisplay], enabled: bothDockConditions, requireAll: true
        ), "All refuses a session while one enabled condition is unmet")
        suite.expect(KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: bothDockConditions, enabled: bothDockConditions, requireAll: true
        ), "All starts a session once every enabled condition is met")
        suite.expect(!KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: [], enabled: [], requireAll: true
        ), "All never treats an empty selection as satisfied")
        let powerPlusUnnamedApps = KeepAwakeAutomationSupport.enabledConditions(
            externalDisplayEnabled: false, powerEnabled: true,
            runningAppsEnabled: true, hasSelectedApps: false)
        suite.expect(powerPlusUnnamedApps == [.power],
               "an app condition with no app named is not a condition All has to satisfy")
        suite.expect(KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: [.power], enabled: powerPlusUnnamedApps, requireAll: true
        ), "All stays usable while the app list is still empty")
        suite.expect(KeepAwakeAutomationSupport.action(
            featureAvailable: true,
            matchingConditions: [.externalDisplay],
            enabledConditions: bothDockConditions,
            requireAll: true,
            sessionActive: false,
            automaticSessionActive: false
        ) == .none, "a monitor on battery does not start an All session")
        suite.expect(KeepAwakeAutomationSupport.action(
            featureAvailable: true,
            matchingConditions: [.runningApps],
            enabledConditions: KeepAwakeAutomationSupport.enabledConditions(
                externalDisplayEnabled: false, powerEnabled: true, runningAppsEnabled: true),
            requireAll: true,
            sessionActive: true,
            automaticSessionActive: true
        ) == .deactivate, "unplugging power ends an All session the running app alone would hold open")
        suite.expect(KeepAwakeAutomationSupport.action(
            featureAvailable: true,
            matchingConditions: [.runningApps],
            enabledConditions: KeepAwakeAutomationSupport.enabledConditions(
                externalDisplayEnabled: false, powerEnabled: true, runningAppsEnabled: true),
            requireAll: false,
            sessionActive: true,
            automaticSessionActive: true
        ) == .none, "the same unplug leaves an Any session running, which is why All exists")
        let automationEditor = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/KeepAwakeAutomationView.swift",
            encoding: .utf8)) ?? ""
        suite.expect(automationEditor.contains(".pickerStyle(.segmented)")
                && automationEditor.contains(".controlSize(compact ? .small : .regular)"),
               "the match mode picker follows the compact layout of the panel card")
        let matchModeWidth = 308.0 - 20 - 19 - 22
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.keepAwakeAutomation(language)
            suite.expect(strings.activeStatus(for: [], waitingForPower: true) == strings.waitingForPower
                   && strings.activeStatus(for: [.externalDisplay], waitingForPower: true) == strings.waitingForPower
                   && strings.activeStatus(for: [.externalDisplay], waitingForPower: false) == strings.externalDisplayActive
                   && strings.activeStatus(for: [], waitingForPower: false) == strings.automationActive,
                   "\(language.rawValue): only a session waiting for power shows the waiting message")
            if language != .enUS {
                suite.expect(strings.powerDisconnectDelay != KeepAwakeAutomationStrings.enUS.powerDisconnectDelay
                       && strings.waitingForPower != KeepAwakeAutomationStrings.enUS.waitingForPower,
                       "\(language.rawValue): the power disconnect delay and waiting message are translated")
            }
            let control = NSSegmentedControl(labels: [strings.matchAny, strings.matchAll],
                                             trackingMode: .selectOne, target: nil, action: nil)
            control.controlSize = .small
            control.font = NSFont.systemFont(ofSize: 10, weight: .medium)
            control.sizeToFit()
            let width = Double(control.fittingSize.width)
            suite.expect(width > 0 && width <= matchModeWidth,
                   "\(language.rawValue): the match mode labels fit the panel card "
                   + "(\(Int(width))pt of \(Int(matchModeWidth))pt)")
        }
        suite.expect(!KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: [.externalDisplay], enabled: bothDockConditions, requireAll: true
        ), "a timer running out on battery hands nothing over to an All automation")
        suite.expect(KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: [.externalDisplay], enabled: bothDockConditions, requireAll: false
        ), "the same timer still hands over under Any")
        suite.expect(KeepAwakeAutomationSupport.isScreenLocked(
            sessionDictionary: ["CGSSessionScreenIsLocked": true]
        ), "the Keep Awake lock guard reads a locked session")
        suite.expect(!KeepAwakeAutomationSupport.isScreenLocked(
            sessionDictionary: ["CGSSessionScreenIsLocked": false]
        ), "the Keep Awake lock guard reads an unlocked session")
        suite.expect(KeepAwakeAutomationSupport.isScreenLocked(
            sessionDictionary: ["CGSSessionScreenIsLocked": NSNumber(value: true)]
        ), "the Keep Awake lock guard accepts the session dictionary's numeric bridge")
        suite.expect(!KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: nil),
               "an unreadable lock state does not strand Keep Awake in a pause")
        let cal = Calendar.current
        let now10 = cal.date(from: DateComponents(
            year: 2026, month: 1, day: 15, hour: 10, minute: 0))!
        let pick14 = cal.date(from: DateComponents(
            year: 2026, month: 1, day: 15, hour: 14, minute: 30))!
        let resolved1 = KeepAwakeAutomationSupport.resolvedUntilDate(picked: pick14, now: now10)
        suite.expect(cal.component(.hour, from: resolved1) == 14
                && cal.component(.day, from: resolved1) == 15,
               "resolvedUntilDate keeps a time still ahead today on today")
        let now22 = cal.date(from: DateComponents(
            year: 2026, month: 1, day: 15, hour: 22, minute: 0))!
        let pick7 = cal.date(from: DateComponents(
            year: 2026, month: 1, day: 15, hour: 7, minute: 0))!
        let resolved2 = KeepAwakeAutomationSupport.resolvedUntilDate(picked: pick7, now: now22)
        suite.expect(cal.component(.hour, from: resolved2) == 7
                && cal.component(.day, from: resolved2) == 16,
               "resolvedUntilDate rolls a time already past today to tomorrow")
        let sleepDisabledReport = """
        System-wide power settings:
         SleepDisabled\t\t1
        Currently in use:
         standby              1
        """
        let sleepEnabledReport = """
        System-wide power settings:
         SleepDisabled\t\t0
        Currently in use:
         standby              1
        """
        suite.expect(SudoersSupport.sleepDisabled(inPmsetOutput: sleepDisabledReport),
               "a pmset report with SleepDisabled 1 reads as lid sleep disabled")
        suite.expect(!SudoersSupport.sleepDisabled(inPmsetOutput: sleepEnabledReport),
               "a pmset report with SleepDisabled 0 reads as lid sleep enabled")
        suite.expect(!SudoersSupport.sleepDisabled(inPmsetOutput: ""),
               "an empty pmset report reads as lid sleep enabled")
        // The rule is granted by uid so every short name works, including the
        // email-style ones SSO enrollment produces (#915). The uid renders as
        // bare digits and the rest is a fixed literal, so the whole line must
        // stay inside a character set that neither sudoers nor a single-quoted
        // shell string can read as anything but itself.
        suite.expect(SudoersSupport.clamshellRule(uid: 501)
               == "#501 ALL=(root) NOPASSWD: /usr/bin/pmset disablesleep 1, /usr/bin/pmset disablesleep 0",
               "the closed-lid sudoers rule grants pmset disablesleep to the uid")
        suite.expect(SudoersSupport.clamshellRule(uid: uid_t.max)
               .range(of: #"^#[0-9]+ [A-Za-z0-9()=:,./ ]+$"#, options: .regularExpression) != nil,
               "the closed-lid sudoers rule never contains shell or sudoers metacharacters")
    }
}
