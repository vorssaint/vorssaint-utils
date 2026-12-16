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

    enum SettingsDestination: Equatable {
        /// Legacy `Privacy_Accessibility` anchor.
        case accessibilityPane
        /// General Privacy & Security root, used when the old anchor points
        /// at a section that no longer holds this permission.
        case privacySecurityRoot
    }

    struct GuideOverride: Equatable {
        let stepOpen: String
        let stepToggle: String
        /// Extra steps between the action and the localized return step.
        let extraSteps: [String]

        init(stepOpen: String, stepToggle: String, extraSteps: [String] = []) {
            self.stepOpen = stepOpen
            self.stepToggle = stepToggle
            self.extraSteps = extraSteps
        }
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
        case .deviceControlDataAccess: return "folder.badge.gearshape"
        case .systemAppProtectionOverride: return "square.stack.3d.up.fill"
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
                stepOpen: "System Settings is open on Privacy & Security. Choose System & App Protection Override.",
                stepToggle: "Click + to add Vorssaint.",
                extraSteps: [
                    "Select Vorssaint in the list.",
                    "Click Override System Protections.",
                    "Click OK on all confirmation warnings.",
                    "Select Allow, then authenticate with Touch ID or a password.",
                ])
        }
    }

    /// Where `openAccessibilitySettings()` should send the person. Keep the
    /// legacy `Privacy_Accessibility` anchor for macOS 26 and the 27.0-27.2
    /// rename. On 27.3+ the issue reports that the old anchor lands on the
    /// Accessibility section reserved for entitled assistive tools, so open
    /// the general Privacy & Security page and let the guide name the new
    /// section.
    static func settingsDestination(for version: OperatingSystemVersion) -> SettingsDestination {
        switch variant(for: version) {
        case .accessibility, .deviceControlDataAccess: return .accessibilityPane
        case .systemAppProtectionOverride: return .privacySecurityRoot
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

    static var currentSettingsDestination: SettingsDestination {
        settingsDestination(for: currentVersion)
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
