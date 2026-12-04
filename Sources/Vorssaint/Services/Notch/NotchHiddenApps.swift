// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// When a listed app keeps Dynamic Island out of its way (issue #4715).
enum NotchHiddenAppRule: String, CaseIterable, Equatable {
    /// While the app is in front in full screen, a Space or its own.
    case fullScreen
    /// Whenever the app is in front, in full screen or not.
    case always
}

/// Apps the island stays away from entirely: no window, no cutout and no
/// hover target, unlike "Hide content in full screen", which keeps a
/// clickable cutout on a notched display.
enum NotchHiddenApps {
    static func rules(storedValue: [String: Any]?) -> [String: NotchHiddenAppRule] {
        guard let storedValue else { return [:] }
        var rules: [String: NotchHiddenAppRule] = [:]
        for raw in storedValue.keys.sorted() {
            guard let identity = sanitizedIdentity(raw),
                  let value = storedValue[raw] as? String,
                  let rule = NotchHiddenAppRule(rawValue: value) else { continue }
            rules[identity] = rule
        }
        return rules
    }

    static func storedValue(_ rules: [String: NotchHiddenAppRule]) -> [String: String] {
        var stored: [String: String] = [:]
        for (raw, rule) in rules {
            guard let identity = sanitizedIdentity(raw) else { continue }
            stored[identity] = rule.rawValue
        }
        return stored
    }

    static func saved(in defaults: UserDefaults = .standard) -> [String: NotchHiddenAppRule] {
        rules(storedValue: defaults.dictionary(forKey: DefaultsKey.notchHiddenApps))
    }

    /// A program listed by its path is matched by that path even when it
    /// reports a bundle identifier, as a JVM does once AWT registers it
    /// (issue #1009), and that entry wins over one for its identifier.
    static func rule(bundleID: String?, executablePath: @autoclosure () -> String?,
                     rules: [String: NotchHiddenAppRule]) -> NotchHiddenAppRule? {
        guard !rules.isEmpty else { return nil }
        return MouseAppExceptionSupport.identities(
            bundleID: bundleID,
            executablePath: executablePath(),
            readsPath: rules.keys.contains(where: MouseAppExceptionSupport.isExecutablePathIdentity))
            .compactMap { rules[$0] }.last
    }

    /// The display's owner is the app in front there. An app that keeps the
    /// island away at all times must also be the frontmost app, so a window
    /// it left behind another app's never hides the island.
    static func hides(rule: NotchHiddenAppRule?, displayFullscreen: Bool, ownerIsFrontmost: Bool) -> Bool {
        switch rule {
        case .fullScreen: return displayFullscreen
        case .always: return displayFullscreen || ownerIsFrontmost
        case nil: return false
        }
    }

    /// A file name may legally end in a space, so only an identifier is trimmed.
    private static func sanitizedIdentity(_ raw: String) -> String? {
        let identity = MouseAppExceptionSupport.isExecutablePathIdentity(raw)
            ? raw : raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return identity.isEmpty ? nil : identity
    }
}
