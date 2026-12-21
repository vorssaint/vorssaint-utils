// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreFoundation
import Foundation

/// The Dock's `showhidden` preference: whether the icons of hidden apps are
/// drawn translucent. A missing key is the system default, opaque.
enum DockHiddenAppsSupport {
    static let dockDomain = "com.apple.dock"
    static let preferenceKey = "showhidden"

    /// Reads the stored value the way `defaults write` leaves it: a Boolean
    /// from `-bool`, a number from `-int`, or a string such as `YES`.
    static func isTranslucent(raw: Any?) -> Bool {
        switch raw {
        case let number as NSNumber:
            return number.boolValue
        case let string as String:
            return ["1", "yes", "true"].contains(string.lowercased())
        default:
            return false
        }
    }
}

/// Every system touch point, injected. No defaults on the init, so a test can
/// never reach the real Dock.
struct DockHiddenAppsSystem {
    /// The stored `showhidden` value, nil when the key is missing.
    var read: () -> Any?
    /// A management profile sets the value; the toggle never writes over it.
    var isForced: () -> Bool
    /// Writes `showhidden` to the Dock's preferences.
    var write: (Bool) -> Bool
    /// Restarts the Dock so it reads the written preference.
    var restartDock: () -> Bool
}

extension DockHiddenAppsSystem {
    static let live = DockHiddenAppsSystem(
        read: {
            let domain = DockHiddenAppsSupport.dockDomain as CFString
            CFPreferencesAppSynchronize(domain)
            return CFPreferencesCopyAppValue(DockHiddenAppsSupport.preferenceKey as CFString, domain)
        },
        isForced: {
            CFPreferencesAppValueIsForced(DockHiddenAppsSupport.preferenceKey as CFString,
                                          DockHiddenAppsSupport.dockDomain as CFString)
        },
        write: { translucent in
            let domain = DockHiddenAppsSupport.dockDomain as CFString
            CFPreferencesSetAppValue(DockHiddenAppsSupport.preferenceKey as CFString,
                                     translucent as CFBoolean, domain)
            return CFPreferencesAppSynchronize(domain)
        },
        // A terminated Dock counts as an unexpected exit, so the system
        // starts it again at once; a clean quit would leave it closed.
        restartDock: { Shell.run("/usr/bin/killall", ["Dock"]).status == 0 }
    )
}

/// Shows hidden apps translucent or opaque in the Dock. The state is the
/// system's own preference, read again whenever the settings appear, so a
/// change made in Terminal shows up and nothing is kept in the app's defaults.
final class DockHiddenApps: ObservableObject {
    static let shared = DockHiddenApps(system: .live,
                                       background: { DispatchQueue.global(qos: .userInitiated).async(execute: $0) },
                                       main: { DispatchQueue.main.async(execute: $0) },
                                       notifications: .default)

    @Published private(set) var translucent = false
    @Published private(set) var isForced = false
    /// A write and Dock restart are in flight; the toggle waits for them.
    @Published private(set) var isApplying = false

    private let system: DockHiddenAppsSystem
    private let background: (@escaping () -> Void) -> Void
    private let main: (@escaping () -> Void) -> Void
    private let notifications: NotificationCenter
    private var refreshObserver: NSObjectProtocol?

    init(system: DockHiddenAppsSystem,
         background: @escaping (@escaping () -> Void) -> Void,
         main: @escaping (@escaping () -> Void) -> Void,
         notifications: NotificationCenter) {
        self.system = system
        self.background = background
        self.main = main
        self.notifications = notifications
        refresh()
        // Settings keeps its window and last page alive when closed, so
        // reopening it on the Dock page never runs the row's onAppear; the
        // reopen (and coming back to the app) posts this instead.
        refreshObserver = notifications.addObserver(
            forName: LaunchAtLoginSupport.settingsRefreshRequested,
            object: nil, queue: nil) { [weak self] _ in self?.refresh() }
    }

    deinit {
        if let refreshObserver { notifications.removeObserver(refreshObserver) }
    }

    /// Main thread: reading the preference is a cheap local lookup.
    func refresh() {
        guard !isApplying else { return }
        translucent = DockHiddenAppsSupport.isTranslucent(raw: system.read())
        isForced = system.isForced()
    }

    /// Writes the preference and restarts the Dock off the main thread (the
    /// restart waits for killall). The Dock is left alone when the value
    /// already matches or the write fails. When the restart fails the running
    /// Dock keeps its old look, so the old value is written back and the
    /// toggle settles where the Dock really is, ready to be tried again.
    func setTranslucent(_ value: Bool) {
        guard !isApplying, !isForced, value != translucent else { return }
        let previous = system.read()
        isApplying = true
        translucent = value
        background {
            if self.system.write(value), !self.system.restartDock() {
                _ = self.system.write(DockHiddenAppsSupport.isTranslucent(raw: previous))
            }
            self.main {
                self.isApplying = false
                self.refresh()
            }
        }
    }
}
