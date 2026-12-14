// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Exercises the closed-lid lock through the same production bodies and fake
/// IOKit as the dimming suite. `C.reset()` leaves the fixture lid closed, so
/// most scenarios open it before arming; closing it again is what locks.
enum KeepAwakeLidLockTests {
    private typealias C = KeepAwakeLidSleepContract

    /// A session with the lock armed and the lid open, ready to be closed.
    /// `external` is what the display list reads.
    private static func armed(external: Bool? = false) -> C.Service {
        let service = C.reset()
        C.BrightnessService.lid = false
        C.externalDisplay = external
        service.isActive = true
        service.clamshellActive = true
        service.lockScreenOnLidClose = true
        return service
    }

    /// Moves the lid and delivers the notification. The observer holds the
    /// service unretained, the same as the IOKit context, so it is kept alive.
    private static func setLid(_ service: C.Service, closed: Bool) {
        C.BrightnessService.lid = closed
        withExtendedLifetime(service) {
            C.DimmingObserver.callback?()
            C.drain()
        }
    }

    /// A display reconfiguration, read once the display list has settled.
    private static func displaysChanged(_ service: C.Service, external: Bool?) {
        C.externalDisplay = external
        service.lidLockDisplaysMayHaveChanged()
        C.DispatchQueue.main.advance()
    }

