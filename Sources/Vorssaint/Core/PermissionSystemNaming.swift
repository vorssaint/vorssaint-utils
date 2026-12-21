// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The TCC Accessibility permission was renamed and split across macOS 27.
/// These pure helpers take an explicit `OperatingSystemVersion` so every
/// range can be covered by unit tests without depending on the host OS.
enum AccessibilityPermissionNaming {
    enum Variant: Equatable {
        /// macOS 26 and earlier: Accessibility.
        case accessibility
        /// macOS 27.0 through 27.2: Device Control & Data Access.
        case deviceControlDataAccess
        /// macOS 27.3 and later: System & App Protection Override with manual add.
        case systemAppProtectionOverride
    }

    struct GuideOverride: Equatable {
        let stepOpen: String
        let stepToggle: String
    }

    static func variant(for version: OperatingSystemVersion) -> Variant {
        if version.majorVersion < 27 { return .accessibility }
        if version.majorVersion == 27 && version.minorVersion < 3 {
            return .deviceControlDataAccess
        }
        return .systemAppProtectionOverride
    }

    /// Older systems keep their localized legacy label; macOS 27 uses the
    /// localized names from the current string catalog.
    static func label(for version: OperatingSystemVersion,
                      localizedLegacy: String,
                      guide: PermissionGuideStrings) -> String {
        switch variant(for: version) {
        case .accessibility: return localizedLegacy
        case .deviceControlDataAccess: return guide.deviceControl
        case .systemAppProtectionOverride: return guide.appControl
        }
    }

    static func symbolName(for version: OperatingSystemVersion) -> String {
        switch variant(for: version) {
        case .accessibility: return "accessibility"
        case .deviceControlDataAccess: return "folder.badge.gearshape"
        case .systemAppProtectionOverride: return "square.stack.3d.up.fill"
        }
    }

    /// Overrides the two instructions that name the destination or action.
    /// Everything else (title, waiting, granted, stale hint) stays localized.
    static func guideOverride(for version: OperatingSystemVersion,
                              guide: PermissionGuideStrings) -> GuideOverride? {
        switch variant(for: version) {
        case .accessibility:
            return nil
        case .deviceControlDataAccess:
            return GuideOverride(stepOpen: guide.deviceStepOpen,
                                 stepToggle: guide.deviceStepToggle)
        case .systemAppProtectionOverride:
            // macOS 27.3+ uses the localized scoped-access guide
            // (`PermissionGuideStrings.appControlPath` and `overrideProtections`).
            return nil
        }
    }

    /// Inline directions for permission rows and the Features portal. Legacy
    /// systems keep their existing localized copy and return nil here.
    static func instruction(for version: OperatingSystemVersion,
                            guide: PermissionGuideStrings) -> String? {
        switch variant(for: version) {
        case .accessibility:
            return nil
        case .deviceControlDataAccess:
            return guide.deviceInstruction
        case .systemAppProtectionOverride:
            // Handled by the localized `appControlInstructions` on 27.3+.
            return nil
        }
    }

    // MARK: - Current system

    static var currentVersion: OperatingSystemVersion {
        ProcessInfo.processInfo.operatingSystemVersion
    }

    static var currentSymbolName: String {
        symbolName(for: currentVersion)
    }

    static func currentGuideOverride(guide: PermissionGuideStrings) -> GuideOverride? {
        guideOverride(for: currentVersion, guide: guide)
    }

    static func currentInstruction(guide: PermissionGuideStrings) -> String? {
        instruction(for: currentVersion, guide: guide)
    }

    static func currentLabel(localizedLegacy: String, guide: PermissionGuideStrings) -> String {
        label(for: currentVersion, localizedLegacy: localizedLegacy, guide: guide)
    }
}

extension Strings {
    /// Localized name on macOS 26 and earlier; the renamed system settings
    /// term on macOS 27 and later.
    func accessibilityPermissionDisplayName(_ language: AppLanguage) -> String {
        AccessibilityPermissionNaming.currentLabel(
            localizedLegacy: permissionAccessibility,
            guide: FeatureStrings.permissionGuide(language))
    }
}
