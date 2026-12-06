// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// A sound the island plays when it mirrors a notification. The native
/// banner's own sound belongs to macOS and cannot be changed from outside, so
/// people who want this one turn the app's sound off in System Settings.
/// Silent unless chosen. An app in the sender lists may have a sound of its
/// own; any other app uses the general one.
enum NotchNotificationSound {
    static let directory = URL(fileURLWithPath: "/System/Library/Sounds", isDirectory: true)

    /// The system's alert sounds by name, read once.
    static let available: [String] = names(in: directory)

    static func names(in directory: URL) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { ["aiff", "aif", "caf", "wav"].contains($0.pathExtension.lowercased()) }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// The sound for a message from this app: its own when it has one
    /// (empty is "silent"), otherwise the general one. A name the system no
    /// longer has is silent rather than a beep.
    static func name(for bundleIdentifier: String?, in defaults: UserDefaults = .standard,
                     available: [String] = available) -> String {
        let own = bundleIdentifier.flatMap {
            (defaults.dictionary(forKey: DefaultsKey.notchNotificationAppSounds) as? [String: String])?[$0]
        }
        let chosen = own ?? defaults.string(forKey: DefaultsKey.notchNotificationSound) ?? ""
        return available.contains(chosen) ? chosen : ""
    }

    static func play(_ name: String) {
        guard !name.isEmpty else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }

    static func play(for bundleIdentifier: String?) {
        play(name(for: bundleIdentifier))
    }
}
