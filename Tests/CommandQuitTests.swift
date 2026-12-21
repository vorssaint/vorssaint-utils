// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum CommandQuitTests {
    static func run(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.keepRunningOnCommandQ] as? Bool == false,
                     "Cmd+Q quits the app unless the user opts in to keeping it running")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.keepRunningOnCommandQ),
                     "the keep-running preference travels in a settings backup")

        let name = "CommandQuitTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else {
            suite.expect(false, "a scratch defaults suite is available")
            return
        }
        defer { defaults.removePersistentDomain(forName: name) }
        suite.expect(!CommandQuitSupport.keepsRunning(defaults), "an unset preference means Cmd+Q quits")
        defaults.set(true, forKey: DefaultsKey.keepRunningOnCommandQ)
        suite.expect(CommandQuitSupport.keepsRunning(defaults), "the preference turns keep-running on")

        suite.expect(CommandQuitSupport.closesWithCommandQ(isVisible: true, isTitled: true),
                     "a visible titled window is closed")
        suite.expect(!CommandQuitSupport.closesWithCommandQ(isVisible: false, isTitled: true)
                     && !CommandQuitSupport.closesWithCommandQ(isVisible: true, isTitled: false),
                     "hidden and borderless windows are left to the key-panel rule")
    }
}
