// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Reads and writes macOS global menu bar status item spacing keys
/// (`NSStatusItemSpacing` and `NSStatusItemSelectionPadding`) in the
/// current-host global domain, then refreshes system menu bar daemons.
enum SystemMenuBarSpacingSupport {
    static let spacingKey = "NSStatusItemSpacing"
    static let selectionPaddingKey = "NSStatusItemSelectionPadding"
    static let defaultSpacing = 16
    static let range = 0...16

    static func sanitized(_ value: Int) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    static func parse(_ raw: Any?) -> Int? {
        if let number = raw as? NSNumber {
            return sanitized(number.intValue)
        }
        if let text = raw as? String, let parsed = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return sanitized(parsed)
        }
        return nil
    }

    /// Normalizes a chosen slider value into the value written to macOS.
    /// Returning nil removes the custom overrides and restores the system default.
    static func storedValue(for value: Int?) -> Int? {
        guard let value else { return nil }
        let clamped = sanitized(value)
        return clamped >= defaultSpacing ? nil : clamped
    }
}

/// System touch points injected so tests never modify the live user's defaults
/// or restart ControlCenter.
struct SystemMenuBarSpacingSystem {
    var read: (String) -> Int?
    var write: (String, Int?) -> Bool
    var restartSystemBars: () -> Bool
}

extension SystemMenuBarSpacingSystem {
    static let live = SystemMenuBarSpacingSystem(
        read: { key in
            CFPreferencesSynchronize(kCFPreferencesAnyApplication,
                                     kCFPreferencesCurrentUser,
                                     kCFPreferencesCurrentHost)
            let raw = CFPreferencesCopyValue(key as CFString,
                                             kCFPreferencesAnyApplication,
                                             kCFPreferencesCurrentUser,
                                             kCFPreferencesCurrentHost)
            return SystemMenuBarSpacingSupport.parse(raw)
        },
        write: { key, value in
            CFPreferencesSetValue(key as CFString,
                                  value.map { NSNumber(value: $0) },
                                  kCFPreferencesAnyApplication,
                                  kCFPreferencesCurrentUser,
                                  kCFPreferencesCurrentHost)
            return CFPreferencesSynchronize(kCFPreferencesAnyApplication,
                                            kCFPreferencesCurrentUser,
                                            kCFPreferencesCurrentHost)
        },
        restartSystemBars: {
            let cc = Shell.run("/usr/bin/killall", ["ControlCenter"]).status == 0
            let sui = Shell.run("/usr/bin/killall", ["SystemUIServer"]).status == 0
            return cc || sui
        }
    )
}

final class SystemMenuBarSpacingManager {
    static let shared = SystemMenuBarSpacingManager(system: .live)

    private let system: SystemMenuBarSpacingSystem
    /// Captured once when the app starts so the UI knows whether Vorssaint's
    /// own process needs a relaunch to reflect a newer global spacing value.
    let launchedSpacing: Int?

    init(system: SystemMenuBarSpacingSystem) {
        self.system = system
        self.launchedSpacing = Self.readStoredSpacing(from: system)
    }

    func currentSpacing() -> Int? {
        Self.readStoredSpacing(from: system)
    }

    @discardableResult
    func apply(_ value: Int?) -> Bool {
        let target = SystemMenuBarSpacingSupport.storedValue(for: value)
        let wroteSpacing = system.write(SystemMenuBarSpacingSupport.spacingKey, target)
        let wrotePadding = system.write(SystemMenuBarSpacingSupport.selectionPaddingKey, target)
        guard wroteSpacing && wrotePadding else { return false }
        _ = system.restartSystemBars()
        return true
    }

    private static func readStoredSpacing(from system: SystemMenuBarSpacingSystem) -> Int? {
        guard let raw = system.read(SystemMenuBarSpacingSupport.spacingKey) else { return nil }
        return SystemMenuBarSpacingSupport.storedValue(for: raw)
    }

    static func relaunchCurrentApp() {
        let bundlePath = Bundle.main.bundlePath
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.4; /usr/bin/open \"$1\"", "_", bundlePath]
        try? process.run()
        DispatchQueue.main.async {
            NSApp.terminate(nil)
        }
    }
}
