// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Away mode's decisions, run through the production controller with fake
/// effects and a manual clock: when the lid opens, what happens in which order,
/// and what must never happen (a lock after Touch ID, a lock before the final
/// photo, an episode from a lid report that changed nothing).
enum AwayModeTests {
    private static let folder = URL(fileURLWithPath: "/tmp/vorssaint-away/2026-01-02 03-04-05")

    private final class Fake: AwayModeEffects {
        struct Timer { let delay: TimeInterval; let work: () -> Void; var cancelled = false }

        var log: [String] = []
        var folderResult: URL? = AwayModeTests.folder
        var holdPhotos = false
        var heldPhotos: [() -> Void] = []
        var holdRecordingStop = false
        var heldStops: [() -> Void] = []
        var authCompletions: [(AwayModeAuthResult) -> Void] = []
        var timers: [Timer] = []
        var panelRemaining: [Int] = []
        var guarding: [Bool] = []
        var respawns = 0

        func makeEpisodeFolder(at date: Date) -> URL? { log.append("folder"); return folderResult }
        func takePhoto(to url: URL, completion: @escaping () -> Void) {
            log.append("photo:\(url.lastPathComponent)")
            if holdPhotos { heldPhotos.append(completion) } else { completion() }
        }
        func startRecording(in folder: URL) { log.append("record") }
        func stopRecording(completion: @escaping () -> Void) {
            log.append("stopRecording")
            if holdRecordingStop { heldStops.append(completion) } else { completion() }
        }
        func authenticate(reason: String?, completion: @escaping (AwayModeAuthResult) -> Void) {
            log.append("auth")
            authCompletions.append(completion)
        }
        func cancelAuthentication() { log.append("cancelAuth") }
        func schedule(after seconds: TimeInterval, _ work: @escaping () -> Void) -> () -> Void {
            let index = timers.count
            timers.append(Timer(delay: seconds, work: work))
            if seconds != 1 { log.append("watchdog") }
            return { [unowned self] in self.timers[index].cancelled = true }
        }
        func showRetryPanel(remaining: Int) { log.append("panel"); panelRemaining.append(remaining) }
        func hideRetryPanel() { log.append("hidePanel") }
        func lockScreen() { log.append("lock") }
        func deleteFolder(_ url: URL) { log.append("delete") }
        func notifyCaptured(in folder: URL) { log.append("notify") }
        func pruneOldEpisodes() { log.append("prune") }
        var notes: [String] = []
        func note(_ message: String) { notes.append(message) }
        func guardingChanged(_ guarding: Bool) { self.guarding.append(guarding) }
        func respawnWatchdog() { respawns += 1 }

        /// Fires the next live one-second tick.
        @discardableResult
        func tick() -> Bool {
            guard let index = timers.firstIndex(where: { !$0.cancelled && $0.delay == 1 }) else { return false }
            timers[index].cancelled = true
            timers[index].work()
            return true
        }
        func runCountdown() { while tick() {} }
        func fireWatchdog() {
            guard let index = timers.firstIndex(where: { !$0.cancelled && $0.delay > 1 }) else { return }
            timers[index].cancelled = true
            timers[index].work()
        }
        func count(_ entry: String) -> Int { log.filter { $0 == entry }.count }
        func index(of entry: String) -> Int? { log.firstIndex(of: entry) }
    }

    private static func make(grace: Int = 20) -> (AwayModeController, Fake) {
        let fake = Fake()
        let controller = AwayModeController(effects: fake, graceSeconds: { grace })
        return (controller, fake)
    }

    private static func arm(_ controller: AwayModeController) {
        controller.update(enabled: true, featureAvailable: true, clamshellActive: true, lidClosed: true)
    }

    private static func openLid(_ controller: AwayModeController, clamshell: Bool = true) {
        controller.update(enabled: true, featureAvailable: true, clamshellActive: clamshell, lidClosed: false)
    }

    static func run(_ suite: TestSuite) {
        arming(suite)
        trigger(suite)
        ownerConfirms(suite)
        timeout(suite)
        retryPanel(suite)
        termination(suite)
        keepAwakeAndFeature(suite)
        authorization(suite)
        retention(suite)
        preferences(suite)
        lidObserver(suite)
        quitRequest(suite)
        watchdog(suite)
        watchdogArguments(suite)
        recordingPolicy(suite)
    }

