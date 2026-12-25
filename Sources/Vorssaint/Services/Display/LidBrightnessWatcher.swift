// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation
import IOKit
import os

/// Puts the built-in panel back to the brightness it had before the lid
/// closed or the screen locked. The write uses the instant DisplayServices
/// setter, on a queue that does not wait behind UI work. It keeps writing
/// until the panel has held that level through the wake, because a matching
/// read a moment after the blank ends is not the last word. A control the
/// person holds, or a second level they set, stops that and keeps their
/// level. The port is created and destroyed on the main thread. Tearing it
/// down from its own queue deadlocks, because that waits for the queue.
final class LidBrightnessWatcher {
    static let shared = LidBrightnessWatcher()
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "display")

    private let queue = DispatchQueue(label: "com.vorssaint.screen-brightness-lid", qos: .userInteractive)
    private let lock = NSLock()
    private static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    private var port: IONotificationPortRef?
    private var notification: io_object_t = 0
    private var lockObservers: [NSObjectProtocol] = []
    private var started = false
    private var armed = false
    private var wasClosed: Bool?
    private var wasLocked: Bool?
    private var saved: Double?
    private var persisted: Double?
    private var generation = 0
    private var restorePending = false
    private var matchedOnce = false
    private var drift = LidBrightnessRestore.Resistance()
    /// Set when a control wins. Stays set until the lid closes or the screen
    /// locks, so a later power event cannot put the old level back.
    private var yieldedToUser = false
    private var sample: DispatchSourceTimer?

    private init() {}

    /// A brightness control the person moved. Drops a restore that is still
    /// queued, so the chosen level is not written over. `value` is nil when
    /// the system is applying the control and the new level is not known yet.
    func userAdjustedBuiltInBrightness(to value: Double?) {
        guard started else { return }
        if let value {
            userChoseBuiltInLevel(value)
            return
        }
        lock.lock()
        let cancelled = restorePending
        if cancelled {
            generation &+= 1
            restorePending = false
            yieldedToUser = true
        }
        lock.unlock()
        if cancelled {
            Self.log.log("built-in brightness restore cancelled by a control")
        }
    }

    /// A brightness control the person moved, with the level they set.
    private func userChoseBuiltInLevel(_ value: Double) {
        guard started else { return }
        lock.lock()
        let choice = LidBrightnessRestore.userChoice(saved: saved, level: value)
        let suspended = wasClosed == true || wasLocked == true
        var persist: Double?
        var cancelled = false
        if choice.cancelRestore, restorePending {
            generation &+= 1
            restorePending = false
            yieldedToUser = true
            cancelled = true
        }
        if choice.cancelRestore, !suspended, let chosen = choice.saved {
            persist = store(chosen)
        }
        lock.unlock()
        if cancelled {
            Self.log.log("built-in brightness restore cancelled by a control")
        }
        if let persist {
            UserDefaults.standard.set(persist, forKey: DefaultsKey.builtInBrightnessSavedLevel)
        }
    }

    /// Starts or stops to match Displays and the lid-restore switch. Safe to
    /// call from every brightness preference sync.
    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let wanted = LidBrightnessRestore.enabled(
            brightnessAvailable: AppFeature.brightness.isAvailable,
            controlEnabled: defaults.bool(forKey: DefaultsKey.brightnessControlEnabled),
            restoreEnabled: defaults.bool(forKey: DefaultsKey.builtInBrightnessLidRestoreEnabled))
        if wanted { start() } else { stop() }
    }

    /// Called on the main thread while the switch is on. A launch into a closed
    /// lid or a locked screen still restores later, as long as a level was
    /// remembered while the panel was in use.
    private func start() {
        guard !started else { return }
        started = true
        LidBrightnessRestore.controlHandler = { [weak self] level in
            self?.userAdjustedBuiltInBrightness(to: level)
        }
        let lockedNow = Self.screenIsLocked()
        queue.sync {
            guard self.saved == nil,
                  let number = UserDefaults.standard.object(
                    forKey: DefaultsKey.builtInBrightnessSavedLevel) as? NSNumber,
                  let level = LidBrightnessRestore.remembered(number.doubleValue) else { return }
            self.lock.lock()
            self.saved = level
            self.persisted = level
            self.lock.unlock()
        }
        installWatch()
        installLockWatch()
        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let alreadyKnown = self.wasLocked
            self.lock.unlock()
            self.apply(lidClosed: BrightnessService.lidClosed() == true,
                       screenLocked: alreadyKnown ?? lockedNow)
        }
    }

    func stop() {
        guard started else { return }
        started = false
        LidBrightnessRestore.controlHandler = nil
        queue.sync {
            self.sample?.cancel()
            self.sample = nil
            self.lock.lock()
            self.armed = false
            self.generation &+= 1
            self.restorePending = false
            self.matchedOnce = false
            self.drift = .init()
            self.yieldedToUser = false
            self.wasClosed = nil
            self.wasLocked = nil
            self.lock.unlock()
        }
        releaseWatch()
        releaseLockWatch()
    }

    private func installWatch() {
        guard port == nil else { return }
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return }
        defer { IOObjectRelease(root) }
        guard let created = IONotificationPortCreate(kIOMainPortDefault) else { return }
        lock.lock()
        armed = true
        lock.unlock()
        port = created
        IONotificationPortSetDispatchQueue(created, queue)
        let result = IOServiceAddInterestNotification(
            created, root, kIOGeneralInterest, { context, _, _, _ in
                guard let context else { return }
                let watcher = Unmanaged<LidBrightnessWatcher>.fromOpaque(context).takeUnretainedValue()
                watcher.queue.async { [weak watcher] in
                    watcher?.lidMayHaveChanged()
                }
            }, Unmanaged.passUnretained(self).toOpaque(), &notification)
        guard result == KERN_SUCCESS else {
            lock.lock()
            armed = false
            lock.unlock()
            IONotificationPortDestroy(created)
            port = nil
            Self.log.error("could not observe the lid for display brightness: \(result)")
            return
        }
    }

    /// Lock and unlock are delivered on the main thread, then hopped onto
    /// `queue`. The session dictionary can lag the notification, so the
    /// notification's own value is the one that counts.
    private func installLockWatch() {
        guard lockObservers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        lockObservers = [
            center.addObserver(forName: Self.screenLockedNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.queue.async { self?.screenLockChanged(true) }
            },
            center.addObserver(forName: Self.screenUnlockedNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.queue.async { self?.screenLockChanged(false) }
            },
        ]
    }

    private func releaseLockWatch() {
        let center = DistributedNotificationCenter.default()
        for observer in lockObservers { center.removeObserver(observer) }
        lockObservers.removeAll()
    }

    private static func screenIsLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: session)
    }

    /// Drops the port on the caller. Destroy waits for the port's queue.
    private func releaseWatch() {
        if notification != 0 {
            IOObjectRelease(notification)
            notification = 0
        }
        if let port {
            IONotificationPortDestroy(port)
            self.port = nil
        }
    }

    /// Runs on `queue`. General interest fires for more than the lid, and a
    /// closed panel reads as off, so an unchanged lid does not touch the
    /// saved level.
    private func lidMayHaveChanged() {
        lock.lock()
        guard armed else {
            lock.unlock()
            return
        }
        let locked = wasLocked ?? false
        lock.unlock()
        apply(lidClosed: BrightnessService.lidClosed() == true, screenLocked: locked)
    }

    private func screenLockChanged(_ locked: Bool) {
        lock.lock()
        guard armed else {
            lock.unlock()
            return
        }
        lock.unlock()
        apply(lidClosed: BrightnessService.lidClosed() == true, screenLocked: locked)
    }

    /// Runs on `queue`. A lock dims the panel while the lid stays open, so
    /// the reading at that moment is not stored. Restoring waits until both
    /// the lid is open and the screen is unlocked, and a new blank cancels a
    /// restore that is still holding the level.
    private func apply(lidClosed: Bool, screenLocked: Bool) {
        lock.lock()
        guard armed else {
            lock.unlock()
            return
        }
        let wasLid = wasClosed
        let wasLock = wasLocked
        let remembered = saved
        let yielded = yieldedToUser
        lock.unlock()
        guard wasLid != lidClosed || wasLock != screenLocked else { return }

        let reading = panelBrightness()
        var decision = LidBrightnessRestore.decide(
            lidClosed: lidClosed, wasClosed: wasLid, saved: remembered, reading: reading,
            screenLocked: screenLocked, wasLocked: wasLock)
        // The person already chose a level. A power event that is not a new
        // blank must not start the old restore over.
        let suppress = yielded && decision.restore != nil && !lidClosed && !screenLocked
        if suppress {
            decision = LidBrightnessRestore.Decision(
                saved: LidBrightnessRestore.remembered(reading) ?? decision.saved,
                restore: nil)
        }
        lock.lock()
        guard armed else {
            lock.unlock()
            return
        }
        wasClosed = lidClosed
        wasLocked = screenLocked
        if lidClosed || screenLocked { yieldedToUser = false }
        saved = decision.saved
        var ticket = generation
        if decision.restore != nil {
            generation &+= 1
            ticket = generation
            restorePending = true
            matchedOnce = false
            drift = .init()
        } else if lidClosed || screenLocked || suppress {
            generation &+= 1
            restorePending = false
        }
        let shouldPersist = decision.saved.map { level in
            persisted.map { abs($0 - level) > 0.0001 } ?? true
        } ?? false
        if shouldPersist, let level = decision.saved { persisted = level }
        lock.unlock()
        if shouldPersist, let level = decision.saved {
            UserDefaults.standard.set(level, forKey: DefaultsKey.builtInBrightnessSavedLevel)
        }
        syncSampling(suspended: lidClosed || screenLocked)
        if let target = decision.restore {
            restore(target, generation: ticket, writesIssued: 0,
                    started: DispatchTime.now().uptimeNanoseconds)
        }
    }

    /// The panel leaves the online list while the lid is closed, and the
    /// brightness call fails. A level from that state is never stored.
    private func panelBrightness() -> Double? {
        guard let id = LidDisplayDimmer.builtInDisplayIDEvenIfOffline() else { return nil }
        return LidDisplayDimmer.brightness(of: id)
    }

    /// Control Center and auto-brightness move the panel without telling this
    /// process. The read stops while the lid is closed or the screen is
    /// locked, where the panel is blanked or dimmed.
    private func syncSampling(suspended: Bool) {
        if suspended {
            sample?.cancel()
            sample = nil
            return
        }
        guard sample == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // Often enough that a change made just before the lid blanks the panel
        // is already stored. The close itself frequently reads 0.
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25, leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            self?.sampleBrightness()
        }
        sample = timer
        timer.resume()
    }

    private func sampleBrightness() {
        lock.lock()
        let suspended = wasClosed == true || wasLocked == true
        let pending = restorePending
        lock.unlock()
        guard !suspended, !pending else { return }
        remember(panelBrightness())
    }

    private func remember(_ reading: Double?) {
        guard let level = LidBrightnessRestore.remembered(reading) else { return }
        lock.lock()
        let suspended = wasClosed == true || wasLocked == true
        let pending = restorePending
        let changed = saved.map { abs($0 - level) > 0.0001 } ?? true
        if !suspended, !pending {
            saved = level
            if changed { persisted = level }
        }
        lock.unlock()
        guard !suspended, !pending, changed else { return }
        UserDefaults.standard.set(level, forKey: DefaultsKey.builtInBrightnessSavedLevel)
    }

    /// Caller holds `lock`. Remembers `level` when it differs from the one
    /// already stored, and returns it so the caller can write it after
    /// releasing the lock.
    private func store(_ level: Double) -> Double? {
        let changed = saved.map { abs($0 - level) > 0.0001 } ?? true
        saved = level
        guard changed else { return nil }
        persisted = level
        return level
    }

    /// The queued restore lost. The level on the panel, when it is a real
    /// one, replaces the saved one. A dark or missing read does not.
    private func yieldToControl(reading: Double?, generation ticket: Int) {
        lock.lock()
        guard generation == ticket, restorePending else {
            lock.unlock()
            return
        }
        generation &+= 1
        restorePending = false
        yieldedToUser = true
        let suspended = wasClosed == true || wasLocked == true
        let chosen = suspended ? nil : LidBrightnessRestore.remembered(reading)
        let persist = chosen.flatMap { store($0) }
        lock.unlock()
        Self.log.log("built-in brightness restore cancelled by a control")
        if let persist {
            UserDefaults.standard.set(persist, forKey: DefaultsKey.builtInBrightnessSavedLevel)
        }
    }

    /// The built-in brightness keys are media keys and do not show up as key
    /// codes. These four do: an external keyboard, or F14 and F15. F1 and F2
    /// are left out, because a plain function press during the wake would
    /// drop the restore. A media key is caught when the level keeps moving.
    private static func brightnessKeyIsDown() -> Bool {
        let codes = [
            BrightnessSupport.BrightnessKeyCode.increase,
            BrightnessSupport.BrightnessKeyCode.decrease,
            BrightnessSupport.BrightnessKeyCode.functionIncrease,
            BrightnessSupport.BrightnessKeyCode.functionDecrease,
        ]
        return codes.contains { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }
    }

    private func restore(_ target: Double, generation ticket: Int, writesIssued: Int, started: UInt64) {
        lock.lock()
        let current = generation
        let pending = restorePending
        let matched = matchedOnce
        let drift = self.drift
        lock.unlock()
        guard current == ticket, pending else { return }

        let readback = panelBrightness()
        // Checked before any write. A drag, or a brightness key on another
        // keyboard, moves the panel without this process stepping it.
        if LidBrightnessRestore.yieldsToInput(
            target: target, readback: readback,
            mouseDown: CGEventSource.buttonState(.hidSystemState, button: .left),
            brightnessKeyDown: Self.brightnessKeyIsDown()) {
            yieldToControl(reading: readback, generation: ticket)
            return
        }

        let (action, next) = LidBrightnessRestore.resistance(
            target: target, readback: readback, matchedOnce: matched, state: drift)
        lock.lock()
        guard generation == ticket, restorePending else {
            lock.unlock()
            return
        }
        self.drift = next
        if let level = LidBrightnessRestore.remembered(readback),
           abs(level - target) <= LidBrightnessRestore.matchTolerance {
            matchedOnce = true
        }
        lock.unlock()
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds &- started) / 1_000_000_000
        switch action {
        case .adopt:
            yieldToControl(reading: readback, generation: ticket)
            return
        case .wait:
            // A brand-new level. One more look tells a person still moving it
            // from the wake, which leaves the level where it put it.
            guard elapsed < LidBrightnessRestore.defendFor else {
                finish(target: target, generation: ticket, started: started,
                       writes: writesIssued, stuck: false)
                return
            }
            queue.asyncAfter(deadline: .now() + LidBrightnessRestore.defendPoll) { [weak self] in
                self?.restore(target, generation: ticket, writesIssued: writesIssued, started: started)
            }
            return
        case .write:
            break
        }

        switch LidBrightnessRestore.followUp(
            target: target, readback: readback, writesIssued: writesIssued, elapsed: elapsed) {
        case .done:
            finish(target: target, generation: ticket, started: started,
                   writes: writesIssued, stuck: true)
        case .unfinished:
            finish(target: target, generation: ticket, started: started,
                   writes: writesIssued, stuck: false)
        case .wait(let pause):
            queue.asyncAfter(deadline: .now() + pause) { [weak self] in
                self?.restore(target, generation: ticket, writesIssued: writesIssued, started: started)
            }
        case .write(let wait):
            lock.lock()
            let stillQueued = generation == ticket && restorePending
            lock.unlock()
            guard stillQueued else { return }
            if let id = LidDisplayDimmer.builtInDisplayIDEvenIfOffline() {
                _ = LidDisplayDimmer.setBrightness(target, of: id)
            }
            queue.asyncAfter(deadline: .now() + wait) { [weak self] in
                self?.restore(target, generation: ticket, writesIssued: writesIssued + 1, started: started)
            }
        }
    }

    private func finish(target: Double, generation ticket: Int, started: UInt64,
                        writes: Int, stuck: Bool) {
        lock.lock()
        guard generation == ticket else {
            lock.unlock()
            return
        }
        restorePending = false
        lock.unlock()
        let milliseconds = Double(DispatchTime.now().uptimeNanoseconds &- started) / 1_000_000
        if stuck {
            Self.log.log("built-in display restored to \(target) in \(milliseconds)ms, \(writes) writes")
        } else {
            Self.log.error("built-in display still not \(target) after \(milliseconds)ms, \(writes) writes")
        }
    }
}
