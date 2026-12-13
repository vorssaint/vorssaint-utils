// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import IOKit.ps
import IOKit.pwr_mgt
import os

/// Core of the energy feature: manages "keep awake" sessions through IOKit power
/// assertions, the closed-lid mode (pmset disablesleep, administrator password)
/// and the battery protection watchdog.
final class KeepAwakeManager: ObservableObject {
    static let shared = KeepAwakeManager()
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "keep-awake")

    enum EndReason { case manual, timer, battery, quit }
    enum SessionTrigger { case manual, launch, automation }

    @Published private(set) var isActive = false
    @Published private(set) var endDate: Date? // nil = indefinite
    @Published private(set) var sessionTrigger: SessionTrigger?
    /// The preset the session started from; nil for an end time or automation.
    @Published private(set) var sessionMinutes: Int?
    @Published private(set) var runningAppBundleIDs: [String] = []
    @Published private(set) var activeAutomationConditions = Set<KeepAwakeAutomationCondition>()
    @Published private(set) var waitingForPower = false
    @Published private(set) var clamshellActive = false {
        didSet {
            guard clamshellActive != oldValue else { return }
            syncLidObserver()
        }
    }
    @Published private(set) var passwordlessClamshell = false
    @Published private(set) var clamshellSetupInProgress = false
    @Published private(set) var clamshellSetupFailed = false

    /// Persistent preference: when on, every keep-awake session also disables
    /// lid sleep, and ending the session restores it — no per-session setup.
    @Published var clamshellPreferred: Bool {
        didSet {
            guard clamshellPreferred != oldValue else { return }
            UserDefaults.standard.set(clamshellPreferred, forKey: DefaultsKey.clamshellPreferred)
            clamshellSetupFailed = false
            guard !isTerminating else { return }
            if clamshellPreferred {
                if !sessionPausedForScreenLock { applyClamshellPreference() }
            } else if clamshellNeedsRestore {
                clamshellSetupInProgress = false
                clamshellSetupID = nil
                disableClamshell(synchronous: false)
            } else {
                clamshellSetupInProgress = false
                clamshellSetupID = nil
            }
        }
    }

    /// Persistent preference: dims the built-in display to zero while the
    /// closed-lid mode is actually in effect, restoring the captured
    /// brightness when the lid opens again.
    @Published var dimScreenOnLidClose: Bool {
        didSet {
            guard dimScreenOnLidClose != oldValue else { return }
            UserDefaults.standard.set(dimScreenOnLidClose, forKey: DefaultsKey.dimScreenOnLidClose)
            if !dimScreenOnLidClose { applyDimmingAction(LidDimmingSupport.restoring(saved: savedDisplayBrightness)) }
            syncLidObserver()
        }
    }

    /// Persistent preference: locks the screen whenever the lid is shut with no
    /// external display while the closed-lid mode is in effect.
    @Published var lockScreenOnLidClose: Bool {
        didSet {
            guard lockScreenOnLidClose != oldValue else { return }
            UserDefaults.standard.set(lockScreenOnLidClose, forKey: DefaultsKey.lockScreenOnLidClose)
            syncLidObserver()
        }
    }

    var onSessionEnded: ((EndReason) -> Void)?

    private var systemAssertion = IOPMAssertionID(0)
    private var displayAssertion = IOPMAssertionID(0)
    private var hasSystemAssertion = false
    private var hasDisplayAssertion = false
    private var endTimer: Timer?
    private var batteryTimer: Timer?
    private var mouseJiggleTimer: Timer?
    private var pendingMouseReturn: DispatchWorkItem?
    private var defaultsObserver: AnyCancellable?
    private var screenParametersObserver: NSObjectProtocol?
    private var screenLockObservers: [NSObjectProtocol] = []
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var runningAppsObservation: NSKeyValueObservation?
    private var automationEvaluationWorkItem: DispatchWorkItem?
    private var powerDisconnectGrace = KeepAwakePowerDisconnectGrace()
    private var powerDisconnectEvaluation: (deadline: ContinuousClock.Instant, task: Task<Void, Never>)?
    private var lastExternalDisplayConnected: Bool?
    private var screenLocked = false
    private var sessionPausedForScreenLock = false
    private var automationSuppressedUntilConditionsClear = false
    /// Whether power was connected at some point during the current session.
    /// Only then can losing it end an open-ended session that is not automatic.
    private var sessionSawPower = false
    private var recoveryCompleted = false
    private var launchActivationPending = true
    private var isTerminating = false
    private var clamshellEnablePending = false
    private var clamshellRestorePending = false
    private var clamshellOperationGeneration = 0
    private var clamshellSetupID: UUID?
    private var lidSleepGeneration = 0
    private var lidSleepAttemptsRemaining = 0
    private var lidNotificationPort: IONotificationPortRef?
    private var lidNotification: io_object_t = 0
    private var lidClosedLastSeen: Bool?
    private var savedDisplayBrightness: Double?
    /// The lid lock's last reading; nil while the lock does not apply.
    private var lidLeftUnattended: Bool?
    /// The lid lock request still to be confirmed; nil once it is settled.
    private var pendingLidLock: UUID?
    /// A lid lock that never took, to be reported when someone is back.
    private var lidLockFailed = false
    /// Whether dimming applied on the last sync, so its "already shut" check
    /// runs once when it starts to apply.
    private var lidDimmingWasArmed = false
    private var lidLockDisplayObserver: NSObjectProtocol?
    private static let screenLockNotification = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlockNotification = Notification.Name("com.apple.screenIsUnlocked")
    /// AppKit reports a display change before the online display list settles.
    private static let displaySettleDelay: TimeInterval = 0.35
    private static let lidLockConfirmDelay: TimeInterval = 0.5
    private static let lidLockAttempts = 4
    /// Guards the closed-lid setup against an infinite retry loop: if `pmset
    /// disablesleep` keeps failing while the sudoers rule still checks out as
    /// installed, re-preparing would bounce here forever (and flicker the
    /// caption). One automatic re-acquire per user attempt, then we give up.
    private var clamshellSetupRetried = false
    /// A reply to a settings change already waiting for the next run loop turn.
    private var preferenceSyncScheduled = false

    private init() {
        clamshellPreferred = UserDefaults.standard.bool(forKey: DefaultsKey.clamshellPreferred)
        dimScreenOnLidClose = UserDefaults.standard.bool(forKey: DefaultsKey.dimScreenOnLidClose)
        lockScreenOnLidClose = UserDefaults.standard.bool(forKey: DefaultsKey.lockScreenOnLidClose)
        refreshPasswordlessStatus()
        // Every settings write announces itself, including the ones made from
        // inside this class, so a burst folds into a single reply on the next
        // turn of the run loop rather than one full pass per write.
        defaultsObserver = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .sink { [weak self] _ in
                guard let self, !self.preferenceSyncScheduled else { return }
                self.preferenceSyncScheduled = true
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.preferenceSyncScheduled = false
                    self.syncWithPreferences()
                }
            }
    }

    /// Refreshes (in the background) whether the closed-lid sudoers rule is installed.
    func refreshPasswordlessStatus() {
        guard !isTerminating, !clamshellRestorePending else { return }
        let generation = clamshellOperationGeneration
        DispatchQueue.global(qos: .utility).async {
            let configured = Sudoers.isConfigured()
            DispatchQueue.main.async {
                guard !self.isTerminating, !self.clamshellRestorePending,
                      self.clamshellOperationGeneration == generation else { return }
                self.passwordlessClamshell = configured
            }
        }
    }

    /// Clearing permissions, or an uninstall that stopped, restored normal
    /// sleep directly and left this app running. Discard the old session state
    /// without asking for the rule again: a rule that is still installed rearms
    /// the current session, and a removed one is requested by the next session.
    func resumeAfterSystemTeardown() {
        let restorePending = clamshellRestorePending
        if !restorePending { clamshellOperationGeneration &+= 1 }
        // An installation prompt may already be open. Its existing reply can
        // finish setup without showing a second authorization request.
        clamshellEnablePending = false
        lidSleepGeneration &+= 1
        lidSleepAttemptsRemaining = 0
        clamshellActive = false
        passwordlessClamshell = false
        let generation = clamshellOperationGeneration
        let checksSleep = UserDefaults.standard.bool(forKey: DefaultsKey.sleepDisabledFlag)
        DispatchQueue.global(qos: .utility).async {
            // A session can start while the removal waits for its password and
            // turn sleep off again through the rule. Only a reading that answered
            // "on" lets the recovery marker go.
            var sleepRestored = true
            if checksSleep {
                let report = Shell.run("/usr/bin/pmset", ["-g"])
                sleepRestored = report.status == 0
                    && !SudoersSupport.sleepDisabled(inPmsetOutput: report.output)
            }
            let configured = !restorePending && Sudoers.isConfigured()
            DispatchQueue.main.async {
                guard !self.isTerminating, self.clamshellOperationGeneration == generation else { return }
                if checksSleep, sleepRestored {
                    UserDefaults.standard.set(false, forKey: DefaultsKey.sleepDisabledFlag)
                }
                // A prior restore can still finish with an authorized off. Its
                // reply rearms this session in order after that operation.
                guard !restorePending, !self.clamshellRestorePending else { return }
                self.passwordlessClamshell = configured
                if configured, self.clamshellPreferred, AppFeature.keepAwake.isAvailable {
                    self.enableClamshell()
                }
            }
        }
    }

    // MARK: - Session

    func toggle() {
        if isActive {
            // A session can outlive its last real match while waiting for power.
            // In that case the next connection is a new activation.
            automationSuppressedUntilConditionsClear = automationConditionsHold()
            deactivate(reason: .manual)
        } else {
            startLastPick()
        }
    }

    /// Keep Awake leaving the hub ends any running session; everything else
    /// (saved duration, tint, shortcut setting) stays for its return.
    func syncWithFeatures() {
        guard AppFeature.keepAwake.isAvailable else {
            launchActivationPending = false
            stopAutomationMonitoring()
            if isActive {
                deactivate(reason: .manual)
            } else {
                // Launch recovery may still be waiting to restore a saved session.
                UserDefaults.standard.removeObject(forKey: DefaultsKey.keepAwakeSessionEnd)
            }
            return
        }
        syncWithPreferences()
    }

    func syncWithPreferences() {
        guard !isTerminating else { return }
        syncAutomationMonitoring()
        if isActive, !sessionPausedForScreenLock, !applyAssertions() { return }
        syncMouseJiggleTimer()
    }

    /// Called by automation controls so a deliberate preference change can
    /// resume evaluation after a manually stopped automatic session.
    func automationPreferencesDidChange() {
        automationSuppressedUntilConditionsClear = false
        syncWithPreferences()
    }

    /// `minutes <= 0` activates indefinitely.
    func activate(minutes: Int, trigger: SessionTrigger = .manual) {
        automationSuppressedUntilConditionsClear = false
        let minutes = Defaults.sanitizedDefaultDuration(minutes)
        let end = minutes > 0 ? Date().addingTimeInterval(TimeInterval(minutes) * 60) : nil
        activate(end: end, trigger: trigger, minutes: minutes)
        guard isActive else { return }
        // Every entry point records the pick, so each switch restarts the same session.
        UserDefaults.standard.set(minutes, forKey: DefaultsKey.defaultDuration)
        UserDefaults.standard.set(false, forKey: DefaultsKey.keepAwakeSwitchUsesUntil)
    }

    func activate(until date: Date) {
        guard date > Date() else { return }
        automationSuppressedUntilConditionsClear = false
        activate(end: date, trigger: .manual)
        guard isActive else { return }
        UserDefaults.standard.set(true, forKey: DefaultsKey.keepAwakeSwitchUsesUntil)
        UserDefaults.standard.set(date.timeIntervalSinceReferenceDate, forKey: DefaultsKey.keepAwakeUntilTime)
    }

    /// Restarts the last pick: the saved end time while it is still ahead,
    /// otherwise the saved duration. A passed end time never rolls to
    /// tomorrow here, which would silently start a session of almost a day.
    func startLastPick() {
        let defaults = UserDefaults.standard
        let end = Date(timeIntervalSinceReferenceDate: defaults.double(forKey: DefaultsKey.keepAwakeUntilTime))
        if defaults.bool(forKey: DefaultsKey.keepAwakeSwitchUsesUntil), end > Date() {
            activate(until: end)
        } else {
            activate(minutes: Defaults.sanitizedDefaultDuration(defaults.integer(forKey: DefaultsKey.defaultDuration)))
        }
    }

    private func activate(end: Date?, trigger: SessionTrigger, minutes: Int? = nil,
                          assertionFailureReason: EndReason = .manual) {
        guard !isTerminating, AppFeature.keepAwake.isAvailable else { return }
        clearPowerDisconnectGrace()
        lidSleepGeneration &+= 1
        lidSleepAttemptsRemaining = 0
        endTimer?.invalidate()
        endTimer = nil
        syncScreenLockMonitoring()
        sessionPausedForScreenLock = screenLocked
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakePauseWhenLocked)
        guard sessionPausedForScreenLock || applyAssertions(orEndWith: assertionFailureReason) else { return }
        sessionTrigger = trigger
        sessionMinutes = minutes
        // A session started on power has seen it already, even before the
        // next evaluation.
        sessionSawPower = currentMatchingAutomationConditions(enabled: [.power]).contains(.power)
        if trigger != .automation {
            activeAutomationConditions.removeAll()
        }
        isActive = true
        if let end {
            endDate = end
            scheduleEnd(at: end)
        } else {
            endDate = nil
        }
        if trigger == .manual {
            saveManualSession()
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.keepAwakeSessionEnd)
        }
        if !sessionPausedForScreenLock { startBatteryWatch() }
        guard isActive else { return }
        syncMouseJiggleTimer()
        if clamshellPreferred, !sessionPausedForScreenLock {
            applyClamshellPreference()
        }
    }

    func activateOnLaunchIfNeeded() {
        guard launchActivationPending, !isTerminating else { return }
        launchActivationPending = false
        guard !isActive else { return }
        let defaults = UserDefaults.standard
        guard AppFeature.keepAwake.isAvailable else {
            defaults.removeObject(forKey: DefaultsKey.keepAwakeSessionEnd)
            return
        }
        guard !restoreSessionIfNeeded(), defaults.bool(forKey: DefaultsKey.keepAwakeAutoStart) else { return }
        activate(minutes: defaults.integer(forKey: DefaultsKey.defaultDuration), trigger: .launch)
    }

    private func saveManualSession() {
        // The default duration can change while this preset or end time is running.
        let end = endDate?.timeIntervalSinceReferenceDate ?? 0.0
        var record: [String: Any] = ["end": end]
        if let sessionMinutes { record["minutes"] = sessionMinutes }
        UserDefaults.standard.set(record, forKey: DefaultsKey.keepAwakeSessionEnd)
    }

    /// Picks up the manual session that was running when the app last quit,
    /// restarted or crashed. A timed one resumes with the time it has left;
    /// one whose end passed while the app was closed stays ended.
    private func restoreSessionIfNeeded() -> Bool {
        let defaults = UserDefaults.standard
        guard let saved = defaults.object(forKey: DefaultsKey.keepAwakeSessionEnd) else { return false }
        guard let record = saved as? [String: Any], let stored = record["end"] as? Double,
              stored == 0 || (stored > Date.timeIntervalSinceReferenceDate
                               && stored <= Date.distantFuture.timeIntervalSinceReferenceDate) else {
            defaults.removeObject(forKey: DefaultsKey.keepAwakeSessionEnd)
            return false
        }
        let end = stored == 0 ? nil : Date(timeIntervalSinceReferenceDate: stored)
        let minutes = end == nil ? 0 : record["minutes"] as? Int
        activate(end: end, trigger: .manual, minutes: minutes)
        // Battery protection can end this session immediately. It still consumed
        // the launch request, so start-at-launch must not try again.
        return true
    }

    func extend(minutes: Int) {
        guard isActive, let current = endDate else { return }
        let newEnd = max(current, Date()).addingTimeInterval(TimeInterval(minutes) * 60)
        endDate = newEnd
        scheduleEnd(at: newEnd)
        if sessionTrigger == .manual {
            saveManualSession()
        }
    }

    func deactivate(reason: EndReason) {
        // A stop during asynchronous recovery takes precedence over start-at-launch.
        launchActivationPending = false
        let hadSession = isActive
        clearPowerDisconnectGrace()
        if reason == .quit {
            isTerminating = true
            clamshellSetupID = nil
            clamshellSetupInProgress = false
            stopAutomationMonitoring()
        }
        endTimer?.invalidate()
        endTimer = nil
        endDate = nil
        // Quitting keeps the record so the next launch resumes the session;
        // every other end, the user's own included, is final.
        if reason != .quit {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.keepAwakeSessionEnd)
        }
        releaseAssertions()
        sessionTrigger = nil
        sessionMinutes = nil
        activeAutomationConditions.removeAll()
        isActive = false
        sessionPausedForScreenLock = false
        stopBatteryWatch()
        stopMouseJiggleTimer()
        // An enable can still be on the serialized native queue even though
        // its main-thread reply has not marked the session active yet.
        if clamshellNeedsRestore {
            disableClamshell(synchronous: reason == .quit)
        } else if reason == .quit, lidSleepAttemptsRemaining > 0 {
            sleepIfLidAlreadyClosed(attemptsLeft: lidSleepAttemptsRemaining, synchronous: true)
        }
        if hadSession, reason != .quit, reason != .manual {
            onSessionEnded?(reason)
        }
    }

    // MARK: - Automatic sessions

    private func syncAutomationMonitoring() {
        let available = AppFeature.keepAwake.isAvailable
        let selectedApps = Defaults.sanitizedBundleIdentifierList(
            UserDefaults.standard.stringArray(forKey: DefaultsKey.keepAwakeRunningAppBundleIDs) ?? [])
        if runningAppBundleIDs != selectedApps { runningAppBundleIDs = selectedApps }
        syncScreenLockMonitoring()
        let observeScreens = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeExternalDisplay)
        let observePower = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeConnectedToPower)
        let observeRunningApps = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeRunningApps)
            && !runningAppBundleIDs.isEmpty

        setScreenMonitoringEnabled(observeScreens)
        setPowerMonitoringEnabled(observePower)
        setRunningAppsMonitoringEnabled(observeRunningApps)
        evaluateAutomation()
    }

    private func syncScreenLockMonitoring() {
        let enabled = AppFeature.keepAwake.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakePauseWhenLocked)
        let center = DistributedNotificationCenter.default()

        if enabled {
            guard screenLockObservers.isEmpty else { return }
            screenLockObservers = [
                center.addObserver(forName: Self.screenLockNotification,
                                   object: nil, queue: .main) { [weak self] _ in
                    self?.screenLockStateDidChange(locked: true)
                },
                center.addObserver(forName: Self.screenUnlockNotification,
                                   object: nil, queue: .main) { [weak self] _ in
                    self?.screenLockStateDidChange(locked: false)
                },
            ]
            screenLocked = KeepAwakeAutomationSupport.isScreenLocked(
                sessionDictionary: CGSessionCopyCurrentDictionary() as? [String: Any]
            )
            syncSessionWithScreenLock()
        } else {
            guard !screenLockObservers.isEmpty else { return }
            for observer in screenLockObservers { center.removeObserver(observer) }
            screenLockObservers.removeAll()
            screenLocked = false
            syncSessionWithScreenLock()
        }
    }

    private func screenLockStateDidChange(locked: Bool) {
        guard screenLocked != locked else { return }
        screenLocked = locked
        syncSessionWithScreenLock()
        evaluateAutomation()
    }

    private func syncSessionWithScreenLock() {
        guard isActive else {
            sessionPausedForScreenLock = false
            return
        }
        let shouldPause = screenLocked
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakePauseWhenLocked)
        guard shouldPause != sessionPausedForScreenLock else { return }

        if shouldPause {
            sessionPausedForScreenLock = true
            releaseAssertions()
            if clamshellNeedsRestore { disableClamshell(synchronous: false) }
            stopBatteryWatch()
            stopMouseJiggleTimer()
            return
        }

        sessionPausedForScreenLock = false
        if let endDate, endDate <= Date() {
            if !continueAutomaticallyAfterTimerIfNeeded() { deactivate(reason: .timer) }
            return
        }
        if sessionTrigger == .automation, !automationConditionsHold(includingPowerDelay: true) {
            deactivate(reason: .manual)
            return
        }
        startBatteryWatch()
        guard isActive, applyAssertions() else { return }
        syncMouseJiggleTimer()
        if clamshellPreferred { applyClamshellPreference() }
    }

    private func setScreenMonitoringEnabled(_ enabled: Bool) {
        if enabled {
            guard screenParametersObserver == nil else { return }
            screenParametersObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleAutomationEvaluation(after: Self.displaySettleDelay)
            }
        } else if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
            lastExternalDisplayConnected = nil
        }
    }

    private func setPowerMonitoringEnabled(_ enabled: Bool) {
        if enabled {
            guard powerSourceRunLoopSource == nil else { return }
            let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
            powerSourceRunLoopSource = IOPSNotificationCreateRunLoopSource({ context in
                guard let context else { return }
                let manager = Unmanaged<KeepAwakeManager>.fromOpaque(context).takeUnretainedValue()
                // This source runs on the main run loop. Read the source now so
                // a brief reconnect between two drops starts a fresh deadline.
                if manager.powerDisconnectDelay > 0 {
                    manager.evaluateAutomation()
                } else {
                    manager.scheduleAutomationEvaluation(after: 0.1)
                }
            }, context)?.takeRetainedValue()
            if let powerSourceRunLoopSource {
                CFRunLoopAddSource(CFRunLoopGetMain(), powerSourceRunLoopSource, .commonModes)
            }
        } else if let powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSourceRunLoopSource, .commonModes)
            self.powerSourceRunLoopSource = nil
        }
    }

    private func setRunningAppsMonitoringEnabled(_ enabled: Bool) {
        if enabled {
            guard runningAppsObservation == nil else { return }
            // The running-apps list rather than launch and terminate
            // notifications: macOS posts neither for some background helper
            // apps nested in another app's bundle, while the list still gains
            // and loses them (#1468).
            runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
                DispatchQueue.main.async {
                    self?.scheduleAutomationEvaluation(after: 0.1)
                }
            }
        } else {
            runningAppsObservation?.invalidate()
            runningAppsObservation = nil
        }
    }

    private func scheduleAutomationEvaluation(after delay: TimeInterval) {
        automationEvaluationWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.automationEvaluationWorkItem = nil
            self?.evaluateAutomation()
        }
        automationEvaluationWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func stopAutomationMonitoring() {
        automationEvaluationWorkItem?.cancel()
        automationEvaluationWorkItem = nil
        setScreenMonitoringEnabled(false)
        setPowerMonitoringEnabled(false)
        setRunningAppsMonitoringEnabled(false)
        let center = DistributedNotificationCenter.default()
        for observer in screenLockObservers { center.removeObserver(observer) }
        screenLockObservers.removeAll()
        screenLocked = false
        sessionPausedForScreenLock = false
        activeAutomationConditions.removeAll()
    }

    private func evaluateAutomation() {
        guard recoveryCompleted, !isTerminating else { return }
        let enabled = currentEnabledAutomationConditions()
        let matches = currentMatchingAutomationConditions(enabled: enabled)
        let requireAll = automationRequiresAllConditions()
        let satisfied = KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: matches, enabled: enabled, requireAll: requireAll)

        if automationSuppressedUntilConditionsClear {
            if !satisfied {
                automationSuppressedUntilConditionsClear = false
            }
            if sessionTrigger == .automation {
                deactivate(reason: .manual)
            }
            return
        }

        let available = AppFeature.keepAwake.isAvailable
        let automaticSessionActive = isActive && sessionTrigger == .automation
        if isActive, matches.contains(.power) { sessionSawPower = true }
        // An open-ended session that is not automatic (a manual one, or the
        // one restored on relaunch) follows the Power rule too, grace included.
        let followsPowerRule = KeepAwakeAutomationSupport.powerRuleFollowsSession(
            sessionActive: isActive,
            automatic: automaticSessionActive,
            openEnded: endDate == nil,
            sawPower: sessionSawPower,
            powerRuleEnabled: enabled.contains(.power),
            powerSourceReadable: enabled.contains(.power) && powerSourceIsReadable())
        let effectiveMatches = available && (automaticSessionActive || followsPowerRule)
            ? activeAutomationMatches(matches, enabled: enabled) : matches
        // Such a session ends only when the power itself is gone, so another
        // enabled condition that is missing (All mode) cannot end it on AC.
        let sessionEndsWithRules = automaticSessionActive
            || (followsPowerRule && !effectiveMatches.contains(.power))
        if screenLocked,
           UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakePauseWhenLocked) {
            waitingForPower = false
            return
        }
        if powerDisconnectEvaluation != nil, batteryProtectionPercent() != nil {
            deactivate(reason: .battery)
            return
        }
        let action = KeepAwakeAutomationSupport.action(
            featureAvailable: available,
            matchingConditions: effectiveMatches,
            enabledConditions: enabled,
            requireAll: requireAll,
            sessionActive: isActive,
            automaticSessionActive: sessionEndsWithRules
        )
        switch action {
        case .none:
            // An active automatic session survives unsatisfied real rules only
            // when the power delay supplies the missing match.
            if automaticSessionActive { waitingForPower = !satisfied }
        case .activate:
            guard automaticSessionAllowedByBatteryProtection() else { return }
            activeAutomationConditions = matches
            activate(end: nil, trigger: .automation)
        case .deactivate:
            deactivate(reason: .manual)
        }
    }

    /// Desktop Macs report no battery, so the Power rule can never match there.
    private func powerSourceIsReadable() -> Bool {
        SystemInfo.batterySnapshot() != nil
    }

    private var powerDisconnectDelay: Int {
        Defaults.sanitizedKeepAwakePowerDisconnectDelay(
            UserDefaults.standard.integer(forKey: DefaultsKey.keepAwakePowerDisconnectDelay)
        )
    }

    private func activeAutomationMatches(_ matches: Set<KeepAwakeAutomationCondition>,
                                         enabled: Set<KeepAwakeAutomationCondition>)
        -> Set<KeepAwakeAutomationCondition> {
        let deadline = powerDisconnectGrace.deadline(
            powerEnabled: enabled.contains(.power),
            wasOnPower: activeAutomationConditions.contains(.power),
            onPower: matches.contains(.power),
            delaySeconds: powerDisconnectDelay
        )
        activeAutomationConditions = matches
        if powerDisconnectEvaluation?.deadline != deadline {
            powerDisconnectEvaluation?.task.cancel()
            powerDisconnectEvaluation = deadline.map { deadline in
                let task = Task { @MainActor [weak self] in
                    try? await Task.sleep(until: deadline, clock: .continuous)
                    guard !Task.isCancelled else { return }
                    self?.evaluateAutomation()
                }
                return (deadline, task)
            }
        }
        // Only Power gets a grace period. All still needs every other condition.
        return deadline == nil ? matches : matches.union([.power])
    }

    private func clearPowerDisconnectGrace() {
        waitingForPower = false
        powerDisconnectGrace = KeepAwakePowerDisconnectGrace()
        powerDisconnectEvaluation?.task.cancel()
        powerDisconnectEvaluation = nil
    }

    private func automationRequiresAllConditions() -> Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeAutomationRequireAll)
    }

    private func currentEnabledAutomationConditions() -> Set<KeepAwakeAutomationCondition> {
        KeepAwakeAutomationSupport.enabledConditions(
            externalDisplayEnabled: UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeExternalDisplay),
            powerEnabled: UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeConnectedToPower),
            runningAppsEnabled: UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeRunningApps),
            hasSelectedApps: !runningAppBundleIDs.isEmpty
        )
    }

    /// Whether the automation currently asks for a session, in either match
    /// mode. Every caller that used to read "any condition matches" has to ask
    /// this instead: under All, a session that stops being wanted still has a
    /// non-empty matching set (issue #1587).
    private func automationConditionsHold(includingPowerDelay: Bool = false) -> Bool {
        let enabled = currentEnabledAutomationConditions()
        let matches = currentMatchingAutomationConditions(enabled: enabled)
        return KeepAwakeAutomationSupport.conditionsSatisfied(
            matching: includingPowerDelay ? activeAutomationMatches(matches, enabled: enabled) : matches,
            enabled: enabled,
            requireAll: automationRequiresAllConditions())
    }

    private func currentMatchingAutomationConditions(enabled: Set<KeepAwakeAutomationCondition>)
        -> Set<KeepAwakeAutomationCondition> {
        let powerEnabled = enabled.contains(.power)
        let connectedToPower = powerEnabled && SystemInfo.batterySnapshot()?.isOnExternalPower == true

        let externalDisplayEnabled = enabled.contains(.externalDisplay)
        let externalDisplayConnected: Bool
        if externalDisplayEnabled {
            if let current = Self.hasExternalDisplay() {
                lastExternalDisplayConnected = current
            }
            externalDisplayConnected = lastExternalDisplayConnected ?? false
        } else {
            externalDisplayConnected = false
        }

        let runningAppsEnabled = enabled.contains(.runningApps)
        let selectedAppsRunning: Bool
        if runningAppsEnabled, !runningAppBundleIDs.isEmpty {
            let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
            selectedAppsRunning = KeepAwakeAutomationSupport.selectedAppsAreRunning(
                selectedBundleIDs: runningAppBundleIDs,
                runningBundleIDs: running
            )
        } else {
            selectedAppsRunning = false
        }

        return KeepAwakeAutomationSupport.matchingConditions(
            externalDisplayEnabled: externalDisplayEnabled,
            externalDisplayConnected: externalDisplayConnected,
            powerEnabled: powerEnabled,
            connectedToPower: connectedToPower,
            runningAppsEnabled: runningAppsEnabled,
            selectedAppsRunning: selectedAppsRunning
        )
    }

    private static func hasExternalDisplay() -> Bool? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return nil }
        guard count > 0 else { return false }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return nil }
        let builtInFlags = displays.prefix(Int(count)).map { CGDisplayIsBuiltin($0) != 0 }
        return KeepAwakeAutomationSupport.hasExternalDisplay(builtInFlags: builtInFlags)
    }

    private func automaticSessionAllowedByBatteryProtection() -> Bool {
        let limit = Defaults.sanitizedBatteryLimit(
            UserDefaults.standard.integer(forKey: DefaultsKey.batteryLimit)
        )
        guard limit > 0,
              let battery = SystemInfo.batterySnapshot(),
              battery.isOnBattery else { return true }
        return battery.percent > limit
    }

    private func continueAutomaticallyAfterTimerIfNeeded() -> Bool {
        guard sessionTrigger == .manual || sessionTrigger == .launch,
              AppFeature.keepAwake.isAvailable,
              !automationSuppressedUntilConditionsClear,
              automaticSessionAllowedByBatteryProtection() else { return false }
        // The same full match the automation itself would need to start a
        // session: under All, a timed session must not be handed over on one
        // condition the automation would never have acted on (issue #1587).
        let enabled = currentEnabledAutomationConditions()
        let matches = currentMatchingAutomationConditions(enabled: enabled)
        guard KeepAwakeAutomationSupport.conditionsSatisfied(
                matching: matches,
                enabled: enabled,
                requireAll: automationRequiresAllConditions()) else { return false }
        activeAutomationConditions = matches
        // The timer has expired even if the automatic session cannot take over.
        activate(end: nil, trigger: .automation, assertionFailureReason: .timer)
        return true
    }

    private func scheduleEnd(at date: Date) {
        endTimer?.invalidate()
        let t = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            if !self.continueAutomaticallyAfterTimerIfNeeded() {
                self.deactivate(reason: .timer)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        endTimer = t
    }

    // MARK: - IOKit assertions

    private func applyAssertions(orEndWith reason: EndReason = .manual) -> Bool {
        if !hasSystemAssertion {
            var id = IOPMAssertionID(0)
            let ok = IOPMAssertionCreateWithName("PreventUserIdleSystemSleep" as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Vorssaint: keep the Mac awake" as CFString,
                                                 &id)
            if ok == kIOReturnSuccess {
                systemAssertion = id
                hasSystemAssertion = true
            } else {
                Self.log.error("Could not keep the Mac awake (IOKit status \(ok)).")
            }
        }
        let allowDisplaySleep = UserDefaults.standard.bool(
            forKey: DefaultsKey.keepAwakeAllowDisplaySleep
        )
        if allowDisplaySleep, hasDisplayAssertion {
            IOPMAssertionRelease(displayAssertion)
            hasDisplayAssertion = false
        } else if hasSystemAssertion, !allowDisplaySleep, !hasDisplayAssertion {
            var id = IOPMAssertionID(0)
            let ok = IOPMAssertionCreateWithName("PreventUserIdleDisplaySleep" as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Vorssaint: keep the display on" as CFString,
                                                 &id)
            if ok == kIOReturnSuccess {
                displayAssertion = id
                hasDisplayAssertion = true
            } else {
                Self.log.error("Could not keep the display awake (IOKit status \(ok)).")
            }
        }
        guard hasSystemAssertion, allowDisplaySleep || hasDisplayAssertion else {
            // Ending the session writes preferences and schedules another automation evaluation.
            automationSuppressedUntilConditionsClear = automationConditionsHold()
            deactivate(reason: reason)
            return false
        }
        return true
    }

    private func releaseAssertions() {
        if hasSystemAssertion {
            IOPMAssertionRelease(systemAssertion)
            hasSystemAssertion = false
        }
        if hasDisplayAssertion {
            IOPMAssertionRelease(displayAssertion)
            hasDisplayAssertion = false
        }
    }

    // MARK: - Closed lid (pmset disablesleep)

    private var clamshellNeedsRestore: Bool {
        clamshellActive || clamshellEnablePending || clamshellRestorePending
            || UserDefaults.standard.bool(forKey: DefaultsKey.sleepDisabledFlag)
    }

    private func applyClamshellPreference() {
        guard !isTerminating, !clamshellRestorePending else { return }
        // A fresh user-driven attempt (toggle on, or a new session) gets one
        // automatic setup retry again.
        clamshellSetupRetried = false
        if passwordlessClamshell {
            if isActive, !sessionPausedForScreenLock {
                enableClamshell()
            }
        } else {
            prepareClamshellPreference()
        }
    }

    private func prepareClamshellPreference() {
        guard !isTerminating, !clamshellRestorePending,
              clamshellPreferred, !clamshellSetupInProgress else { return }
        let requestID = UUID()
        clamshellSetupID = requestID
        clamshellSetupInProgress = true
        clamshellSetupFailed = false

        DispatchQueue.global(qos: .userInitiated).async {
            let configured = Sudoers.isConfigured()
            DispatchQueue.main.async {
                guard !self.isTerminating, self.clamshellSetupID == requestID else { return }
                if configured {
                    self.finishClamshellSetup(ok: true, requestID: requestID)
                } else {
                    Sudoers.install { ok in
                        DispatchQueue.main.async {
                            self.finishClamshellSetup(ok: ok, requestID: requestID)
                        }
                    }
                }
            }
        }
    }

    private func finishClamshellSetup(ok: Bool, requestID: UUID) {
        guard !isTerminating, clamshellSetupID == requestID else { return }
        clamshellSetupID = nil
        clamshellSetupInProgress = false
        passwordlessClamshell = ok

        guard ok else {
            markClamshellSetupFailed()
            return
        }

        if isActive, clamshellPreferred, !sessionPausedForScreenLock {
            enableClamshell()
        }
    }

    /// Turns the preference back off and surfaces the error, ending any retry
    /// loop. Setting `clamshellPreferred` false runs its `didSet`, which clears
    /// the in-progress/failed flags, so the failure flag is raised afterwards.
    private func markClamshellSetupFailed() {
        clamshellSetupInProgress = false
        guard clamshellPreferred else { return }
        clamshellPreferred = false
        clamshellSetupFailed = true
    }

    private func enableClamshell() {
        guard !isTerminating, isActive, clamshellPreferred, !sessionPausedForScreenLock,
              !clamshellActive, !clamshellEnablePending, !clamshellRestorePending else { return }
        clamshellOperationGeneration &+= 1
        let generation = clamshellOperationGeneration
        clamshellEnablePending = true
        // Persist before submitting the write: quitting or crashing before
        // its reply must not leave an unrecorded system-wide sleep override.
        UserDefaults.standard.set(true, forKey: DefaultsKey.sleepDisabledFlag)
        Sudoers.pmsetDisableSleep(true) { ok in
            DispatchQueue.main.async {
                guard !self.isTerminating, self.clamshellOperationGeneration == generation else { return }
                self.clamshellEnablePending = false
                guard ok else {
                    // Repair the passwordless path once per deliberate attempt.
                    self.passwordlessClamshell = false
                    guard self.isActive, self.clamshellPreferred, !self.sessionPausedForScreenLock else { return }
                    if self.clamshellSetupRetried {
                        self.markClamshellSetupFailed()
                    } else {
                        self.clamshellSetupRetried = true
                        self.prepareClamshellPreference()
                    }
                    return
                }
                self.passwordlessClamshell = true
                if self.isActive, self.clamshellPreferred, !self.sessionPausedForScreenLock {
                    self.clamshellActive = true
                } else {
                    self.disableClamshell(synchronous: false)
                }
            }
        }
    }

    private func disableClamshell(synchronous: Bool) {
        // A new session waits for an outstanding restore, including its
        // authorization fallback, so an old off cannot overwrite a new on.
        guard synchronous || !clamshellRestorePending else { return }
        clamshellSetupID = nil
        clamshellSetupInProgress = false
        clamshellOperationGeneration &+= 1
        let generation = clamshellOperationGeneration
        lidSleepGeneration &+= 1
        lidSleepAttemptsRemaining = 0
        clamshellActive = false
        clamshellEnablePending = false
        clamshellRestorePending = true
        if synchronous {
            // This drains earlier native writes, including a pending enable.
            // Complete here: no main-queue callback survives process teardown.
            let ok = Sudoers.pmsetDisableSleep(false)
            finishClamshellRestore(ok: ok, usedPasswordless: true,
                                  generation: generation, synchronous: true)
        } else {
            Sudoers.pmsetDisableSleep(false) { ok in
                DispatchQueue.main.async {
                    guard !self.isTerminating, self.clamshellOperationGeneration == generation else { return }
                    if ok {
                        self.finishClamshellRestore(ok: true, usedPasswordless: true,
                                                   generation: generation, synchronous: false)
                    } else {
                        // Never wait for a prompt on Sudoers' native queue:
                        // quit drains that queue while running on the main thread.
                        Sudoers.restoreSleepWithAuthorization(
                            prompt: L10n.shared.s.adminPromptClamshellOff,
                            shouldProceed: { !self.isTerminating && self.clamshellOperationGeneration == generation }
                        ) { restored in
                            DispatchQueue.main.async {
                                guard !self.isTerminating else { return }
                                self.finishClamshellRestore(ok: restored, usedPasswordless: false,
                                                           generation: generation, synchronous: false)
                            }
                        }
                    }
                }
            }
        }
    }

    private func finishClamshellRestore(ok: Bool, usedPasswordless: Bool,
                                        generation: Int, synchronous: Bool) {
        guard clamshellOperationGeneration == generation else { return }
        clamshellRestorePending = false
        if !usedPasswordless { passwordlessClamshell = false }
        // Keep the recovery marker on failure; never request sleep while the
        // system-wide override may still be set.
        guard ok else { return }
        UserDefaults.standard.set(false, forKey: DefaultsKey.sleepDisabledFlag)
        if !isTerminating, isActive, clamshellPreferred, !sessionPausedForScreenLock {
            enableClamshell()
        } else {
            sleepIfLidAlreadyClosed(synchronous: synchronous)
        }
    }

    /// Clearing `disablesleep` only clears a kernel flag. macOS evaluates the
    /// lid when it opens or closes, so a lid that shut during the session is
    /// never looked at again and the Mac stays awake until the battery runs
    /// out (#1729). Request the sleep that closing the lid would have caused.
    /// `pmset` returns before powerd has handed the cleared flag to the
    /// kernel, which refuses sleep until it has, so a refusal is retried.
    private func sleepIfLidAlreadyClosed(attemptsLeft: Int = 10, synchronous: Bool = false,
                                          generation: Int? = nil) {
        let generation = generation ?? lidSleepGeneration
        guard generation == lidSleepGeneration else { return }
        lidSleepAttemptsRemaining = 0
        guard !isActive || sessionPausedForScreenLock, !clamshellActive else { return }
        guard BrightnessService.lidClosed() == true, Self.lidSleepIsAllowed() else { return }
        let rootDomain = IOPMFindPowerManagement(kIOMainPortDefault)
        guard rootDomain != 0 else { return }
        let result = IOPMSleepSystem(rootDomain)
        IOServiceClose(rootDomain)
        guard result != kIOReturnSuccess, attemptsLeft > 1 else { return }
        if synchronous {
            // The existing bounded retry must finish before quit returns.
            // Re-read the lid and external protections after every refusal.
            Thread.sleep(forTimeInterval: 0.5)
            sleepIfLidAlreadyClosed(attemptsLeft: attemptsLeft - 1, synchronous: true,
                                    generation: generation)
        } else {
            lidSleepAttemptsRemaining = attemptsLeft - 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, !self.isTerminating else { return }
                self.sleepIfLidAlreadyClosed(attemptsLeft: attemptsLeft - 1, generation: generation)
            }
        }
    }

    private static func lidSleepIsAllowed() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                  IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        let allowsSleep = IORegistryEntryCreateCFProperty(
            service, kAppleClamshellCausesSleepKey as CFString,
            kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
        guard allowsSleep == true else { return false }

        // The kernel does not republish its lid policy for every assertion
        // change. Read live protections as well, especially display hot-plug.
        var snapshot: Unmanaged<CFDictionary>?
        let result = IOPMCopyAssertionsByProcess(&snapshot)
        let values = snapshot?.takeRetainedValue()
        guard result == kIOReturnSuccess,
              let assertions = values as? [AnyHashable: [[String: Any]]]
        else { return false }
        return KeepAwakeAutomationSupport.lidSleepIsAllowed(
            systemAllowsSleep: allowsSleep, externalDisplayConnected: hasExternalDisplay(),
            connectedToPower: SystemInfo.batterySnapshot().map { !$0.isOnBattery },
            assertions: assertions.values.flatMap { $0 })
    }

    /// If the app died unexpectedly while sleep was disabled, restores normal
    /// behavior on the next launch.
    func recoverIfNeeded(completion: (() -> Void)? = nil) {
        guard !isTerminating else { return }
        recoverDimmedDisplayIfNeeded()
        guard UserDefaults.standard.bool(forKey: DefaultsKey.sleepDisabledFlag) else {
            finishRecovery(completion)
            return
        }
        // A manual session may start while launch recovery is asking for
        // authorization. Its enable must wait until that older off is done.
        clamshellSetupID = nil
        clamshellSetupInProgress = false
        clamshellOperationGeneration &+= 1
        let generation = clamshellOperationGeneration
        clamshellRestorePending = true
        let finish: (Bool) -> Void = { ok in
            guard !self.isTerminating, self.clamshellOperationGeneration == generation else { return }
            self.clamshellRestorePending = false
            if ok { UserDefaults.standard.set(false, forKey: DefaultsKey.sleepDisabledFlag) }
            self.finishRecovery(completion)
            if ok, self.isActive, self.clamshellPreferred, !self.sessionPausedForScreenLock {
                self.enableClamshell()
            }
        }
        DispatchQueue.global(qos: .utility).async {
            let report = Shell.run("/usr/bin/pmset", ["-g"])
            let stillDisabled = SudoersSupport.sleepDisabled(inPmsetOutput: report.output)
            // An unreadable report is not evidence that a persisted override
            // has disappeared. Keep its recovery marker unless an off succeeds.
            if report.status == 0, !stillDisabled {
                DispatchQueue.main.async { finish(true) }
            } else if Sudoers.pmsetDisableSleep(false) {
                DispatchQueue.main.async { finish(true) }
            } else {
                DispatchQueue.main.async {
                    guard !self.isTerminating, self.clamshellOperationGeneration == generation else { return }
                    Sudoers.restoreSleepWithAuthorization(
                        prompt: L10n.shared.s.adminPromptRecover,
                        shouldProceed: { !self.isTerminating && self.clamshellOperationGeneration == generation }
                    ) { ok in
                        DispatchQueue.main.async { finish(ok) }
                    }
                }
            }
        }
    }

    private func finishRecovery(_ completion: (() -> Void)?) {
        guard !isTerminating else { return }
        recoveryCompleted = true
        completion?()
        syncWithPreferences()
    }

    /// A crash or force quit while the lid was closed can leave the built-in
    /// panel dimmed with nothing left running to bring it back. Closed-lid
    /// sleep already recovers its own override the same way: the intent is
    /// written down before acting, and undone on the next launch.
    private func recoverDimmedDisplayIfNeeded() {
        guard let saved = UserDefaults.standard.object(forKey: DefaultsKey.dimmedDisplaySavedBrightness) as? Double
        else { return }
        // Set before attempting, not just on failure: if the write does not
        // report success until later, `syncLidObserver` still has to
        // see this as owed right away to arm the lid observer for a retry.
        savedDisplayBrightness = saved
        applyDimmingAction(.restore(saved))
        syncLidObserver()
    }

    // MARK: - Closed-lid dimming and lock

    private var lidDimmingArmed: Bool {
        clamshellActive && dimScreenOnLidClose
    }

    private var lidLockArmed: Bool {
        clamshellActive && lockScreenOnLidClose
    }

    /// Runs whenever the closed-lid mode, the dimming preference or the lock
    /// preference changes; one lid observer serves both options.
    /// An `IOPMrootDomain` general-interest notification is cheaper than
    /// polling and is already how `BrightnessService` watches the lid for
    /// its own deferred-restoration case; this registers its own interest
    /// independently since the two features dim different things for
    /// different reasons. A restore still owed keeps the observer armed past
    /// the mode ending, the same way `BrightnessService`'s own deferred
    /// display restoration outlives whatever asked for it.
    private func syncLidObserver() {
        let dimmingArmed = lidDimmingArmed
        let dimmingJustArmed = dimmingArmed && !lidDimmingWasArmed
        lidDimmingWasArmed = dimmingArmed
        if !dimmingArmed { applyDimmingAction(LidDimmingSupport.restoring(saved: savedDisplayBrightness)) }
        syncLidLockReading()
        syncLidLockDisplayObserver()
        guard dimmingArmed || lidLockArmed || savedDisplayBrightness != nil else {
            if lidNotification != 0 { IOObjectRelease(lidNotification) }
            lidNotification = 0
            if let lidNotificationPort { IONotificationPortDestroy(lidNotificationPort) }
            lidNotificationPort = nil
            lidClosedLastSeen = nil
            return
        }
        guard lidNotificationPort == nil else {
            // The lock can already hold the observer when dimming is
            // switched on with the lid shut.
            if dimmingJustArmed { dimIfLidAlreadyShut() }
            return
        }
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return }
        defer { IOObjectRelease(root) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        let result = IOServiceAddInterestNotification(
            port, root, kIOGeneralInterest, { context, _, _, _ in
                guard let context else { return }
                let manager = Unmanaged<KeepAwakeManager>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async { [weak manager] in manager?.lidStateMayHaveChanged() }
            }, Unmanaged.passUnretained(self).toOpaque(), &lidNotification)
        guard result == KERN_SUCCESS else {
            IONotificationPortDestroy(port)
            return
        }
        lidNotificationPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        lidClosedLastSeen = BrightnessService.lidClosed()
        if dimmingArmed { dimIfLidAlreadyShut() }
    }

    /// Dimming can be enabled from an external display while the lid is
    /// already shut. No transition follows in that case.
    private func dimIfLidAlreadyShut() {
        guard lidClosedLastSeen == true, savedDisplayBrightness == nil else { return }
        applyDimmingAction(LidDimmingSupport.lidClosed(currentBrightness: LidDisplayDimmer.currentBrightness()))
    }

    /// General interest fires on far more than lid transitions, so the
    /// current state is compared against what was last seen rather than
    /// assumed from the notification itself. The armed check also catches a
    /// callback already queued when the feature was torn down: it lands here
    /// as a no-op instead of acting on a mode that already ended.
    private func lidStateMayHaveChanged() {
        guard lidDimmingArmed || lidLockArmed || savedDisplayBrightness != nil else { return }
        let closed = BrightnessService.lidClosed() ?? false
        guard closed != lidClosedLastSeen else { return }
        lidClosedLastSeen = closed
        if closed {
            if lidDimmingArmed {
                applyDimmingAction(LidDimmingSupport.lidClosed(currentBrightness: LidDisplayDimmer.currentBrightness()))
            }
        } else {
            applyDimmingAction(LidDimmingSupport.restoring(saved: savedDisplayBrightness))
        }
        lockIfLidLeftUnattended(lidClosed: closed)
    }

    private func applyDimmingAction(_ action: LidDimmingSupport.Action) {
        switch action {
        case .dim(let save):
            savedDisplayBrightness = save
            UserDefaults.standard.set(save, forKey: DefaultsKey.dimmedDisplaySavedBrightness)
            LidDisplayDimmer.setBrightness(0)
            Self.log.log("lid closed: dimmed the built-in display, saved \(save)")
        case .restore(let value):
            attemptDisplayRestore(value)
        case .none:
            break
        }
    }

    /// Keeps the saved level and its recovery marker until a write actually
    /// reports success — clearing them on a merely attempted write, the same
    /// way `BrightnessService`'s deferred restoration never drops a display
    /// it could not yet bring back, would leave the panel at zero forever if
    /// it is not in the online list yet (right as the lid opens) or the
    /// write itself fails. A few retries a half second apart cover that
    /// startup race; if the panel is still not back after those, whatever
    /// keeps `syncLidObserver` armed for an owed restore is what
    /// finds the next real lid-open event to try again.
    private func attemptDisplayRestore(_ value: Double, attemptsLeft: Int = 6) {
        guard LidDisplayDimmer.setBrightness(value) else {
            Self.log.log("restoring the built-in display to \(value) found no panel yet, \(attemptsLeft - 1) retries left")
            guard attemptsLeft > 1 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.attemptDisplayRestore(value, attemptsLeft: attemptsLeft - 1)
            }
            return
        }
        savedDisplayBrightness = nil
        UserDefaults.standard.removeObject(forKey: DefaultsKey.dimmedDisplaySavedBrightness)
        Self.log.log("restored the built-in display to \(value)")
        syncLidObserver()
    }

    /// Keeps the lid lock's last reading in step with whether it applies:
    /// seeded without locking when it starts to apply, so switching the option
    /// on or resuming a session with the lid already shut never locks.
    private func syncLidLockReading() {
        guard lidLockArmed else {
            lidLeftUnattended = nil
            lidLockFailed = false
            return
        }
        if lidLeftUnattended == nil {
            lidLeftUnattended = KeepAwakeAutomationSupport.lidLeftUnattended(
                lidClosed: BrightnessService.lidClosed() ?? false,
                externalDisplayConnected: Self.hasExternalDisplay())
        }
    }

    /// Locks on the moment the shut lid is left without an external display:
    /// closing it undocked, or unplugging the last display while it stays shut.
    private func lockIfLidLeftUnattended(lidClosed: Bool) {
        guard lidLockArmed, let wasUnattended = lidLeftUnattended else { return }
        let unattended = KeepAwakeAutomationSupport.lidLeftUnattended(
            lidClosed: lidClosed, externalDisplayConnected: Self.hasExternalDisplay())
        lidLeftUnattended = unattended
        guard unattended else {
            // Opening the lid can be followed by an unlock before the
            // confirmation is due, so a lock that already took counts now.
            if ScreenLock.isLocked { pendingLidLock = nil }
            if lidLockFailed {
                lidLockFailed = false
                showLidLockFailure()
            }
            return
        }
        guard !wasUnattended else { return }
        requestLidLock(attemptsLeft: Self.lidLockAttempts)
    }

    /// The system's status does not prove the screen locked, so the session's
    /// own lock state is read once the request has had time to take.
    private func requestLidLock(attemptsLeft: Int) {
        let request = UUID()
        pendingLidLock = request
        let status = ScreenLock.requestLock()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.lidLockConfirmDelay) { [weak self] in
            self?.confirmLidLock(request, status: status, attemptsLeft: attemptsLeft - 1)
        }
    }

    private func confirmLidLock(_ request: UUID, status: Int32?, attemptsLeft: Int) {
        guard pendingLidLock == request, !isTerminating else { return }
        pendingLidLock = nil
        if ScreenLock.isLocked {
            lidLockFailed = false
            Self.log.log("lid shut without an external display: the screen is locked")
            return
        }
        // The mode ended, so closing the lid sleeps the Mac and macOS locks it.
        guard lidLockArmed else { return }
        let result = status.map(String.init) ?? "unavailable"
        Self.log.error("lid lock did not take (status \(result, privacy: .public)), \(attemptsLeft) retries left")
        guard lidLeftUnattended == true else {
            showLidLockFailure()
            return
        }
        guard attemptsLeft > 0 else {
            lidLockFailed = true
            // Not a lock: the next display change may try again.
            lidLeftUnattended = false
            return
        }
        requestLidLock(attemptsLeft: attemptsLeft)
    }

    private func showLidLockFailure() {
        let strings = FeatureStrings.keepAwakeLidLock(L10n.shared.language)
        QuickToolHUD.show(icon: "lock.open.fill", message: strings.lockFailed, showsFullMessage: true)
    }

    /// Display changes matter to the lid lock alone: unplugging the last
    /// external display with the lid shut leaves the Mac as unattended as
    /// closing it undocked.
    private func syncLidLockDisplayObserver() {
        if lidLockArmed {
            guard lidLockDisplayObserver == nil else { return }
            lidLockDisplayObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.lidLockDisplaysMayHaveChanged()
            }
        } else if let lidLockDisplayObserver {
            NotificationCenter.default.removeObserver(lidLockDisplayObserver)
            self.lidLockDisplayObserver = nil
        }
    }

    /// The display list settles shortly after AppKit reports a change, the
    /// same wait the automation takes, so the reading is taken after it.
    private func lidLockDisplaysMayHaveChanged() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.displaySettleDelay) { [weak self] in
            guard let self, !self.isTerminating else { return }
            self.lockIfLidLeftUnattended(lidClosed: BrightnessService.lidClosed() ?? false)
        }
    }

    // MARK: - Battery protection

    private func startBatteryWatch() {
        stopBatteryWatch()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            self?.checkBattery()
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        batteryTimer = t
        checkBattery()
    }

    private func stopBatteryWatch() {
        batteryTimer?.invalidate()
        batteryTimer = nil
    }

    private func checkBattery() {
        guard isActive, batteryProtectionPercent() != nil else { return }
        deactivate(reason: .battery)
    }

    /// The battery level while battery protection would end any session at
    /// once (on battery, at or below the limit); nil when a session can run.
    func batteryProtectionPercent() -> Int? {
        let limit = Defaults.sanitizedBatteryLimit(UserDefaults.standard.integer(forKey: DefaultsKey.batteryLimit))
        guard limit > 0,
              let battery = SystemInfo.batterySnapshot(),
              battery.isOnBattery,
              battery.percent <= limit else { return nil }
        return battery.percent
    }

    // MARK: - Optional pointer activity

    private func syncMouseJiggleTimer() {
        guard isActive,
              !sessionPausedForScreenLock,
              UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeMouseJiggleEnabled)
        else {
            stopMouseJiggleTimer()
            return
        }

        let minutes = Defaults.sanitizedKeepAwakeMouseJiggleInterval(
            UserDefaults.standard.integer(forKey: DefaultsKey.keepAwakeMouseJiggleInterval)
        )
        let interval = TimeInterval(minutes * 60)
        if mouseJiggleTimer?.timeInterval == interval { return }

        stopMouseJiggleTimer()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.jiggleMousePointer()
        }
        timer.tolerance = min(10, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        mouseJiggleTimer = timer
    }

    private func stopMouseJiggleTimer() {
        mouseJiggleTimer?.invalidate()
        mouseJiggleTimer = nil
        pendingMouseReturn?.cancel()
        pendingMouseReturn = nil
    }

    private func jiggleMousePointer() {
        guard isActive,
              UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeMouseJiggleEnabled),
              let original = Self.currentMouseLocation(),
              let target = Self.mouseJiggleTarget(from: original)
        else {
            syncMouseJiggleTimer()
            return
        }

        guard Self.postMouseMove(to: target) else { return }

        pendingMouseReturn?.cancel()
        let returnMove = DispatchWorkItem { [weak self] in
            self?.pendingMouseReturn = nil
            guard let current = Self.currentMouseLocation() else { return }
            guard abs(current.x - target.x) <= 2,
                  abs(current.y - target.y) <= 2 else { return }
            _ = Self.postMouseMove(to: original)
        }
        pendingMouseReturn = returnMove
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: returnMove)
    }

    private static func currentMouseLocation() -> CGPoint? {
        CGEvent(source: nil)?.location
    }

    private static func mouseJiggleTarget(from original: CGPoint) -> CGPoint? {
        guard let bounds = displayBounds(containing: original) else { return nil }
        let safeFrame = bounds.insetBy(dx: 2, dy: 2)
        let x = min(max(original.x, safeFrame.minX), safeFrame.maxX)
        let y = min(max(original.y, safeFrame.minY), safeFrame.maxY)

        if x + 1 <= safeFrame.maxX {
            return CGPoint(x: x + 1, y: y)
        }
        if x - 1 >= safeFrame.minX {
            return CGPoint(x: x - 1, y: y)
        }
        if y + 1 <= safeFrame.maxY {
            return CGPoint(x: x, y: y + 1)
        }
        if y - 1 >= safeFrame.minY {
            return CGPoint(x: x, y: y - 1)
        }
        return nil
    }

    private static func displayBounds(containing point: CGPoint) -> CGRect? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return nil
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else {
            return nil
        }

        for display in displays.prefix(Int(count)) {
            let bounds = CGDisplayBounds(display)
            if point.x >= bounds.minX, point.x <= bounds.maxX,
               point.y >= bounds.minY, point.y <= bounds.maxY {
                return bounds
            }
        }
        return nil
    }

    private static func postMouseMove(to point: CGPoint) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(mouseEventSource: source,
                                  mouseType: .mouseMoved,
                                  mouseCursorPosition: point,
                                  mouseButton: .left) else { return false }
        event.post(tap: .cghidEventTap)
        return true
    }
}
