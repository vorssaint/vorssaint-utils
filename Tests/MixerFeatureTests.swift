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

enum MixerFeatureTests {
    static func run(_ suite: TestSuite) {
        let switcherOnly = MixerRoutingSupport.observationNeeds {
            $0 == .soundOutputSwitcher
        }
        let mixerOnly = MixerRoutingSupport.observationNeeds { $0 == .mixer }
        let unavailable = MixerRoutingSupport.observationNeeds { _ in false }
        suite.expect(switcherOnly.devices && !switcherOnly.processes
                && mixerOnly.devices && mixerOnly.processes
                && !unavailable.devices && !unavailable.processes,
               "output switcher alone watches devices without starting per-app mixer taps")

        suite.expectClose(Defaults.sanitizedAppVolume(1.5), 1.5, "valid app volume is preserved")
        suite.expectClose(Defaults.sanitizedAppVolume(3), 2, "high app volume clamps to boost maximum")
        suite.expectClose(Defaults.sanitizedAppVolume(-1), 0, "negative app volume clamps to mute")
        suite.expectClose(Defaults.sanitizedAppVolume(.infinity), 1, "non-finite app volume falls back to unity")
        suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: 0)), 0, "a muted app stays silent")
        suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: 0.5)), 0.25,
                    "half the slider is a clearly quieter app, not a 6 dB trim")
        suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: 1)), 1, "100% plays the app untouched")
        suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: 2)), 4, "200% is +12 dB, the same curve as below 100%")
        suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: 2)),
                          Double(MixerRoutingSupport.maximumGain), "engines clamp to what the top of the slider plays")
        // Reciprocal position ratios give opposite dB changes. Adding ten
        // percentage points gives a smaller change near the top.
        let stepDB = { (from: Double, to: Double) -> Double in
            20 * log10(Double(MixerRoutingSupport.gain(forVolume: to))
                       / Double(MixerRoutingSupport.gain(forVolume: from)))
        }
        suite.expectClose(stepDB(1.0, 1.1), -stepDB(1.0, 1.0 / 1.1),
                          "the slider is as steep just above 100% as just below it", tol: 1e-6)
        suite.expectClose(stepDB(1, 1.1), 1.6557, "100% to 110% adds about 1.66 dB")
        suite.expectClose(stepDB(1.9, 2), 0.8911, "190% to 200% adds about 0.89 dB")
        for invalid in [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude] {
            suite.expect(MixerRoutingSupport.gain(forVolume: invalid) == 1
                         && MixerRoutingSupport.volume(forGain: invalid) == 1,
                         "an invalid level cannot request a boost")
        }
        for (input, expected): (Float, Float) in [(.nan, 1), (.infinity, 1), (-1, 0), (4, 4), (8, 4)] {
            suite.expect(MixerRoutingSupport.engineGain(input) == expected, "engine gain is bounded for \(input)")
        }
        suite.expectClose(MixerRoutingSupport.volume(forLinearBoostPosition: 2), 2.0.squareRoot(),
                          "a 200% saved on the linear boost moves to where it plays +6 dB")
        suite.expectClose(MixerRoutingSupport.volume(forLinearBoostPosition: 0.5), 0.5,
                          "positions below 100% were already on the curve")
        suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: -1)), 0, "a level below zero never plays")
        suite.expect(MixerRoutingSupport.displayPercent(forVolume: 0.456) == 46, "a volume shows as a rounded percent")
        suite.expect(MixerRoutingSupport.inputPercentText(forVolume: 0) == "0%"
                    && MixerRoutingSupport.inputPercentText(forVolume: Double(Float(0.005))) == "<1%"
                    && MixerRoutingSupport.inputPercentText(forVolume: 0.00005) == "<1%"
                    && MixerRoutingSupport.inputPercentText(forVolume: 0.456) == "46%",
                    "input gain labels reserve 0% for zero and keep positive residuals visible")
        suite.expect(MixerRoutingSupport.displayPercent(forVolume: 2) == 200, "a boosted volume shows above 100%")
        suite.expect(MixerRoutingSupport.displayPercent(forVolume: .infinity) == 0, "infinity shows as 0% instead of trapping")
        suite.expect(MixerRoutingSupport.displayPercent(forVolume: -.infinity) == 0, "negative infinity shows as 0%")
        suite.expect(MixerRoutingSupport.displayPercent(forVolume: .nan) == 0, "NaN shows as 0%")
        suite.expect(MixerRoutingSupport.displayPercent(forVolume: 1e300) == 100_000, "a huge finite volume cannot overflow")

        for maximum in [1.0, 2.0] {
            let first = maximum / 3, second = 2 * maximum / 3
            for (level, waves) in [(0.0, 1), (first.nextDown, 1), (first, 2), (second.nextDown, 2),
                                   (second, 3), (maximum, 3)] {
                let symbol = MixerRoutingSupport.speakerSymbol(volume: level, maximum: maximum, muted: false)
                suite.expect(symbol == "speaker.wave.\(waves).fill"
                             && NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil,
                             "a fader at \(level) of \(maximum) has a native symbol for its third")
            }
        }
        for (level, percent, waves) in [(1.0, 100, 2), (1.003, 101, 2), (1.25, 125, 2),
                                        (1.33, 133, 2), (1.34, 134, 3), (2.0, 200, 3)] {
            let symbol = MixerRoutingSupport.speakerSymbol(volume: level, maximum: 2, muted: false)
            suite.expect(MixerRoutingSupport.displayPercent(forAppVolume: level) == percent
                         && symbol == "speaker.wave.\(waves).fill",
                         "the app shows \(percent)% with \(waves) waves on its 200% scale")
        }
        for level: Double? in [nil, Double.nan, 0, 1] {
            suite.expect(MixerRoutingSupport.speakerSymbol(volume: level, maximum: 1, muted: true) == "speaker.slash.fill",
                         "mute takes precedence even if the device reports a stored or unavailable level")
        }
        suite.expect(MixerRoutingSupport.speakerSymbol(volume: nil, maximum: 1, muted: false) == "speaker.wave.2.fill"
                     && MixerRoutingSupport.speakerSymbol(volume: .nan, maximum: 1, muted: false) == "speaker.wave.2.fill",
                     "an unavailable level keeps the neutral output icon")

        suite.expectClose(MixerRoutingSupport.volume(forGain: 0.25), 0.5,
                    "a saved gain moves to the slider position that plays it")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.appVolumesArePositions),
               "the importer recognizes an explicit position marker")
        let curveSuite = "vorss.tests.mixer.volumecurve"
        if let curveDefaults = UserDefaults(suiteName: curveSuite) {
            curveDefaults.removePersistentDomain(forName: curveSuite)
            curveDefaults.set(["com.example.quiet": 0.25, "com.example.boosted": 1.5, "com.example.muted": 0.0],
                              forKey: DefaultsKey.appVolumes)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            let migrated = curveDefaults.dictionary(forKey: DefaultsKey.appVolumes) as? [String: Double] ?? [:]
            suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: migrated["com.example.quiet"] ?? -1)), 0.25,
                        "an app saved below 100% plays exactly as loud after the update, converted once")
            suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: migrated["com.example.boosted"] ?? -1)), 1.5,
                        "a boosted gain plays exactly as loud after the update")
            suite.expect(migrated["com.example.muted"] == 0
                         && curveDefaults.bool(forKey: DefaultsKey.appVolumeBoostFollowsCurve),
                   "a muted app stays muted, and gains land on the current boost curve directly")
            // A 3.4.6 installation has positions with linear boost.
            curveDefaults.removePersistentDomain(forName: curveSuite)
            curveDefaults.set(true, forKey: DefaultsKey.appVolumesArePositions)
            curveDefaults.set(["com.example.quiet": 0.5, "com.example.boosted": 1.5, "com.example.top": 2.0],
                              forKey: DefaultsKey.appVolumes)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            let boosted = curveDefaults.dictionary(forKey: DefaultsKey.appVolumes) as? [String: Double] ?? [:]
            suite.expect(boosted["com.example.quiet"] == 0.5, "a position below 100% stays where it was")
            suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: boosted["com.example.boosted"] ?? -1)), 1.5,
                              "a boosted app plays exactly as loud as before, converted once")
            suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: boosted["com.example.top"] ?? -1)), 2,
                              "a 200% app keeps its +6 dB instead of jumping to +12 dB")
            // A downgrade retains both flags. The old slider only rewrites the shared map.
            var older = boosted
            older["com.example.top"] = 2
            older["new"] = 1.5
            older["quiet"] = 0.4
            older["muted"] = 0
            curveDefaults.set(older, forKey: DefaultsKey.appVolumes)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            let updated = curveDefaults.dictionary(forKey: DefaultsKey.appVolumes) as? [String: Double] ?? [:]
            suite.expect(updated["com.example.boosted"] == boosted["com.example.boosted"]
                         && updated["com.example.top"] == boosted["com.example.top"]
                         && updated["new"] == boosted["com.example.boosted"]
                         && updated["quiet"] == 0.4 && updated["muted"] == 0,
                         "only boosts changed by an older build move to the new curve, exactly once")
            curveDefaults.removeObject(forKey: DefaultsKey.appVolumes)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            curveDefaults.set(["new": updated["new"] ?? -1], forKey: DefaultsKey.appVolumes)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            let added = curveDefaults.dictionary(forKey: DefaultsKey.appVolumes)?["new"] as? Double ?? 0
            suite.expectClose(Double(MixerRoutingSupport.gain(forVolume: added)), updated["new"] ?? -1,
                              "a removed app leaves no stale curve record when an old build adds it back")
            curveDefaults.removeObject(forKey: DefaultsKey.curvedAppVolumeBoosts)
            curveDefaults.set(["existing": 2.0], forKey: DefaultsKey.appVolumes)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            suite.expect(curveDefaults.dictionary(forKey: DefaultsKey.appVolumes)?["existing"] as? Double == 2,
                         "an already migrated build without the per-app record keeps its curve")
            // A crash between writing the converted map and its flags must
            // not amplify a cut or convert a boost for the second time.
            for positions in [false, true] {
                curveDefaults.set(positions, forKey: DefaultsKey.appVolumesArePositions)
                curveDefaults.removeObject(forKey: DefaultsKey.appVolumeBoostFollowsCurve)
                curveDefaults.set(boosted, forKey: DefaultsKey.pendingAppVolumePositions)
                Defaults.migrateAppVolumesToPositions(in: curveDefaults)
                suite.expect(curveDefaults.dictionary(forKey: DefaultsKey.appVolumes) as? [String: Double] == boosted
                             && curveDefaults.object(forKey: DefaultsKey.pendingAppVolumePositions) == nil,
                             "an interrupted migration resumes from the converted positions once")
            }
            curveDefaults.removeObject(forKey: DefaultsKey.appVolumesArePositions)
            curveDefaults.set(["com.example.quiet": 0.25], forKey: DefaultsKey.appVolumes)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            let restored = curveDefaults.dictionary(forKey: DefaultsKey.appVolumes) as? [String: Double] ?? [:]
            suite.expectClose(restored["com.example.quiet"] ?? -1, 0.5,
                        "a backup restored from before the change is converted on the next launch")
            Defaults.storeAppVolumePositions(["com.example.quiet": 0.5, "com.example.boosted": 1.5],
                                             set: curveDefaults.set)
            let exported = SettingsBackupSupport.payload(appVersion: "test") { curveDefaults.object(forKey: $0) }
            let exportedSettings = exported[SettingsBackupSupport.settingsKey] as? [String: Any] ?? [:]
            let exportedVolumes = exportedSettings[DefaultsKey.appVolumes] as? [String: Double] ?? [:]
            suite.expectClose(exportedVolumes["com.example.quiet"] ?? -1, 0.25,
                        "a backup saves app volumes as the gains 3.4.1 plays, at the same loudness")
            suite.expectClose(exportedVolumes["com.example.boosted"] ?? -1, 2.25,
                        "a backup saves a boosted level as the gain it plays")
            suite.expect(exportedSettings[DefaultsKey.appVolumesArePositions] == nil
                   && exportedSettings[DefaultsKey.appVolumeBoostFollowsCurve] == nil
                   && exportedSettings[DefaultsKey.curvedAppVolumeBoosts] == nil,
                   "a backup leaves local migration records out")
            let imported = SettingsBackupSupport.sanitizedSettings(from: exported) ?? [:]
            SettingsFileTests.Backup.apply(settings: imported, in: curveDefaults)
            Defaults.migrateAppVolumesToPositions(in: curveDefaults)
            let reimported = curveDefaults.dictionary(forKey: DefaultsKey.appVolumes) as? [String: Double] ?? [:]
            suite.expectClose(reimported["com.example.quiet"] ?? -1, 0.5,
                        "importing that backup here puts the sliders back where they were")
            suite.expectClose(reimported["com.example.boosted"] ?? -1, 1.5,
                        "a boosted slider comes back where it was too")
            curveDefaults.removePersistentDomain(forName: curveSuite)
        }
        suite.expectClose(MixerRoutingSupport.volumeFraction(fromPercentageText: "40",
                                                       maximumPercent: 200) ?? -1,
                    0.4,
                    "mixer percentage input becomes app gain")
        suite.expectClose(MixerRoutingSupport.volumeFraction(fromPercentageText: " 75% ",
                                                       maximumPercent: 100) ?? -1,
                    0.75,
                    "mixer percentage input accepts a percent sign")
        suite.expectClose(MixerRoutingSupport.volumeFraction(fromPercentageText: "250",
                                                       maximumPercent: 200) ?? -1,
                    2,
                    "mixer percentage input clamps to the row maximum")
        suite.expectClose(MixerRoutingSupport.volumeFraction(fromPercentageText: "-10",
                                                       maximumPercent: 100) ?? -1,
                    0,
                    "mixer percentage input clamps negative values")
        suite.expect(MixerRoutingSupport.volumeFraction(fromPercentageText: "loud",
                                                  maximumPercent: 100) == nil,
               "mixer percentage input rejects non-numbers")
        suite.expect(MixerRoutingSupport.volumeFraction(fromPercentageText: "nan",
                                                  maximumPercent: 100) == nil,
               "mixer percentage input rejects non-finite numbers")
        let percentWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 80, height: 24),
                                     styleMask: .borderless,
                                     backing: .buffered,
                                     defer: false)
        let percentField = MixerPercentNativeTextField(frame: percentWindow.contentView!.bounds)
        percentField.stringValue = "37"
        var percentFieldAttached = false
        percentField.didAttachToWindow = { percentFieldAttached = true }
        percentWindow.contentView?.addSubview(percentField)
        suite.expect(percentFieldAttached,
               "mixer percentage field notices when it joins its popover window")
        suite.expect(percentField.focusAndSelectAll(),
               "mixer percentage field becomes the native first responder")
        suite.expect((percentField.currentEditor() as? NSTextView)?.selectedRange()
                == NSRange(location: 0, length: 2),
               "mixer percentage field selects its existing value for direct replacement")
        percentWindow.orderOut(nil)
        suite.expect(Defaults.sanitizedMixerHeadphonesDisconnectVolumePercent(35) == 35,
               "headphone disconnect volume preserves valid percentages")
        suite.expect(Defaults.sanitizedMixerHeadphonesDisconnectVolumePercent(-5) == 0,
               "headphone disconnect volume never drops below silence")
        suite.expect(Defaults.sanitizedMixerHeadphonesDisconnectVolumePercent(0) == 0,
               "headphone disconnect volume can silence the speakers")
        suite.expect(Defaults.sanitizedMixerHeadphonesDisconnectVolumePercent(105) == 100,
               "headphone disconnect volume clamps high values")
        suite.expect(MixerRoutingSupport.shouldMuteOutputLoweredForDisconnect(lowerToPercent: 0,
                                                                         currentlyMuted: false),
               "silence chosen for a headphone disconnect also mutes the speakers")
        suite.expect(!MixerRoutingSupport.shouldMuteOutputLoweredForDisconnect(lowerToPercent: 5,
                                                                          currentlyMuted: false),
               "a low but audible headphone disconnect volume leaves the speakers unmuted")
        suite.expect(!MixerRoutingSupport.shouldMuteOutputLoweredForDisconnect(lowerToPercent: 0,
                                                                          currentlyMuted: true),
               "speakers muted before a headphone disconnect are not claimed by the lowering")
        suite.expect(!MixerRoutingSupport.shouldMuteOutputLoweredForDisconnect(lowerToPercent: 0,
                                                                          currentlyMuted: nil),
               "an output without a mute switch is only lowered")
        suite.expect((Defaults.registeredDefaults[DefaultsKey.mixerHeadphonesDisconnectSilenceAllowed] as? Bool) == false
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.mixerHeadphonesDisconnectSilenceAllowed)
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.mixerHeadphonesDisconnectVolumePercent),
               "silence becomes a saved choice only after the one-time migration, and both travel in a backup")
        suite.expect(!SettingsBackupSupport.valueLooksRight(DefaultsKey.mixerHeadphonesDisconnectSilenceAllowed, "true"),
               "an imported silence marker must be a boolean")
        let headphonesSuite = "vorss.tests.mixer.headphones"
        if let silentHeadphoneVolume = UserDefaults(suiteName: headphonesSuite) {
            let volumeKey = DefaultsKey.mixerHeadphonesDisconnectVolumePercent
            let markerKey = DefaultsKey.mixerHeadphonesDisconnectSilenceAllowed
            silentHeadphoneVolume.removePersistentDomain(forName: headphonesSuite)
            silentHeadphoneVolume.set(0, forKey: volumeKey)
            Defaults.migrateSilentHeadphonesDisconnectVolume(in: silentHeadphoneVolume)
            suite.expect(silentHeadphoneVolume.integer(forKey: volumeKey)
                   == Defaults.defaultMixerHeadphonesDisconnectVolumePercent
                   && silentHeadphoneVolume.bool(forKey: markerKey),
                   "a stored volume of zero from the first release of the option migrates to the default")
            silentHeadphoneVolume.set(60, forKey: volumeKey)
            Defaults.migrateSilentHeadphonesDisconnectVolume(in: silentHeadphoneVolume)
            suite.expect(silentHeadphoneVolume.integer(forKey: volumeKey) == 60,
                   "a volume the user chose is never migrated")
            silentHeadphoneVolume.set(0, forKey: volumeKey)
            Defaults.migrateSilentHeadphonesDisconnectVolume(in: silentHeadphoneVolume)
            suite.expect(silentHeadphoneVolume.integer(forKey: volumeKey) == 0,
                   "silence chosen after that migration is kept")
            let kept = SettingsBackupSupport.sanitizedSettings(from: SettingsBackupSupport.payload(
                appVersion: "3.4.1") { silentHeadphoneVolume.object(forKey: $0) }) ?? [:]
            for key in SettingsBackupSupport.exportKeys() { silentHeadphoneVolume.removeObject(forKey: key) }
            for (key, value) in kept { silentHeadphoneVolume.set(value, forKey: key) }
            Defaults.migrateSilentHeadphonesDisconnectVolume(in: silentHeadphoneVolume)
            suite.expect(silentHeadphoneVolume.integer(forKey: volumeKey) == 0
                   && silentHeadphoneVolume.bool(forKey: markerKey),
                   "restoring a backup keeps a chosen silence instead of rewriting it")
            for key in SettingsBackupSupport.exportKeys() { silentHeadphoneVolume.removeObject(forKey: key) }
            silentHeadphoneVolume.set(0, forKey: volumeKey)
            Defaults.migrateSilentHeadphonesDisconnectVolume(in: silentHeadphoneVolume)
            suite.expect(silentHeadphoneVolume.integer(forKey: volumeKey)
                   == Defaults.defaultMixerHeadphonesDisconnectVolumePercent,
                   "an old backup with the accidental zero is still rewritten once")
            silentHeadphoneVolume.removeObject(forKey: markerKey)
            silentHeadphoneVolume.set(Defaults.legacyMixerHeadphonesDisconnectVolumeFloor, forKey: volumeKey)
            Defaults.migrateSilentHeadphonesDisconnectVolume(in: silentHeadphoneVolume)
            suite.expect(silentHeadphoneVolume.integer(forKey: volumeKey)
                   == Defaults.legacyMixerHeadphonesDisconnectVolumeFloor,
                   "the old floor of 10 percent was a real choice and stays where it was set")
            silentHeadphoneVolume.removePersistentDomain(forName: headphonesSuite)
        }
        suite.expect(Defaults.sanitizedAppOutputDeviceUID(" BuiltInSpeakerDevice ") == "BuiltInSpeakerDevice",
               "audio output device UIDs are trimmed")
        suite.expect(Defaults.sanitizedAppOutputDeviceUID("") == nil,
               "empty audio output device UIDs are ignored")
        suite.expect(Defaults.sanitizedAppOutputDeviceUID("bad\nuid") == nil,
               "control characters are rejected from audio output device UIDs")
        suite.expect(Defaults.sanitizedPreferredInputDeviceUID(" BuiltInMicrophoneDevice ") == "BuiltInMicrophoneDevice",
               "audio input device UIDs are trimmed")
        suite.expect(Defaults.sanitizedPreferredInputDeviceUID("") == nil,
               "empty audio input device UIDs are ignored")
        let savedRoutes = Defaults.sanitizedAppOutputDevices([
            "com.apple.Safari": "BuiltInSpeakerDevice",
            "bad\napp": "ExternalDisplay",
            "com.example.Empty": "",
        ])
        suite.expect(savedRoutes == ["com.apple.Safari": "BuiltInSpeakerDevice"],
               "app output device routes keep only valid app and device ids")
        suite.expect(Defaults.sanitizedSoundOutputSwitcherDeviceUIDs([
            " BuiltInSpeakerDevice ",
            "bad\nuid",
            "BuiltInSpeakerDevice",
            "ExternalDisplay",
            7,
        ]) == ["BuiltInSpeakerDevice", "ExternalDisplay"],
               "sound output switcher keeps valid unique device ids in order")
        let savedMixerVolumes = ["com.apple.Safari": 0.35, "com.apple.Music": 1.4]
        let successfulUniversalOutput = MixerRoutingSupport.preferencesAfterUniversalOutputSwitch(
            outputDeviceUIDs: savedRoutes,
            volumes: savedMixerVolumes,
            switchSucceeded: true)
        suite.expect(successfulUniversalOutput.outputDeviceUIDs.isEmpty,
               "universal output clears per-app routes after a successful switch")
        suite.expect(successfulUniversalOutput.volumes == savedMixerVolumes,
               "universal output preserves saved app volumes")
        let failedUniversalOutput = MixerRoutingSupport.preferencesAfterUniversalOutputSwitch(
            outputDeviceUIDs: savedRoutes,
            volumes: savedMixerVolumes,
            switchSucceeded: false)
        suite.expect(failedUniversalOutput.outputDeviceUIDs == savedRoutes,
               "failed universal output keeps per-app routes")
        suite.expect(failedUniversalOutput.volumes == savedMixerVolumes,
               "failed universal output keeps saved app volumes")
        suite.expect(MixerRoutingSupport.nextSelectedOutputDeviceUID(
            currentUID: "BuiltInSpeakerDevice",
            selectedUIDs: ["BuiltInSpeakerDevice", "ExternalDisplay"],
            availableUIDs: ["BuiltInSpeakerDevice", "ExternalDisplay"]) == "ExternalDisplay",
               "sound output switcher moves from the current selected output to the next")
        suite.expect(MixerRoutingSupport.nextSelectedOutputDeviceUID(
            currentUID: "ExternalDisplay",
            selectedUIDs: ["BuiltInSpeakerDevice", "ExternalDisplay"],
            availableUIDs: ["BuiltInSpeakerDevice", "ExternalDisplay"]) == "BuiltInSpeakerDevice",
               "sound output switcher wraps selected outputs")
        suite.expect(MixerRoutingSupport.nextSelectedOutputDeviceUID(
            currentUID: "USBHeadphones",
            selectedUIDs: ["BuiltInSpeakerDevice", "ExternalDisplay"],
            availableUIDs: ["BuiltInSpeakerDevice", "ExternalDisplay"]) == "BuiltInSpeakerDevice",
               "sound output switcher starts at the first selected output when current is outside the cycle")
        suite.expect(MixerRoutingSupport.nextSelectedOutputDeviceUID(
            currentUID: "BuiltInSpeakerDevice",
            selectedUIDs: ["BuiltInSpeakerDevice", "MissingDisplay", "ExternalDisplay"],
            availableUIDs: ["BuiltInSpeakerDevice", "ExternalDisplay"]) == "ExternalDisplay",
               "sound output switcher skips unavailable selected outputs")
        suite.expect(MixerRoutingSupport.nextSelectedOutputDeviceUID(
            currentUID: "BuiltInSpeakerDevice",
            selectedUIDs: ["BuiltInSpeakerDevice"],
            availableUIDs: ["BuiltInSpeakerDevice"]) == nil,
               "sound output switcher does nothing when the only selected output is already current")
        suite.expect(MixerRoutingSupport.outputLooksLikeHeadphones(name: "AirPods Pro",
                                                             uid: "",
                                                             dataSourceName: nil),
               "AirPods are treated as headphones")
        suite.expect(MixerRoutingSupport.outputLooksLikeHeadphones(name: "Built-in Output",
                                                             uid: "",
                                                             dataSourceName: "Headphones"),
               "wired headphone data source is treated as headphones")
        suite.expect(MixerRoutingSupport.outputLooksLikeHeadphones(name: "Sony WH-1000XM5",
                                                             uid: "",
                                                             dataSourceName: nil),
               "common Bluetooth headphone names are treated as headphones")
        suite.expect(!MixerRoutingSupport.outputLooksLikeHeadphones(name: "MacBook Pro Speakers",
                                                              uid: "BuiltInSpeakerDevice",
                                                              dataSourceName: nil),
               "built-in speakers are not treated as headphones")
        suite.expect(!MixerRoutingSupport.outputLooksLikeHeadphones(name: "JBL Flip",
                                                              uid: "",
                                                              dataSourceName: nil),
               "Bluetooth speakers are not treated as headphones")
        for name in ["HUAWEI FreeClip 2", "My renamed audio device", ""] {
            suite.expect(MixerRoutingSupport.outputLooksLikeHeadphones(
                name: name, uid: "output", dataSourceName: nil,
                terminalTypes: [kAudioStreamTerminalTypeHeadphones]),
                "a headphone terminal identifies the output independently of its name: \(name)")
        }
        suite.expect(MixerRoutingSupport.outputLooksLikeHeadphones(
            name: "HUAWEI FreeClip 2", uid: "output", dataSourceName: nil,
            terminalTypes: [kAudioStreamTerminalTypeUnknown, kAudioStreamTerminalTypeHeadphones]),
            "an unknown first stream does not hide a later headphone terminal")
        for terminal in [kAudioStreamTerminalTypeSpeaker, kAudioStreamTerminalTypeLFESpeaker,
                         kAudioStreamTerminalTypeReceiverSpeaker] {
            suite.expect(!MixerRoutingSupport.outputLooksLikeHeadphones(
                name: "Soundcore speaker", uid: "output", dataSourceName: nil, terminalTypes: [terminal]),
                "a speaker terminal takes precedence over headphone brand keywords")
        }
        for terminals: [UInt32] in [[], [kAudioStreamTerminalTypeUnknown], [kAudioStreamTerminalTypeLine]] {
            suite.expect(MixerRoutingSupport.outputLooksLikeHeadphones(
                name: "AirPods Pro", uid: "output", dataSourceName: nil, terminalTypes: terminals),
                "unavailable or generic terminal metadata preserves named headphone support")
            suite.expect(MixerRoutingSupport.outputLooksLikeHeadphones(
                name: "Built-in Output", uid: "output", dataSourceName: "Headphones", terminalTypes: terminals),
                "unavailable or generic terminal metadata preserves wired headphone data sources")
            suite.expect(!MixerRoutingSupport.outputLooksLikeHeadphones(
                name: "JBL Flip", uid: "output", dataSourceName: nil, terminalTypes: terminals),
                "an unknown terminal does not turn every output into headphones")
        }
        // Issue #256: some browsers' audio helpers answer for themselves, so
        // the mixer walks the parent chain to the nearest regular app.
        let helperParents: [pid_t: pid_t] = [500: 100, 100: 1, 700: 1,
                                             900: 901, 901: 902, 902: 903, 903: 904,
                                             904: 905, 905: 906, 906: 907, 907: 100]
        func owningApp(of responsible: pid_t, regularApps: Set<pid_t> = [100]) -> pid_t? {
            MixerRoutingSupport.owningRegularAppPid(
                responsiblePid: responsible,
                isRegularApp: { regularApps.contains($0) },
                parentPid: { helperParents[$0] ?? 0 })
        }
        suite.expect(owningApp(of: 100) == 100,
               "a responsible regular app is billed directly")
        suite.expect(owningApp(of: 500) == 100,
               "a helper answering for itself is billed to the app that spawned it")
        suite.expect(owningApp(of: 700) == nil,
               "daemons whose parent chain ends at launchd stay unlisted")
        suite.expect(owningApp(of: 42) == nil,
               "a failed parent lookup stops the walk")
        suite.expect(owningApp(of: 900) == nil,
               "the parent walk gives up beyond the depth cap")
        suite.expect(owningApp(of: 902) == 100,
               "a regular app within the depth cap is still found")
        suite.expect(owningApp(of: 0) == nil,
               "a missing responsible pid maps to no app")
        func resolvedOwningApp(responsible: pid_t, pid: pid_t, regularApps: Set<pid_t> = [100],
                               preferProcessItself: Bool = true) -> pid_t? {
            MixerRoutingSupport.regularAppOwnerPid(
                of: pid,
                responsiblePid: responsible,
                preferProcessItself: preferProcessItself,
                isRegularApp: { regularApps.contains($0) },
                parentPid: { helperParents[$0] ?? 0 })
        }
        suite.expect(resolvedOwningApp(responsible: 700, pid: 500) == 100,
               "a helper whose responsibility returns a daemon still falls back to its parent app")
        suite.expect(resolvedOwningApp(responsible: 100, pid: 500) == 100,
               "a helper is billed to the regular app responsible for it")
        // Issue #3929: Steam (real pid 14271) and Device Hub (2836) both report
        // a running-application pid of -1. Rows are keyed by the real pid that
        // was checked, so they stay apart, and a game Steam launched is a
        // regular app of its own and gets its own row.
        let steamApps: Set<pid_t> = [14271, 2836, 44794]
        let steamOwners = [(responsible: pid_t(14271), pid: pid_t(14271)),
                           (responsible: 2836, pid: 2836),
                           (responsible: 14271, pid: 44794)]
            .map { resolvedOwningApp(responsible: $0.responsible, pid: $0.pid, regularApps: steamApps) }
        suite.expect(steamOwners == [14271, 2836, 44794],
               "apps the workspace lists with pid -1 are keyed by their real pids, never merged")
        suite.expect(resolvedOwningApp(responsible: 14271, pid: 44794, regularApps: steamApps,
                                       preferProcessItself: false) == 14271,
               "Secure Input and Now Playing still attribute a regular child to its responsible app")
        suite.expect(resolvedOwningApp(responsible: 700, pid: 500, preferProcessItself: false) == 100,
               "a legacy owner lookup still falls back to the child's parent when responsibility dead-ends")
        suite.expect(resolvedOwningApp(responsible: 14271, pid: 44794, regularApps: [14271]) == 14271,
               "a non-regular process launched by Steam is still billed to Steam")
        suite.expect([pid_t(-1), 0].allSatisfy {
            resolvedOwningApp(responsible: $0, pid: $0, regularApps: [-1, 0]) == nil
        }, "a non-positive pid is never a row key")
        suite.expect(MixerRoutingSupport.keepsTapAtUnity(volume: 1, isPlaying: true, hasCapturedSignal: true,
                                                       engineMatchesRoute: true),
                     "a playing app keeps its tap when the slider passes through 100%, so the sound does not drop")
        suite.expect(!MixerRoutingSupport.keepsTapAtUnity(volume: 1, isPlaying: true, hasCapturedSignal: false,
                                                        engineMatchesRoute: true),
                     "a tap that delivered only zeros yields to the default output at 100%")
        suite.expect(!MixerRoutingSupport.keepsTapAtUnity(volume: 1, isPlaying: false, hasCapturedSignal: true,
                                                        engineMatchesRoute: true),
                     "a quiet app at 100% gives its tap back, where the switch cannot be heard")
        suite.expect(!MixerRoutingSupport.keepsTapAtUnity(volume: 1, isPlaying: true, hasCapturedSignal: true,
                                                        engineMatchesRoute: false),
                     "a tap on another output or other objects is not kept at 100%")
        suite.expect(!MixerRoutingSupport.keepsTapAtUnity(volume: 0.99, isPlaying: true, hasCapturedSignal: true,
                                                        engineMatchesRoute: true),
                     "below 100% the tap is needed anyway, not merely kept")
        suite.expect(!MixerRoutingSupport.requiresEngine(volume: 1,
                                                   selectedOutputDeviceUID: nil,
                                                   targetOutputDeviceUID: "BuiltInSpeakerDevice",
                                                   defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "default output at 100 percent stays passthrough")
        suite.expect(MixerRoutingSupport.requiresEngine(volume: 0.5,
                                                  selectedOutputDeviceUID: nil,
                                                  targetOutputDeviceUID: "BuiltInSpeakerDevice",
                                                  defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "default output with changed volume uses an engine")
        suite.expect(MixerRoutingSupport.requiresEngine(volume: 1,
                                                  selectedOutputDeviceUID: "ExternalDisplay",
                                                  targetOutputDeviceUID: "ExternalDisplay",
                                                  defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "specific non-default output at 100 percent uses an engine")
        suite.expect(MixerRoutingSupport.requiresEngine(volume: 1,
                                                  selectedOutputDeviceUID: "AirPods",
                                                  targetOutputDeviceUID: "AirPods",
                                                  defaultOutputDeviceUID: "AirPods"),
               "an explicit output at 100 percent is enforced even when it is also the system default")
        suite.expect(!MixerRoutingSupport.requiresEngine(volume: 1,
                                                   selectedOutputDeviceUID: "DisconnectedAirPods",
                                                   targetOutputDeviceUID: "BuiltInSpeakerDevice",
                                                   defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "an unavailable explicit output still falls back to untouched default playback at unity")
        suite.expect(!MixerRoutingSupport.requiresEngine(hasAudioObjects: false,
                                                   volume: 0.5,
                                                   selectedOutputDeviceUID: nil,
                                                   targetOutputDeviceUID: "BuiltInSpeakerDevice",
                                                   defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "a persistent mixer row waits for an audio connection before building a tap")

        // The stereo mixdown tap divides by the channel pairs of the output the
        // app plays to, so the engine has to give that level back.
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: [2]), 1,
                          "an app on a stereo output keeps its level")
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: [8]), 4,
                          "an app on an eight channel output gets back the quarter the tap kept")
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: [4]), 2,
                          "an app on a four channel output gets back the half the tap kept")
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: []), 1,
                          "a silent app has nothing to correct")
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: [8, 2]), 1,
                          "an app on several outputs gets the smallest correction")
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: [1]), 1,
                          "a mono output never turns an app down")
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: [512]),
                          MixerRoutingSupport.maximumTapLevelCompensation,
                          "a very wide output is corrected no further than the maximum")
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: [8, nil]), 1,
                          "an output that cannot be read counts as stereo and never lifts the correction")
        suite.expectClose(MixerRoutingSupport.tapLevelCompensation(streamChannels: [nil]), 1,
                          "an app on outputs that cannot be read is left at its level")
        let tv: AudioObjectID = 40, speakers: AudioObjectID = 41
        suite.expect(MixerRoutingSupport.tapLevelBeforeReading(devices: [], lastDevices: [tv],
                                                               defaultOutputDevices: [tv]) == nil,
                     "a silent app keeps its correction while its last output is still the default")
        suite.expect(MixerRoutingSupport.tapLevelBeforeReading(devices: [], lastDevices: [tv, speakers],
                                                               defaultOutputDevices: [tv, speakers]) == nil,
                     "a silent app on an aggregate default keeps its correction while the devices inside it stay")
        suite.expect(MixerRoutingSupport.tapLevelBeforeReading(devices: [], lastDevices: [tv],
                                                               defaultOutputDevices: [tv, speakers]) == 1,
                     "a silent app drops its correction when the default adds a device it was not corrected for")
        suite.expect(MixerRoutingSupport.tapLevelBeforeReading(devices: [], lastDevices: [tv],
                                                               defaultOutputDevices: [speakers]) == 1,
                     "a silent app drops its correction once the default moved elsewhere")
        suite.expect(MixerRoutingSupport.tapLevelBeforeReading(devices: [], lastDevices: [tv],
                                                               defaultOutputDevices: []) == 1,
                     "a silent app drops its correction when the default output cannot be read")
        suite.expect(MixerRoutingSupport.tapLevelBeforeReading(devices: [speakers], lastDevices: [tv],
                                                               defaultOutputDevices: []) == 1,
                     "a move stores no correction before the new output is read")
        suite.expect(MixerRoutingSupport.tapLevelBeforeReading(devices: [tv], lastDevices: [tv],
                                                               defaultOutputDevices: []) == nil,
                     "the same output keeps its correction while it is read again")
        suite.expect(MixerRoutingSupport.tapLevelReadIsDue(immediately: true, sinceLastRead: 0),
                     "an announced move is read at once")
        suite.expect(!MixerRoutingSupport.tapLevelReadIsDue(immediately: false, sinceLastRead: 0.2),
                     "the mixer's own pass skips a read made less than a second ago")
        suite.expect(MixerRoutingSupport.tapLevelReadIsDue(
                        immediately: false, sinceLastRead: MixerRoutingSupport.tapLevelBackstopInterval),
                     "the mixer's own pass reads again once the interval has passed")
        let hostTime = { (seconds: Double) -> UInt64 in
            AudioConvertNanosToHostTime(UInt64(seconds * 1_000_000_000))
        }
        let firstRamp = TapLevelRamp()
        suite.expectClose(Double(firstRamp.next(toward: 4, hostTime: hostTime(1))), 4,
                          "the first cycle applies the correction as it is")
        let dropped = Double(firstRamp.next(toward: 1, hostTime: hostTime(1.001)))
        suite.expect(dropped > 1 && dropped < 4, "a lower correction eases out instead of jumping")
        suite.expectClose(Double(firstRamp.next(toward: 1, hostTime: hostTime(1.001 + MixerRoutingSupport.tapLevelDropDuration))), 1,
                          "a lower correction lands within its short drop")
        let risingRamp = TapLevelRamp()
        _ = risingRamp.next(toward: 1, hostTime: hostTime(1))
        let risen = Double(risingRamp.next(toward: 4, hostTime: hostTime(1.001)))
        suite.expect(risen > 1 && risen < 4, "a higher correction eases in instead of jumping")
        suite.expect(risen < 4 / dropped, "a correction rises more gently than it drops")
        suite.expectClose(Double(risingRamp.next(toward: 1.1, hostTime: hostTime(1.1))), 1.1,
                          "a cycle longer than the ramp moves all the way, never past the target")
        let rampSeconds = { (buffer: Double) -> Double in
            let ramp = TapLevelRamp()
            var elapsed = 0.0
            _ = ramp.next(toward: 1, hostTime: hostTime(1))
            repeat { elapsed += buffer } while ramp.next(toward: 4, hostTime: hostTime(1 + elapsed)) < 4 && elapsed < 1
            return elapsed
        }
        let rampDuration = MixerRoutingSupport.tapLevelRampDuration
        suite.expect([64.0, 512, 1024].allSatisfy { frames in
                        let buffer = frames / 48000
                        return (rampDuration - 0.0001...(rampDuration + buffer + 0.0001)).contains(rampSeconds(buffer))
                     },
                     "the ramp takes the same time on every buffer size, timed by the host clock")
        let reversingRamp = TapLevelRamp()
        _ = reversingRamp.next(toward: 4, hostTime: hostTime(1))
        let dip = Double(reversingRamp.next(toward: 1, hostTime: hostTime(1.001)))
        var climbed = dip
        var climbedAt = 1.001
        while climbed < 4, climbedAt < 1.1 {
            climbedAt += 0.001
            climbed = Double(reversingRamp.next(toward: 4, hostTime: hostTime(climbedAt)))
        }
        suite.expect(dip > 2 && climbed == 4
                        && climbedAt - 1.001 <= MixerRoutingSupport.tapLevelRampDuration,
                     "a no correction replaced at once by the old value dips only briefly and climbs back gently")
        let aggregateOutput: AudioObjectID = 90, innerAggregate: AudioObjectID = 91
        let knownDevices: [String: AudioObjectID] = ["tv": 40, "speakers": 41, "inner": innerAggregate]
        let devicesInside = { (subDevices: [AudioObjectID: [String]]) in
            { (output: AudioObjectID) in subDevices[output] ?? [] }
        }
        let outputDevices = { (output: AudioObjectID, subDevices: [AudioObjectID: [String]]) in
            MixerRoutingSupport.outputDevices(of: output, subDeviceUIDs: devicesInside(subDevices),
                                              deviceForUID: { knownDevices[$0] })
        }
        suite.expect(outputDevices(aggregateOutput, [aggregateOutput: ["tv", "speakers"]]) == [40, 41],
                     "an aggregate output lists the devices inside it, found by UID")
        suite.expect(outputDevices(aggregateOutput, [aggregateOutput: ["tv", "gone"]]) == [40],
                     "a device missing from an aggregate is left out")
        suite.expect(outputDevices(41, [:]) == [41], "a plain output lists itself")
        suite.expect(outputDevices(aggregateOutput, [aggregateOutput: ["gone"]]) == [aggregateOutput],
                     "an aggregate whose devices cannot be found keeps its own ID, which never keeps a correction")
        suite.expect(outputDevices(aggregateOutput, [aggregateOutput: ["inner", "speakers"],
                                                     innerAggregate: ["tv"]]) == [40, 41],
                     "an aggregate inside an aggregate lists the devices inside it too")
        suite.expect(outputDevices(aggregateOutput, [aggregateOutput: ["inner"], innerAggregate: ["inner"]])
                        == [innerAggregate],
                     "an aggregate nested without end stops at a depth and keeps an ID no app lists")
        suite.expect(MixerRoutingSupport.enginesKeepingTheirOutput(
                        engineOutputs: ["followsDefault": "tv", "pinned": "tv", "airplay": "airplay", "gone": "tv"],
                        targets: ["followsDefault": "speakers", "pinned": "tv", "airplay": "airplay"])
                        == ["pinned", "airplay"],
                     "a change reads at once only the engines kept on their output, a pinned one included")
        suite.expect(MixerRoutingSupport.stereoStreamChannels(streamChannels: [8],
                                                              preferredLeftChannel: 1) == 8,
                     "a single stream output reports all of its channels")
        suite.expect(MixerRoutingSupport.stereoStreamChannels(streamChannels: [2, 6],
                                                              preferredLeftChannel: 3) == 6,
                     "the stream holding the preferred stereo pair decides")
        suite.expect(MixerRoutingSupport.stereoStreamChannels(streamChannels: [2, 6],
                                                              preferredLeftChannel: 1) == 2,
                     "a stereo pair in the first stream ignores the wider one after it")
        suite.expect(MixerRoutingSupport.stereoStreamChannels(streamChannels: [0, 4],
                                                              preferredLeftChannel: 1) == 4,
                     "a stream without channels is skipped")
        suite.expect(MixerRoutingSupport.stereoStreamChannels(streamChannels: [2],
                                                              preferredLeftChannel: 9) == 2,
                     "a stereo pair outside every stream falls back to the first stream")
        // Listener registrations are named by number, so a callback that
        // arrives late finds nothing once its owner forgot it or went away.
        final class ListenerOwner {}
        var listenerOwner: ListenerOwner? = ListenerOwner()
        let firstClient = AudioListenerClients.reserve(for: listenerOwner!)
        let secondClient = AudioListenerClients.reserve(for: listenerOwner!)
        suite.expect(firstClient != secondClient
                     && AudioListenerClients.owner(of: firstClient) === listenerOwner,
                     "each listener registration gets its own number that leads back to its owner")
        AudioListenerClients.forget(firstClient)
        suite.expect(AudioListenerClients.owner(of: firstClient) == nil
                     && AudioListenerClients.owner(of: secondClient) === listenerOwner,
                     "a forgotten registration finds nothing while the others still do")
        listenerOwner = nil
        suite.expect(AudioListenerClients.owner(of: secondClient) == nil,
                     "a listener registration never keeps its owner alive")
        AudioListenerClients.forget(secondClient)
        suite.expect(AudioListenerClients.owner(of: nil) == nil,
                     "a callback without a client finds nothing")
        let listenerChanges = MixerRoutingSupport.listenerChanges(listened: Set([1, 2, 3]),
                                                                  wanted: Set([2, 3, 4]))
        suite.expect(listenerChanges.add == [4] && listenerChanges.remove == [1],
                     "following the process list touches only the processes that arrived or left")
        let steadyListeners = MixerRoutingSupport.listenerChanges(listened: Set([5, 6]),
                                                                  wanted: Set([6, 5]))
        suite.expect(steadyListeners.add.isEmpty && steadyListeners.remove.isEmpty,
                     "processes still present keep their listeners")
        suite.expect(MixerRoutingSupport.stereoStreamChannels(streamChannels: [],
                                                              preferredLeftChannel: 1) == nil,
                     "an output without streams reports nothing")

        suite.expect(MixerRoutingSupport.shouldShowApp(isPlaying: false,
                                                 volume: 1,
                                                 selectedOutputDeviceUID: nil,
                                                 hideInactiveApps: false),
               "the inactive-app filter changes nothing until the user enables it")
        suite.expect(!MixerRoutingSupport.shouldShowApp(isPlaying: false,
                                                  volume: 1,
                                                  selectedOutputDeviceUID: nil,
                                                  hideInactiveApps: true),
               "an idle uncustomized mixer app can be hidden")
        suite.expect(MixerRoutingSupport.shouldShowApp(isPlaying: true,
                                                 volume: 1,
                                                 selectedOutputDeviceUID: nil,
                                                 hideInactiveApps: true),
               "a playing mixer app remains visible")
        suite.expect(MixerRoutingSupport.shouldShowApp(isPlaying: false,
                                                 volume: 0.75,
                                                 selectedOutputDeviceUID: nil,
                                                 hideInactiveApps: true)
                && MixerRoutingSupport.shouldShowApp(isPlaying: false,
                                                     volume: 1,
                                                     selectedOutputDeviceUID: "ExternalDisplay",
                                                     hideInactiveApps: true),
               "custom volume and output choices keep inactive mixer apps visible")

        // Issue #296. A tap mutes the app on the real output, so which build
        // may be installed, when an engine is allowed to go away and who may
        // be tapped at all decide whether an app suddenly plays at full
        // volume, plays twice as loud, or goes silent.
        suite.expect(!MixerRoutingSupport.rowMayBeTapped(savedVolume: nil,
                                                   savedRouteUID: nil,
                                                   defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "an app with no saved volume and no saved route is never tapped")
        suite.expect(!MixerRoutingSupport.rowMayBeTapped(savedVolume: 1,
                                                   savedRouteUID: nil,
                                                   defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "a row saved at 100 percent is never tapped")
        suite.expect(MixerRoutingSupport.rowMayBeTapped(savedVolume: nil,
                                                   savedRouteUID: "BuiltInSpeakerDevice",
                                                   defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "a user-selected device is a routing request even when it is already the default")
        suite.expect(MixerRoutingSupport.rowMayBeTapped(savedVolume: 0.4,
                                                  savedRouteUID: nil,
                                                  defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "a row the user turned down is tapped")
        suite.expect(MixerRoutingSupport.rowMayBeTapped(savedVolume: nil,
                                                  savedRouteUID: "ExternalDisplay",
                                                  defaultOutputDeviceUID: "BuiltInSpeakerDevice"),
               "a row routed to another output is tapped")

        let buildTarget = MixerEngineRecovery.Configuration(objects: [41], outputDeviceUID: "speakers")
        var mixerBuilds = MixerEngineBuilds()
        suite.expect(mixerBuilds.isEmpty, "a mixer with nothing being built has no builds in flight")
        // No real token is ever negative, so the sentinel cannot pass a check.
        let firstBuild = mixerBuilds.begin("com.example.Player", configuration: buildTarget, volume: 2)?.token ?? -1
        suite.expect(firstBuild > 0, "the first engine build for a row starts")
        suite.expect(mixerBuilds.begin("com.example.Player", configuration: buildTarget, volume: 2)?.token == nil,
               "a second engine build for the same row is refused while one is in flight")
        suite.expect(mixerBuilds.isCurrent("com.example.Player", token: firstBuild),
               "a build that nothing invalidated is the one to install")
        mixerBuilds.finish("com.example.Player", token: firstBuild)
        suite.expect(mixerBuilds.isEmpty,
               "finishing a build frees the row for the next one")
        let staleBuild = mixerBuilds.begin("com.example.Player", configuration: buildTarget, volume: 2)?.token ?? -1
        mixerBuilds.invalidateAll()
        suite.expect(!mixerBuilds.isCurrent("com.example.Player", token: staleBuild),
               "an engine build that lands after everything was invalidated is discarded")
        let freshBuild = mixerBuilds.begin("com.example.Player", configuration: buildTarget, volume: 2)?.token ?? -1
        suite.expect(freshBuild > 0 && freshBuild != staleBuild
               && mixerBuilds.isCurrent("com.example.Player", token: freshBuild),
               "the build started after an invalidation is the one to install")
        mixerBuilds.finish("com.example.Player", token: staleBuild)
        suite.expect(mixerBuilds.isCurrent("com.example.Player", token: freshBuild),
               "a stale build landing late leaves the current build alone")
        var manyBuilds = MixerEngineBuilds()
        let firstRow = manyBuilds.begin("com.example.Player", configuration: buildTarget, volume: 2)?.token ?? -1
        let secondRow = manyBuilds.begin("com.example.Radio", configuration: buildTarget, volume: 2)?.token ?? -1
        manyBuilds.invalidateAll()
        suite.expect(manyBuilds.isEmpty,
               "invalidating clears every engine build in flight")
        suite.expect(!manyBuilds.isCurrent("com.example.Player", token: firstRow)
               && !manyBuilds.isCurrent("com.example.Radio", token: secondRow),
               "one invalidation makes every row's build in flight stale")

        var mixerRecovery = MixerEngineRecovery()
        let firstAudioPath = MixerEngineRecovery.Configuration(objects: [41],
                                                                outputDeviceUID: "speaker-a")
        suite.expect(mixerRecovery.allowsBuild("player", configuration: firstAudioPath),
               "a new mixer audio path may build")
        suite.expect(mixerRecovery.recordFailure("player", configuration: firstAudioPath),
               "a dead mixer engine gets one replacement")
        suite.expect(mixerRecovery.allowsBuild("player", configuration: firstAudioPath),
               "the one replacement may build")
        suite.expect(!mixerRecovery.recordFailure("player", configuration: firstAudioPath)
               && !mixerRecovery.allowsBuild("player", configuration: firstAudioPath),
               "the same dead replacement stays untapped instead of muting forever")
        let changedAudioPath = MixerEngineRecovery.Configuration(objects: [42],
                                                                  outputDeviceUID: "speaker-a")
        suite.expect(mixerRecovery.allowsBuild("player", configuration: changedAudioPath),
               "a new audio object gets its own recovery attempt")
        mixerRecovery.clear("player")
        suite.expect(mixerRecovery.allowsBuild("player", configuration: firstAudioPath),
               "an explicit mixer change re-enables the audio path")

        var refreshes = MixerRefreshCoordinator()
        suite.expect(!refreshes.isReading, "a mixer that is not reading the audio devices holds no slot")
        // No real generation is ever negative, so the sentinel cannot pass.
        let firstRefresh = refreshes.begin() ?? -1
        suite.expect(firstRefresh > 0 && refreshes.isReading, "the first refresh takes the slot")
        suite.expect(refreshes.begin() == nil,
               "a second refresh is refused while one is still reading the audio devices")
        suite.expect(refreshes.takeRepeatRequest(),
               "the refused refresh is remembered so nothing asked for is lost")
        suite.expect(!refreshes.takeRepeatRequest(),
               "a remembered refresh runs once, not on every landing")
        suite.expect(refreshes.finish(firstRefresh), "the refresh that owns the slot publishes what it read")
        suite.expect(!refreshes.isReading, "finishing a refresh frees the slot for the next one")
        let secondRefresh = refreshes.begin() ?? -1
        suite.expect(secondRefresh > firstRefresh, "generations move forward, never repeat")
        suite.expect(!refreshes.finish(firstRefresh),
               "a refresh from an older generation never publishes")
        suite.expect(refreshes.isReading,
               "an older refresh landing late leaves the current one holding the slot")
        suite.expect(refreshes.finish(secondRefresh), "the current refresh still publishes after that")

        var discarded = MixerRefreshCoordinator()
        let staleRefresh = discarded.begin() ?? -1
        _ = discarded.begin()
        discarded.discardInFlight()
        suite.expect(!discarded.isReading, "discarding what is in flight frees the slot at once")
        suite.expect(!discarded.finish(staleRefresh),
               "a refresh reading while the output changed publishes nothing")
        suite.expect(!discarded.takeRepeatRequest(),
               "discarding also drops the repeat request, since a fresh refresh follows it")
        let afterDiscard = discarded.begin() ?? -1
        suite.expect(afterDiscard > staleRefresh && discarded.finish(afterDiscard),
               "the refresh started after a discard is the one that publishes")

        suite.expect(MixerRoutingSupport.engineTeardownDelay(hasAudioObjects: true,
                                                       lastChangeAt: nil,
                                                       now: 100) == nil,
               "a row that still has audio is never left waiting for its tap")
        suite.expect(MixerRoutingSupport.engineTeardownDelay(hasAudioObjects: true,
                                                       lastChangeAt: 99.9,
                                                       now: 100) == nil,
               "a row that got its audio back is handled at once")
        suite.expect(MixerRoutingSupport.engineTeardownDelay(hasAudioObjects: false,
                                                       lastChangeAt: nil,
                                                       now: 100,
                                                       window: 0.2) == 0.2,
               "a row that just lost its audio objects keeps its tap for one window")
        suite.expectClose(MixerRoutingSupport.engineTeardownDelay(hasAudioObjects: false,
                                                            lastChangeAt: 99.95,
                                                            now: 100,
                                                            window: 0.2) ?? -1,
                    0.15,
                    "repeated churn in one window waits out the remainder instead of acting again")
        suite.expect(MixerRoutingSupport.engineTeardownDelay(hasAudioObjects: false,
                                                       lastChangeAt: 99.5,
                                                       now: 100,
                                                       window: 0.2) == nil,
               "a row still without audio after the window loses its tap")
        suite.expect(MixerRoutingSupport.engineTeardownDelay(hasAudioObjects: false,
                                                       lastChangeAt: 101,
                                                       now: 100,
                                                       window: 0.2) == 0.2,
               "a clock that jumps backwards falls back to a full window")

        // Render health of a live engine (issue #341): a tap whose aggregate
        // stopped rendering after wake keeps muting the app and must be caught.
        typealias RenderLook = MixerRoutingSupport.EngineRenderObservation
        suite.expect(MixerRoutingSupport.engineRenderVerdict(previous: RenderLook(cycles: 7, at: 90),
                                                       cycles: 7,
                                                       isPlaying: false,
                                                       now: 100) == nil,
               "a silent app gives no render verdict and clears the observation")
        suite.expect(MixerRoutingSupport.engineRenderVerdict(previous: nil,
                                                       cycles: 7,
                                                       isPlaying: true,
                                                       now: 100,
                                                       window: 1.5)
               == .note(RenderLook(cycles: 7, at: 100), recheckAfter: 1.5),
               "the first look notes the count and schedules a conclusive recheck")
        suite.expect(MixerRoutingSupport.engineRenderVerdict(previous: RenderLook(cycles: 7, at: 100),
                                                       cycles: 9,
                                                       isPlaying: true,
                                                       now: 100.4,
                                                       window: 1.5)
               == .note(RenderLook(cycles: 9, at: 100.4), recheckAfter: 1.5),
               "an advancing count keeps checking for a later stall without a HAL event")
        suite.expect(MixerRoutingSupport.engineRenderVerdict(previous: RenderLook(cycles: 7, at: 100),
                                                       cycles: 7,
                                                       isPlaying: true,
                                                       now: 100.5,
                                                       window: 1.5)
               == .stalled(recheckAfter: 1.0),
               "a count at rest inside the window waits out the remainder")
        suite.expect(MixerRoutingSupport.engineRenderVerdict(previous: RenderLook(cycles: 7, at: 100),
                                                       cycles: 7,
                                                       isPlaying: true,
                                                       now: 102,
                                                       window: 1.5) == .wedged,
               "a count at rest for the whole window while the app plays is wedged")
        suite.expect(MixerRoutingSupport.engineRenderVerdict(previous: RenderLook(cycles: 7, at: 101),
                                                       cycles: 7,
                                                       isPlaying: true,
                                                       now: 100,
                                                       window: 1.5)
               == .stalled(recheckAfter: 1.5),
               "a clock that jumps backwards waits a full window before judging")

        // Drive only the checks requested by the watchdog, with no HAL events
        // or user interaction. A stream that worked first must still recover
        // when it later freezes, and pausing must stop the checks.
        do {
            var previous: RenderLook?
            var nextCheck: Double? = 0
            var detectedStall = false
            for cycles: UInt64 in [10, 20, 30, 30] {
                guard let now = nextCheck else { break }
                let verdict = MixerRoutingSupport.engineRenderVerdict(
                    previous: previous, cycles: cycles, isPlaying: true, now: now)
                nextCheck = nil
                switch verdict {
                case .note(let observation, let delay):
                    previous = observation
                    nextCheck = now + delay
                case .stalled(let delay):
                    nextCheck = now + delay
                case .wedged:
                    detectedStall = true
                case nil:
                    break
                }
            }
            suite.expect(detectedStall,
                         "scheduled checks catch a stream freezing after successful playback")
            suite.expect(MixerRoutingSupport.engineRenderVerdict(
                previous: previous, cycles: 30, isPlaying: false, now: 100) == nil,
                         "pausing after successful playback stops render checks")
        }

        // The wedged tap that verdict tears down is also the one whose
        // `AudioHardwareDestroyProcessTap` parks inside the HAL. Serialized,
        // that one parked call held every later engine's aggregate and tap
        // alive behind it; unbounded, each one strands a worker of the shared
        // pool, which is issue #971's exhaustion. Read as source text because
        // the engine lives in a file the test target does not compile.
        let mixerCode = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Audio/AppVolumeMixer.swift",
            encoding: .utf8)) ?? ""
        let teardownQueueSetup = mixerCode.range(of: "let teardownQueue").flatMap { start in
            mixerCode.range(of: "}()", range: start.upperBound..<mixerCode.endIndex)
                .map { String(mixerCode[start.upperBound..<$0.lowerBound]) }
        } ?? ""
        suite.expect(teardownQueueSetup.contains("maxConcurrentOperationCount"),
               "engine teardown runs on a queue with a concurrency bound, not one thread and not one per engine")
        suite.expect(mixerCode.contains("keepsTapAtUnity(app, engine: engine) {")
                     && mixerCode.contains("guard appNeedsEngine(app) || (keepsAtUnity && !clockIsGone) else {"),
                     "both routing and reconcile keep a playing app's tap at 100%")
        suite.expect(mixerCode.contains("let gain = box.value * ramp.next(toward: compensation.value, hostTime: now.pointee.mHostTime)")
                     && mixerCode.contains("let currentGain = box.value * ramp.next(toward: compensation.value, hostTime: now.pointee.mHostTime)")
                     && mixerCode.components(separatedBy: "let ramp = TapLevelRamp()").count == 3,
                     "both engines give back the level the tap's mixdown took, eased")
        suite.expect(mixerCode.contains("var gain: Float { MixerRoutingSupport.gain(forVolume: routedVolume) }")
                     && mixerCode.components(separatedBy: "gainBox: build.gainBox").count == 3
                     && !mixerCode.contains("Float(app.volume)")
                     && !mixerCode.contains("Float(latestApp.volume)"),
                     "both engines use the current slider curve and the pending build's gain box")
        suite.expect(mixerCode.contains("static let maxVolume: Double = 2.0")
                     && mixerCode.components(separatedBy: "gainBox.value = MixerRoutingSupport.engineGain(newValue)").count == 3
                     && mixerCode.components(separatedBy: "self.gainBox = gainBox").count == 3
                     && !mixerCode.contains("Float(AppVolumeMixer.maxVolume)"),
                     "every engine retains its bounded starting gain and clamps subsequent writes")
        let levelWatch = mixerCode.range(of: "final class LevelCompensationWatch")
            .flatMap { start in
                mixerCode.range(of: "\n}\n", range: start.upperBound..<mixerCode.endIndex)
                    .map { String(mixerCode[start.upperBound..<$0.lowerBound]) }
            } ?? ""
        suite.expect(levelWatch.contains("mSelector: kAudioProcessPropertyDevices")
                     && levelWatch.contains("mScope: kAudioObjectPropertyScopeOutput")
                     && mixerCode.components(separatedBy: "LevelCompensationWatch.started(objects: objects").count == 3,
                     "both engines follow the app to another output, on the scope the HAL announces it")
        let engineInits = ["init?(objects: [AudioObjectID], gainBox: MixerGainBox, outputDeviceUID: String)",
                           "init?(appID: String, objects: [AudioObjectID], gainBox: MixerGainBox, clockDeviceUID: String)"]
            .map { signature in
                mixerCode.range(of: signature).flatMap { start in
                    mixerCode.range(of: "\n    }\n", range: start.upperBound..<mixerCode.endIndex)
                        .map { String(mixerCode[start.upperBound..<$0.lowerBound]) }
                } ?? ""
            }
        let appearsInOrder = { (body: String, calls: [String]) -> Bool in
            let positions = calls.compactMap { body.range(of: $0)?.lowerBound }
            return positions.count == calls.count && positions == positions.sorted()
        }
        suite.expect(mixerCode.contains("mSelector: kAudioAggregateDevicePropertyFullSubDeviceList")
                     && mixerCode.contains("mSelector: kAudioHardwarePropertyTranslateUIDToDevice")
                     && levelWatch.contains("subDeviceUIDs: AppVolumeMixer.subDeviceUIDs(of:)")
                     && levelWatch.contains("deviceForUID: AppVolumeMixer.deviceID(forUID:)"),
                     "a paused app compares the default output's devices by UID, never by the aggregate's own objects")
        suite.expect(levelWatch.contains("firstRead.wait(timeout: .now() + Self.firstReadWait)")
                     && engineInits.allSatisfy { appearsInOrder($0, ["LevelCompensationWatch.started(",
                                                                     "AudioHardwareCreateAggregateDevice(",
                                                                     "levelWatch?.waitForFirstRead()",
                                                                     "AudioDeviceStart("]) },
                     "both engines read the level while the aggregate is built and wait for it only just before rendering")

        // The IO callback's two exits, read the same way: a cycle that never
        // found its tap must hand the device silence rather than what the HAL
        // left in the buffer (issue #326), and must leave without counting
        // itself alive — a callback that resolved no tap has done nothing for
        // the app that a callback which never ran would not have done, and
        // `tapChannels` is read once when the engine is built, so input that
        // never carried that shape never will. Ordering alone would not say
        // that: a count inside the missed-tap branch also reads as "after the
        // lookup". The branch is cut out by brace matching and the two halves
        // are checked apart.
        let mixerBody = mixerCode
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        let missedTapBrace = mixerBody
            .range(of: "MixerRender.tapBufferIndex(in: inputBuffers")
            .flatMap { mixerBody.range(of: "else {", range: $0.upperBound..<mixerBody.endIndex) }
        var missedTapBranch = ""
        var afterMissedTap = ""
        if let missedTapBrace {
            var depth = 1
            var index = missedTapBrace.upperBound
            while index < mixerBody.endIndex, depth > 0 {
                if mixerBody[index] == "{" { depth += 1 }
                if mixerBody[index] == "}" { depth -= 1 }
                index = mixerBody.index(after: index)
            }
            if depth == 0 {
                missedTapBranch = String(mixerBody[missedTapBrace.upperBound..<mixerBody.index(before: index)])
                afterMissedTap = String(mixerBody[index...])
            }
        }
        suite.expect(missedTapBranch.contains("MixerRender.silence(outputBuffers)")
               && missedTapBranch.contains("return"),
               "a callback that finds no tap silences the output before it leaves")
        suite.expect(!missedTapBranch.isEmpty && !missedTapBranch.contains("cycles.increment()"),
               "a callback that finds no tap leaves without counting a cycle")
        let framesGuard = afterMissedTap.range(of: "guard frames > 0 else")?.upperBound
        let cycleCount = afterMissedTap.range(of: "cycles.increment()")?.lowerBound
        suite.expect(framesGuard != nil && cycleCount != nil && framesGuard! < cycleCount!,
               "a cycle is counted only once the engine has handed the device audio")

        // A refresh pass has to publish and reconcile the volumes resolved when it
        // lands, not the ones captured when it was requested. The pass lives in a
        // class the contracts cannot instantiate, so its body is read as text.
        let applyBody = mixerBody
            .range(of: "private func apply(_ snapshot: RefreshSnapshot, generation: Int) {")
            .flatMap { start in
                mixerBody.range(of: "\n    }\n", range: start.upperBound..<mixerBody.endIndex)
                    .map { String(mixerBody[start.upperBound..<$0.lowerBound]) }
            } ?? ""
        suite.expect(appearsInOrder(applyBody, ["var next = applyingCurrentVolumes(to: readApps)", "apps = next",
                                                "reconcileEngines(with: next)"]),
                     "a refresh pass publishes and reconciles the current saved volumes, not the ones captured at request time")

        let identifiedRow = MixerRoutingSupport.rowIdentity(bundleIdentifier: "com.example.Player",
                                                           ownerPid: 501,
                                                           displayName: "Player")
        suite.expect(identifiedRow.rowID == "com.example.Player"
               && identifiedRow.persistenceID == "com.example.Player",
               "an app with a bundle id keeps it as both row and storage identity")
        let namedRow = MixerRoutingSupport.rowIdentity(bundleIdentifier: nil,
                                                       ownerPid: 501,
                                                       displayName: "Retro Game")
        let otherNamedRow = MixerRoutingSupport.rowIdentity(bundleIdentifier: nil,
                                                            ownerPid: 502,
                                                            displayName: "Retro Game")
        suite.expect(namedRow.persistenceID == "Retro Game",
               "an app without a bundle id saves its volume under its display name, the same key older versions used")
        suite.expect(!namedRow.rowID.isEmpty && namedRow.rowID != otherNamedRow.rowID,
               "two same-named processes without a bundle id stay separate rows")
        let namelessRow = MixerRoutingSupport.rowIdentity(bundleIdentifier: nil,
                                                          ownerPid: 501,
                                                          displayName: nil)
        suite.expect(!namelessRow.rowID.isEmpty && namelessRow.persistenceID == nil,
               "a process with neither bundle id nor name is still listable but stores nothing")
        suite.expect(MixerRoutingSupport.rowIdentity(bundleIdentifier: "   ",
                                               ownerPid: 501,
                                               displayName: "  ").persistenceID == nil,
               "blank identifiers are not identities")

        suite.expect(MixerRoutingSupport.restorableInputDeviceUID(originalUID: "BuiltInMicrophoneDevice",
                                                            appliedUID: "USBMicrophone",
                                                            currentUID: "USBMicrophone",
                                                            availableUIDs: ["BuiltInMicrophoneDevice",
                                                                            "USBMicrophone"])
               == "BuiltInMicrophoneDevice",
               "the microphone the system had before the app changed it is put back")
        suite.expect(MixerRoutingSupport.restorableInputDeviceUID(originalUID: "BuiltInMicrophoneDevice",
                                                            appliedUID: "USBMicrophone",
                                                            currentUID: "HeadsetMicrophone",
                                                            availableUIDs: ["BuiltInMicrophoneDevice",
                                                                            "USBMicrophone"]) == nil,
               "a microphone chosen elsewhere since is left alone")
        suite.expect(MixerRoutingSupport.restorableInputDeviceUID(originalUID: "BuiltInMicrophoneDevice",
                                                            appliedUID: "USBMicrophone",
                                                            currentUID: "USBMicrophone",
                                                            availableUIDs: ["USBMicrophone"]) == nil,
               "a microphone that is gone is not restored")
        suite.expect(MixerRoutingSupport.restorableInputDeviceUID(originalUID: nil,
                                                            appliedUID: nil,
                                                            currentUID: "USBMicrophone",
                                                            availableUIDs: ["USBMicrophone"]) == nil,
               "nothing is restored when the app never changed the microphone")
        suite.expect(MixerRoutingSupport.shouldRestoreOutputVolume(appliedVolume: 0.25, currentVolume: 0.25),
               "a volume still at the value the app set goes back to what it was")
        suite.expect(!MixerRoutingSupport.shouldRestoreOutputVolume(appliedVolume: 0.25, currentVolume: 0.6),
               "a volume changed since the app lowered it is left alone")
        suite.expect(!MixerRoutingSupport.shouldRestoreOutputVolume(appliedVolume: 0.25, currentVolume: nil),
               "a volume that cannot be read is left alone")
        suite.expect(MixerRoutingSupport.mutesOutput(atVolume: 0), "a level of zero mutes the output")
        suite.expect(MixerRoutingSupport.mutesOutput(atVolume: 0.004),
               "a level the percent labels show as 0% mutes the output")
        suite.expect(!MixerRoutingSupport.mutesOutput(atVolume: 0.005) && !MixerRoutingSupport.mutesOutput(atVolume: 1),
               "a level the percent labels show as 1% or more keeps the output audible")
        suite.expect(!MixerRoutingSupport.isHiddenFromMixer(
                    persistenceID: "com.apple.finder",
                    hiddenIDs: MixerRoutingSupport.hiddenRowIDs(hiddenApps: [:], showFinder: true)),
               "Finder shows in the mixer when enabled")
        suite.expect(MixerRoutingSupport.isHiddenFromMixer(
                    persistenceID: "com.apple.finder",
                    hiddenIDs: MixerRoutingSupport.hiddenRowIDs(hiddenApps: [:], showFinder: false)),
               "Finder can be hidden from the mixer")
        suite.expect(MixerRoutingSupport.isHiddenFromMixer(
                    persistenceID: "com.example.Player",
                    hiddenIDs: MixerRoutingSupport.hiddenRowIDs(
                        hiddenApps: ["com.example.Player": "Player"], showFinder: true)),
               "any app the user hid stays out of the mixer list")
        suite.expect(!MixerRoutingSupport.isHiddenFromMixer(
                    persistenceID: "com.example.Player",
                    hiddenIDs: MixerRoutingSupport.hiddenRowIDs(hiddenApps: [:], showFinder: false)),
               "hiding Finder leaves every other app visible")
        suite.expect(MixerRoutingSupport.isHiddenFromMixer(
                    persistenceID: "Bare Tool",
                    hiddenIDs: MixerRoutingSupport.hiddenRowIDs(
                        hiddenApps: ["Bare Tool": "Bare Tool"], showFinder: true)),
               "apps saved under a display name can be hidden too")
        suite.expect(!MixerRoutingSupport.isHiddenFromMixer(persistenceID: nil,
                                                      hiddenIDs: ["com.example.Player"]),
               "a row with nothing to remember it by is always listed")
        let hiddenSanitized = MixerRoutingSupport.sanitizedHiddenApps([
            "com.example.Player": "Player",
            "com.apple.finder": "Finder",
            "": "Nameless",
            "com.example.Silent": "",
            "com.example.Broken": 3,
        ])
        suite.expect(hiddenSanitized == ["com.example.Player": "Player"],
               "the hidden map keeps only real entries and never carries the Finder")
        suite.expect(MixerRoutingSupport.needsPersistentFinderRow(showFinder: true,
                                                            hasFinderRow: false),
               "Finder gets a persistent row before Quick Look opens")
        suite.expect(!MixerRoutingSupport.needsPersistentFinderRow(showFinder: true,
                                                             hasFinderRow: true)
                && !MixerRoutingSupport.needsPersistentFinderRow(showFinder: false,
                                                                 hasFinderRow: false),
               "Finder is never duplicated and stays absent when hidden")
        suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "us.zoom.xos", name: "zoom.us"),
               "Zoom is kept out of process-tap audio routing")
        suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "us.zoom.ZoomAutoUpdater", name: "Zoom"),
               "Zoom helper bundle ids are kept out of process-tap audio routing")
        suite.expect(!MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "com.apple.Safari", name: "Safari"),
               "regular apps remain eligible for process-tap audio routing")
        suite.expect(!MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: nil, name: "Zoomable Notes"),
               "unrelated app names are not treated as Zoom")
        suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "com.apple.logic10", name: "Logic Pro"),
               "Logic Pro is kept out of process-tap audio routing")
        suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "com.ableton.live", name: "Live"),
               "Ableton Live is kept out of process-tap audio routing")
        suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "com.steinberg.cubase13", name: "Cubase"),
               "Cubase is kept out of process-tap audio routing")
        suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "com.presonus.studioone6", name: "Studio One"),
               "Studio One is kept out of process-tap audio routing")
        suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "com.fender.studioapp", name: "Studio Pro"),
               "Studio Pro is kept out of process-tap audio routing")
        suite.expect(!MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "com.spotify.client", name: "Spotify"),
               "music players remain eligible for process-tap audio routing")
        for id in ["com.hnc.Discord", "com.hnc.Discord.helper.Renderer", "com.hnc.DiscordPTB",
                   "com.hnc.DiscordCanary", "com.hnc.DiscordDevelopment", "COM.HNC.DISCORD",
                   "com.microsoft.teams", "com.microsoft.teams2", "com.microsoft.teams2.helper"] {
            suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: id, name: "Call"),
                         "\(id) bypasses processing before any user override, preventing screen-share echo")
            suite.expect(!MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: id, name: "Call",
                                                                allowCallAppVolume: true),
                         "\(id) volume control is available after explicit opt-in")
        }
        for id in ["com.hnc.discordian", "com.microsoft.teams2000", "com.microsoft.teamspeak",
                   "com.spotify.client", "com.apple.Safari"] {
            suite.expect(!MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: id, name: "Discord"),
                         "\(id) is not blocked by a similar bundle prefix or app name")
        }
        suite.expect(!MixerRoutingSupport.needsScreenSharingProtection(bundleIdentifier: nil),
                     "an unknown process is not assumed to be a call app")
        suite.expect(MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "us.zoom.xos", name: "Zoom",
                                                            allowCallAppVolume: true)
                     && MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: "com.apple.logic10", name: "Logic Pro",
                                                               allowCallAppVolume: true),
                     "the optional call app override cannot remove permanent Zoom or DAW bypasses")
        suite.expect(MixerRoutingSupport.sanitizedCallAppVolumeIDs([
            "com.hnc.Discord", "COM.HNC.DISCORD", "com.microsoft.teams2", "com.microsoft.teams2000", "", "us.zoom.xos"
        ]) == ["com.hnc.discord", "com.microsoft.teams2"],
                     "saved opt-ins normalize bundle case, deduplicate and reject unrelated apps")
        let callSettings: [String: Any] = [DefaultsKey.mixerCallAppVolumeEnabled: ["com.hnc.discord"]]
        let callBackup = SettingsBackupSupport.payload(appVersion: "test") { callSettings[$0] }
        let restoredCalls = SettingsBackupSupport.sanitizedSettings(from: callBackup)
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.mixerCallAppVolumeEnabled)
                     && restoredCalls?[DefaultsKey.mixerCallAppVolumeEnabled] as? [String] == ["com.hnc.discord"],
                     "explicit call app volume choices round-trip through settings backup")
        for language in AppLanguage.allCases {
            let strings = MixerScreenSharingStrings.localized(language)
            suite.expect(!strings.allowVolumeControl.isEmpty && !strings.protectedCaption.isEmpty
                         && !strings.sharingWarning.isEmpty,
                         "\(language) explains call audio protection and the override")
        }
        suite.expect(MixerRoutingSupport.effectiveDeviceUID(selectedUID: "ExternalDisplay",
                                                      availableUIDs: ["BuiltInSpeakerDevice"],
                                                      defaultUID: "BuiltInSpeakerDevice") == "BuiltInSpeakerDevice",
               "missing saved output falls back to default")
        suite.expect(MixerRoutingSupport.selectedDeviceUnavailable(selectedUID: "ExternalDisplay",
                                                             availableUIDs: ["BuiltInSpeakerDevice"]),
               "missing saved output is marked unavailable without deleting the preference")
        let defaultInput = MixerRoutingSupport.resolveInputDevice(
            preferredUID: nil,
            availableUIDs: ["BuiltInMicrophoneDevice"],
            currentUID: "BuiltInMicrophoneDevice")
        suite.expect(defaultInput == MixerInputRouteResolution(effectiveUID: "BuiltInMicrophoneDevice",
                                                         selectedUnavailable: false,
                                                         shouldApplyPreferred: false),
               "no preferred input follows the current system input")
        let connectedPreferredInput = MixerRoutingSupport.resolveInputDevice(
            preferredUID: "StudioMic",
            availableUIDs: ["BuiltInMicrophoneDevice", "StudioMic"],
            currentUID: "BuiltInMicrophoneDevice")
        suite.expect(connectedPreferredInput == MixerInputRouteResolution(effectiveUID: "StudioMic",
                                                                    selectedUnavailable: false,
                                                                    shouldApplyPreferred: true),
               "connected preferred input is applied when different from current")
        let alreadyCurrentInput = MixerRoutingSupport.resolveInputDevice(
            preferredUID: "StudioMic",
            availableUIDs: ["BuiltInMicrophoneDevice", "StudioMic"],
            currentUID: "StudioMic")
        suite.expect(!alreadyCurrentInput.shouldApplyPreferred,
               "preferred input is not reapplied when already current")
        let disconnectedPreferredInput = MixerRoutingSupport.resolveInputDevice(
            preferredUID: "StudioMic",
            availableUIDs: ["BuiltInMicrophoneDevice"],
            currentUID: "BuiltInMicrophoneDevice")
        suite.expect(disconnectedPreferredInput == MixerInputRouteResolution(effectiveUID: "BuiltInMicrophoneDevice",
                                                                       selectedUnavailable: true,
                                                                       shouldApplyPreferred: false),
               "missing preferred input falls back visually without deleting preference")
        do {
            let original = ["app.a", "app.b", "app.c", "app.d"]
            var layout = MixerAppArrangement()
            suite.expect(layout.ordered(original, identity: { $0 }) == original,
                   "mixer keeps alphabetical input until the user arranges it")
            layout.move("app.c", offset: -1, visibleIDs: original)
            let arranged = ["app.a", "app.c", "app.b", "app.d"]
            suite.expect(layout.ordered(original, identity: { $0 }) == arranged,
                   "mixer moves an app to its chosen position")
            let reopened = MixerAppArrangement(rawValue: layout.rawValue)
            suite.expect(reopened.ordered(["app.a", "app.b", "app.d"], identity: { $0 }) == ["app.a", "app.b", "app.d"]
                   && reopened.ordered(original, identity: { $0 }) == arranged,
                   "closing and reopening an app or mixer preserves its position")
            layout.move("app.d", offset: -1, visibleIDs: ["app.a", "app.b", "app.d"])
            suite.expect(layout.ordered(original, identity: { $0 }) == ["app.a", "app.c", "app.d", "app.b"],
                   "reordering live rows preserves the slot of a closed or hidden app")
            layout.togglePin("app.b")
            layout.togglePin("app.d")
            suite.expect(layout.ordered(original, identity: { $0 }) == ["app.d", "app.b", "app.a", "app.c"],
                   "pinned apps lead the list while keeping their chosen order")
            layout.move("app.b", offset: -1, visibleIDs: layout.ordered(original, identity: { $0 }))
            suite.expect(layout.ordered(original, identity: { $0 }) == ["app.b", "app.d", "app.a", "app.c"],
                   "pinned apps can be rearranged independently")
            suite.expect(layout.neighbor(of: "app.d", offset: 1, visibleIDs: ["app.b", "app.d", "app.a", "app.c"]) == nil
                   && layout.neighbor(of: "app.a", offset: -1, visibleIDs: ["app.b", "app.d", "app.a", "app.c"]) == nil,
                   "reordering does not cross the pinned boundary")
            let saved = layout
            layout.move("missing", offset: -1, visibleIDs: original)
            suite.expect(layout == saved, "a vanished row cannot overwrite the saved arrangement")
            layout.togglePin("app.b")
            suite.expect(!layout.isPinned("app.b") && layout.isPinned("app.d"), "unpinning affects only the chosen app")
            suite.expect(layout.ordered(original + ["app.e"], identity: { $0 }).last == "app.e",
                   "new apps follow the remembered order")
            var dragged = MixerAppArrangement()
            dragged.move("app.a", to: "app.d", after: true, visibleIDs: original)
            suite.expect(dragged.ordered(original, identity: { $0 }) == ["app.b", "app.c", "app.d", "app.a"],
                   "one drag can insert the first app below the last app")
            dragged.move("app.a", to: "app.b", after: false,
                         visibleIDs: dragged.ordered(original, identity: { $0 }))
            suite.expect(dragged.ordered(original, identity: { $0 }) == original,
                   "one drag can insert an app above the first row")
            dragged.move("app.d", to: "app.a", after: false, visibleIDs: ["app.a", "app.c", "app.d"])
            suite.expect(dragged.ordered(original, identity: { $0 }) == ["app.d", "app.b", "app.a", "app.c"],
                   "a long drag leaves a closed app's remembered slot intact")
            let beforeInvalidDrop = dragged
            dragged.move("app.a", to: "missing", after: false, visibleIDs: original)
            dragged.move("missing", to: "app.a", after: true, visibleIDs: original)
            dragged.move("app.a", to: "app.a", after: false, visibleIDs: original)
            suite.expect(dragged == beforeInvalidDrop, "missing or same-row drop targets do not change preferences")
            dragged.togglePin("app.d")
            let beforeCrossGroupDrop = dragged
            dragged.move("app.a", to: "app.d", after: false, visibleIDs: original)
            suite.expect(dragged == beforeCrossGroupDrop, "dragging does not silently pin or unpin an app")
            let malformed = MixerAppArrangement(rawValue: "invalid")
            suite.expect(malformed == MixerAppArrangement(), "invalid saved arrangement falls back safely")
            let duplicate = MixerAppArrangement(rawValue: #"{"order":["app.b","app.b","","app.a"],"pinned":["app.b","app.b",""]}"#)
            suite.expect(duplicate.order == ["app.b", "app.a"] && duplicate.pinned == ["app.b"],
                   "restored arrangement removes duplicate and empty identities")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.mixerAppArrangement] as? String == ""
                   && SettingsBackupSupport.exportKeys().contains(DefaultsKey.mixerAppArrangement),
                   "mixer arrangement is opt-in and included in settings backups")
            let payload = SettingsBackupSupport.payload(appVersion: "test") { key in
                key == DefaultsKey.mixerAppArrangement ? saved.rawValue : nil
            }
            let data = try? PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
            let plist = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
            let restored = plist.flatMap { SettingsBackupSupport.sanitizedSettings(from: $0) }
            let restoredLayout = MixerAppArrangement(rawValue: restored?[DefaultsKey.mixerAppArrangement] as? String ?? "")
            suite.expect(restoredLayout == saved && restoredLayout.ordered(original, identity: { $0 }) == ["app.b", "app.d", "app.a", "app.c"],
                   "export and import preserve both pins and positions, including absent apps")
            suite.expect(!SettingsBackupSupport.valueLooksRight(DefaultsKey.mixerAppArrangement, ["invalid"]),
                   "backup rejects an arrangement with the wrong storage type")
        }

        suite.expect(MixerRoutingSupport.displayOrderedBefore(name: "Music", id: "com.apple.Music",
                                                        otherName: "Safari", otherID: "com.apple.Safari"),
               "mixer rows order by display name")
        suite.expect(MixerRoutingSupport.displayOrderedBefore(name: "safari", id: "a",
                                                        otherName: "Safari", otherID: "b")
                   && !MixerRoutingSupport.displayOrderedBefore(name: "Safari", id: "b",
                                                                otherName: "safari", otherID: "a"),
               "mixer rows with equal names order deterministically by id")
        suite.expect(MixerRoutingSupport.deviceDisplayOrderedBefore(isDefault: true, name: "Zeta", uid: "z",
                                                              otherIsDefault: false, otherName: "Alpha",
                                                              otherUID: "a"),
               "the default device orders before any other device")
        suite.expect(MixerRoutingSupport.deviceDisplayOrderedBefore(isDefault: false, name: "AirPods Pro", uid: "aa",
                                                              otherIsDefault: false, otherName: "AirPods Pro",
                                                              otherUID: "bb")
                   && !MixerRoutingSupport.deviceDisplayOrderedBefore(isDefault: false, name: "AirPods Pro",
                                                                      uid: "bb",
                                                                      otherIsDefault: false,
                                                                      otherName: "AirPods Pro",
                                                                      otherUID: "aa"),
               "identically named devices order deterministically by uid")

        // MARK: Boost limiter (issue #326)

        // A boost above 100% used to clamp overshooting samples, flattening
        // every peak into crackle. The limiter must cap peaks without touching
        // audio that already fits, and its gain must ride across buffers.

        func sine(amplitude: Float, frames: Int, channels: Int = 1) -> [Float] {
            var samples = [Float](repeating: 0, count: frames * channels)
            for frame in 0..<frames {
                let value = amplitude * Float(sin(2 * Double.pi * 440 * Double(frame) / 48000))
                for channel in 0..<channels { samples[frame * channels + channel] = value }
            }
            return samples
        }
        func limited(_ samples: [Float], channels: Int = 1,
                     release: Float = BoostLimiter.release(sampleRate: 48000),
                     with limiter: inout BoostLimiter) -> [Float] {
            var output = samples
            output.withUnsafeMutableBufferPointer { buffer in
                limiter.process(buffer.baseAddress!,
                                frames: samples.count / channels,
                                channels: channels,
                                release: release)
            }
            return output
        }

        var quietLimiter = BoostLimiter()
        let quiet = sine(amplitude: 0.6, frames: 4800)
        suite.expect(limited(quiet, with: &quietLimiter) == quiet,
               "audio inside the ceiling passes through bit-identical")

        var loudLimiter = BoostLimiter()
        let loud = limited(sine(amplitude: 1.5, frames: 9600), with: &loudLimiter)
        suite.expect(loud.allSatisfy { abs($0) <= BoostLimiter.ceiling + 0.0001 },
               "boosted peaks never leave the ceiling")
        let steady = loud.dropFirst(4800)
        let pinned = steady.filter { abs($0) >= BoostLimiter.ceiling - 0.001 }.count
        suite.expect(pinned < steady.count / 5,
               "the limiter rides the level instead of flattening the wave into clipping")

        var recoveryLimiter = BoostLimiter()
        _ = limited(sine(amplitude: 1.5, frames: 4800), with: &recoveryLimiter)
        let afterLoud = limited(sine(amplitude: 0.5, frames: 48000), with: &recoveryLimiter)
        suite.expect(afterLoud.prefix(480).max()! < 0.45,
               "right after a loud stretch the gain is still turned down")
        suite.expect(afterLoud.suffix(4800).max()! > 0.499,
               "the gain recovers to unity once the audio gets quiet")

        var wholeLimiter = BoostLimiter()
        var chunkedLimiter = BoostLimiter()
        let long = sine(amplitude: 1.5, frames: 2048)
        let whole = limited(long, with: &wholeLimiter)
        let chunked = limited(Array(long[0..<1024]), with: &chunkedLimiter)
            + limited(Array(long[1024...]), with: &chunkedLimiter)
        suite.expect(whole == chunked,
               "splitting the stream into buffers does not change the result")

        var stereoLimiter = BoostLimiter()
        var stereo = [Float](repeating: 0, count: 9600 * 2)
        for frame in 0..<9600 {
            let value = Float(sin(2 * Double.pi * 440 * Double(frame) / 48000))
            stereo[frame * 2] = 1.5 * value
            stereo[frame * 2 + 1] = 0.75 * value
        }
        let linked = limited(stereo, channels: 2, with: &stereoLimiter)
        var stereoLinked = true
        for frame in 0..<9600 where abs(linked[frame * 2 + 1] - linked[frame * 2] / 2) > 0.0001 {
            stereoLinked = false
            break
        }
        suite.expect(stereoLinked,
               "both channels of a frame share one gain so the stereo image stays put")

        var lookaheadInput = sine(amplitude: 1.5, frames: 9600)
        let lookahead = BoostLookaheadLimiter(channels: 1)
        _ = lookaheadInput.withUnsafeMutableBufferPointer { buffer in
            lookahead.process(buffer.baseAddress!, frames: buffer.count, channels: 1,
                              release: BoostLimiter.release(sampleRate: 48000))
        }
        let delayedSine = Array(repeating: Float(0), count: BoostLookaheadLimiter.lookaheadFrames)
            + Array(sine(amplitude: BoostLimiter.ceiling,
                         frames: 9600 - BoostLookaheadLimiter.lookaheadFrames))
        suite.expect(lookaheadInput.allSatisfy { abs($0) <= BoostLimiter.ceiling + 0.0001 },
               "lookahead keeps every boosted sample inside the output range")
        suite.expect(zip(lookaheadInput.dropFirst(960), delayedSine.dropFirst(960)).allSatisfy {
            abs($0 - $1) < 0.0001
        }, "lookahead preserves a steady loud waveform instead of reshaping its peaks")

        var quietLookahead = sine(amplitude: 0.6, frames: 2048)
        let quietLookaheadSource = quietLookahead
        let quietLookaheadLimiter = BoostLookaheadLimiter(channels: 1)
        _ = quietLookahead.withUnsafeMutableBufferPointer { buffer in
            quietLookaheadLimiter.process(buffer.baseAddress!, frames: buffer.count, channels: 1,
                                          release: BoostLimiter.release(sampleRate: 48000))
        }
        suite.expect(Array(quietLookahead.prefix(BoostLookaheadLimiter.lookaheadFrames))
                == Array(repeating: 0, count: BoostLookaheadLimiter.lookaheadFrames)
            && Array(quietLookahead.dropFirst(BoostLookaheadLimiter.lookaheadFrames))
                == Array(quietLookaheadSource.dropLast(BoostLookaheadLimiter.lookaheadFrames)),
               "quiet routed audio stays bit-identical after the fixed lookahead delay")

        let lookaheadSource = sine(amplitude: 1.5, frames: 4096)
        var wholeLookahead = lookaheadSource
        let wholeLookaheadLimiter = BoostLookaheadLimiter(channels: 1)
        _ = wholeLookahead.withUnsafeMutableBufferPointer { buffer in
            wholeLookaheadLimiter.process(buffer.baseAddress!, frames: buffer.count, channels: 1,
                                          release: BoostLimiter.release(sampleRate: 48000))
        }
        let chunkedLookaheadLimiter = BoostLookaheadLimiter(channels: 1)
        var chunkedLookahead = [Float]()
        for sourceChunk in [Array(lookaheadSource[0..<511]),
                            Array(lookaheadSource[511..<1537]),
                            Array(lookaheadSource[1537...])] {
            var chunk = sourceChunk
            _ = chunk.withUnsafeMutableBufferPointer { buffer in
                chunkedLookaheadLimiter.process(buffer.baseAddress!, frames: buffer.count,
                                                channels: 1,
                                                release: BoostLimiter.release(sampleRate: 48000))
            }
            chunkedLookahead += chunk
        }
        suite.expect(wholeLookahead == chunkedLookahead,
               "lookahead produces the same signal across realtime buffer boundaries")

        var impulseTrain = [Float](repeating: 0.2, count: 4096)
        for frame in stride(from: 256, to: impulseTrain.count, by: 173) {
            impulseTrain[frame] = frame.isMultiple(of: 2) ? 2 : -2
        }
        let impulseLimiter = BoostLookaheadLimiter(channels: 1)
        _ = impulseTrain.withUnsafeMutableBufferPointer { buffer in
            impulseLimiter.process(buffer.baseAddress!, frames: buffer.count, channels: 1,
                                   release: BoostLimiter.release(sampleRate: 48000))
        }
        suite.expect(impulseTrain.allSatisfy { abs($0) <= BoostLimiter.ceiling + 0.0001 },
               "overlapping future peaks are attenuated before they reach the output")

        var lookaheadStereo = [Float](repeating: 0, count: 4096 * 2)
        for frame in 0..<4096 {
            let value = Float(sin(2 * Double.pi * 440 * Double(frame) / 48000))
            lookaheadStereo[frame * 2] = 1.5 * value
            lookaheadStereo[frame * 2 + 1] = 0.75 * value
        }
        let stereoLookaheadLimiter = BoostLookaheadLimiter(channels: 2)
        _ = lookaheadStereo.withUnsafeMutableBufferPointer { buffer in
            stereoLookaheadLimiter.process(buffer.baseAddress!, frames: buffer.count / 2,
                                           channels: 2,
                                           release: BoostLimiter.release(sampleRate: 48000))
        }
        suite.expect((BoostLookaheadLimiter.lookaheadFrames..<4096).allSatisfy { frame in
            abs(lookaheadStereo[frame * 2 + 1] - lookaheadStereo[frame * 2] / 2) < 0.0001
        }, "lookahead applies one gain to every channel in a frame")

        func planarLookahead(_ sources: [[Float]], capacity: Int)
            -> (handled: Bool, output: [[Float]]) {
            let frames = sources.map(\.count).min() ?? 0
            let pointers = sources.map { source -> UnsafeMutablePointer<Float> in
                let pointer = UnsafeMutablePointer<Float>.allocate(capacity: max(1, source.count))
                pointer.update(from: source, count: source.count)
                return pointer
            }
            let list = AudioBufferList.allocate(maximumBuffers: max(1, sources.count))
            for index in sources.indices {
                list[index] = AudioBuffer(
                    mNumberChannels: 1,
                    mDataByteSize: UInt32(frames * MemoryLayout<Float>.size),
                    mData: pointers[index])
            }
            let limiter = BoostLookaheadBufferListLimiter(channelCapacity: capacity)
            let handled = limiter.process(list, frames: frames,
                                          release: BoostLimiter.release(sampleRate: 48_000))
            let output = pointers.map { Array(UnsafeBufferPointer(start: $0, count: frames)) }
            pointers.forEach { $0.deallocate() }
            free(list.unsafeMutablePointer)
            return (handled, output)
        }
        // Two peaks so close to the ceiling that an attack step can
        // round away. A later peak must not delay the first one's limit.
        var nearCeiling = [Float](repeating: 0, count: 512)
        nearCeiling[0] = 0.944004
        nearCeiling[16] = -0.944005
        let planarPeaks = planarLookahead([nearCeiling], capacity: 1)
        var mixedPeaks = nearCeiling
        let mixedFrames = mixedPeaks.count
        BoostLookaheadLimiter(channels: 1).process(&mixedPeaks, frames: mixedFrames, channels: 1,
                                                   release: BoostLimiter.release(sampleRate: 44_100))
        for output in [planarPeaks.output[0], mixedPeaks] {
            let first = output[BoostLookaheadLimiter.lookaheadFrames]
            suite.expect(first > 0.9439 && output.allSatisfy { abs($0) <= BoostLimiter.ceiling },
                         "the first of two close peaks is limited on time, got \(first)")
        }
        let planarFrames = 1_024
        let planarWave = (0..<planarFrames).map {
            Float(sin(2 * Double.pi * 440 * Double($0) / 48_000))
        }
        let planarStereo = planarLookahead(
            [planarWave.map { $0 * 1.5 }, planarWave.map { $0 * 0.5 }], capacity: 2)
        suite.expect(planarStereo.handled
                && (BoostLookaheadLimiter.lookaheadFrames..<planarFrames).allSatisfy { frame in
                    abs(planarStereo.output[1][frame] - planarStereo.output[0][frame] / 3) < 0.0001
                },
               "non-interleaved stereo buffers share one lookahead gain")
        let ninePlanar = planarLookahead(
            (1...9).map { channel in
                Array(repeating: Float(channel) / 20, count: 512)
            }, capacity: 9)
        let thirtyThreePlanar = planarLookahead(
            (1...33).map { _ in Array(repeating: Float(0.2), count: 300) }, capacity: 33)
        suite.expect(ninePlanar.handled && thirtyThreePlanar.handled
                && ninePlanar.output.allSatisfy {
                    Array($0.prefix(BoostLookaheadLimiter.lookaheadFrames))
                        == Array(repeating: 0, count: BoostLookaheadLimiter.lookaheadFrames)
                },
               "lookahead keeps one latency across nine buffers and 33 channels")

        var changedChannels = [Float](repeating: 0.4, count: 16)
        let adaptableLimiter = BoostLookaheadLimiter(channels: 2)
        let changedChannelsWereHandled = changedChannels.withUnsafeMutableBufferPointer { buffer in
            adaptableLimiter.process(
                buffer.baseAddress!, frames: 8, channels: 2,
                release: BoostLimiter.release(sampleRate: 48000))
        }
        suite.expect(changedChannelsWereHandled,
               "a stream shape change reuses the preallocated lookahead storage")

        var tooManyChannels = [Float](repeating: 1.2, count: 24)
        let overflowWasHandled = tooManyChannels.withUnsafeMutableBufferPointer { buffer in
            BoostLookaheadLimiter(channels: 2).process(
                buffer.baseAddress!, frames: 8, channels: 3,
                release: BoostLimiter.release(sampleRate: 48000))
        }
        suite.expect(!overflowWasHandled && tooManyChannels.allSatisfy { $0 == 1.2 },
               "a stream larger than the preallocated capacity falls through safely")

        var fallbackLimiter = BoostLimiter()
        let fallbackLimited = limited(sine(amplitude: 1.5, frames: 480),
                                      release: BoostLimiter.release(sampleRate: 0),
                                      with: &fallbackLimiter)
        suite.expect(fallbackLimited.allSatisfy { abs($0) <= BoostLimiter.ceiling + 0.0001 },
               "an unreadable sample rate still limits at the common device rate")

        // A headset that takes the microphone for a call changes the rate the
        // device runs at while the audio path stays up. The recovery has to
        // stay the same length of time, not the same number of samples.

        /// How many seconds the gain takes to come back after a loud stretch.
        func recoverySeconds(rate: Double, release: Float) -> Double {
            var limiter = BoostLimiter()
            let step = max(Int(rate / 1000), 1)
            func tone(_ amplitude: Float, seconds: Double) -> [Float] {
                let frames = Int(rate * seconds)
                var samples = [Float](repeating: 0, count: frames)
                for frame in 0..<frames {
                    samples[frame] = amplitude * Float(sin(2 * Double.pi * 440 * Double(frame) / rate))
                }
                return samples
            }
            _ = limited(tone(1.5, seconds: 0.1), release: release, with: &limiter)
            let quiet = limited(tone(0.5, seconds: 1.0), release: release, with: &limiter)
            let peaks = stride(from: 0, to: quiet.count, by: step).map { start in
                quiet[start..<min(start + step, quiet.count)].map { abs($0) }.max() ?? 0
            }
            guard let recovered = peaks.firstIndex(where: { $0 > 0.499 }) else { return .infinity }
            return Double(recovered) / 1000
        }

        let releaseAt48k = BoostLimiter.release(sampleRate: 48000)
        let releaseAt16k = BoostLimiter.release(sampleRate: 16000)
        suite.expect(releaseAt16k < releaseAt48k,
               "a slower rate keeps less of the previous level in each sample")

        let recoveryAt48k = recoverySeconds(rate: 48000, release: releaseAt48k)
        let recoveryAt16k = recoverySeconds(rate: 16000, release: releaseAt16k)
        suite.expect(abs(recoveryAt16k - recoveryAt48k) < 0.02,
               "the gain takes the same time to come back whatever rate the device runs at")

        // The defect this replaced: the figure was worked out once when the
        // engine was built, so a device that changed rate afterwards recovered
        // at the wrong speed for as long as it kept playing.
        let staleRecovery = recoverySeconds(rate: 16000, release: releaseAt48k)
        suite.expect(staleRecovery > recoveryAt16k * 2,
               "keeping the old rate's figure after a change drags the recovery out")

        // MARK: Mixer render (issue #397)

        // The tap always hands over two interleaved channels; the device on
        // the other side does not have to match. Pouring stereo into a
        // headset's single channel used to copy every sample straight across,
        // which plays the audio an octave low and half as long.

        /// Runs `render` over freshly allocated buffers and hands back what
        /// each output buffer received, plus the frame count it reported.
        var renderedFrames = 0
        func rendered(source: [Float], sourceChannels: UInt32,
                      outputs: [(channels: UInt32, frames: Int)],
                      gain: Float = 1) -> [[Float]] {
            let sourceStorage = UnsafeMutablePointer<Float>.allocate(capacity: max(source.count, 1))
            sourceStorage.update(from: source, count: source.count)
            var storages: [UnsafeMutablePointer<Float>] = []
            let list = AudioBufferList.allocate(maximumBuffers: max(outputs.count, 1))
            for (index, output) in outputs.enumerated() {
                let count = max(output.frames * Int(output.channels), 1)
                let storage = UnsafeMutablePointer<Float>.allocate(capacity: count)
                storage.update(repeating: -99, count: count)
                storages.append(storage)
                list[index] = AudioBuffer(
                    mNumberChannels: output.channels,
                    mDataByteSize: UInt32(output.frames * Int(output.channels) * MemoryLayout<Float>.size),
                    mData: UnsafeMutableRawPointer(storage))
            }
            let buffer = AudioBuffer(
                mNumberChannels: sourceChannels,
                mDataByteSize: UInt32(source.count * MemoryLayout<Float>.size),
                mData: UnsafeMutableRawPointer(sourceStorage))
            renderedFrames = MixerRender.render(source: buffer, into: list, gain: gain)
            var results: [[Float]] = []
            for (index, output) in outputs.enumerated() {
                let count = output.frames * Int(output.channels)
                results.append(Array(UnsafeBufferPointer(start: storages[index], count: count)))
            }
            storages.forEach { $0.deallocate() }
            sourceStorage.deallocate()
            free(list.unsafeMutablePointer)
            return results
        }

        /// Positive-going zero crossings, the cheap way to hear speed change.
        func crossings(_ samples: [Float], channels: Int) -> Int {
            var count = 0
            var previous: Float = 0
            for frame in 0..<(samples.count / channels) {
                let value = samples[frame * channels]
                if previous <= 0, value > 0 { count += 1 }
                previous = value
            }
            return count
        }

        suite.expect(MixerRender.frames(bytes: 4096, channels: 2) == 512,
               "a stereo buffer of 4096 bytes carries 512 frames")
        suite.expect(MixerRender.frames(bytes: 2048, channels: 1) == 512,
               "a mono buffer of 2048 bytes carries the same 512 frames")
        suite.expect(MixerRender.frames(bytes: 4096, channels: 0) == 0,
               "a buffer with no channels carries nothing")
        let missingOutputSource = UnsafeMutablePointer<Float>.allocate(capacity: 2)
        missingOutputSource.initialize(repeating: 0.5, count: 2)
        let missingOutputList = AudioBufferList.allocate(maximumBuffers: 1)
        missingOutputList[0] = AudioBuffer(mNumberChannels: 2,
                                           mDataByteSize: 2 * UInt32(MemoryLayout<Float>.size),
                                           mData: nil)
        let missingOutputFrames = MixerRender.render(
            source: AudioBuffer(mNumberChannels: 2,
                                mDataByteSize: 2 * UInt32(MemoryLayout<Float>.size),
                                mData: missingOutputSource),
            into: missingOutputList,
            gain: 1)
        suite.expect(missingOutputFrames == 0,
               "mixer progress advances only when a destination received audio")
        missingOutputSource.deallocate()
        free(missingOutputList.unsafeMutablePointer)

        let unmappedOutputSource = UnsafeMutablePointer<Float>.allocate(capacity: 2)
        unmappedOutputSource.initialize(repeating: 0.5, count: 2)
        let unmappedOutputDestination = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        unmappedOutputDestination.initialize(to: -99)
        let unmappedOutputList = AudioBufferList.allocate(maximumBuffers: 2)
        unmappedOutputList[0] = AudioBuffer(
            mNumberChannels: 2,
            mDataByteSize: 2 * UInt32(MemoryLayout<Float>.size),
            mData: nil)
        unmappedOutputList[1] = AudioBuffer(
            mNumberChannels: 1,
            mDataByteSize: UInt32(MemoryLayout<Float>.size),
            mData: unmappedOutputDestination)
        let unmappedOutputFrames = MixerRender.render(
            source: AudioBuffer(mNumberChannels: 2,
                                mDataByteSize: 2 * UInt32(MemoryLayout<Float>.size),
                                mData: unmappedOutputSource),
            into: unmappedOutputList,
            gain: 1)
        suite.expect(unmappedOutputFrames == 0 && unmappedOutputDestination.pointee == 0,
               "a writable channel that can only receive silence does not advance mixer progress")
        unmappedOutputSource.deallocate()
        unmappedOutputDestination.deallocate()
        free(unmappedOutputList.unsafeMutablePointer)

        // MARK: Unwritten output frames (issue #326)

        // The output buffer arrives holding whatever CoreAudio last left in
        // that memory. A tap shorter than the buffer used to fill the front
        // and leave the rest, and a cycle that found no tap left the whole
        // buffer, so the device played back a fragment of older audio.
        let shortTap = rendered(source: [0.5, 0.5, 0.5, 0.5], sourceChannels: 2,
                                outputs: [(channels: 2, frames: 4)])[0]
        suite.expect(renderedFrames == 2,
               "a tap shorter than the output writes only the frames it has")
        suite.expect(shortTap == [0.5, 0.5, 0.5, 0.5, 0, 0, 0, 0],
               "the frames the tap could not fill are silenced, not left as the device found them")
        let splitTail = rendered(source: [0.5, 0.5], sourceChannels: 2,
                                 outputs: [(channels: 1, frames: 3), (channels: 1, frames: 3)])
        suite.expect(splitTail[0] == [0.5, 0, 0] && splitTail[1] == [0.5, 0, 0],
               "every buffer of a split output is silenced past the frames the tap filled")
        let staleOutput = UnsafeMutablePointer<Float>.allocate(capacity: 4)
        staleOutput.update(repeating: -99, count: 4)
        let staleList = AudioBufferList.allocate(maximumBuffers: 1)
        staleList[0] = AudioBuffer(mNumberChannels: 2,
                                   mDataByteSize: 4 * UInt32(MemoryLayout<Float>.size),
                                   mData: staleOutput)
        MixerRender.silence(staleList)
        suite.expect(Array(UnsafeBufferPointer(start: staleOutput, count: 4)) == [0, 0, 0, 0],
               "a cycle with no tap to read hands the device silence, not what it left behind")
        staleOutput.deallocate()
        free(staleList.unsafeMutablePointer)

        let toneFrames = 4800
        var toneStereo = [Float](repeating: 0, count: toneFrames * 2)
        for frame in 0..<toneFrames {
            let value = Float(sin(2 * Double.pi * 440 * Double(frame) / 48000))
            toneStereo[frame * 2] = value
            toneStereo[frame * 2 + 1] = value
        }
        let toneCrossings = crossings(toneStereo, channels: 2)

        let toMono = rendered(source: toneStereo, sourceChannels: 2,
                              outputs: [(channels: 1, frames: toneFrames)])[0]
        suite.expect(crossings(toMono, channels: 1) == toneCrossings,
               "a device with one channel plays the tapped audio at its own speed")
        var monoMatches = true
        for frame in 0..<toneFrames
        where abs(toMono[frame] - (toneStereo[frame * 2] + toneStereo[frame * 2 + 1]) / 2) > 0.0001 {
            monoMatches = false
            break
        }
        suite.expect(monoMatches, "one channel gets both sides of the stereo, averaged")

        let quieterMono = rendered(source: toneStereo, sourceChannels: 2,
                                   outputs: [(channels: 1, frames: toneFrames)], gain: 0.4)[0]
        var quieterMatches = true
        for frame in 0..<toneFrames where abs(quieterMono[frame] - toMono[frame] * 0.4) > 0.0001 {
            quieterMatches = false
            break
        }
        suite.expect(quieterMatches && quieterMono.map({ abs($0) }).max()! > 0.39,
               "the chosen volume still applies when the audio is folded to one channel")
        suite.expect(renderedFrames == toneFrames,
               "the fold reports every frame it wrote, which is what bounds the limiter")

        let toStereo = rendered(source: toneStereo, sourceChannels: 2,
                                outputs: [(channels: 2, frames: toneFrames)], gain: 0.5)[0]
        var stereoMatches = true
        for index in 0..<(toneFrames * 2) where abs(toStereo[index] - toneStereo[index] * 0.5) > 0.0001 {
            stereoMatches = false
            break
        }
        suite.expect(stereoMatches, "a stereo device still gets a plain scaled copy")

        let toSurround = rendered(source: [1, 2, 3, 4], sourceChannels: 2,
                                  outputs: [(channels: 4, frames: 2)])[0]
        suite.expect(toSurround == [1, 2, 0, 0, 3, 4, 0, 0],
               "a device with more channels than the tap fills the first pair and silences the rest")

        let split = rendered(source: [1, 2, 3, 4], sourceChannels: 2,
                             outputs: [(channels: 1, frames: 2), (channels: 1, frames: 2)])
        suite.expect(split == [[1, 3], [2, 4]],
               "a device that keeps its channels in separate buffers gets one channel each")

        let quieterSplit = rendered(source: [1, 2, 3, 4], sourceChannels: 2,
                                    outputs: [(channels: 1, frames: 2), (channels: 1, frames: 2)],
                                    gain: 0.5)
        suite.expect(quieterSplit == [[0.5, 1.5], [1, 2]],
               "the chosen volume applies to every channel a spread-out device carries")

        let quieterSurround = rendered(source: [1, 2, 3, 4], sourceChannels: 2,
                                       outputs: [(channels: 4, frames: 2)], gain: 0.5)[0]
        suite.expect(quieterSurround == [0.5, 1, 0, 0, 1.5, 2, 0, 0],
               "the chosen volume applies when the tap is spread over more channels")

        let fromMono = rendered(source: [1, 2], sourceChannels: 1,
                                outputs: [(channels: 2, frames: 2)])[0]
        suite.expect(fromMono == [1, 1, 2, 2],
               "a single-channel source is heard on both sides, not only the left")

        let shortOutput = rendered(source: [1, 2, 3, 4, 5, 6], sourceChannels: 2,
                                   outputs: [(channels: 2, frames: 2)])[0]
        suite.expect(shortOutput == [1, 2, 3, 4] && renderedFrames == 2,
               "an output buffer smaller than the tap's is filled without running past its end")

        let tapOnly = AudioBufferList.allocate(maximumBuffers: 2)
        let deviceInput = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        let tapSamples = UnsafeMutablePointer<Float>.allocate(capacity: 2)
        defer {
            deviceInput.deallocate()
            tapSamples.deallocate()
        }
        tapOnly[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 4,
                                 mData: UnsafeMutableRawPointer(deviceInput))
        tapOnly[1] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 8,
                                 mData: UnsafeMutableRawPointer(tapSamples))
        suite.expect(MixerRender.tapBufferIndex(in: tapOnly, tapChannels: 2) == 1,
               "on an output device that also records, the tap is not the first buffer")
        suite.expect(MixerRender.tapBufferIndex(in: tapOnly, tapChannels: 1) == 0,
               "the tap is picked by the shape it announced, not by its position")
        suite.expect(MixerRender.tapBufferIndex(in: tapOnly, tapChannels: 7) == nil,
               "with nothing matching the tap, the microphone is never played out of the speakers")
        tapOnly[1] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 8, mData: nil)
        suite.expect(MixerRender.tapBufferIndex(in: tapOnly, tapChannels: 2) == nil,
               "a buffer with no samples is never mistaken for the tap")
        free(tapOnly.unsafeMutablePointer)

        let lonely = AudioBufferList.allocate(maximumBuffers: 1)
        lonely[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 8,
                                mData: UnsafeMutableRawPointer(tapSamples))
        suite.expect(MixerRender.tapBufferIndex(in: lonely, tapChannels: 7) == 0,
               "an output device with nothing of its own leaves only the tap to render")
        free(lonely.unsafeMutablePointer)

        suite.expect(MixerRender.sourceChannel(for: 0, sourceChannels: 2) == 0
            && MixerRender.sourceChannel(for: 1, sourceChannels: 2) == 1,
               "stereo feeds the first two channels in order")
        suite.expect(MixerRender.sourceChannel(for: 2, sourceChannels: 2) == nil,
               "channels the tap cannot fill stay silent")
        suite.expect(MixerRender.sourceChannel(for: 1, sourceChannels: 1) == 0,
               "a single channel is copied to the right as well as to the left")

        // The panel is not compiled into this target. Pin the three attachment
        // sites for this regression instead of trying to parse arbitrary SwiftUI.
        let panel = (try? String(contentsOfFile: "Sources/Vorssaint/UI/MenuPanel/MixerSection.swift",
                                 encoding: .utf8)) ?? ""
        let notch = (try? String(contentsOfFile: "Sources/Vorssaint/UI/Notch/NotchMixerView.swift",
                                 encoding: .utf8)) ?? ""
        suite.expect([panel, notch].allSatisfy {
            $0.contains("MixerRoutingSupport.displayPercent(forAppVolume: app.volume)")
                && $0.contains("inputVolume: app.volume")
        }, "both app rows show the gain adjustment and keep the exact level when editing")
        suite.expect(panel.contains("mixer.resetVolume(for: app)")
                     && notch.components(separatedBy: "mixer.resetVolume(for: app)").count >= 3
                     && !panel.contains("mixer.setVolume(1, for: app)") && !notch.contains("mixer.setVolume(1, for: app)"),
                     "all three explicit reset controls release an unnecessary tap")
        func section(from start: String, to end: String) -> String {
            guard let lower = panel.range(of: start),
                  let upper = panel.range(of: end, range: lower.upperBound..<panel.endIndex) else { return "" }
            return String(panel[lower.upperBound..<upper.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let rowList = section(from: "private var rowList: some View {", to: "private func updateArrangement")
        suite.expect(!rowList.isEmpty && !rowList.contains(".help("),
               "the mixer row does not replace its controls' tooltips with the reorder hint")
        let icon = section(from: "ZStack(alignment: .bottomTrailing) {", to: "VStack(alignment: .leading, spacing: 5)")
        let name = section(from: "Text(app.name)", to: "if isPinned {")
        let hint = ".help(arrangementStrings.arrange)"
        suite.expect(icon.contains("ResponsibleProcess.icon(for: app.ownerPid") && icon.hasSuffix(hint)
                && !name.isEmpty && name.hasSuffix(hint)
                && panel.components(separatedBy: hint).count == 3,
               "the reorder hint remains on both the app icon and name")

        // MARK: Output slider count and assignment
        let sliders = MixerRoutingSupport.MixerOutputSliders.self

        var reads = MixerRoutingSupport.MixerOutputSliders.ReadCoordinator()
        let oldRoute = reads.begin(devices: [1, 2])
        suite.expect(reads.isCurrent(oldRoute), "a fresh captured output route may publish")
        let newRoute = reads.begin(devices: [1, 3])
        suite.expect(!reads.isCurrent(oldRoute) && reads.isCurrent(newRoute),
                     "changing a row's device rejects a stale read with the same row count")
        let newDefault = reads.begin(devices: [4, 3])
        suite.expect(!reads.isCurrent(newRoute) && reads.isCurrent(newDefault),
                     "changing the default rejects reads captured against the previous default")
        let confirmation = reads.begin(devices: [4, 3])
        suite.expect(!reads.isCurrent(newDefault) && reads.isCurrent(confirmation),
                     "a newer single-row confirmation supersedes an older all-row read")
        reads.invalidate()
        suite.expect(!reads.isCurrent(confirmation), "stopping the mixer rejects pending slider reads")

        // The count the mixer has always had, and anything below it.
        suite.expect(sliders.sanitizedCount(1, maximumCount: 6) == 1,
               "one slider is what the mixer has always shown")
        suite.expect(sliders.sanitizedCount(0, maximumCount: 6) == 1,
               "a stored zero cannot take the volume control away")
        suite.expect(sliders.sanitizedCount(-4, maximumCount: 6) == 1,
               "a negative stored count reads as one")

        // The ceiling wins over the stored count, in both directions.
        suite.expect(sliders.sanitizedCount(9, maximumCount: 3) == 3,
               "more sliders than the screen fits are capped, not refused")
        suite.expect(sliders.sanitizedCount(2, maximumCount: 0) == 1,
               "a screen measured as fitting nothing still keeps the one slider")

        // The count the screen allows grows with the space and never past the
        // hard ceiling, however tall the display reports.
        let tall = sliders.maximumCount(screenHeight: 1600, reservedHeight: 430)
        let short = sliders.maximumCount(screenHeight: 600, reservedHeight: 430)
        suite.expect(tall > short,
               "a taller screen offers more sliders (\(tall) vs \(short))")
        suite.expect(sliders.maximumCount(screenHeight: 1600, reservedHeight: 430)
            <= sliders.hardMaximumCount,
               "the ceiling holds however much room there is")
        suite.expect(sliders.maximumCount(screenHeight: 0, reservedHeight: 430)
            == sliders.hardMaximumCount,
               "an unmeasurable screen falls back to the hard ceiling")
        suite.expect(sliders.maximumCount(screenHeight: 300, reservedHeight: 430) >= 1,
               "a screen too short for a row still gets the one slider it always had")

        // Each row keeps its own output, and the rows are read independently.
        let resolved = sliders.resolvedDeviceUIDs(storedUIDs: [1: "speakers"],
                                                   count: 3,
                                                   availableUIDs: ["speakers", "headphones"])
        suite.expect(resolved.count == 3,
               "the resolved assignment always has one entry per row")
        suite.expect(resolved[0] == nil,
               "a row never assigned follows the system default")
        suite.expect(resolved[1] == "speakers",
               "a row keeps the output it was given")
        suite.expect(resolved[2] == nil,
               "the third row is its own default until it is set")

        // A device that has gone must not take the row with it.
        let missing = sliders.resolvedDeviceUIDs(storedUIDs: [1: "unplugged"],
                                                  count: 2,
                                                  availableUIDs: ["speakers"])
        suite.expect(missing[1] == nil,
               "a row whose device has gone falls back to the default instead of disappearing")

        // Storing what the user set: junk keys, rows past the count and empty
        // UIDs are dropped, and the valid ones survive.
        let stored = sliders.sanitizedStoredUIDs(["0": "speakers",
                                                  "1": "headphones",
                                                  "5": "extra",
                                                  "-2": "negative",
                                                  "bad": "nokey",
                                                  "2": "  padded  "],
                                                 count: 3)
        suite.expect(stored == [0: "speakers", 1: "headphones", 2: "padded"],
               "only rows inside the count with a usable UID are kept, got \(stored)")

        // Shrinking the count and growing it back must not resurrect a routing
        // the user could no longer see.
        let trimmed = sliders.sanitizedStoredUIDs(["0": "speakers", "1": "headphones"],
                                                  count: 1)
        suite.expect(trimmed == [0: "speakers"],
               "a row past the count is dropped when the count shrinks")

        // The whole range the panel offers has to be representable.
        for count in sliders.minimumCount...sliders.hardMaximumCount {
            suite.expect(sliders.sanitizedCount(count,
                                                 maximumCount: sliders.hardMaximumCount) == count,
                   "a count inside the range is kept as asked (\(count))")
        }

        // MARK: Slider preferences as they are persisted
        //
        // The first version of these tests covered only the pure helpers, and
        // three defects shipped green behind them: nothing checked that the
        // shrink was written back, or that measuring a screen left the stored
        // count alone. These drive the same functions the mixer calls, with a
        // real defaults store, so a regression in the persistence itself fails
        // here instead of only on a user's Mac.
        let defaults = UserDefaults.standard
        let countKey = DefaultsKey.mixerOutputSliderCount
        let devicesKey = DefaultsKey.mixerOutputSliderDevices
        let savedCount = defaults.object(forKey: countKey)
        let savedDevices = defaults.object(forKey: devicesKey)
        defer {
            if let savedCount { defaults.set(savedCount, forKey: countKey) }
            else { defaults.removeObject(forKey: countKey) }
            if let savedDevices { defaults.set(savedDevices, forKey: devicesKey) }
            else { defaults.removeObject(forKey: devicesKey) }
        }
        let storedCount = { defaults.integer(forKey: countKey) }
        let storedDevices = { defaults.dictionary(forKey: devicesKey) ?? [:] }

        // Shrinking the count has to survive on disk. A row the user can no
        // longer see is one they can no longer correct, so growing the count
        // back must not silently restore a route they never saw again.
        defaults.set(3, forKey: countKey)
        defaults.set(["0": "speakers", "1": "headphones", "2": "display"], forKey: devicesKey)
        let trimmedOnShrink = sliders.persistedDeviceUIDs(storedDevices(),
                                                           count: 1,
                                                           defaults: defaults,
                                                           key: devicesKey)
        suite.expect(trimmedOnShrink == [0: "speakers"],
               "shrinking drops the hidden rows")
        suite.expect(storedDevices().count == 1,
               "the drop is written back, not just returned, got \(storedDevices())")

        defaults.set(3, forKey: countKey)
        let grownBack = sliders.persistedDeviceUIDs(storedDevices(),
                                                     count: 3,
                                                     defaults: defaults,
                                                     key: devicesKey)
        suite.expect(grownBack == [0: "speakers"],
               "growing the count back does not resurrect a hidden route, got \(grownBack)")

        // Reconnecting a device restores the row rather than resetting it, so
        // the stored route outlives a disconnection.
        defaults.set(1, forKey: countKey)
        defaults.set(["0": "speakers"], forKey: devicesKey)
        _ = sliders.persistedDeviceUIDs(storedDevices(), count: 1,
                                         defaults: defaults, key: devicesKey)
        suite.expect((storedDevices()["0"] as? String) == "speakers",
               "a row inside the count is left alone")

        // Measuring a smaller screen shows fewer sliders but never rewrites
        // what the user chose, so a count set on a large display comes back
        // with it. Writing the clamp back lost the setting for good.
        defaults.set(12, forKey: countKey)
        suite.expect(sliders.displayedCount(stored: storedCount(), maximumCount: 8) == 8,
               "a small screen shows only what fits")
        suite.expect(storedCount() == 12,
               "reading the count for a screen does not overwrite the stored choice")
        // The same read on the display it was set for still shows all twelve.
        suite.expect(sliders.displayedCount(stored: storedCount(), maximumCount: 12) == 12,
               "the stored count returns on a display that fits it")

        defaults.set(["1": "headphones", "11": "external"], forKey: devicesKey)
        let routesOnShortScreen = sliders.sanitizedStoredUIDs(storedDevices(), count: storedCount())
        suite.expect(routesOnShortScreen[11] == "external" && storedDevices()["11"] as? String == "external",
                     "a shorter display preserves hidden device assignments along with the requested count")
        let restoredRoutes = sliders.resolvedDeviceUIDs(storedUIDs: routesOnShortScreen, count: 12,
                                                       availableUIDs: ["headphones", "external"])
        suite.expect(restoredRoutes[11] == "external",
                     "returning to a larger display restores each hidden row's device")

        // An explicit request is the one thing that writes.
        let accepted = sliders.storeCount(5, maximumCount: 8,
                                          defaults: defaults, key: countKey)
        suite.expect(accepted == 5, "a request inside the ceiling is accepted")
        suite.expect(storedCount() == 5, "an explicit request is persisted")
        let tooMany = sliders.storeCount(40, maximumCount: 8,
                                         defaults: defaults, key: countKey)
        suite.expect(tooMany == 8,
               "a request past the screen ceiling is capped, got \(tooMany)")
        suite.expect(storedCount() == 8,
               "the capped request is what gets stored, got \(storedCount())")
    }
}
