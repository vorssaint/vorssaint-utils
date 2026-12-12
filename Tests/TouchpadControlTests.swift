// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

enum TouchpadControlTests {
    static func run(_ suite: TestSuite) {
        // MARK: Catalog, availability, permissions, and destination
        suite.expect(AppFeature.touchpadControl.group == .mouseKeyboard
                && !AppFeature.touchpadControl.installedByDefault
                && AppFeature.touchpadControl.enabledKeys == [DefaultsKey.touchpadControlEnabled]
                && AppFeature.touchpadControl.permissions == [.accessibility]
                && AppFeature.touchpadControl.energyProfile == .pointer
                && AppFeature.touchpadControl.settingsDestination
                    == FeatureSettingsDestination(.mouse, sectionAnchor: .touchpadControl)
                && FeatureVisibilitySupport.features(for: .mouse).contains(.touchpadControl),
               "Touchpad Control is an opt-in Mouse & Keyboard feature anchored inside Mouse & Trackpad")

        // MARK: Defaults & sanitization
        let defaultsSuiteName = "com.vorssaint.tests.touchpad-control.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsSuiteName)!
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }

        let defaultConfig = TouchpadControlConfig.fromDefaults(defaults)
        suite.expect(defaultConfig.fingerCount == 1
                && abs(defaultConfig.edgeWidthFraction - 0.14) < 0.0001
                && defaultConfig.sensitivity == 50
                && defaultConfig.showHUD
                && defaultConfig.config(for: .right).action == .volume
                && defaultConfig.config(for: .left).action == .displayBrightness
                && defaultConfig.config(for: .bottom).action == .playbackSeek
                && defaultConfig.config(for: .top).action == .switchSpaces,
               "default edge configuration matches right=volume, left=brightness, bottom=seek, top=spaces")

        suite.expect(TouchpadControlConfig.sanitizedFingerCount(1) == 1
                && TouchpadControlConfig.sanitizedFingerCount(2) == 2
                && TouchpadControlConfig.sanitizedFingerCount(9) == 1
                && TouchpadControlConfig.sanitizedEdgeWidthPercent(0) == 14
                && TouchpadControlConfig.sanitizedEdgeWidthPercent(3) == 8
                && TouchpadControlConfig.sanitizedEdgeWidthPercent(40) == 24
                && TouchpadControlConfig.sanitizedSensitivity(0) == 50
                && TouchpadControlConfig.sanitizedSensitivity(2) == 10
                && TouchpadControlConfig.sanitizedSensitivity(200) == 100,
               "config sanitizers clamp invalid persisted numbers into supported ranges")

        // MARK: Right edge volume up & down + cursor suppression
        var tracker = TouchpadControlSupport.Tracker()
        var t: TimeInterval = 100.0
        suite.expect(tracker.process(.init(count: 1, center: (0.94, 0.30), timestamp: t), config: defaultConfig) == .none
                && tracker.suppressionMode(fingerCount: 1) == .none,
               "touchdown inside right edge arms without immediately suppressing cursor")

        t += 0.02
        let rightLock = tracker.process(.init(count: 1, center: (0.94, 0.34), timestamp: t), config: defaultConfig)
        suite.expect(rightLock == .step(edge: .right, action: .volume, direction: 1, steps: 1)
                && tracker.activeEdge == .right
                && tracker.suppressionMode(fingerCount: 1) == .cursor,
               "sliding up on extreme right locks onto right edge, steps volume up, and suppresses cursor")

        t += 0.02
        let rightDown = tracker.process(.init(count: 1, center: (0.94, 0.27), timestamp: t), config: defaultConfig)
        suite.expect(rightDown == .step(edge: .right, action: .volume, direction: -1, steps: 2),
               "sliding back down reverses volume direction with multi-step carryover")

