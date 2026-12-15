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

    static let deviceControlDataAccessLabel = "Device Control & Data Access"
    static let systemAppProtectionOverrideLabel = "System & App Protection Override"

    static func variant(for version: OperatingSystemVersion) -> Variant {
        if version.majorVersion < 27 { return .accessibility }
        if version.majorVersion == 27 && version.minorVersion < 3 {
            return .deviceControlDataAccess
        }
        return .systemAppProtectionOverride
    }

    /// New system names are English for now, falling back to the existing
    /// localized label on systems where the rename has not happened.
    static func label(for version: OperatingSystemVersion, localizedLegacy: String) -> String {
        switch variant(for: version) {
        case .accessibility: return localizedLegacy
        case .deviceControlDataAccess: return deviceControlDataAccessLabel
        case .systemAppProtectionOverride: return systemAppProtectionOverrideLabel
        }
    }

    static func symbolName(for version: OperatingSystemVersion) -> String {
        switch variant(for: version) {
        case .accessibility: return "accessibility"
        case .deviceControlDataAccess: return "slider.horizontal.3"
        case .systemAppProtectionOverride: return "shield.lefthalf.filled"
        }
    }

    /// Overrides the two instructions that name the destination or action.
    /// Everything else (title, waiting, granted, stale hint) stays localized.
    static func guideOverride(for version: OperatingSystemVersion) -> GuideOverride? {
        switch variant(for: version) {
        case .accessibility:
            return nil
        case .deviceControlDataAccess:
            return GuideOverride(
                stepOpen: "macOS opened System Settings to Privacy & Security › Device Control & Data Access.",
                stepToggle: "Turn Vorssaint on in the Device Control & Data Access list.")
        case .systemAppProtectionOverride:
            return GuideOverride(
                stepOpen: "macOS opened System Settings to Privacy & Security › System & App Protection Override.",
                stepToggle: "Click + to add Vorssaint, then turn on its override and confirm.")
        }
    }

    /// Inline directions for permission rows and the Features portal. Legacy
    /// systems keep their existing localized copy and return nil here.
    static func instruction(for version: OperatingSystemVersion) -> String? {
        switch variant(for: version) {
        case .accessibility:
            return nil
        case .deviceControlDataAccess:
            return "Open System Settings › Privacy & Security › Device Control & Data Access and turn on Vorssaint."
        case .systemAppProtectionOverride:
            return "Open System Settings › Privacy & Security › System & App Protection Override, click + to add Vorssaint, then allow the override."
        }
    }

    static func requiresManualAdd(for version: OperatingSystemVersion) -> Bool {
        variant(for: version) == .systemAppProtectionOverride
    }

    // MARK: - Current system

    static var currentVersion: OperatingSystemVersion {
        ProcessInfo.processInfo.operatingSystemVersion
    }

    static var currentVariant: Variant {
        variant(for: currentVersion)
    }

    static var currentSymbolName: String {
        symbolName(for: currentVersion)
    }

    static var currentGuideOverride: GuideOverride? {
        guideOverride(for: currentVersion)
    }

    static var currentInstruction: String? {
        instruction(for: currentVersion)
    }

    static func currentLabel(localizedLegacy: String) -> String {
        label(for: currentVersion, localizedLegacy: localizedLegacy)
    }
}

extension Strings {
    /// Localized name on macOS 26 and earlier; the renamed system settings
    /// term on macOS 27 and later.
    var accessibilityPermissionDisplayName: String {
        AccessibilityPermissionNaming.currentLabel(localizedLegacy: permissionAccessibility)
    }
}
