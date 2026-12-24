// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The decisions Focus Blur makes outside its overlay windows: which window the
/// overlay sits under, how stored choices are clamped, and how it is wired into
/// the catalog, shortcuts and settings backup. No window is created.
enum FocusBlurTests {
    private static func window(_ number: Int, pid: Int32, layer: Int = 0,
                               width: CGFloat = 800, height: CGFloat = 600) -> FocusBlurWindowInfo {
        FocusBlurWindowInfo(number: number, ownerPID: pid, layer: layer,
                            bounds: CGRect(x: 0, y: 0, width: width, height: height))
    }

    static func run(_ suite: TestSuite) {
        // MARK: Anchor window

        // Front to back, the way the window server lists them.
        let stack = [
            window(90, pid: 1, layer: 25),                       // another app's floating panel
            window(40, pid: 7),                                  // front app, topmost
            window(30, pid: 2),                                  // some other app between
            window(20, pid: 7),                                  // front app, behind it
            window(15, pid: 7, width: 40, height: 40),           // front app helper, too small
            window(10, pid: 7, layer: 24),                       // front app menu level
        ]
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: stack, frontmostPID: 7, mode: .activeWindow) == 40,
                     "active window mode anchors to the front app's topmost normal window")
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: stack, frontmostPID: 7, mode: .wholeApp) == 20,
                     "whole app mode anchors to the front app's lowest visible normal window")
        let single = [window(5, pid: 3)]
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: single, frontmostPID: 3, mode: .activeWindow) == 5
                && FocusBlurSupport.anchorWindowNumber(in: single, frontmostPID: 3, mode: .wholeApp) == 5,
                     "an app with one window anchors to it in both modes")
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: stack, frontmostPID: 99, mode: .activeWindow) == nil
                && FocusBlurSupport.anchorWindowNumber(in: stack, frontmostPID: nil, mode: .wholeApp) == nil
                && FocusBlurSupport.anchorWindowNumber(in: [], frontmostPID: 7, mode: .activeWindow) == nil,
                     "no front app window means nothing to anchor to, so the overlay hides")
        let onlyHelpers = [window(1, pid: 7, layer: 3), window(2, pid: 7, width: 100, height: 400)]
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: onlyHelpers, frontmostPID: 7, mode: .wholeApp) == nil,
                     "menus, panels at other layers and windows of 100 points or less are never anchors")
        let ownOverlay = [window(200, pid: 7, width: 1728, height: 1117), window(41, pid: 7)]
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: ownOverlay, frontmostPID: 7, mode: .activeWindow,
                                                         excluding: [200]) == 41
                && FocusBlurSupport.anchorWindowNumber(in: ownOverlay, frontmostPID: 7, mode: .activeWindow) == 200,
                     "the overlay's own windows are skipped when this app is in front")

        // MARK: Recent windows

        let desk = [
            window(95, pid: 9, layer: 25),                       // floating panel
            window(80, pid: 1),                                  // most recent, app 1
            window(70, pid: 2),                                  // app 2
            window(65, pid: 2, width: 60, height: 500),          // too narrow to matter
            window(60, pid: 3),                                  // app 3
            window(50, pid: 1),                                  // app 1 again
            window(300, pid: 77),                                // this app's own panel
        ]
        func recent(_ count: Int, excluding own: Set<Int> = []) -> Int? {
            FocusBlurSupport.anchorWindowNumber(in: desk, frontmostPID: 1, mode: .recentWindows,
                                                excluding: own, recentCount: count, ownPID: 77)
        }
        suite.expect(recent(2) == 70 && recent(3) == 60 && recent(4) == 50,
                     "recent windows mode anchors below the Nth most recent window across apps")
        suite.expect(recent(1) == 70 && recent(9) == 50,
                     "the count is kept between two and four")
        suite.expect(recent(2, excluding: [70]) == 60,
                     "the overlay's own windows never count as recent windows")
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: [window(300, pid: 77), window(1, pid: 3, layer: 3)],
                                                         frontmostPID: 1, mode: .recentWindows,
                                                         recentCount: 2, ownPID: 77) == nil,
                     "no usable window means nothing to anchor to")
        let few = [window(10, pid: 4), window(11, pid: 5)]
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: few, frontmostPID: nil, mode: .recentWindows,
                                                         recentCount: 4) == 11,
                     "with fewer windows than the count, every one stays sharp")
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: desk, frontmostPID: 1, mode: .activeWindow) == 80
                && FocusBlurSupport.anchorWindowNumber(in: desk, frontmostPID: 1, mode: .wholeApp) == 50,
                     "the other modes still follow the front app")
        suite.expect(FocusBlurMode.sanitized("recentWindows") == .recentWindows
                && FocusBlurSupport.sanitizedRecentCount(0) == 2 && FocusBlurSupport.sanitizedRecentCount(9) == 4
                && Defaults.registeredDefaults[DefaultsKey.focusBlurRecentCount] as? Int == 2
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.focusBlurRecentCount),
                     "recent windows is a saved mode with a count of two by default")

        // MARK: Ignored apps

        let rules: [String: FocusBlurAppRule] = ["com.example.keep": .keepInPlace, "com.example.hide": .hide]
        func decide(_ front: String?, own: String? = "com.vorssaint.utils") -> FocusBlurFrontDecision {
            FocusBlurSupport.frontDecision(frontBundleID: front, ownBundleID: own, rules: rules)
        }
        suite.expect(decide("com.example.keep") == .keepInPlace && decide("com.example.hide") == .hide
                && decide("com.example.other") == .reanchor && decide(nil) == .reanchor,
                     "a listed app follows its rule and any other app re-anchors the blur")
        suite.expect(decide("com.vorssaint.utils") == .keepInPlace
                && FocusBlurSupport.frontDecision(frontBundleID: "com.vorssaint.utils", ownBundleID: "com.vorssaint.utils",
                                                  rules: [:]) == .keepInPlace
                && decide("com.vorssaint.utils", own: nil) == .reanchor,
                     "this app is always ignored, even with nothing listed")
        let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
        let ownFront = [FocusBlurWindowInfo(number: 1, ownerPID: 9, layer: 0, bounds: screen),
                     FocusBlurWindowInfo(number: 2, ownerPID: 5, layer: 0, bounds: CGRect(x: 0, y: 0, width: 40, height: 40)),
                     FocusBlurWindowInfo(number: 3, ownerPID: 7, layer: 0, bounds: screen),
                     FocusBlurWindowInfo(number: 4, ownerPID: 5, layer: 0, bounds: screen)]
        suite.expect(FocusBlurSupport.anchorPID(frontmostPID: 9, ownPID: 9, in: ownFront) == 7
                && FocusBlurSupport.anchorPID(frontmostPID: 9, ownPID: 9, in: Array(ownFront.prefix(1))) == nil
                && FocusBlurSupport.anchorPID(frontmostPID: 7, ownPID: 9, in: ownFront) == 7
                && FocusBlurSupport.anchorPID(frontmostPID: nil, ownPID: 9, in: ownFront) == nil,
                     "with this app in front (its island took the click) the blur anchors to the app whose window is on top")
        suite.expect(FocusBlurSupport.ignoredApps(from: ["a.b": "hide", "c.d": "keepInPlace", "e.f": "bogus",
                                                         "": "hide", "g.h": 3]) == ["a.b": .hide, "c.d": .keepInPlace]
                && FocusBlurSupport.ignoredApps(from: nil).isEmpty
                && FocusBlurSupport.storedValue(["a.b": .hide]) == ["a.b": "hide"],
                     "the stored list keeps only known behaviors and round trips")
        let starter = FocusBlurSupport.ignoredApps(from: FocusBlurSupport.starterIgnoredApps)
        suite.expect(starter.count == FocusBlurSupport.starterIgnoredApps.count
                && starter.values.allSatisfy { $0 == .keepInPlace }
                && ["com.apple.Spotlight", "com.apple.DigitalColorMeter", "com.apple.notificationcenterui",
                    "com.apple.screenshot.launcher"].allSatisfy { starter[$0] != nil },
                     "the starter list keeps blur in place for system and launcher apps")
        suite.expect((Defaults.registeredDefaults[DefaultsKey.focusBlurIgnoredApps] as? [String: String])
                == FocusBlurSupport.starterIgnoredApps
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.focusBlurIgnoredApps),
                     "the starter list ships as the default and travels with the settings backup")
        let ignoredSuite = "com.vorssaint.tests.focus-blur-ignored.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: ignoredSuite) {
            defaults.set(["x.y": "hide"], forKey: DefaultsKey.focusBlurIgnoredApps)
            suite.expect(FocusBlurSettings.load(from: defaults).ignoredApps == ["x.y": .hide],
                         "the saved list, not the starter one, is what the overlay reads")
            defaults.removePersistentDomain(forName: ignoredSuite)
        } else {
            suite.expect(false, "the Focus Blur preference suite can be created")
        }

        // MARK: Window server entries

        let entry: [String: Any] = [
            kCGWindowNumber as String: 12,
            kCGWindowOwnerPID as String: 345,
            kCGWindowLayer as String: 0,
            kCGWindowBounds as String: ["X": 10.0, "Y": 20.0, "Width": 640.0, "Height": 480.0] as [String: CGFloat],
        ]
        suite.expect(FocusBlurWindowInfo(dictionary: entry)
                == FocusBlurWindowInfo(number: 12, ownerPID: 345, layer: 0,
                                       bounds: CGRect(x: 10, y: 20, width: 640, height: 480))
                && FocusBlurWindowInfo(dictionary: entry)?.isNormalWindow == true,
                     "a window server entry reads back into the fields the overlay needs")
        suite.expect(FocusBlurWindowInfo(dictionary: [kCGWindowNumber as String: 1]) == nil,
                     "an entry without an owner or layer is ignored")

        // MARK: Clamping and colour storage

        suite.expect(FocusBlurSupport.sanitizedTintOpacity(0.5) == 0.5
                && FocusBlurSupport.sanitizedTintOpacity(0) == 0.1
                && FocusBlurSupport.sanitizedTintOpacity(7) == 1.0
                && FocusBlurSupport.sanitizedTintOpacity(-1) == 0.1
                && FocusBlurSupport.sanitizedTintOpacity(.nan) == FocusBlurSupport.defaultTintOpacity,
                     "tint opacity stays between 10 and 100 percent and falls back when it is not a number")
        suite.expect(FocusBlurSupport.sanitizedGrainLevel(0.25) == 0.25
                && FocusBlurSupport.sanitizedGrainLevel(-3) == 0
                && FocusBlurSupport.sanitizedGrainLevel(2) == 0.5
                && FocusBlurSupport.sanitizedGrainLevel(.infinity) == 0,
                     "film grain stays between 0 and 50 percent and never turns on by accident")
        suite.expect(FocusBlurSupport.parseHex("FF8000") == FocusBlurRGB(red: 1, green: 128.0 / 255, blue: 0)
                && FocusBlurSupport.parseHex("#00ff00") == FocusBlurRGB(red: 0, green: 1, blue: 0)
                && FocusBlurSupport.parseHex("red") == nil
                && FocusBlurSupport.parseHex("FFF") == nil
                && FocusBlurSupport.parseHex(nil) == nil,
                     "stored colours accept six hex digits and nothing else")
        suite.expect(FocusBlurSupport.rgb(fromHex: "nonsense") == FocusBlurRGB(red: 0, green: 0, blue: 0),
                     "a broken stored colour falls back to black")
        suite.expect(FocusBlurSupport.hex(red: 1, green: 128.0 / 255, blue: 0) == "FF8000"
                && FocusBlurSupport.hex(red: 3, green: -2, blue: .nan) == "FF0000"
                && FocusBlurSupport.parseHex(FocusBlurSupport.hex(red: 0.2, green: 0.4, blue: 0.6)) != nil,
                     "colours convert to storage text and back without leaving range")
        suite.expect(FocusBlurMode.sanitized("wholeApp") == .wholeApp
                && FocusBlurMode.sanitized("bogus") == .activeWindow
                && FocusBlurMode.sanitized(nil) == .activeWindow,
                     "an unknown stored mode keeps the active window behavior")
        suite.expect(FocusBlurSupport.grainTile?.width == FocusBlurSupport.grainTileSide
                && FocusBlurSupport.grainTile?.height == FocusBlurSupport.grainTileSide
                && Set(FocusBlurSupport.grainTile?.dataProvider?.data as Data? ?? Data()).count > 100,
                     "the film grain tile is full size and really noisy")

        // MARK: Stored settings

        let suiteName = "com.vorssaint.tests.focus-blur.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suiteName) {
            defaults.register(defaults: Defaults.registeredDefaults)
            let fresh = FocusBlurSettings.load(from: defaults)
            var expectedFresh = FocusBlurSettings(mode: .activeWindow, blurEnabled: true,
                                                  tint: FocusBlurRGB(red: 0, green: 0, blue: 0),
                                                  tintOpacity: 0.5, grainLevel: 0, fadeEnabled: false)
            expectedFresh.ignoredApps = FocusBlurSupport.ignoredApps(from: FocusBlurSupport.starterIgnoredApps)
            suite.expect(fresh == expectedFresh,
                         "a fresh install blurs with a half-opaque black tint, no grain and no fade")
            suite.expect(defaults.bool(forKey: DefaultsKey.focusBlurEnabled) == false
                    && defaults.bool(forKey: DefaultsKey.focusBlurShortcutEnabled) == false,
                         "nothing is dimmed and no shortcut is claimed until it is switched on")
            defaults.set("wholeApp", forKey: DefaultsKey.focusBlurMode)
            defaults.set(false, forKey: DefaultsKey.focusBlurBlurEnabled)
            defaults.set("3366CC", forKey: DefaultsKey.focusBlurTintColor)
            defaults.set(40.0, forKey: DefaultsKey.focusBlurTintOpacity)
            defaults.set(-1.0, forKey: DefaultsKey.focusBlurGrainLevel)
            defaults.set(true, forKey: DefaultsKey.focusBlurFadeEnabled)
            let edited = FocusBlurSettings.load(from: defaults)
            suite.expect(edited.mode == .wholeApp && !edited.blurEnabled && edited.fadeEnabled
                    && edited.tintOpacity == 1.0 && edited.grainLevel == 0
                    && edited.tint == FocusBlurSupport.rgb(fromHex: "3366CC"),
                         "saved choices load, with out-of-range values clamped")
            defaults.removePersistentDomain(forName: suiteName)
        } else {
            suite.expect(false, "the Focus Blur preference suite can be created")
        }
        // A reader with nothing registered still lands on the shipped look.
        let bare = "com.vorssaint.tests.focus-blur-bare.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: bare) {
            let loaded = FocusBlurSettings.load(from: defaults)
            suite.expect(loaded.blurEnabled && loaded.tintOpacity == 0.5,
                         "missing values read as the shipped defaults, not as zero")
            defaults.removePersistentDomain(forName: bare)
        } else {
            suite.expect(false, "the Focus Blur preference suite can be created")
        }

        // MARK: Catalog, shortcut and backup wiring

        suite.expect(AppFeature.focusBlur.group == .deepWork
                && AppFeature.features(in: .deepWork) == [.focusBlur]
                && FeatureGroup.allCases.contains(.deepWork),
                     "Focus Blur is the Deep Work group")
        suite.expect(AppFeature.focusBlur.enabledKeys == [DefaultsKey.focusBlurEnabled]
                && AppFeature.focusBlur.permissions == [.accessibility]
                && AppFeature.focusBlur.onboardingPermissions.isEmpty
                && !AppFeature.focusBlur.installedByDefault
                && AppFeature.availabilityDefaults[AppFeature.focusBlur.availabilityKey] as? Bool == false,
                     "Focus Blur lists Accessibility, never asks for it at first run and ships uninstalled")
        suite.expect(!AppFeature.focusBlur.symbolName.isEmpty,
                     "Focus Blur has a symbol")
        let installSuite = "com.vorssaint.tests.focus-blur-install.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: installSuite) {
            AppFeature.focusBlur.enableOnFirstInstall(in: defaults, savedValues: [:])
            suite.expect(!defaults.bool(forKey: DefaultsKey.focusBlurEnabled)
                    && defaults.persistentDomain(forName: installSuite)?[DefaultsKey.focusBlurEnabled] == nil,
                         "installing Focus Blur never dims the screen by itself")
            defaults.removePersistentDomain(forName: installSuite)
        } else {
            suite.expect(false, "the Focus Blur preference suite can be created")
        }
        suite.expect(GlobalShortcutRole.focusBlur.feature == .focusBlur
                && GlobalShortcutRole.focusBlur.requiredEnableKeys == [DefaultsKey.focusBlurShortcutEnabled]
                && GlobalShortcutRole.focusBlur.storageKey == DefaultsKey.focusBlurShortcut
                && GlobalShortcutRole.focusBlur.defaultShortcut == .focusBlurDefault
                && GlobalShortcut.focusBlurDefault.isValid
                && GlobalShortcut(storageValue: GlobalShortcut.focusBlurDefault.storageValue)
                    == .focusBlurDefault,
                     "the Focus Blur shortcut role is wired to its own keys and survives storage")
        suite.expect(GlobalShortcutRole.allCases.filter { $0 != .focusBlur }
                .allSatisfy { $0.defaultShortcut != .focusBlurDefault },
                     "no other feature ships the Focus Blur combination")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.focusBlurShortcut] as? String
                == GlobalShortcut.focusBlurDefault.storageValue,
                     "the Focus Blur shortcut ships registered")
        let backupKeys = SettingsBackupSupport.exportKeys()
        let focusBlurKeys = [DefaultsKey.focusBlurEnabled, DefaultsKey.focusBlurMode,
                             DefaultsKey.focusBlurBlurEnabled, DefaultsKey.focusBlurTintColor,
                             DefaultsKey.focusBlurTintOpacity, DefaultsKey.focusBlurGrainLevel,
                             DefaultsKey.focusBlurFadeEnabled, DefaultsKey.focusBlurShortcutEnabled,
                             DefaultsKey.focusBlurAutoColor, DefaultsKey.focusBlurStrength,
                             DefaultsKey.focusBlurFadeHeight, DefaultsKey.focusBlurGrainSize,
                             DefaultsKey.focusBlurShortcut, AppFeature.focusBlur.availabilityKey]
        suite.expect(focusBlurKeys.allSatisfy(backupKeys.contains),
                     "every Focus Blur preference travels with the settings backup")

        // MARK: Day and night tint

        func near(_ x: Double, _ y: Double) -> Bool { abs(x - y) < 0.0001 }
        let night = FocusBlurSupport.dayNightTint(hourOfDay: 3)
        let lateEvening = FocusBlurSupport.dayNightTint(hourOfDay: 22.5)
        suite.expect(near(night.hue, lateEvening.hue) && near(night.brightness, lateEvening.brightness)
                && near(night.hue, 0.02) && near(night.brightness, 0.4),
                     "late night and late evening share the deep red")
        let sunrise = FocusBlurSupport.dayNightTint(hourOfDay: 6)
        let midMorning = FocusBlurSupport.dayNightTint(hourOfDay: 8)
        let tenOClock = FocusBlurSupport.dayNightTint(hourOfDay: 10)
        suite.expect(near(sunrise.hue, 0.65) && near(midMorning.hue, 0.575)
                && near(tenOClock.hue, 0.50) && near(tenOClock.brightness, 0.95),
                     "the morning runs from deep blue to cyan")
        let noon = FocusBlurSupport.dayNightTint(hourOfDay: 12)
        let twoPM = FocusBlurSupport.dayNightTint(hourOfDay: 14)
        suite.expect(near(noon.hue, 0.375) && near(twoPM.hue, 0.25),
                     "midday runs from cyan to yellow-green")
        let sixPM = FocusBlurSupport.dayNightTint(hourOfDay: 18)
        let sevenPM = FocusBlurSupport.dayNightTint(hourOfDay: 19)
        suite.expect(near(sixPM.hue, 0.05) && near(sixPM.brightness, 0.8)
                && near(sevenPM.hue, 0.035) && near(sevenPM.brightness, 0.6)
                && near(FocusBlurSupport.dayNightTint(hourOfDay: 20).hue, 0.02),
                     "the evening fades from orange to deep red")
        suite.expect((0..<96).allSatisfy {
                    let tint = FocusBlurSupport.dayNightTint(hourOfDay: Double($0) / 4).rgb
                    return [tint.red, tint.green, tint.blue].allSatisfy { (0...1).contains($0) }
                } && FocusBlurSupport.dayNightTint(hourOfDay: .nan) == FocusBlurSupport.dayNightTint(hourOfDay: 12),
                     "every time of day gives a valid colour, and a bad time reads as noon")
        suite.expect(FocusBlurHSB(hue: 0, saturation: 1, brightness: 1).rgb == FocusBlurRGB(red: 1, green: 0, blue: 0)
                && FocusBlurHSB(hue: 1.0 / 3, saturation: 1, brightness: 1).rgb
                    == FocusBlurRGB(red: 0, green: 1, blue: 0)
                && FocusBlurHSB(hue: 0.5, saturation: 0, brightness: 0.5).rgb
                    == FocusBlurRGB(red: 0.5, green: 0.5, blue: 0.5),
                     "hue, saturation and brightness convert to the expected colours")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let halfPastNine = Date(timeIntervalSince1970: 9.5 * 3600)
        suite.expect(FocusBlurSupport.hourOfDay(halfPastNine, calendar: calendar) == 9.5,
                     "the time of day counts minutes as a fraction of the hour")

        // MARK: Strength, fade height, grain size

        suite.expect(FocusBlurSupport.sanitizedStrength(0) == 0.1 && FocusBlurSupport.sanitizedStrength(3) == 1
                && FocusBlurSupport.sanitizedStrength(.nan) == 1
                && FocusBlurSupport.sanitizedFadeHeight(0) == 0.1 && FocusBlurSupport.sanitizedFadeHeight(9) == 2
                && FocusBlurSupport.sanitizedFadeHeight(1.2) == 1.2
                && FocusBlurSupport.sanitizedGrainSize(0) == 0.25 && FocusBlurSupport.sanitizedGrainSize(9) == 2
                && FocusBlurSupport.sanitizedGrainSize(.infinity) == 1,
                     "blur strength, fade height and grain size stay in their ranges")
        let looksSuite = "com.vorssaint.tests.focus-blur-looks.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: looksSuite) {
            defaults.register(defaults: Defaults.registeredDefaults)
            let fresh = FocusBlurSettings.load(from: defaults)
            suite.expect(fresh.blurStrength == 1 && fresh.fadeHeight == 1 && fresh.grainSize == 1 && !fresh.autoColor,
                         "a fresh install blurs at full strength with automatic colour off")
            defaults.set("3366CC", forKey: DefaultsKey.focusBlurTintColor)
            defaults.set(true, forKey: DefaultsKey.focusBlurAutoColor)
            defaults.set(0.0, forKey: DefaultsKey.focusBlurStrength)
            let auto = FocusBlurSettings.load(from: defaults, now: Date(timeIntervalSince1970: 0))
            let expected = FocusBlurSupport.dayNightTint(
                hourOfDay: FocusBlurSupport.hourOfDay(Date(timeIntervalSince1970: 0))).rgb
            suite.expect(auto.tint == expected && auto.autoColor && auto.blurStrength == 0.1,
                         "automatic colour overrides the picked colour, and a stored strength is clamped")
            defaults.set(false, forKey: DefaultsKey.focusBlurAutoColor)
            suite.expect(FocusBlurSettings.load(from: defaults).tint == FocusBlurSupport.rgb(fromHex: "3366CC"),
                         "the picked colour returns when automatic colour is off")
            defaults.removePersistentDomain(forName: looksSuite)
        } else {
            suite.expect(false, "the Focus Blur preference suite can be created")
        }

        // MARK: Following windows of the same app

        let sameApp = [window(50, pid: 7), window(40, pid: 7), window(30, pid: 7)]
        let afterSwitch = [window(30, pid: 7), window(50, pid: 7), window(40, pid: 7)]
        let expectedAnchors: [(mode: FocusBlurMode, before: Int, after: Int)] = [
            (.activeWindow, 50, 30), (.wholeApp, 30, 40), (.recentWindows, 40, 50),
        ]
        for (mode, before, after) in expectedAnchors {
            suite.expect(FocusBlurSupport.anchorWindowNumber(in: sameApp, frontmostPID: 7, mode: mode) == before
                    && FocusBlurSupport.anchorWindowNumber(in: afterSwitch, frontmostPID: 7, mode: mode) == after,
                         "\(mode.rawValue) follows a switch between windows of one app")
        }

        // MARK: Placing the overlay

        func place(_ decision: FocusBlurFrontDecision, anchor: Int?, last: Int? = nil, visible: Bool = false,
                   settledHidden: Bool = false, settingsChanged: Bool = false,
                   periodic: Bool = false) -> FocusBlurPlacement {
            FocusBlurSupport.placement(decision: decision, anchor: anchor, lastAnchor: last, isVisible: visible,
                                       settledHidden: settledHidden, settingsChanged: settingsChanged,
                                       onlyIfChanged: periodic)
        }
        suite.expect(place(.reanchor, anchor: 40) == .place(40)
                && place(.reanchor, anchor: 20, last: 40, visible: true, periodic: true) == .place(20)
                && place(.reanchor, anchor: 40, last: 40, visible: true) == .place(40),
                     "an ordinary app gets the overlay under its anchor window")
        suite.expect(place(.reanchor, anchor: 40, last: 40, visible: true, periodic: true) == .stay
                && place(.reanchor, anchor: 40, last: 40, periodic: true) == .place(40),
                     "a periodic look leaves a correct overlay alone but brings a hidden one back")
        suite.expect(place(.reanchor, anchor: nil, last: 40, visible: true) == .hide
                && place(.hide, anchor: 40, last: 40, visible: true, settingsChanged: true) == .hide,
                     "no window to sit under, or an app set to hide the blur, takes the overlay away")
        suite.expect(place(.keepInPlace, anchor: 20, last: 40, visible: true) == .stay
                && place(.keepInPlace, anchor: 20) == .place(20),
                     "an app that keeps the blur in place never moves it, yet turning it on there shows it")
        suite.expect(place(.keepInPlace, anchor: 20, settledHidden: true) == .stay,
                     "an app that keeps the blur in place does not bring back one taken away before it")
        suite.expect(place(.keepInPlace, anchor: 20, last: 40) == .place(40),
                     "overlays rebuilt behind such an app go back where they were")
        suite.expect(place(.keepInPlace, anchor: 20, last: 40, visible: true, settingsChanged: true) == .place(20),
                     "changing what stays sharp applies while Settings is in front")

        suite.expect(FocusBlurSupport.shouldPoll(isObserving: false, hiddenByRule: false)
                && !FocusBlurSupport.shouldPoll(isObserving: true, hiddenByRule: false)
                && !FocusBlurSupport.shouldPoll(isObserving: false, hiddenByRule: true),
                     "the poll runs only without the observer, and rests while an app hides the blur")
        let look = FocusBlurSettings(mode: .activeWindow, blurEnabled: true,
                                     tint: FocusBlurRGB(red: 0, green: 0, blue: 0), tintOpacity: 0.5,
                                     grainLevel: 0, fadeEnabled: false)
        func moves(_ change: (inout FocusBlurSettings) -> Void) -> Bool {
            var changed = look
            change(&changed)
            return FocusBlurSupport.movesOverlay(from: look, to: changed)
        }
        suite.expect(moves { $0.mode = .wholeApp } && moves { $0.recentCount = 4 }
                && moves { $0.ignoredApps = ["com.example.hide": .hide] }
                && !moves { $0.tintOpacity = 0.9 },
                     "choices about which windows stay sharp move the overlay, its look does not")
        suite.expect(FocusBlurSupport.fadeLength(height: 0.1) < FocusBlurSupport.fadeLength(height: 1)
                && FocusBlurSupport.fadeLength(height: 1) == 0.5
                && FocusBlurSupport.fadeLength(height: 2) == 1,
                     "a larger fade height is a longer fade, never past the bottom of the screen")

        let own = "com.vorssaint.utils"
        let hideRule: [String: FocusBlurAppRule] = ["com.example.hide": .hide, "com.example.keep": .keepInPlace]
        func behind(_ id: String?) -> FocusBlurFrontDecision {
            FocusBlurSupport.frontDecision(frontBundleID: own, ownBundleID: own, behindBundleID: id, rules: hideRule)
        }
        suite.expect(behind("com.example.hide") == .hide && behind("com.example.keep") == .keepInPlace
                && behind("com.example.other") == .keepInPlace && behind(nil) == .keepInPlace,
                     "opening the island over an app set to hide the blur keeps it hidden")

        let ghost = FocusBlurWindowInfo(number: 60, ownerPID: 7, layer: 0,
                                        bounds: CGRect(x: 0, y: 0, width: 800, height: 600), alpha: 0)
        suite.expect(FocusBlurSupport.anchorWindowNumber(in: [ghost] + sameApp, frontmostPID: 7, mode: .activeWindow) == 50
                && FocusBlurSupport.anchorWindowNumber(in: [ghost] + sameApp, frontmostPID: 7, mode: .recentWindows) == 40,
                     "an invisible window is never the one kept sharp")
        suite.expect(FocusBlurWindowInfo(dictionary: [
            kCGWindowNumber as String: 60, kCGWindowOwnerPID as String: 7,
            kCGWindowLayer as String: 0, kCGWindowAlpha as String: 0.0,
        ])?.alpha == 0, "the window server's opacity is read")

        // MARK: Words

        for language in AppLanguage.allCases {
            let strings = FocusBlurStrings.localized(language)
            let all = [strings.groupName, strings.title, strings.hubDescription, strings.caption,
                       strings.modeLabel, strings.modeActiveWindow, strings.modeWholeApp,
                       strings.blurToggle, strings.tintColor, strings.tintOpacity,
                       strings.grainLevel, strings.fadeToggle, strings.autoColorToggle,
                       strings.blurStrength, strings.fadeHeight, strings.grainSize,
                       strings.blurSectionTitle, strings.textureSectionTitle]
            let more = FocusBlurMoreStrings.localized(language)
            suite.expect([more.modeRecentWindows, more.recentCountLabel, more.ignoredTitle, more.ignoredCaption,
                          more.addAppButton, more.removeButton, more.behaviorLabel, more.keepInPlace,
                          more.hideBlur].allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                         "\(language.rawValue) has every Focus Blur recent windows and ignore list string")
            suite.expect(all.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                         "\(language.rawValue) has every Focus Blur string")
            if language != .enUS {
                let english = FocusBlurStrings.localized(.enUS)
                suite.expect(strings.groupName != english.groupName && strings.title != english.title
                        && strings.hubDescription != english.hubDescription,
                             "\(language.rawValue) translates the Focus Blur names instead of copying English")
            }
        }
    }
}