    private static func arming(_ suite: TestSuite) {
        for enabled in [false, true] {
            for feature in [false, true] {
                for clamshell in [false, true] {
                    for lid in [nil, false, true] as [Bool?] {
                        let armed = AwayModeSupport.isArmed(enabled: enabled, featureAvailable: feature,
                                                            clamshellActive: clamshell, lidClosed: lid)
                        suite.expect(armed == (enabled && feature && clamshell && lid == true),
                                     "armed only with the preference, the feature, the closed-lid mode and a closed lid "
                                     + "(\(enabled) \(feature) \(clamshell) \(String(describing: lid)))")
                    }
                }
            }
        }
        let (controller, fake) = make()
        controller.update(enabled: true, featureAvailable: true, clamshellActive: false, lidClosed: true)
        suite.expect(controller.phase == .idle && !controller.isGuarding,
                     "a closed lid without the closed-lid mode is not watched")
        arm(controller)
        suite.expect(controller.phase == .armed && controller.isGuarding && fake.count("prune") == 1,
                     "arming prunes old episodes once")
        arm(controller)
        suite.expect(fake.count("prune") == 1, "repeated reports of the same state do not prune again")
    }

    private static func trigger(_ suite: TestSuite) {
        let (controller, fake) = make()
        arm(controller)
        openLid(controller)
        suite.expect(controller.phase == .episode && fake.count("folder") == 1,
                     "the lid opening while armed starts an episode")
        let order = ["photo:photo-1.jpg", "record", "auth"].map { fake.index(of: $0) }
        suite.expect(order.allSatisfy { $0 != nil } && order[0]! < order[1]! && order[1]! < order[2]!,
                     "the first photo, the recording and the Touch ID prompt start in that order")
        suite.expect(fake.timers.contains { $0.delay == 1 && !$0.cancelled },
                     "the countdown is running")
        for _ in 0..<3 {
            openLid(controller)
            controller.update(enabled: true, featureAvailable: true, clamshellActive: true, lidClosed: true)
            openLid(controller)
        }
        suite.expect(fake.count("folder") == 1 && fake.count("auth") == 1 && fake.count("record") == 1,
                     "repeated reports during an episode do not start another one")

        let (idle, idleFake) = make()
        openLid(idle)
        suite.expect(idle.phase == .idle && idleFake.log.isEmpty,
                     "an open lid that was never seen closed starts nothing")
        let (noMode, noModeFake) = make()
        arm(noMode)
        openLid(noMode, clamshell: false)
        suite.expect(noMode.phase == .idle && noModeFake.count("folder") == 0,
                     "the lid opening after the closed-lid mode ended is not an episode")
        let (disabled, disabledFake) = make()
        arm(disabled)
        disabled.update(enabled: false, featureAvailable: true, clamshellActive: true, lidClosed: false)
        suite.expect(disabled.phase == .idle && disabledFake.count("folder") == 0,
                     "Away mode switched off while armed does not start an episode")
    }

    private static func ownerConfirms(_ suite: TestSuite) {
        let (controller, fake) = make()
        arm(controller)
        openLid(controller)
        fake.authCompletions[0](.success)
        suite.expect(fake.count("lock") == 0 && fake.count("delete") == 1 && fake.count("stopRecording") == 1
                     && controller.phase == .idle && !controller.isGuarding,
                     "Touch ID in time stops the recording, deletes the captures and does not lock")
        suite.expect(fake.count("photo:photo-final.jpg") == 0, "no final photo is taken after Touch ID")
        suite.expect(fake.index(of: "stopRecording")! < fake.index(of: "delete")!,
                     "the recording is closed before its folder is deleted")
        fake.runCountdown()
        suite.expect(fake.count("lock") == 0, "the countdown does not lock after the owner confirmed")
        suite.expect(!controller.terminationRequested(), "a quit after Touch ID is allowed")

        controller.update(enabled: true, featureAvailable: true, clamshellActive: true, lidClosed: true)
        suite.expect(controller.phase == .armed, "Away mode stays on and arms again when the lid closes")
        openLid(controller)
        suite.expect(fake.count("folder") == 2, "the next lid opening starts a new episode")

        let (slow, slowFake) = make()
        slowFake.holdPhotos = true
        arm(slow)
        openLid(slow)
        slowFake.authCompletions[0](.success)
        suite.expect(slowFake.count("delete") == 0, "the folder is not deleted while its first photo is being written")
        slowFake.heldPhotos.forEach { $0() }
        suite.expect(slowFake.count("delete") == 1 && slowFake.count("lock") == 0,
                     "the folder is deleted once the photo finished")
    }

