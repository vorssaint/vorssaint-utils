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

    /// Everything the permission UI presents for one OS version and grant
    /// state. Keeping this decision outside the views lets the same rules be
    /// tested for macOS 26, 27.0–27.2 and 27.3+ without the host OS.
    struct Presentation: Equatable {
        let name: String
        let symbolName: String
        /// The numbered steps on the guide card.
        let steps: [String]
        /// Shown only while the permission is missing. A partial grant is a
        /// valid choice and never invites the full override flow.
        let instruction: String?
        /// Shown for a partial grant instead of the full-access instructions.
        let partialHint: String?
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
            return guide.appControlInstructions
        }
    }

    static func presentation(for version: OperatingSystemVersion,
                             language: AppLanguage,
                             localizedLegacy: String,
                             scope: AccessibilityScope,
                             guide: PermissionGuideStrings? = nil) -> Presentation {
        let guide = guide ?? FeatureStrings.permissionGuide(language)
        let variant = variant(for: version)
        let instruction = scope == .missing ? instruction(for: version, guide: guide) : nil
        return Presentation(
            name: label(for: version, localizedLegacy: localizedLegacy, guide: guide),
            symbolName: symbolName(for: version),
            steps: guide.steps(for: variant),
            instruction: instruction,
            partialHint: scope == .partial ? guide.partialHint : nil)
    }

    /// The Features hub stores its own legacy fallback string per language;
    /// the visible name still uses the explicit `language` passed by the view
    /// instead of reading the process-wide current language.
    static func hubName(for version: OperatingSystemVersion,
                        language: AppLanguage,
                        hub: FeatureHubStrings) -> String {
        label(for: version,
              localizedLegacy: hub.permAccessibility,
              guide: FeatureStrings.permissionGuide(language))
    }

    // MARK: - Current system

    static var currentVersion: OperatingSystemVersion {
        ProcessInfo.processInfo.operatingSystemVersion
    }

    static var currentSymbolName: String {
        symbolName(for: currentVersion)
    }

    static func currentPresentation(language: AppLanguage,
                                    localizedLegacy: String,
                                    scope: AccessibilityScope,
                                    guide: PermissionGuideStrings? = nil) -> Presentation {
        presentation(for: currentVersion,
                     language: language,
                     localizedLegacy: localizedLegacy,
                     scope: scope,
                     guide: guide)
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

    /// Older alert captions name the legacy permission. Replace that exact
    /// localized term with the current macOS name so no dialog sends someone
    /// to a pane that no longer holds this permission.
    func accessibilityNamed(_ template: String, language: AppLanguage) -> String {
        let legacy = permissionAccessibility
        let current = accessibilityPermissionDisplayName(language)
        guard !legacy.isEmpty, legacy != current else { return template }
        return template.replacingOccurrences(of: legacy, with: current)
    }
}
