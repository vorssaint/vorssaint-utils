// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum PermissionSystemNamingTests {
    static func run(_ suite: TestSuite) {
        func version(_ major: Int, _ minor: Int, _ patch: Int = 0) -> OperatingSystemVersion {
            OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
        }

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
                                                         localizedLegacy: "Универсальный доступ")
        suite.expect(legacy == "Универсальный доступ",
                     "older systems keep the localized legacy label")
        suite.expect(AccessibilityPermissionNaming.label(for: version(27, 1), localizedLegacy: "Legacy")
                == "Device Control & Data Access",
                     "macOS 27.1 shows the renamed permission")
        suite.expect(AccessibilityPermissionNaming.label(for: version(27, 3), localizedLegacy: "Legacy")
                == "System & App Protection Override",
                     "macOS 27.3 shows the split permission")

        suite.expect(AccessibilityPermissionNaming.symbolName(for: version(26, 6)) == "accessibility",
                     "legacy icon stays accessibility")
        suite.expect(AccessibilityPermissionNaming.symbolName(for: version(27, 0)) == "folder.badge.gearshape",
                     "renamed permission gets a different icon")
        suite.expect(AccessibilityPermissionNaming.symbolName(for: version(27, 3)) == "square.stack.3d.up.fill",
                     "override permission gets its own icon")

        suite.expect(AccessibilityPermissionNaming.guideOverride(for: version(26, 6)) == nil,
                     "legacy guide strings are left untouched")
        let deviceGuide = AccessibilityPermissionNaming.guideOverride(for: version(27, 2))
        suite.expect(deviceGuide?.stepOpen.contains("Device Control & Data Access") == true
                && deviceGuide?.stepToggle.contains("Device Control & Data Access") == true,
                     "27.0-27.2 guide names Device Control & Data Access")
        suite.expect(AccessibilityPermissionNaming.guideOverride(for: version(27, 3)) == nil,
                     "27.3+ uses the localized scoped guide instead of an override")

        suite.expect(AccessibilityPermissionNaming.instruction(for: version(26, 6)) == nil,
                     "legacy rows do not add a second instruction")
        suite.expect(AccessibilityPermissionNaming.instruction(for: version(27, 0))?.contains("Device Control & Data Access") == true,
                     "27.0-27.2 row instruction names the renamed section")
        suite.expect(AccessibilityPermissionNaming.instruction(for: version(27, 3)) == nil,
                     "27.3+ uses the localized scoped instructions")

        let localizedGuide = PermissionGuideStrings.enUS
        let legacyGuide = localizedGuide.applying(nil)
        suite.expect(legacyGuide.stepOpen == localizedGuide.stepOpen
                && legacyGuide.stepToggle == localizedGuide.stepToggle
                && legacyGuide.staleHint == localizedGuide.staleHint
                && legacyGuide.appControlInstructions == localizedGuide.appControlInstructions,
                     "nil override preserves the localized guide")
        let appliedOverride = AccessibilityPermissionNaming.guideOverride(for: version(27, 2))
        let overrideGuideStrings = localizedGuide.applying(appliedOverride)
        suite.expect(overrideGuideStrings.stepOpen == appliedOverride?.stepOpen
                && overrideGuideStrings.stepToggle == appliedOverride?.stepToggle
                && overrideGuideStrings.title == localizedGuide.title
                && overrideGuideStrings.granted == localizedGuide.granted
                && overrideGuideStrings.chooseApps == localizedGuide.chooseApps,
                     "guide override replaces only the destination and action steps")
        let overrideSteps = localizedGuide.steps(with: appliedOverride)
        suite.expect(overrideSteps == [appliedOverride?.stepOpen ?? "",
                                       appliedOverride?.stepToggle ?? "",
                                       localizedGuide.stepReturn],
                     "27.0-27.2 card names the renamed pane in three steps")
        suite.expect(localizedGuide.steps(with: nil) == [localizedGuide.stepOpen,
                localizedGuide.stepToggle, localizedGuide.stepReturn],
                     "legacy card keeps its three localized steps")

        for language in AppLanguage.allCases {
            let guide = FeatureStrings.permissionGuide(language)
            suite.expect(guide.appControlInstructions.contains("+")
                    && guide.appControlInstructions.contains("Recently Requested"),
                         "scoped instructions mention Recently Requested in \(language)")
        }

        // Feature hub strings keep their per-language layout while the
        // current-system name helper falls back to the localized legacy copy.
        let hub = FeatureStrings.hub(.enUS)
        suite.expect(!hub.accessibilityPermissionDisplayName.isEmpty,
                     "hub exposes the current permission name")
        suite.expect(Strings.enUS.accessibilityPermissionDisplayName
                == AccessibilityPermissionNaming.currentLabel(localizedLegacy: Strings.enUS.permissionAccessibility),
                     "Strings display name follows the current system naming")
    }
}