    private static func timeout(_ suite: TestSuite) {
        let (controller, fake) = make(grace: 3)
        arm(controller)
        openLid(controller)
        fake.tick(); fake.tick()
        suite.expect(fake.count("lock") == 0 && controller.phase == .episode,
                     "the screen does not lock before the countdown ends")
        fake.holdRecordingStop = true
        fake.tick()
        let photo = fake.index(of: "photo:photo-final.jpg")
        let stop = fake.index(of: "stopRecording")
        suite.expect(photo != nil && stop != nil && photo! < stop! && fake.count("lock") == 0,
                     "the final photo is taken first and the lock waits for the recording to close")
        suite.expect(fake.count("cancelAuth") == 1, "the Touch ID prompt is dismissed when the countdown ends")
        fake.heldStops.forEach { $0() }
        suite.expect(fake.count("lock") == 1 && fake.index(of: "lock")! > stop!,
                     "the screen locks only after the recording is finalized")
        suite.expect(fake.count("delete") == 0, "captures are kept when the countdown ends")
        controller.screenUnlocked()
        controller.screenUnlocked()
        suite.expect(fake.count("notify") == 1, "unlocking reports the captured activity once")

        let (silent, silentFake) = make()
        arm(silent)
        openLid(silent)
        silent.screenUnlocked()
        suite.expect(silentFake.count("notify") == 0, "an unlock with nothing captured reports nothing")

        let (stuck, stuckFake) = make(grace: 1)
        stuckFake.holdPhotos = true
        stuckFake.holdRecordingStop = true
        arm(stuck)
        openLid(stuck)
        stuckFake.tick()
        suite.expect(stuckFake.count("lock") == 0, "a camera that never answers has not locked yet")
        stuckFake.fireWatchdog()
        suite.expect(stuckFake.count("lock") == 1, "a camera or encoder that hangs cannot keep the Mac unlocked")
        stuckFake.heldPhotos.forEach { $0() }
        stuckFake.heldStops.forEach { $0() }
        suite.expect(stuckFake.count("lock") == 1, "late completions after the watchdog do not lock twice")

        let (noFolder, noFolderFake) = make(grace: 1)
        noFolderFake.folderResult = nil
        arm(noFolder)
        openLid(noFolder)
        noFolderFake.tick()
        suite.expect(noFolderFake.count("lock") == 1 && noFolderFake.count("photo:photo-1.jpg") == 0,
                     "an episode whose folder cannot be created still locks")
    }

    private static func retryPanel(_ suite: TestSuite) {
        let (controller, fake) = make(grace: 5)
        arm(controller)
        openLid(controller)
        fake.authCompletions[0](.failed)
        suite.expect(fake.panelRemaining == [5] && controller.phase == .episode,
                     "a cancelled prompt shows the retry panel and does not disarm")
        fake.tick()
        suite.expect(fake.panelRemaining == [5, 4], "the panel follows the countdown")
        controller.retryAuthentication()
        suite.expect(fake.count("auth") == 2, "the panel button asks for Touch ID again")
        controller.retryAuthentication()
        suite.expect(fake.count("auth") == 2, "a second prompt is not stacked on one that is showing")
        fake.authCompletions[1](.success)
        suite.expect(fake.count("lock") == 0 && fake.count("hidePanel") >= 1 && fake.count("delete") == 1,
                     "a retry that succeeds ends the episode without a lock")

        let (lockedOut, lockedOutFake) = make(grace: 2)
        arm(lockedOut)
        openLid(lockedOut)
        lockedOutFake.authCompletions[0](.unavailable)
        suite.expect(lockedOutFake.panelRemaining.isEmpty, "a locked-out sensor shows no retry button")
        lockedOutFake.runCountdown()
        suite.expect(lockedOutFake.count("lock") == 1, "a locked-out sensor lets the countdown run out and lock")

        let (late, lateFake) = make(grace: 1)
        arm(late)
        openLid(late)
        lateFake.tick()
        lateFake.authCompletions[0](.success)
        suite.expect(lateFake.count("delete") == 0 && lateFake.count("lock") == 1,
                     "a Touch ID answer that arrives after the lock began does not delete the captures")
    }

