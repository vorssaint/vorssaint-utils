// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Appended beside the production methods to exercise the tap's recovery.
extension MouseNavigationTapTransitionContract.MouseNavigationService {
    /// A refused re-arm ends the tap's lifetime, and its port is handed back a
    /// turn later on the main queue. The session coming back is what caused the
    /// refusal, so that resync runs first and must install again.
    static func transitionChecks(_ suite: TestSuite) {
        typealias Contract = MouseNavigationTapTransitionContract
        let defaults = Contract.UserDefaults.standard
        defaults.removePersistentDomain(forName: "vorss.tests.mouse-nav-transition")
        defer { defaults.removePersistentDomain(forName: "vorss.tests.mouse-nav-transition") }
        defaults.set(true, forKey: DefaultsKey.mouseNavigationEnabled)

        var available = true
        let service = Self(tapCreation: EventTapInstallationTests.localCreation { available })
        defer { service.stop() }
        EventTapInstallationTests.checkOwnerRecovery(suite, owner: "mouse navigation",
            current: { service.eventTap }, running: { service.isRunning },
            sync: service.syncWithPreferences, refused: service.tapWasRefused,
            failNextInstall: { available = false })
    }
}