    static func run(expect: (Bool, String) -> Void) {
        func unattended(_ closed: Bool, _ external: Bool?) -> Bool {
            KeepAwakeAutomationSupport.lidLeftUnattended(lidClosed: closed, externalDisplayConnected: external)
        }
        expect(unattended(true, false) && unattended(true, nil) && !unattended(true, true)
               && !unattended(false, false) && !unattended(false, nil) && !unattended(false, true),
               "only a shut lid without a readable external display counts as left unattended")

        let undocked = armed()
        setLid(undocked, closed: true)
        expect(C.ScreenLock.locks == 1, "closing the lid with no external display locks the screen once")
        setLid(undocked, closed: true)
        expect(C.ScreenLock.locks == 1, "another lid notification while the lid stays shut does not lock again")
        setLid(undocked, closed: false)
        expect(C.ScreenLock.locks == 1, "opening the lid does not lock the screen")
        setLid(undocked, closed: true)
        expect(C.ScreenLock.locks == 2, "closing the lid again after opening it locks again")

        let docked = armed(external: true)
        setLid(docked, closed: true)
        expect(C.ScreenLock.locks == 0, "closing the lid onto an external display does not lock")
        displaysChanged(docked, external: false)
        expect(C.ScreenLock.locks == 1, "unplugging the last external display with the lid shut locks the screen")
        displaysChanged(docked, external: false)
        expect(C.ScreenLock.locks == 1, "a display change while the shut lid stays undocked does not lock again")
        displaysChanged(docked, external: true)
        displaysChanged(docked, external: false)
        expect(C.ScreenLock.locks == 2, "reconnecting a display and unplugging it again with the lid shut locks again")

        let open = armed()
        displaysChanged(open, external: true)
        displaysChanged(open, external: false)
        displaysChanged(open, external: nil)
        expect(C.ScreenLock.locks == 0, "display changes with the lid open never lock")

        let unreadable = armed(external: nil)
        setLid(unreadable, closed: true)
        expect(C.ScreenLock.locks == 1, "an unreadable display list at close counts as no external display and locks")

        let dimOnly = C.reset()
        C.BrightnessService.lid = false
        dimOnly.isActive = true
        dimOnly.clamshellActive = true
        C.LidDisplayDimmer.reading = 0.6
        dimOnly.dimScreenOnLidClose = true
        setLid(dimOnly, closed: true)
        displaysChanged(dimOnly, external: false)
        expect(C.LidDisplayDimmer.written == [0] && C.ScreenLock.locks == 0 && !dimOnly.lidLockDisplayObserverArmed,
               "with the lock option off, closing the lid only dims and display changes are not watched")

        let inactive = C.reset()
        inactive.isActive = true
        inactive.lockScreenOnLidClose = true
        displaysChanged(inactive, external: false)
        expect(C.DimmingObserver.registrations == 0 && C.DimmingObserver.callback == nil
               && !inactive.lidLockDisplayObserverArmed && C.ScreenLock.locks == 0,
               "without the closed-lid mode in effect the lock option watches nothing and never locks")

        let ended = armed()
        let stale = C.DimmingObserver.callback
        ended.clamshellActive = false
        C.BrightnessService.lid = true
        withExtendedLifetime(ended) {
            stale?()
            C.drain()
        }
        expect(C.ScreenLock.locks == 0 && C.DimmingObserver.destroyedPorts == 1,
               "a lid notification that lands after the closed-lid mode ended does not lock")

        let enabledShut = C.reset()
        enabledShut.isActive = true
        enabledShut.clamshellActive = true
        enabledShut.lockScreenOnLidClose = true
        setLid(enabledShut, closed: true)
        displaysChanged(enabledShut, external: false)
        expect(C.ScreenLock.locks == 0 && C.DimmingObserver.registrations == 1,
               "switching the lock on with the lid already shut does not lock")
        setLid(enabledShut, closed: false)
        setLid(enabledShut, closed: true)
        expect(C.ScreenLock.locks == 1, "after switching the lock on with the lid shut, the next close locks")

        // Pause while locked ends the closed-lid mode on the lock and brings
        // it back on unlock, possibly with the lid still shut: that return
        // must not lock again, or the two would loop.
        let resumed = armed()
        setLid(resumed, closed: true)
        resumed.clamshellActive = false
        resumed.clamshellActive = true
        setLid(resumed, closed: true)
        displaysChanged(resumed, external: false)
        expect(C.ScreenLock.locks == 1 && C.DimmingObserver.registrations == 2,
               "a closed-lid session resuming with the lid still shut does not lock again")

        let lockOnly = armed()
        C.LidDisplayDimmer.reading = 0.6
        setLid(lockOnly, closed: true)
        expect(C.LidDisplayDimmer.written.isEmpty && lockOnly.savedDisplayBrightness == nil
               && C.ScreenLock.locks == 1,
               "the lock option alone locks without dimming the display")

        let both = armed()
        C.LidDisplayDimmer.reading = 0.6
        both.dimScreenOnLidClose = true
        setLid(both, closed: true)
        expect(C.LidDisplayDimmer.written == [0] && C.ScreenLock.locks == 1,
               "with both options on, one close dims the display and locks the screen")
        setLid(both, closed: false)
        expect(C.LidDisplayDimmer.written == [0, 0.6] && both.savedDisplayBrightness == nil
               && C.ScreenLock.locks == 1,
               "with both options on, opening the lid restores the brightness without locking")

        let lifetime = armed()
        let watchedAlone = C.DimmingObserver.registrations == 1 && lifetime.lidLockDisplayObserverArmed
        lifetime.lockScreenOnLidClose = false
        expect(watchedAlone && C.DimmingObserver.destroyedPorts == 1 && C.DimmingObserver.callback == nil
               && !lifetime.lidLockDisplayObserverArmed,
               "the lock option alone watches the lid and displays, and switching it off stops both")

        let lockOff = armed()
        lockOff.dimScreenOnLidClose = true
        lockOff.lockScreenOnLidClose = false
        C.LidDisplayDimmer.reading = 0.6
        setLid(lockOff, closed: true)
        expect(C.DimmingObserver.registrations == 1 && C.DimmingObserver.destroyedPorts == 0
               && C.LidDisplayDimmer.written == [0] && C.ScreenLock.locks == 0,
               "switching the lock off while dimming is on keeps the shared lid observer for dimming")

        let dimOff = armed()
        dimOff.dimScreenOnLidClose = true
        dimOff.dimScreenOnLidClose = false
        setLid(dimOff, closed: true)
        expect(C.DimmingObserver.destroyedPorts == 0 && C.ScreenLock.locks == 1,
               "switching dimming off while the lock is on keeps watching the lid for the lock")

        let dimShut = C.reset()
        dimShut.isActive = true
        dimShut.clamshellActive = true
        dimShut.lockScreenOnLidClose = true
        C.LidDisplayDimmer.reading = 0.7
        dimShut.dimScreenOnLidClose = true
        expect(C.LidDisplayDimmer.written == [0] && dimShut.savedDisplayBrightness == 0.7,
               "switching dimming on with the lid already shut dims even while the lock watches the lid")

        let persisted = armed()
        let savedOn = C.UserDefaults.standard.bool(forKey: C.DefaultsKey.lockScreenOnLidClose)
        persisted.lockScreenOnLidClose = false
        expect(savedOn && C.UserDefaults.standard.object(forKey: C.DefaultsKey.lockScreenOnLidClose) as? Bool == false,
               "the lid lock preference is saved whenever it is switched")

        let confirmed = armed()
        setLid(confirmed, closed: true)
        C.DispatchQueue.main.advance()
        setLid(confirmed, closed: false)
        C.DispatchQueue.main.advance()
        expect(C.ScreenLock.locks == 1 && confirmed.lidLockFailuresShown == 0 && confirmed.pendingLidLock == nil,
               "a lock the session confirms is neither retried nor reported")

        let refused = armed()
        C.ScreenLock.takes = false
        setLid(refused, closed: true)
        for _ in 0..<6 { C.DispatchQueue.main.advance() }
        expect(C.ScreenLock.locks == 4 && refused.lidLockFailed && refused.lidLockFailuresShown == 0,
               "a lock that never takes is retried a bounded number of times and reported only on return")
        setLid(refused, closed: false)
        expect(refused.lidLockFailuresShown == 1 && !refused.lidLockFailed,
               "opening the lid after a failed lock says so once")
        setLid(refused, closed: true)
        expect(C.ScreenLock.locks == 5, "a failed lock does not stop the next close from locking")

        let recovered = armed()
        C.ScreenLock.takes = false
        setLid(recovered, closed: true)
        C.ScreenLock.takes = true
        for _ in 0..<3 { C.DispatchQueue.main.advance() }
        setLid(recovered, closed: false)
        expect(C.ScreenLock.locks == 2 && recovered.lidLockFailuresShown == 0,
               "a lock that takes on a retry is not reported as a failure")

        let later = armed()
        C.ScreenLock.takes = false
        setLid(later, closed: true)
        for _ in 0..<6 { C.DispatchQueue.main.advance() }
        C.ScreenLock.takes = true
        displaysChanged(later, external: false)
        C.DispatchQueue.main.advance()
        setLid(later, closed: false)
        expect(C.ScreenLock.locks == 5 && later.lidLockFailuresShown == 0,
               "a display change after a failed lock tries again, and a lock that takes clears the failure")

        let quick = armed()
        setLid(quick, closed: true)
        setLid(quick, closed: false)
        C.ScreenLock.isLocked = false
        C.DispatchQueue.main.advance()
        expect(C.ScreenLock.locks == 1 && quick.lidLockFailuresShown == 0,
               "unlocking before the confirmation is due is not mistaken for a failed lock")

        let early = armed()
        C.ScreenLock.takes = false
        setLid(early, closed: true)
        setLid(early, closed: false)
        C.DispatchQueue.main.advance()
        expect(C.ScreenLock.locks == 1 && early.lidLockFailuresShown == 1,
               "a lid opened before a failed lock was noticed is reported without locking the open Mac")

        let over = armed()
        C.ScreenLock.takes = false
        setLid(over, closed: true)
        over.clamshellActive = false
        for _ in 0..<3 { C.DispatchQueue.main.advance() }
        expect(C.ScreenLock.locks == 1 && over.lidLockFailuresShown == 0,
               "a closed-lid mode that ends stops retrying the lock")
    }
}
