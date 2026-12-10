// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Low Power Mode: its own narrow sudoers rule, the power-change decision,
/// and its place in the catalog, the Energy page and the settings backup.
enum LowPowerModeContract {
    static func run(_ suite: TestSuite) {
        // The rule is granted by uid like the closed-lid one (#915) and lists
        // exactly the two pmset calls the feature makes, nothing wider.
        suite.expect(SudoersSupport.lowPowerRule(uid: 501)
               == "#501 ALL=(root) NOPASSWD: /usr/bin/pmset -a lowpowermode 1, /usr/bin/pmset -a lowpowermode 0",
               "the Low Power Mode sudoers rule grants only pmset -a lowpowermode 1 and 0 to the uid")
        suite.expect(SudoersSupport.lowPowerRule(uid: uid_t.max)
               .range(of: #"^#[0-9]+ [A-Za-z0-9()=:,./ -]+$"#, options: .regularExpression) != nil,
               "the Low Power Mode sudoers rule never contains shell or sudoers metacharacters")
        suite.expect(LowPowerSudoers.rulePath == "/etc/sudoers.d/vorssaint-lowpower"
                && LowPowerSudoers.rulePath != Sudoers.rulePath,
               "Low Power Mode keeps a rule file of its own, apart from the closed-lid rule")
        suite.expect(SudoersSupport.clamshellRule(uid: 501)
               == "#501 ALL=(root) NOPASSWD: /usr/bin/pmset disablesleep 1, /usr/bin/pmset disablesleep 0",
               "adding Low Power Mode leaves the closed-lid rule unchanged")

        // Power-source notifications fire for every change in charge. Only a
        // real move between adapter and battery, with the mode off, acts.
        typealias Support = LowPowerModeSupport
        suite.expect(Support.powerSource(providingType: "AC Power") == .adapter
                && Support.powerSource(providingType: "Battery Power") == .battery
                && Support.powerSource(providingType: "UPS Power") == .other
                && Support.powerSource(providingType: nil) == .other,
               "IOKit power source names map to adapter, battery or other")
        func target(_ previous: Support.PowerSource?, _ current: Support.PowerSource,
                    on: Bool = false, _ trigger: Support.Trigger = .both) -> Bool? {
            Support.targetState(previous: previous, current: current, lowPowerModeOn: on, trigger: trigger)
        }
        suite.expect(target(.adapter, .battery) == true && target(.battery, .adapter) == true,
               "with both chosen, unplugging or plugging in the charger switches Low Power Mode back on")
        suite.expect(target(.adapter, .battery, on: true) == nil && target(.battery, .adapter, on: true) == nil,
               "with both chosen, no power change switches Low Power Mode off")
        suite.expect(target(.adapter, .battery, .unplug) == true
                && target(.battery, .adapter, on: true, .unplug) == false,
               "with unplug chosen, moving to the battery switches it on and back to the adapter switches it off")
        suite.expect(target(.battery, .adapter, .plugIn) == true
                && target(.adapter, .battery, on: true, .plugIn) == false,
               "with plug in chosen, moving to the adapter switches it on and back to the battery switches it off")
        suite.expect(Support.Trigger.allCases.allSatisfy { trigger in
                    [false, true].allSatisfy { on in
                        target(.battery, .battery, on: on, trigger) == nil
                            && target(.adapter, .adapter, on: on, trigger) == nil
                    }
                },
               "a change in charge on the same source leaves Low Power Mode alone")
        suite.expect(target(.adapter, .battery, on: true, .unplug) == nil
                && target(.battery, .adapter, on: true, .plugIn) == nil,
               "Low Power Mode already on is not switched on again")
        suite.expect(target(.battery, .adapter, .unplug) == false
                && target(.adapter, .battery, .plugIn) == false,
               "the opposite change switches it off even when it reads off, so macOS cannot turn it back on")
        suite.expect(Support.Trigger.allCases.allSatisfy { trigger in
                    [false, true].allSatisfy { on in
                        target(nil, .battery, on: on, trigger) == nil && target(.other, .battery, on: on, trigger) == nil
                            && target(.adapter, .other, on: on, trigger) == nil
                            && target(.other, .adapter, on: on, trigger) == nil
                    }
                },
               "an unknown source on either side is never read as a switch")
        suite.expect(Support.Trigger.sanitized("unplug") == .unplug
                && Support.Trigger.sanitized("plugIn") == .plugIn
                && Support.Trigger.sanitized("both") == .both
                && Support.Trigger.sanitized(nil) == .both
                && Support.Trigger.sanitized("garbage") == .both,
               "a missing or unknown trigger falls back to both directions")

        // Catalog: an opt-in energy feature that costs nothing at rest and
        // switches nothing on by itself, since both options need a password.
        let feature = AppFeature.lowPowerMode
        suite.expect(feature.group == .energyDisplay
                && feature.enabledKeys == [DefaultsKey.lowPowerModeAutoEnable,
                                           DefaultsKey.lowPowerModeShortcutEnabled]
                && feature.permissions.isEmpty
                && feature.energyProfile == .idle
                && !feature.isBeta
                && !feature.installedByDefault,
               "Low Power Mode is an opt-in energy feature that costs nothing at rest")
        let installDefaults = UserDefaults(suiteName: "com.vorssaint.tests.low-power-install")!
        installDefaults.removePersistentDomain(forName: "com.vorssaint.tests.low-power-install")
        feature.enableOnFirstInstall(in: installDefaults, savedValues: [:])
        suite.expect(!installDefaults.bool(forKey: DefaultsKey.lowPowerModeAutoEnable)
                && !installDefaults.bool(forKey: DefaultsKey.lowPowerModeShortcutEnabled),
               "installing Low Power Mode turns on no option that would need a password")
        installDefaults.removePersistentDomain(forName: "com.vorssaint.tests.low-power-install")
        suite.expect(feature.settingsDestination == FeatureSettingsDestination(.energy, sectionAnchor: .lowPowerMode)
                && feature.settingsDestination.hasValidSectionAnchor
                && FeatureVisibilitySupport.features(for: .energy).contains(.lowPowerMode),
               "Low Power Mode owns a section of the Energy page")

        // Shortcut and backup.
        suite.expect(GlobalShortcutRole.lowPowerMode.storageKey == DefaultsKey.lowPowerModeShortcut
                && GlobalShortcutRole.lowPowerMode.requiredEnableKeys == [DefaultsKey.lowPowerModeShortcutEnabled]
                && GlobalShortcutRole.lowPowerMode.feature == .lowPowerMode
                && GlobalShortcutRole.lowPowerMode.defaultShortcut == .lowPowerModeDefault,
               "the Low Power Mode shortcut is gated on its own switch and feature")
        let registered = Defaults.registeredDefaults
        suite.expect(registered[DefaultsKey.lowPowerModeAutoEnable] as? Bool == false
                && registered[DefaultsKey.lowPowerModeShortcutEnabled] as? Bool == false
                && registered[DefaultsKey.lowPowerModeAutoEnableTrigger] as? String == "both"
                && registered[DefaultsKey.lowPowerModeShortcut] as? String
                    == GlobalShortcut.lowPowerModeDefault.storageValue
                && registered[DefaultsKey.panelToggleLowPowerMode] as? Bool == true,
               "Low Power Mode options start off and its quick toggle starts visible")
        let backupKeys = SettingsBackupSupport.exportKeys()
        suite.expect(backupKeys.contains(DefaultsKey.lowPowerModeAutoEnable)
                && backupKeys.contains(DefaultsKey.lowPowerModeAutoEnableTrigger)
                && backupKeys.contains(DefaultsKey.lowPowerModeShortcutEnabled)
                && backupKeys.contains(DefaultsKey.lowPowerModeShortcut)
                && backupKeys.contains(DefaultsKey.panelToggleLowPowerMode)
                && backupKeys.contains(feature.availabilityKey),
               "Low Power Mode settings travel with the settings backup")

        // Every language has its own strings.
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.lowPowerMode(language)
            let values = [strings.pageTitle, strings.hubDescription, strings.stateCaptionOn,
                          strings.stateCaptionOff, strings.toggleCaption, strings.autoEnable,
                          strings.autoEnableCaption, strings.triggerLabel, strings.triggerUnplug,
                          strings.triggerPlugIn, strings.triggerBoth, strings.permissionTitle, strings.permissionGranted,
                          strings.permissionMissing, strings.permissionAllow, strings.permissionRemove,
                          strings.hudOn, strings.hudOff, strings.hudFailed, strings.adminPromptInstall,
                          strings.adminPromptRemove]
            suite.expect(values.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                   "every Low Power Mode string is filled in for \(language.rawValue)")
            suite.expect(language == .enUS || strings.pageTitle != LowPowerModeStrings.enUS.pageTitle,
                   "Low Power Mode has a translated title in \(language.rawValue)")
            suite.expect(strings.adminPromptInstall.contains("pmset -a lowpowermode"),
                   "the \(language.rawValue) password prompt names the only command the rule allows")
        }
    }
}