    private static func termination(_ suite: TestSuite) {
        let (idle, idleFake) = make()
        arm(idle)
        suite.expect(!idle.terminationRequested() && idleFake.count("lock") == 0,
                     "quitting while only armed is allowed")

        let (controller, fake) = make()
        arm(controller)
        openLid(controller)
        suite.expect(controller.terminationRequested(), "a quit during an episode is cancelled")
        let photo = fake.index(of: "photo:photo-final.jpg")
        let stop = fake.index(of: "stopRecording")
        let lock = fake.index(of: "lock")
        suite.expect(photo != nil && stop != nil && lock != nil && photo! < stop! && stop! < lock!,
                     "the quit request runs the timeout path: final photo, recording closed, then lock")
        suite.expect(controller.terminationRequested() == false && fake.count("lock") == 1,
                     "once the episode is over a quit goes through and nothing locks twice")

        let (repeated, repeatedFake) = make()
        repeatedFake.holdRecordingStop = true
        arm(repeated)
        openLid(repeated)
        suite.expect(repeated.terminationRequested() && repeated.terminationRequested(),
                     "a second quit while the lock is pending is also cancelled")
        repeatedFake.heldStops.forEach { $0() }
        suite.expect(repeatedFake.count("lock") == 1 && repeatedFake.count("photo:photo-final.jpg") == 1,
                     "repeated quit requests lock once")
    }

    private static func keepAwakeAndFeature(_ suite: TestSuite) {
        let (controller, fake) = make(grace: 2)
        arm(controller)
        openLid(controller)
        controller.update(enabled: true, featureAvailable: true, clamshellActive: false, lidClosed: false)
        suite.expect(controller.phase == .episode && fake.count("lock") == 0 && fake.count("hidePanel") == 0,
                     "Keep Awake ending mid-episode does not cancel it")
        fake.runCountdown()
        suite.expect(fake.count("lock") == 1, "the episode still ends in a lock")

        let (ended, endedFake) = make()
        arm(ended)
        ended.update(enabled: true, featureAvailable: true, clamshellActive: false, lidClosed: true)
        openLid(ended, clamshell: false)
        suite.expect(ended.phase == .idle && endedFake.count("folder") == 0,
                     "Keep Awake ending while armed only prevents later arming")

        let (hub, hubFake) = make()
        arm(hub)
        hub.update(enabled: true, featureAvailable: false, clamshellActive: true, lidClosed: true)
        suite.expect(hub.phase == .idle && !hub.isGuarding, "uninstalling Keep Awake disarms")
        hub.update(enabled: true, featureAvailable: false, clamshellActive: true, lidClosed: false)
        suite.expect(hubFake.count("folder") == 0, "nothing starts while the feature is unavailable")
        hub.update(enabled: true, featureAvailable: true, clamshellActive: true, lidClosed: true)
        suite.expect(hub.phase == .armed, "installing it again arms from the real lid state")

        let (running, runningFake) = make()
        arm(running)
        openLid(running)
        running.update(enabled: true, featureAvailable: false, clamshellActive: true, lidClosed: false)
        let photo = runningFake.index(of: "photo:photo-final.jpg")
        let lock = runningFake.index(of: "lock")
        suite.expect(running.phase == .idle && photo != nil && lock != nil && photo! < lock!
                     && !runningFake.timers.contains { !$0.cancelled && $0.delay == 1 },
                     "removing the feature during an episode stops the countdown and takes the lock path")
    }

