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

        func refusedTap() -> EventTap {
            let tap = EventTap(
                location: .cghidEventTap,
                mask: CGEventMask(1 << CGEventType.otherMouseDown.rawValue),
                handler: { _, event in Unmanaged.passUnretained(event) },
                rearm: { false }
            )
            tap.stop()
            return tap
        }

        let service = Self()
        defer { service.stop() }

        let refused = refusedTap()
        service.eventTap = refused
        service.isRunning = true
        service.syncWithPreferences()
        suite.expect(service.eventTap !== refused,
                     "a resync in the gap after a refused re-arm drops the tap that ended")
        suite.expect(service.isRunning == (service.eventTap != nil),
                     "mouse navigation reports running only while it holds a tap")

        service.stop()
        let replaced = refusedTap()
        let newer = EventTap(
            location: .cghidEventTap,
            mask: CGEventMask(1 << CGEventType.otherMouseDown.rawValue),
            handler: { _, event in Unmanaged.passUnretained(event) },
            rearm: { true }
        )
        service.eventTap = newer
        service.isRunning = true
        service.tapWasRefused(replaced)
        suite.expect(service.eventTap === newer && newer.isActive,
                     "a refusal for a tap already replaced leaves the newer tap alone")

        service.stop()
        let released = refusedTap()
        service.eventTap = released
        service.isRunning = true
        service.tapWasRefused(released)
        suite.expect(service.eventTap !== released,
                     "mouse navigation releases the refused tap before syncing again")
        suite.expect(service.isRunning == (service.eventTap != nil),
                     "the sync after a refusal never reports the released tap as running")
    }
}
