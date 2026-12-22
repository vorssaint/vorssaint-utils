// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum PermissionSystemNamingTests {
    static func run(_ suite: TestSuite) {
        func version(_ major: Int, _ minor: Int, _ patch: Int = 0) -> OperatingSystemVersion {
            OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
        }

        let enGuide = PermissionGuideStrings.enUS
        suite.expect(enGuide.deviceControl == "Device Control & Data Access"
                && enGuide.appControl == "System & App Protection Override",
                     "English keeps the macOS 27 permission names")

        suite.expect(AccessibilityPermissionNaming.variant(for: version(26, 7, 9)) == .accessibility,
                     "macOS 26 and earlier keep the Accessibility name")
        suite.expect(AccessibilityPermissionNaming.variant(for: version(27, 0)) == .deviceControlDataAccess,
                     "macOS 27.0 uses Device Control & Data Access")
        suite.expect(AccessibilityPermissionNaming.variant(for: version(27, 2, 9)) == .deviceControlDataAccess,
                     "macOS 27.2 still uses Device Control & Data Access")
        suite.expect(AccessibilityPermissionNaming.variant(for: version(27, 3)) == .systemAppProtectionOverride,
                     "macOS 27.3 switches to System & App Protection Override")
        suite.expect(AccessibilityPermissionNaming.variant(for: version(28, 0)) == .systemAppProtectionOverride,
                     "later major versions stay on System & App Protection Override")

        let legacy = AccessibilityPermissionNaming.label(for: version(26, 7),
                                                         localizedLegacy: "Универсальный доступ",
                                                         guide: enGuide)
        suite.expect(legacy == "Универсальный доступ",
                     "older systems keep the localized legacy label")
        suite.expect(AccessibilityPermissionNaming.label(for: version(27, 1),
                                                         localizedLegacy: "Legacy",
                                                         guide: enGuide) == enGuide.deviceControl,
                     "macOS 27.1 shows the renamed permission")
        suite.expect(AccessibilityPermissionNaming.label(for: version(27, 3),
                                                         localizedLegacy: "Legacy",
                                                         guide: enGuide) == enGuide.appControl,
                     "macOS 27.3 shows the split permission")

        suite.expect(AccessibilityPermissionNaming.symbolName(for: version(26, 6)) == "accessibility",
                     "legacy icon stays accessibility")
        suite.expect(AccessibilityPermissionNaming.symbolName(for: version(27, 0)) == "folder.badge.gearshape",
                     "renamed permission gets a different icon")
        suite.expect(AccessibilityPermissionNaming.symbolName(for: version(27, 3)) == "square.stack.3d.up.fill",
                     "override permission gets its own icon")

        suite.expect(AccessibilityPermissionNaming.instruction(for: version(26, 6), guide: enGuide) == nil,
                     "legacy rows do not add a second instruction")
        suite.expect(AccessibilityPermissionNaming.instruction(for: version(27, 0), guide: enGuide)
                == enGuide.deviceInstruction,
                     "27.0-27.2 row instruction names the renamed section")
        suite.expect(AccessibilityPermissionNaming.instruction(for: version(27, 3), guide: enGuide)
                == enGuide.appControlInstructions,
                     "27.3+ row instruction uses the override route")

        // Presentation is the single source the UI selects from: check the
        // visible name, steps and partial/missing instructions per version.
        let missingLegacy = AccessibilityPermissionNaming.presentation(
            for: version(26, 7), language: .enUS, localizedLegacy: "Legacy",
            scope: .missing, guide: enGuide)
        suite.expect(missingLegacy.name == "Legacy"
                && missingLegacy.steps == [enGuide.stepOpen, enGuide.stepToggle, enGuide.stepReturn]
                && missingLegacy.instruction == nil && missingLegacy.partialHint == nil,
                     "legacy presentation keeps its localized steps")

        let missingDevice = AccessibilityPermissionNaming.presentation(
            for: version(27, 1), language: .enUS, localizedLegacy: "Legacy",
            scope: .missing, guide: enGuide)
        suite.expect(missingDevice.name == enGuide.deviceControl
                && missingDevice.steps == [enGuide.deviceStepOpen, enGuide.deviceStepToggle, enGuide.stepReturn]
                && missingDevice.instruction == enGuide.deviceInstruction
                && missingDevice.partialHint == nil,
                     "27.0-27.2 presentation names the renamed pane")

        let missingOverride = AccessibilityPermissionNaming.presentation(
            for: version(27, 3), language: .enUS, localizedLegacy: "Legacy",
            scope: .missing, guide: enGuide)
        suite.expect(missingOverride.name == enGuide.appControl
                && missingOverride.name == "System & App Protection Override"
                && missingOverride.steps == [enGuide.appControlPath,
                                              enGuide.overrideProtections, enGuide.stepReturn]
                && missingOverride.instruction == enGuide.appControlInstructions
                && missingOverride.partialHint == nil,
                     "27.3+ presentation shows the exact System & App Protection Override label")

        let partialOverride = AccessibilityPermissionNaming.presentation(
            for: version(27, 3), language: .enUS, localizedLegacy: "Legacy",
            scope: .partial, guide: enGuide)
        suite.expect(partialOverride.instruction == nil
                && partialOverride.partialHint == enGuide.partialHint,
                     "partial grants never receive the full override instructions")

        // The guide steps must never fall back to the legacy "turn on in
        // that list" copy on 27.3+, even without a guide override object.
        suite.expect(enGuide.steps(for: .accessibility)
                == [enGuide.stepOpen, enGuide.stepToggle, enGuide.stepReturn],
                     "legacy guide uses the legacy steps")
        suite.expect(enGuide.steps(for: .deviceControlDataAccess)
                == [enGuide.deviceStepOpen, enGuide.deviceStepToggle, enGuide.stepReturn],
                     "27.0-27.2 guide names the renamed pane in three localized steps")
        suite.expect(enGuide.steps(for: .systemAppProtectionOverride)
                == [enGuide.appControlPath, enGuide.overrideProtections, enGuide.stepReturn],
                     "27.3+ guide always uses the override steps")

        // The wait timeout is bounded on every path, including the slower
        // override grant. A resolved card is never marked stale.
        suite.expect(PermissionGuideTiming.staleInterval(isAccessibility: true, scoped: true)
                > PermissionGuideTiming.staleInterval(isAccessibility: true, scoped: false),
                     "the scoped override waits longer than the legacy toggle")
        suite.expect(PermissionGuideTiming.staleInterval(isAccessibility: false, scoped: true)
                == PermissionGuideTiming.staleInterval(isAccessibility: false, scoped: false),
                     "screen recording keeps the short stale delay")
        suite.expect(PermissionGuideTiming.staleInterval(isAccessibility: true, scoped: true) > 0
                && PermissionGuideTiming.staleInterval(isAccessibility: true, scoped: false)
                == PermissionGuideTiming.staleDelay,
                     "every guide path has a finite stale delay")

        // Opening System Settings directly must register the request on
        // 27.3+ without changing older versions.
        var registrations = 0
        let shouldRegister = AccessibilityRequestFlow.registerBeforeOpening(
            version: version(27, 3), trusted: false) { registrations += 1 }
        suite.expect(shouldRegister && registrations == 1,
                     "27.3+ registers before opening Settings")
        registrations = 0
        _ = AccessibilityRequestFlow.registerBeforeOpening(
            version: version(27, 3), trusted: true) { registrations += 1 }
        _ = AccessibilityRequestFlow.registerBeforeOpening(
            version: version(27, 2), trusted: false) { registrations += 1 }
        _ = AccessibilityRequestFlow.registerBeforeOpening(
            version: version(26, 7), trusted: false) { registrations += 1 }
        suite.expect(registrations == 0,
                     "granted and older systems do not register a legacy request")

        // The consent copy must explain the scope instead of coaching users
        // through warnings and authentication.
        suite.expect(enGuide.overrideProtections.contains("Override System Protections")
                && enGuide.overrideProtections.contains("Choose App")
                && enGuide.overrideProtections.contains("Dock")
                && enGuide.overrideProtections.contains("Finder")
                && enGuide.overrideProtections.contains("warn")
                && !enGuide.overrideProtections.contains("Touch ID")
                && !enGuide.overrideProtections.lowercased().contains("authenticate")
                && !enGuide.overrideProtections.lowercased().contains("confirm the warning"),
                     "27.3+ consent explains the scope and avoids coaching through warnings")
        suite.expect(enGuide.overrideStaleHint.contains("+")
                && enGuide.overrideStaleHint.contains("Choose App"),
                     "the override stale hint offers a manual-add fallback")
        suite.expect(enGuide.diskHint.contains("Choose App"),
                     "Full Disk Access fallback names the Choose App menu item")

        for language in AppLanguage.allCases {
            let guide = FeatureStrings.permissionGuide(language)
            suite.expect(guide.appControlInstructions.contains(guide.appControl)
                    && guide.appControlInstructions.contains("+")
                    && guide.overrideProtections.contains("+")
                    && !guide.partialHint.isEmpty
                    && !guide.overrideStaleHint.isEmpty,
                         "app-control instructions and fallbacks exist in \(language.rawValue)")
            suite.expect(!guide.deviceControl.isEmpty
                    && !guide.deviceStepOpen.isEmpty
                    && !guide.deviceStepToggle.isEmpty
                    && !guide.deviceInstruction.isEmpty,
                         "device-control strings are present in \(language.rawValue)")
            suite.expect(AccessibilityPermissionNaming.presentation(
                for: version(27, 3), language: language, localizedLegacy: "Legacy",
                scope: .missing, guide: guide).name == guide.appControl,
                         "macOS 27.3 UI label uses the localized pane name in \(language.rawValue)")
            if language != .enUS {
                suite.expect(guide.deviceControl != enGuide.deviceControl
                        && guide.deviceStepOpen != enGuide.deviceStepOpen
                        && guide.deviceStepToggle != enGuide.deviceStepToggle
                        && guide.deviceInstruction != enGuide.deviceInstruction
                        && guide.appControl != enGuide.appControl
                        && guide.overrideProtections != enGuide.overrideProtections
                        && guide.partialHint != enGuide.partialHint
                        && guide.overrideStaleHint != enGuide.overrideStaleHint,
                             "macOS 27 strings are translated in \(language.rawValue)")
            }
        }

        // Feature hub names use the language they were given instead of the
        // process-wide current language, and keep the legacy fallback.
        let ruGuide = FeatureStrings.permissionGuide(.ru)
        let ruHub = FeatureStrings.hub(.ru)
        suite.expect(Strings.ru.accessibilityPermissionDisplayName(.ru)
                == AccessibilityPermissionNaming.currentLabel(localizedLegacy: Strings.ru.permissionAccessibility,
                                                               guide: ruGuide)
                && AccessibilityPermissionNaming.hubName(for: AccessibilityPermissionNaming.currentVersion,
                                                         language: .ru, hub: ruHub)
                == AccessibilityPermissionNaming.currentLabel(localizedLegacy: ruHub.permAccessibility,
                                                               guide: ruGuide),
                     "display names follow the current naming and passed language")

        for language in AppLanguage.allCases {
            let strings = Strings.localized(language)
            let legacy = strings.permissionAccessibility
            let current = strings.accessibilityPermissionDisplayName(language)
            let sample = "\(legacy) text"
            suite.expect(strings.accessibilityNamed(sample, language: language) == "\(current) text",
                         "alert replacement names the current permission in \(language.rawValue)")
            if current != legacy {
                let windowLayout = FeatureStrings.windowLayout(language)
                let raw = [strings.cleaningNeedsAxTitle, strings.cleaningNeedsAxBody,
                           strings.musicBlockCaption, strings.advancedResetDescription,
                           windowLayout.permissionCaption, windowLayout.missingPermission,
                           FeatureStrings.radialMenu(language).permissionCaption,
                           FeatureStrings.notch(language).menuBarAccessHint,
                           FeatureStrings.screenshot(language).scrollingAutoScrollCaption,
                           FeatureStrings.quitProtection(language).accessibilityCaption,
                           FeatureStrings.superKey(language).keyboardTapRetry]
                for template in raw {
                    suite.expect(template.contains(legacy)
                             && !strings.accessibilityNamed(template, language: language).contains(legacy),
                                 "legacy permission name is replaced in every user-facing caption in \(language.rawValue)")
                }
            }
        }
    }
}