    private static func authorization(_ suite: TestSuite) {
        let (controller, fake) = make()
        var answers: [Bool] = []
        controller.authorize(reason: "off") { answers.append($0) }
        suite.expect(answers == [true] && fake.count("auth") == 0,
                     "turning Away mode off while nothing is guarded needs no Touch ID")
        arm(controller)
        controller.authorize(reason: "off") { answers.append($0) }
        suite.expect(answers == [true] && fake.count("auth") == 1, "turning it off while armed asks for Touch ID")
        fake.authCompletions[0](.failed)
        suite.expect(answers == [true, false], "a failed Touch ID keeps it on")
        controller.authorize(reason: "off") { answers.append($0) }
        fake.authCompletions[1](.success)
        suite.expect(answers == [true, false, true] && controller.phase == .armed,
                     "a successful Touch ID lets the caller turn it off")
        controller.authorize(reason: "off") { answers.append($0) }
        fake.authCompletions[2](.unavailable)
        suite.expect(answers.last == false, "a locked-out sensor does not let it be turned off")

        let (episode, episodeFake) = make()
        arm(episode)
        openLid(episode)
        var episodeAnswer: Bool?
        episode.authorize(reason: "off") { episodeAnswer = $0 }
        suite.expect(episodeAnswer == false, "the switch stays on during an episode until Touch ID succeeds")
        episodeFake.authCompletions[0](.failed)
        episode.authorize(reason: "off") { _ in }
        episodeFake.authCompletions[1](.success)
        suite.expect(episodeFake.count("lock") == 0 && episodeFake.count("delete") == 1,
                     "Touch ID requested from the switch during an episode ends it")
    }

    private static func retention(_ suite: TestSuite) {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        func name(daysAgo: Int, extraSeconds: Int = 0) -> String {
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: now)!
                .addingTimeInterval(TimeInterval(extraSeconds))
            return AwayModeSupport.folderName(for: date)
        }
        for days in [1, 7, 14, 30, 60, 90] {
            let older = name(daysAgo: days + 1)
            let edge = name(daysAgo: days)
            let justOver = name(daysAgo: days, extraSeconds: -1)
            let newer = name(daysAgo: days - 1)
            let junk = ["Notes", ".DS_Store", "2026-13-45 99-99-99", "2020-01-01", " " + older]
            let expired = AwayModeSupport.expiredFolderNames([older, edge, justOver, newer] + junk,
                                                             now: now, retentionDays: days)
            suite.expect(Set(expired) == [older, justOver],
                         "\(days) days: only episode folders older than the cutoff go, got \(expired)")
        }
        let everything = [name(daysAgo: 1000), name(daysAgo: 31), name(daysAgo: 0)]
        suite.expect(AwayModeSupport.expiredFolderNames(everything, now: now, retentionDays: 0).isEmpty,
                     "never delete keeps every folder, however old")
        suite.expect(AwayModeSupport.expiredFolderNames(everything, now: now, retentionDays: 30)
                        == [name(daysAgo: 1000), name(daysAgo: 31)],
                     "30 days removes the two old folders and keeps today's")
        suite.expect(AwayModeSupport.folderName(for: now) == "2026-06-15 12-00-00",
                     "episode folders are named by their start time")