        t += 0.02
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t), config: defaultConfig)
        suite.expect(tracker.activeEdge == nil && tracker.suppressionMode(fingerCount: 1) == .none,
               "lifting finger clears active edge and releases cursor suppression")

        // MARK: Left edge display brightness
        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.05, 0.60), timestamp: t), config: defaultConfig)
        t += 0.02
        let leftDown = tracker.process(.init(count: 1, center: (0.05, 0.56), timestamp: t), config: defaultConfig)
        suite.expect(leftDown == .step(edge: .left, action: .displayBrightness, direction: -1, steps: 1),
               "sliding down on extreme left decreases display brightness")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        // MARK: Bottom edge video seek
        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.40, 0.05), timestamp: t), config: defaultConfig)
        t += 0.02
        _ = tracker.process(.init(count: 1, center: (0.45, 0.05), timestamp: t), config: defaultConfig)
        t += 0.06
        let bottomSeek = tracker.process(.init(count: 1, center: (0.51, 0.05), timestamp: t), config: defaultConfig)
        suite.expect(bottomSeek == .step(edge: .bottom, action: .playbackSeek, direction: 1, steps: 1),
               "swiping right along extreme bottom triggers video playback seek forward")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        // MARK: Top edge Spaces switching with cooldown
        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.30, 0.94), timestamp: t), config: defaultConfig)
        t += 0.02
        _ = tracker.process(.init(count: 1, center: (0.34, 0.94), timestamp: t), config: defaultConfig)
        t += 0.02
        let spaceStep1 = tracker.process(.init(count: 1, center: (0.46, 0.94), timestamp: t), config: defaultConfig)
        suite.expect(spaceStep1 == .step(edge: .top, action: .switchSpaces, direction: 1, steps: 1),
               "swiping right along extreme top triggers next Space")
        t += 0.05
        let throttledSpace = tracker.process(.init(count: 1, center: (0.65, 0.94), timestamp: t), config: defaultConfig)
        suite.expect(throttledSpace == .none,
               "cooldown prevents Space burst while the system slide animation is running")
        t += 0.20
        _ = tracker.process(.init(count: 1, center: (0.65, 0.94), timestamp: t), config: defaultConfig)
        t += 0.20
        let spaceStep2 = tracker.process(.init(count: 1, center: (0.80, 0.94), timestamp: t), config: defaultConfig)
        suite.expect(spaceStep2 == .step(edge: .top, action: .switchSpaces, direction: 1, steps: 1),
               "after cooldown expires, banked travel switches the next Space")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        // MARK: Corner disambiguation (top-right corner resolves by first dominant axis)
        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.95, 0.95), timestamp: t), config: defaultConfig)
        t += 0.02
        _ = tracker.process(.init(count: 1, center: (0.94, 0.91), timestamp: t), config: defaultConfig)
        suite.expect(tracker.activeEdge == .right,
               "moving vertically from the top-right corner commits to the right edge")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.95, 0.95), timestamp: t), config: defaultConfig)
        t += 0.02
        _ = tracker.process(.init(count: 1, center: (0.90, 0.94), timestamp: t), config: defaultConfig)
        suite.expect(tracker.activeEdge == .top,
               "moving horizontally from the top-right corner commits to the top edge")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        // MARK: Inward escape & center touch rejection
        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.95, 0.50), timestamp: t), config: defaultConfig)
        t += 0.02
        _ = tracker.process(.init(count: 1, center: (0.88, 0.50), timestamp: t), config: defaultConfig)
        suite.expect(tracker.activeEdge == nil && tracker.suppressionMode(fingerCount: 1) == .none,
               "moving inward from the right edge cancels immediately instead of blocking cursor travel")
        t += 0.02
        let afterCancel = tracker.process(.init(count: 1, center: (0.94, 0.70), timestamp: t), config: defaultConfig)
        suite.expect(afterCancel == .none,
               "once cancelled, the touch stays ignored until the finger lifts")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.50, 0.50), timestamp: t), config: defaultConfig)
        t += 0.02
        let slideFromCenter = tracker.process(.init(count: 1, center: (0.95, 0.70), timestamp: t), config: defaultConfig)
        suite.expect(slideFromCenter == .none && tracker.activeEdge == nil,
               "sliding from the center of the trackpad into an edge never activates edge control")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        // MARK: 2-finger mode, spread guard, typing guard, click guard, reverse direction, one-shot
        var twoFingerConfig = defaultConfig
        twoFingerConfig.fingerCount = 2
        twoFingerConfig.edges[.top] = TouchpadEdgeConfig(
            action: .keyboardBrightness, reversed: true,
            negativeShortcut: nil, positiveShortcut: nil,
            negativePayload: nil, positivePayload: nil)
        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.40, 0.94), timestamp: t), config: twoFingerConfig)
        t += 0.01
        _ = tracker.process(.init(count: 2, center: (0.40, 0.94), spread: 0.06, timestamp: t), config: twoFingerConfig)
        t += 0.02
        let twoFingerMove = tracker.process(
            .init(count: 2, center: (0.44, 0.94), spread: 0.06, timestamp: t), config: twoFingerConfig)
        suite.expect(twoFingerMove == .step(edge: .top, action: .keyboardBrightness, direction: -1, steps: 1)
                && tracker.suppressionMode(fingerCount: 2) == .scroll,
               "2-finger mode survives staggered landing, respects reverse toggle, and suppresses scroll")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: twoFingerConfig)

        t += 0.1
        _ = tracker.process(
            .init(count: 2, center: (0.40, 0.94), spread: 0.45, timestamp: t), config: twoFingerConfig)
        t += 0.02
        suite.expect(tracker.process(
            .init(count: 2, center: (0.48, 0.94), spread: 0.45, timestamp: t), config: twoFingerConfig) == .none,
                     "widely separated fingers/palms are rejected in 2-finger mode")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: twoFingerConfig)

        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.94, 0.50), timestamp: t, secondsSinceLastKeyDown: 0.1),
                            config: defaultConfig)
        t += 0.02
        suite.expect(tracker.process(.init(count: 1, center: (0.94, 0.60), timestamp: t), config: defaultConfig) == .none,
                     "edge gestures stay quiet right after typing to prevent palm brushes")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.94, 0.50), timestamp: t, buttonPressed: true),
                            config: defaultConfig)
        t += 0.02
        suite.expect(tracker.process(.init(count: 1, center: (0.94, 0.60), timestamp: t), config: defaultConfig) == .none,
                     "physical mouse clicks cancel edge gestures")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: defaultConfig)

        // One-shot macOS Shortcut fires at most once per touch
        var oneShotConfig = defaultConfig
        oneShotConfig.edges[.top] = TouchpadEdgeConfig(
            action: .macOSShortcut, reversed: false,
            negativeShortcut: nil, positiveShortcut: nil,
            negativePayload: nil, positivePayload: "v1|178B9C8B-C66C-4E7F-9D04-0ABDA6A768DC|DND Until I Leave")
        t += 0.1
        _ = tracker.process(.init(count: 1, center: (0.40, 0.94), timestamp: t), config: oneShotConfig)
        t += 0.02
        let firstShot = tracker.process(.init(count: 1, center: (0.52, 0.94), timestamp: t), config: oneShotConfig)
        t += 0.02
        let secondShot = tracker.process(.init(count: 1, center: (0.70, 0.94), timestamp: t), config: oneShotConfig)
        suite.expect(firstShot == .step(edge: .top, action: .macOSShortcut, direction: 1, steps: 1)
                && secondShot == .none,
               "one-shot edge actions including macOS Shortcuts fire at most once per touch")
        _ = tracker.process(.init(count: 0, center: nil, timestamp: t + 0.01), config: oneShotConfig)

        // MARK: macOS Shortcuts CLI parser, payload fallback, URL normalization, Window mapping, Presets
        let rawShortcutsOutput = """
        New Shortcut (3976CDC2-2A6B-442B-A3BE-7A3393A2F797)
        Resize Image (Web) (21AE63DE-1861-4165-96F9-973119A1E029)
        Quick Note Without ID
        new shortcut (3976CDC2-2A6B-442B-A3BE-7A3393A2F797)
        """
        let parsedShortcuts = MacOSShortcutInfo.parseListOutput(rawShortcutsOutput)
        suite.expect(parsedShortcuts.count == 3
                && parsedShortcuts.contains(where: {
                    $0.name == "Resize Image (Web)" && $0.id == "21AE63DE-1861-4165-96F9-973119A1E029"
                })
                && parsedShortcuts.contains(where: { $0.name == "Quick Note Without ID" }),
               "macOS Shortcuts list parser handles parenthesized names, deduplicates UUIDs, and preserves plain entries")

        let encodedMacShortcut = MacOSShortcutInfo(id: "21AE63DE-1861-4165-96F9-973119A1E029",
                                                   name: "Video to GIF").storageValue
        let decodedMacShortcut = MacOSShortcutInfo.decode(storageValue: encodedMacShortcut)
        suite.expect(decodedMacShortcut?.id == "21AE63DE-1861-4165-96F9-973119A1E029"
                && decodedMacShortcut?.name == "Video to GIF",
               "macOS Shortcut storage value preserves both identifier and display name")

        let singleTargetEdge = TouchpadEdgeConfig(
            action: .macOSShortcut, reversed: false,
            negativeShortcut: nil, positiveShortcut: nil,
            negativePayload: nil, positivePayload: encodedMacShortcut)
        suite.expect(singleTargetEdge.resolvedPayload(directionPositive: true) == encodedMacShortcut
                && singleTargetEdge.resolvedPayload(directionPositive: false) == encodedMacShortcut,
               "automation edges with one assigned target fall back cleanly for opposite swipes")

        let dualTargetEdge = TouchpadEdgeConfig(
            action: .launchApp, reversed: false,
            negativeShortcut: nil, positiveShortcut: nil,
            negativePayload: "/Applications/Notes.app", positivePayload: "/Applications/Safari.app")
        suite.expect(dualTargetEdge.resolvedPayload(directionPositive: true) == "/Applications/Safari.app"
                && dualTargetEdge.resolvedPayload(directionPositive: false) == "/Applications/Notes.app",
               "automation edges with separate targets return distinct payloads per swipe direction")

        suite.expect(TouchpadControlConfig.normalizedURLString("apple.com") == "https://apple.com"
                && TouchpadControlConfig.normalizedURLString("shortcuts://run-shortcut?name=Morning")
                    == "shortcuts://run-shortcut?name=Morning"
                && TouchpadControlConfig.normalizedURLString("http://") == nil
                && TouchpadControlConfig.normalizedURLString("https://") == nil
                && TouchpadControlConfig.normalizedURLString("file:///etc/passwd") == nil
                && TouchpadControlConfig.normalizedURLString("smb://fileserver/share") == nil
                && TouchpadControlConfig.normalizedURLString("javascript:alert(1)") == nil
                && TouchpadControlConfig.normalizedURLString("not a valid host") == nil,
               "URL normalizer upgrades bare domains, restricts to safe schemes with non-empty host, and rejects file/smb/js/empty URLs")

        suite.expect(MacOSShortcutInfo.decode(storageValue: "--input-path=/etc/passwd") == nil
                && MacOSShortcutInfo.decode(storageValue: "-f") == nil
                && MacOSShortcutInfo.decode(storageValue: "Bad\nName") == nil
                && MacOSShortcutInfo.decode(storageValue: "v1|not-a-uuid|Name") == nil
                && TouchpadControlConfig.validatedAppBundleURL(from: "/bin/sh") == nil
                && TouchpadControlConfig.validatedAppBundleURL(from: "relative/Safari.app") == nil,
               "macOS Shortcut decoder rejects CLI flags/control chars/bad IDs and app validator rejects non-bundle executables")

        suite.expect(TouchpadWindowPlacement.layoutAction(for: .windowSnapHalf, edge: .bottom, direction: -1) == .leftHalf
                && TouchpadWindowPlacement.layoutAction(for: .windowSnapHalf, edge: .bottom, direction: 1) == .rightHalf
                && TouchpadWindowPlacement.layoutAction(for: .windowSnapHalf, edge: .right, direction: -1) == .bottomHalf
                && TouchpadWindowPlacement.layoutAction(for: .windowSnapHalf, edge: .right, direction: 1) == .topHalf
                && TouchpadEdgeAction.windowSnapHalf.directionLabels(in: .enUS, edge: .right)
                    == (FeatureStrings.touchpadControl(.enUS).hudSnapBottomHalf, FeatureStrings.touchpadControl(.enUS).hudSnapTopHalf)
                && TouchpadEdgeAction.windowSnapHalf.directionLabels(in: .enUS, edge: .bottom)
                    == (FeatureStrings.touchpadControl(.enUS).hudSnapLeftHalf, FeatureStrings.touchpadControl(.enUS).hudSnapRightHalf)
                && TouchpadWindowPlacement.layoutAction(for: .windowMaximizeRestore, edge: .top, direction: 1) == .maximize
                && TouchpadWindowPlacement.layoutAction(for: .windowMaximizeRestore, edge: .top, direction: -1) == .restore
                && TouchpadWindowPlacement.layoutAction(for: .windowMoveDisplay, edge: .top, direction: 1) == .nextDisplay,
               "window placement actions and UI labels map cleanly to horizontal and vertical trackpad edge axes")

        for preset in TouchpadControlPreset.allCases {
            suite.expect(preset.edgeActions().count == TouchpadEdge.allCases.count,
                   "preset \(preset.rawValue) defines actions for all four trackpad edges")
        }

        // MARK: Custom shortcuts (including single keys & Shift-only), automation payloads & backup round-trip
        let leftShortcut = GlobalShortcut(keyCode: Int64(kVK_ANSI_LeftBracket), modifiers: .command)
        let rightShortcut = GlobalShortcut(keyCode: Int64(kVK_ANSI_RightBracket), modifiers: .command)
        let singleKeyShortcut = GlobalShortcut(keyCode: Int64(kVK_Space), modifiers: [])
        let shiftOnlyShortcut = GlobalShortcut(keyCode: Int64(kVK_ANSI_Period), modifiers: .shift)
        let encoded = TouchpadControlConfig.encodeCustomShortcuts([
            TouchpadEdge.bottom.customShortcutStorageKey(positive: false): leftShortcut,
            TouchpadEdge.bottom.customShortcutStorageKey(positive: true): rightShortcut,
            TouchpadEdge.left.customShortcutStorageKey(positive: false): singleKeyShortcut,
            TouchpadEdge.left.customShortcutStorageKey(positive: true): shiftOnlyShortcut,
        ])
        let payloads = [
            TouchpadEdge.top.payloadStorageKey(for: .macOSShortcut, positive: true): encodedMacShortcut,
            TouchpadEdge.right.payloadStorageKey(for: .openURL, positive: true): "https://example.com",
            TouchpadEdge.bottom.payloadStorageKey(for: .launchApp, positive: true): "/Applications/Safari.app",
        ]
        defaults.set(true, forKey: AppFeature.touchpadControl.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.touchpadControlEnabled)
        defaults.set(2, forKey: DefaultsKey.touchpadControlFingerCount)
        defaults.set(18, forKey: DefaultsKey.touchpadControlEdgeWidth)
        defaults.set(75, forKey: DefaultsKey.touchpadControlSensitivity)
        defaults.set(TouchpadEdgeAction.customShortcut.rawValue, forKey: DefaultsKey.touchpadControlBottomAction)
        defaults.set(TouchpadEdgeAction.macOSShortcut.rawValue, forKey: DefaultsKey.touchpadControlTopAction)
        defaults.set(encoded, forKey: DefaultsKey.touchpadControlCustomShortcuts)
        defaults.set(payloads, forKey: DefaultsKey.touchpadControlActionPayloads)

        let encodedZones = TouchpadControlConfig.encodeEdgeZones([
            .right: TouchpadEdgeZone(depthPercent: 28, startPercent: 55, endPercent: 100),
            .bottom: TouchpadEdgeZone(depthPercent: 20, startPercent: 0, endPercent: 45),
        ])
        defaults.set(encodedZones, forKey: DefaultsKey.touchpadControlEdgeZones)

        let customRightZone = TouchpadEdgeZone(depthPercent: 28, startPercent: 55, endPercent: 100)
        let customBottomZone = TouchpadEdgeZone(depthPercent: 20, startPercent: 0, endPercent: 45)
        suite.expect(customRightZone.contains(point: (x: 0.74, y: 0.80), on: .right)
                && !customRightZone.contains(point: (x: 0.74, y: 0.40), on: .right)
                && customBottomZone.contains(point: (x: 0.25, y: 0.18), on: .bottom)
                && !customBottomZone.contains(point: (x: 0.60, y: 0.18), on: .bottom)
                && TouchpadEdgeZone(depthPercent: 2, startPercent: -10, endPercent: 5)
                    == TouchpadEdgeZone(depthPercent: 6, startPercent: 0, endPercent: 25),
               "per-edge resizable corner & bar zones clamp bounds and match coordinates accurately")

        let decoded = TouchpadControlConfig.fromDefaults(defaults)
        suite.expect(decoded.fingerCount == 2
                && abs(decoded.edgeWidthFraction - 0.18) < 0.0001
                && decoded.sensitivity == 75
                && decoded.zone(for: .right) == customRightZone
                && decoded.zone(for: .bottom) == customBottomZone
                && decoded.zone(for: .left) == .default(depthPercent: 18)
                && decoded.config(for: .bottom).action == .customShortcut
                && decoded.config(for: .bottom).negativeShortcut == leftShortcut
                && decoded.config(for: .bottom).positiveShortcut == rightShortcut
                && decoded.config(for: .left).negativeShortcut == singleKeyShortcut
                && decoded.config(for: .left).positiveShortcut == shiftOnlyShortcut
                && decoded.config(for: .top).action == .macOSShortcut
                && decoded.config(for: .top).positivePayload == encodedMacShortcut,
               "modifierless & Shift-only custom shortcuts, per-edge zones, and macOS Shortcut payloads decode cleanly")

        let portablePayloadsExpected = [
            TouchpadEdge.top.payloadStorageKey(for: .macOSShortcut, positive: true): encodedMacShortcut,
            TouchpadEdge.right.payloadStorageKey(for: .openURL, positive: true): "https://example.com",
        ]
        let backupPayload = SettingsBackupSupport.payload(appVersion: "test", valueFor: defaults.object(forKey:))
        let restored = SettingsBackupSupport.sanitizedSettings(from: backupPayload)
        suite.expect(restored?[DefaultsKey.touchpadControlEnabled] as? Bool == true
                && restored?[DefaultsKey.touchpadControlFingerCount] as? Int == 2
                && restored?[DefaultsKey.touchpadControlEdgeWidth] as? Int == 18
                && (restored?[DefaultsKey.touchpadControlEdgeZones] as? [String: String]) == encodedZones
                && restored?[DefaultsKey.touchpadControlBottomAction] as? String == TouchpadEdgeAction.customShortcut.rawValue
                && restored?[DefaultsKey.touchpadControlTopAction] as? String == TouchpadEdgeAction.macOSShortcut.rawValue
                && (restored?[DefaultsKey.touchpadControlCustomShortcuts] as? [String: String]) == encoded
                && (restored?[DefaultsKey.touchpadControlActionPayloads] as? [String: String]) == portablePayloadsExpected,
               "backups strip machine-local .launchApp paths while preserving shortcuts, safe URLs, and edge zones")

        let poisonedOverrides = SettingsBackupSupport.configOverrides(from: [
            DefaultsKey.touchpadControlActionPayloads: [
                TouchpadEdge.bottom.payloadStorageKey(for: .launchApp, positive: true): "/bin/sh",
                TouchpadEdge.right.payloadStorageKey(for: .openURL, positive: true): "file:///etc/passwd",
                TouchpadEdge.left.payloadStorageKey(for: .macOSShortcut, positive: true): "--input-path=/etc/passwd",
                TouchpadEdge.top.payloadStorageKey(for: .openURL, positive: true): "https://apple.com",
            ],
            DefaultsKey.touchpadControlSensitivity: 999,
            DefaultsKey.touchpadControlRightAction: "invalidAction",
        ])
        let cleanOverridePayloads = poisonedOverrides[DefaultsKey.touchpadControlActionPayloads] as? [String: String]
        suite.expect(cleanOverridePayloads == [TouchpadEdge.top.payloadStorageKey(for: .openURL, positive: true): "https://apple.com"]
                && poisonedOverrides[DefaultsKey.touchpadControlSensitivity] as? Int == 100
                && poisonedOverrides[DefaultsKey.touchpadControlRightAction] as? String == TouchpadEdge.right.defaultAction.rawValue,
               "launch config overrides sanitize poisoned payloads, unknown actions, and out-of-range sensitivity")

        // MARK: Category & localization coverage across all 15 languages
        let categorizedCount = TouchpadActionCategory.allCases.reduce(0) { $0 + $1.actions.count }
        suite.expect(categorizedCount == TouchpadEdgeAction.allCases.count,
               "every TouchpadEdgeAction belongs to exactly one UI category")

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.touchpadControl(language)
            let actionTitles = TouchpadEdgeAction.allCases.map { $0.title(in: strings) }
            suite.expect(!strings.title.isEmpty
                    && !strings.hubDescription.isEmpty
                    && actionTitles.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    && Set(actionTitles).count == TouchpadEdgeAction.allCases.count,
                   "\(language.rawValue) has distinct non-empty labels across all \(TouchpadEdgeAction.allCases.count) actions")
        }
    }
}
