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

        suite.expect(AccessibilityPermissionNaming.guideOverride(for: version(26, 6), guide: enGuide) == nil,
                     "legacy guide strings are left untouched")
        let deviceGuide = AccessibilityPermissionNaming.guideOverride(for: version(27, 2), guide: enGuide)
        suite.expect(deviceGuide?.stepOpen == enGuide.deviceStepOpen
                && deviceGuide?.stepToggle == enGuide.deviceStepToggle,
                     "27.0-27.2 guide uses the localized Device Control & Data Access strings")
        suite.expect(deviceGuide?.stepOpen.contains("Open System Settings") == true
                && deviceGuide?.stepOpen.contains("macOS opened") == false,
                     "27.0-27.2 guide points at the prompt's Open System Settings button")
        suite.expect(AccessibilityPermissionNaming.guideOverride(for: version(27, 3), guide: enGuide) == nil,
                     "27.3+ uses the localized scoped guide instead of an override")

        suite.expect(AccessibilityPermissionNaming.instruction(for: version(26, 6), guide: enGuide) == nil,
                     "legacy rows do not add a second instruction")
        suite.expect(AccessibilityPermissionNaming.instruction(for: version(27, 0), guide: enGuide)
                == enGuide.deviceInstruction,
                     "27.0-27.2 row instruction names the renamed section")
        suite.expect(AccessibilityPermissionNaming.instruction(for: version(27, 3), guide: enGuide) == nil,
                     "27.3+ uses the localized scoped instructions")

        let localizedGuide = enGuide
        let legacyGuide = localizedGuide.applying(nil)
        suite.expect(legacyGuide.stepOpen == localizedGuide.stepOpen
                && legacyGuide.stepToggle == localizedGuide.stepToggle
                && legacyGuide.staleHint == localizedGuide.staleHint
                && legacyGuide.appControlInstructions == localizedGuide.appControlInstructions,
                     "nil override preserves the localized guide")
        let appliedOverride = AccessibilityPermissionNaming.guideOverride(for: version(27, 2), guide: enGuide)
        let overrideGuideStrings = localizedGuide.applying(appliedOverride)
        suite.expect(overrideGuideStrings.stepOpen == appliedOverride?.stepOpen
                && overrideGuideStrings.stepToggle == appliedOverride?.stepToggle
                && overrideGuideStrings.title == localizedGuide.title
                && overrideGuideStrings.granted == localizedGuide.granted
                && overrideGuideStrings.overrideProtections == localizedGuide.overrideProtections,
                     "guide override replaces only the destination and action steps")
        let overrideSteps = localizedGuide.steps(with: appliedOverride)
        suite.expect(overrideSteps == [localizedGuide.deviceStepOpen,
                                       localizedGuide.deviceStepToggle,
                                       localizedGuide.stepReturn],
                     "27.0-27.2 card names the renamed pane in three localized steps")
        suite.expect(localizedGuide.steps(with: nil) == [localizedGuide.stepOpen,
                localizedGuide.stepToggle, localizedGuide.stepReturn],
                     "legacy card keeps its three localized steps")

        for language in AppLanguage.allCases {
            let guide = FeatureStrings.permissionGuide(language)
            suite.expect(guide.appControlInstructions.contains(guide.appControl)
                    && guide.appControlInstructions.contains("+")
                    && guide.overrideProtections.contains("+"),
                         "app-control instructions describe the override flow in \(language.rawValue)")
            suite.expect(!guide.deviceControl.isEmpty
                    && !guide.deviceStepOpen.isEmpty
                    && !guide.deviceStepToggle.isEmpty
                    && !guide.deviceInstruction.isEmpty,
                         "device-control strings are present in \(language.rawValue)")
            suite.expect(AccessibilityPermissionNaming.label(for: version(27, 1),
                                                             localizedLegacy: "Legacy",
                                                             guide: guide) == guide.deviceControl
                    && AccessibilityPermissionNaming.label(for: version(27, 3),
                                                           localizedLegacy: "Legacy",
                                                           guide: guide) == guide.appControl,
                         "macOS 27 labels use the localized catalog in \(language.rawValue)")
            let override = AccessibilityPermissionNaming.guideOverride(for: version(27, 1), guide: guide)
            suite.expect(override?.stepOpen == guide.deviceStepOpen
                    && override?.stepToggle == guide.deviceStepToggle
                    && AccessibilityPermissionNaming.instruction(for: version(27, 1), guide: guide)
                        == guide.deviceInstruction,
                         "Device Control guide and instruction are localized in \(language.rawValue)")
            if language != .enUS {
                suite.expect(guide.deviceControl != enGuide.deviceControl
                        && guide.deviceStepOpen != enGuide.deviceStepOpen
                        && guide.deviceStepToggle != enGuide.deviceStepToggle
                        && guide.deviceInstruction != enGuide.deviceInstruction
                        && guide.appControl != enGuide.appControl
                        && guide.overrideProtections != enGuide.overrideProtections,
                             "macOS 27 strings are translated in \(language.rawValue)")
            }
        }

        // Feature hub strings keep their per-language layout while the
        // current-system name helper falls back to the localized legacy copy.
        let hub = FeatureStrings.hub(.enUS)
        suite.expect(!hub.accessibilityPermissionDisplayName(.enUS).isEmpty,
                     "hub exposes the current permission name")
        suite.expect(Strings.enUS.accessibilityPermissionDisplayName(.enUS)
                == AccessibilityPermissionNaming.currentLabel(localizedLegacy: Strings.enUS.permissionAccessibility,
                                                               guide: enGuide),
                     "Strings display name follows the current system naming")
        let ruGuide = FeatureStrings.permissionGuide(.ru)
        let ruHub = FeatureStrings.hub(.ru)
        suite.expect(Strings.ru.accessibilityPermissionDisplayName(.ru)
                == AccessibilityPermissionNaming.currentLabel(localizedLegacy: Strings.ru.permissionAccessibility,
                                                               guide: ruGuide)
                && ruHub.accessibilityPermissionDisplayName(.ru)
                == AccessibilityPermissionNaming.currentLabel(localizedLegacy: ruHub.permAccessibility,
                                                               guide: ruGuide),
                     "display names follow the current naming in every language")
    }
}