        suite.expect(Defaults.sanitizedAwayModeRetentionDays(30) == 30
                     && Defaults.allowedAwayModeRetentionDays.allSatisfy { Defaults.sanitizedAwayModeRetentionDays($0) == $0 }
                     && Defaults.sanitizedAwayModeRetentionDays(0) == 0
                     && Defaults.sanitizedAwayModeRetentionDays(5) == 30
                     && Defaults.sanitizedAwayModeRetentionDays(-1) == 30
                     && Defaults.sanitizedAwayModeRetentionDays(365) == 30,
                     "retention accepts only the offered choices, never delete included, and maps the rest to 30")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.awayModeRetentionDays] as? Int == 30
                     && SettingsBackupSupport.exportKeys().contains(DefaultsKey.awayModeRetentionDays),
                     "retention defaults to 30 days and travels in a settings backup")

        let strings = AwayModeStrings.enUS
        let ru = AwayModeStrings.ru
        suite.expect(strings.retentionLabel(days: 1, agreement: .oneAndMany) == "1 day"
                     && strings.retentionLabel(days: 7, agreement: .oneAndMany) == "7 days"
                     && strings.retentionLabel(days: 0, agreement: .oneAndMany) == "Never delete"
                     && ru.retentionLabel(days: 1, agreement: .byLastDigits) == "1 день"
                     && ru.retentionLabel(days: 7, agreement: .byLastDigits) == "7 дней"
                     && ru.retentionLabel(days: 14, agreement: .byLastDigits) == "14 дней"
                     && AwayModeStrings.sk.retentionLabel(days: 7, agreement: .byWholeNumber) == "7 dní",
                     "the retention label agrees its day count with the language")
    }

    private static func preferences(_ suite: TestSuite) {
        let defaults = Defaults.registeredDefaults
        suite.expect(defaults[DefaultsKey.awayModeEnabled] as? Bool == false
                     && defaults[DefaultsKey.awayModeGraceSeconds] as? Int == 20,
                     "Away mode is off by default with a 20 second countdown")
        let exported = SettingsBackupSupport.exportKeys()
        suite.expect(exported.contains(DefaultsKey.awayModeEnabled)
                     && exported.contains(DefaultsKey.awayModeGraceSeconds),
                     "both Away mode preferences travel in a settings backup")
        suite.expect(Defaults.allowedAwayModeGraceSeconds == [10, 20, 30, 60]
                     && Defaults.sanitizedAwayModeGraceSeconds(30) == 30
                     && Defaults.sanitizedAwayModeGraceSeconds(7) == 20
                     && Defaults.sanitizedAwayModeGraceSeconds(0) == 20,
                     "the countdown accepts only the offered choices")
        suite.expect(!exported.contains("vorssaintAwayCaptures"), "captures are not part of a backup")
    }

    /// The shared lid observer, exercised through the production bodies and
    /// fake IOKit of the closed-lid suite.
    private static func lidObserver(_ suite: TestSuite) {
        typealias C = KeepAwakeLidSleepContract
        let service = C.reset()
        C.BrightnessService.lid = false
        service.isActive = true
        service.clamshellActive = true
        let away = C.AwayModeService.shared
        away.wantsLidEvents = true
        service.awayModePreferenceChanged()
        suite.expect(C.DimmingObserver.registrations == 1 && !service.dimScreenOnLidClose,
                     "Away mode alone keeps the lid observer registered")
        suite.expect(away.reports.last?.clamshellActive == true && away.reports.last?.lidClosed == false,
                     "the first reading is reported when the observer registers")

        C.BrightnessService.lid = true
        C.DimmingObserver.callback?()
        C.drain()
        suite.expect(away.reports.last?.lidClosed == true, "a lid closing is reported to Away mode")
        let reported = away.reports.count
        C.DimmingObserver.callback?()
        C.drain()
        suite.expect(away.reports.count == reported,
                     "a general-interest callback with no lid change reports nothing")
        C.BrightnessService.lid = false
        C.DimmingObserver.callback?()
        C.drain()
        suite.expect(away.reports.last?.lidClosed == false && C.LidDisplayDimmer.written.isEmpty,
                     "a lid opening is reported and touches no brightness when dimming is off")

        service.dimScreenOnLidClose = true
        away.wantsLidEvents = false
        service.awayModePreferenceChanged()
        suite.expect(C.DimmingObserver.destroyedPorts == 0,
                     "the observer stays while closed-lid dimming still needs it")
        service.dimScreenOnLidClose = false
        suite.expect(C.DimmingObserver.destroyedPorts == 1,
                     "the observer is released once neither dimming nor Away mode needs it")

        away.wantsLidEvents = true
        service.awayModePreferenceChanged()
        service.clamshellActive = false
        suite.expect(C.DimmingObserver.destroyedPorts == 2 && away.reports.last?.clamshellActive == false,
                     "the closed-lid mode ending releases the observer and tells Away mode")
        away.wantsLidEvents = false
    }

    /// The real quit delegate, extracted into the command bar's termination
    /// fixture: an episode cancels the quit before any other quit work begins.
    private static func quitRequest(_ suite: TestSuite) {
        typealias T = CommandBarTerminationContract
        defer {
            T.AwayMode.shared = T.AwayMode()
            T.AppFeature.keepAwake.isAvailable = false
        }
        T.Finder.io = FinderNewFileIO()
        T.Finder.closing = false
        T.Runtime.shared = T.Runtime()
        T.AppFeature.keepAwake.isAvailable = true
        T.AwayMode.shared.cancelsQuit = true
        let app = T.Application()
        suite.expect(T.Host().applicationShouldTerminate(app) == .terminateCancel
                     && !T.Finder.closing && T.Runtime.shared.preparationCount == 0 && app.replies.isEmpty,
                     "a quit during an Away mode episode is cancelled before any other quit work starts")
        T.AppFeature.keepAwake.isAvailable = false
        suite.expect(T.Host().applicationShouldTerminate(app) == .terminateNow,
                     "with Keep Awake uninstalled the quit is not intercepted")
        T.AppFeature.keepAwake.isAvailable = true
        T.AwayMode.shared.cancelsQuit = false
        suite.expect(T.Host().applicationShouldTerminate(app) == .terminateNow,
                     "a quit with no episode running goes through")
    }

    private static func watchdog(_ suite: TestSuite) {
        let (controller, fake) = make(grace: 2)
        suite.expect(fake.guarding.isEmpty, "nothing is guarded before Away mode arms")
        arm(controller)
        suite.expect(fake.guarding == [true], "arming starts guarding")
        arm(controller)
        controller.update(enabled: true, featureAvailable: true, clamshellActive: true, lidClosed: true)
        openLid(controller)
        suite.expect(fake.guarding == [true], "the lid opening during guarding does not start a second watchdog")
        fake.runCountdown()
        suite.expect(fake.guarding == [true, false] && fake.count("lock") == 1,
                     "guarding ends once the timeout lock is done")

        let (owner, ownerFake) = make()
        arm(owner)
        openLid(owner)
        ownerFake.authCompletions[0](.success)
        suite.expect(ownerFake.guarding == [true, false], "guarding ends after the owner confirms with Touch ID")
        arm(owner)
        suite.expect(ownerFake.guarding == [true, false, true], "closing the lid again guards again")

        let (off, offFake) = make()
        arm(off)
        off.update(enabled: false, featureAvailable: true, clamshellActive: true, lidClosed: true)
        suite.expect(offFake.guarding == [true, false], "turning Away mode off stops guarding")

        let (removed, removedFake) = make()
        arm(removed)
        removed.update(enabled: true, featureAvailable: false, clamshellActive: true, lidClosed: true)
        suite.expect(removedFake.guarding == [true, false], "removing the feature stops guarding")

        let (episodeRemoved, episodeRemovedFake) = make()
        arm(episodeRemoved)
        openLid(episodeRemoved)
        episodeRemoved.update(enabled: true, featureAvailable: false, clamshellActive: true, lidClosed: false)
        suite.expect(episodeRemovedFake.guarding == [true, false], "removing the feature mid-episode stops guarding once")

        // The watchdog ending.
        let (killed, killedFake) = make()
        arm(killed)
        openLid(killed)
        killed.watchdogExited(retired: false)
        let photo = killedFake.index(of: "photo:photo-final.jpg")
        let lock = killedFake.index(of: "lock")
        suite.expect(photo != nil && lock != nil && photo! < lock! && killedFake.respawns == 0,
                     "a watchdog killed during an episode runs the lock path, final photo first")

        let (armed, armedFake) = make()
        arm(armed)
        armed.watchdogExited(retired: false)
        suite.expect(armedFake.respawns == 1 && armedFake.count("lock") == 0 && armed.phase == .armed,
                     "a watchdog killed while armed is started again and nothing locks")

        let (retired, retiredFake) = make()
        arm(retired)
        retired.watchdogExited(retired: true)
        openLid(retired)
        retiredFake.authCompletions[0](.success)
        retired.watchdogExited(retired: true)
        suite.expect(retiredFake.respawns == 0 && retiredFake.count("lock") == 0,
                     "a watchdog the app retired changes nothing")

        let (idle, idleFake) = make()
        idle.watchdogExited(retired: false)
        suite.expect(idleFake.respawns == 0 && idleFake.log.isEmpty, "a watchdog ending while not guarding does nothing")
    }

    private static func watchdogArguments(_ suite: TestSuite) {
        typealias W = AwayModeWatchdogSupport
        suite.expect(W.command(in: ["Vorssaint"]) == .notRequested, "a normal launch is not watchdog mode")
        suite.expect(W.command(in: ["x", "--away-watchdog", "123", "456"]) == .watch(.init(pid: 123, startTime: 456)),
                     "the parent pid and start time are read")
        suite.expect(W.command(in: ["x", "--away-watchdog", "123"]) == .watch(.init(pid: 123, startTime: nil)),
                     "the start time is optional")
        for bad in [["--away-watchdog"], ["--away-watchdog", "abc"], ["--away-watchdog", "0"],
                    ["--away-watchdog", "1"], ["--away-watchdog", "-5"], ["--away-watchdog", "123", "x"],
                    ["--away-watchdog", "--selftest"]] {
            suite.expect(W.command(in: bad) == .invalid, "an unusable pid is invalid, never watched: \(bad)")
        }
        suite.expect(W.state(currentStart: nil, expected: 5) == .gone
                     && W.state(currentStart: 9, expected: 5) == .reused
                     && W.state(currentStart: 5, expected: 5) == .alive
                     && W.state(currentStart: 5, expected: nil) == .alive,
                     "a missing parent is gone, a different start time is a reused pid")
        var buffer = Data()
        func feed(_ text: String?) -> W.PipeEvent? { W.consume(&buffer, bytes: text.map { Data($0.utf8) }) }
        suite.expect(feed("retire\n") == .retire, "the retire line retires the watchdog")
        suite.expect(feed(nil) == .endOfInput, "the pipe closing is the app dying, not a retirement")
        for other in ["retire", "Retire\n", "retire \n", "quit\n", "\n", "xretire\n"] {
            buffer = Data()
            suite.expect(feed(other) == nil, "anything but the exact retire line is ignored: \(other.debugDescription)")
        }
        buffer = Data()
        suite.expect(feed("ret") == nil && feed("ire\n") == .retire, "a retire line split across reads still retires")
        buffer = Data()
        suite.expect(feed("junk\nretire\n") == .retire && feed("retire") == nil && feed("\n") == .retire,
                     "a retire line is found among other lines")
        buffer = Data()
        _ = feed(String(repeating: "x", count: 10_000))
        suite.expect(buffer.isEmpty && feed("retire\n") == .retire,
                     "an endless line without a newline cannot grow the buffer or block a retire")
        let own = getpid()
        let start = W.startTime(of: own)
        suite.expect(start != nil && start! > 0 && W.startTime(of: own) == start,
                     "a running process has a stable start time")
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try? child.run()
        child.waitUntilExit()
        suite.expect(W.startTime(of: child.processIdentifier) == nil, "an exited process has no start time")
    }

    private static func recordingPolicy(_ suite: TestSuite) {
        typealias R = AwayModeRecordingSupport
        for failure in [R.StartFailure.noDisplay, .writerFailed, .noContent, .streamFailed] {
            for attempt in 1..<R.maxAttempts {
                suite.expect(R.nextStep(after: failure, attempt: attempt) == .retry(after: 0.5),
                             "\(failure) is retried on attempt \(attempt)")
            }
            suite.expect(R.nextStep(after: failure, attempt: R.maxAttempts) == .captureStills,
                         "\(failure) falls back to screenshots after the last attempt")
        }
        suite.expect(R.nextStep(after: .permissionMissing, attempt: 1) == .giveUp
                     && R.nextStep(after: .permissionMissing, attempt: 4) == .giveUp,
                     "a missing Screen Recording permission is neither retried nor worked around")
        suite.expect(R.maxAttempts == 6 && R.retryDelay == 0.5 && R.stillName(index: 3) == "screen-03.png"
                     && R.stillName(index: 12) == "screen-12.png", "attempts, delay and still names")

        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 17, minute: 30, second: 1))!
        suite.expect(AwayModeSupport.logLine("episode started", at: date) == "2026-12-04 17:30:01.000  episode started\n",
                     "log lines carry a timestamp and end with a newline")

        let (controller, fake) = make(grace: 1)
        arm(controller)
        openLid(controller)
        fake.tick()
        suite.expect(fake.notes.first?.hasPrefix("episode started") == true
                     && fake.notes.contains("locking: countdown ended without Touch ID"),
                     "the episode log records its start and why the Mac locked")
        let (quit, quitFake) = make()
        arm(quit)
        openLid(quit)
        _ = quit.terminationRequested()
        suite.expect(quitFake.notes.contains("locking: quit requested"), "the log says a quit request caused the lock")
    }
}
