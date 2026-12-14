// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Central guard for every modifying (`.defaultTap`) `CGEventTap` in this process.
///
/// On macOS, revoking Accessibility (via System Settings or `tccutil reset`) while
/// an active `.defaultTap` remains enabled does not disable the tap: WindowServer
/// keeps delivering clicks, drags, scrolls and keystrokes to the tap, then drops
/// every event the callback returns because `kTCCServicePostEvent` is denied —
/// freezing input system-wide while mouse movement continues.
///
/// Worse, both `AXIsProcessTrusted()` (which only invalidates on the
/// `com.apple.accessibility.api` distributed notification, which `tccutil` does
/// not post) and `CGPreflightPostEventAccess()` (cached in-process via
/// `std::call_once` after the first `.defaultTap` creation attempt) can continue
/// returning stale `true` indefinitely after revocation.
///
/// This guard enforces three invariants for all `.defaultTap`s:
/// 1. Every active tap is created and re-enabled through this guard, which tracks
///    its `CFMachPort` and refuses creation or re-enable whenever a permission
///    reset is in progress or live access has been revoked.
/// 2. Live PostEvent access is verified off-thread (using `CGPreflightPostEventAccess`
///    before any `.defaultTap` creation attempt, and a zero-mask `.defaultTap`
///    probe directly against WindowServer afterwards) on accessibility notifications,
///    wake/unlock, permission refreshes, and coalesced active-tap input activity.
/// 3. Before any in-app `tccutil reset`, callers latch a reset token, disable all
///    registered active ports immediately, and wait for owning threads to
///    invalidate them before invoking `tccutil`.
final class ActiveEventTapGuard {
    static let shared: ActiveEventTapGuard = {
        let guardInstance = ActiveEventTapGuard()
        guardInstance.installSystemObservers()
        return guardInstance
    }()

    /// Opaque token returned by `beginPermissionReset()` and passed to
    /// `endPermissionReset(_:)`. Double-ending a token is a safe no-op.
    struct ResetToken: Hashable {
        fileprivate let id: UUID
    }

    enum ProbeOutcome: Equatable {
        case granted
        case revoked
        case deferred
    }

    typealias PortFactory = (
        _ location: CGEventTapLocation,
        _ place: CGEventTapPlacement,
        _ options: CGEventTapOptions,
        _ mask: CGEventMask,
        _ callback: CGEventTapCallBack,
        _ userInfo: UnsafeMutableRawPointer?
    ) -> CFMachPort?

    /// Invoked on the main queue when live probing transitions into a revoked state
    /// so feature owners can tear down their tap lifecycles cleanly.
    var onAccessRevoked: (() -> Void)? {
        get { lock.withLock { accessRevokedHandler } }
        set { lock.withLock { accessRevokedHandler = newValue } }
    }

    /// Invoked on the main queue whenever live probing establishes a concrete
    /// granted/revoked answer, keeping `Permissions.shared.accessibility` truthful
    /// even when `AXIsProcessTrusted()` is stale after `tccutil reset`.
    var onLiveAccessibilityChanged: ((Bool) -> Void)? {
        get { lock.withLock { liveAccessibilityHandler } }
        set { lock.withLock { liveAccessibilityHandler = newValue } }
    }

    private let lock = NSLock()
    private let probeQueue: DispatchQueue
    private let mainDelivery: (@escaping () -> Void) -> Void
    private let makePort: PortFactory
    private let setPortEnabled: (CFMachPort, Bool) -> Void
    private let invalidatePort: (CFMachPort) -> Void
    private let isPortValid: (CFMachPort) -> Bool
    private let axIsProcessTrusted: () -> Bool
    private let preflightPostEventAccess: () -> Bool
    private let probeWindowServerTap: () -> Bool
    private let sessionAllowsProbe: () -> Bool
    private let settleOwners: () -> Void
    private let clock: () -> TimeInterval
    private let sleepSlice: (TimeInterval) -> Void
    private let verificationInterval: TimeInterval
    private let trailingVerificationDelay: TimeInterval

    private var activeResetTokens: Set<UUID> = []
    private var revokedBySystem = false
    private var hasAttemptedActiveTap = false
    private var activePorts: [ObjectIdentifier: CFMachPort] = [:]
    private var verificationInFlight = false
    private var needsRecheck = false
    private var lastVerifiedAt: TimeInterval = -.infinity
    private var trailingWork: DispatchWorkItem?
    private var liveAccessWaiters: [(Bool) -> Void] = []
    private var accessRevokedHandler: (() -> Void)?
    private var liveAccessibilityHandler: ((Bool) -> Void)?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    init(
        probeQueue: DispatchQueue = DispatchQueue(
            label: "com.vorssaint.active-event-tap-guard",
            qos: .userInteractive
        ),
        mainDelivery: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) },
        makePort: @escaping PortFactory = {
            CGEvent.tapCreate(tap: $0, place: $1, options: $2,
                              eventsOfInterest: $3, callback: $4, userInfo: $5)
        },
        setPortEnabled: @escaping (CFMachPort, Bool) -> Void = { CGEvent.tapEnable(tap: $0, enable: $1) },
        invalidatePort: @escaping (CFMachPort) -> Void = { CFMachPortInvalidate($0) },
        isPortValid: @escaping (CFMachPort) -> Bool = { CFMachPortIsValid($0) },
        axIsProcessTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        preflightPostEventAccess: @escaping () -> Bool = { CGPreflightPostEventAccess() },
        probeWindowServerTap: @escaping () -> Bool = ActiveEventTapGuard.liveWindowServerProbe,
        sessionAllowsProbe: @escaping () -> Bool = ActiveEventTapGuard.liveSessionAllowsProbe,
        settleOwners: @escaping () -> Void = {
            MainHandledTap.settleIfStarted()
            PointerTapRunLoop.settleIfStarted()
        },
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        sleepSlice: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
        verificationInterval: TimeInterval = 1.0,
        trailingVerificationDelay: TimeInterval = 0.35
    ) {
        self.probeQueue = probeQueue
        self.mainDelivery = mainDelivery
        self.makePort = makePort
        self.setPortEnabled = setPortEnabled
        self.invalidatePort = invalidatePort
        self.isPortValid = isPortValid
        self.axIsProcessTrusted = axIsProcessTrusted
        self.preflightPostEventAccess = preflightPostEventAccess
        self.probeWindowServerTap = probeWindowServerTap
        self.sessionAllowsProbe = sessionAllowsProbe
        self.settleOwners = settleOwners
        self.clock = clock
        self.sleepSlice = sleepSlice
        self.verificationInterval = verificationInterval
        self.trailingVerificationDelay = trailingVerificationDelay
    }

    deinit {
        for entry in observers {
            entry.center.removeObserver(entry.token)
        }
    }

    /// True only while no permission reset is in progress and live probing has
    /// not observed Accessibility/PostEvent revocation. Safe on any thread.
    var allowsActiveTaps: Bool {
        lock.withLock { activeResetTokens.isEmpty && !revokedBySystem }
    }

    /// True if live access is currently known to be revoked by the system.
    var isRevoked: Bool {
        lock.withLock { revokedBySystem }
    }

    /// Number of currently tracked active tap ports (for diagnostics and tests).
    var trackedActivePortCount: Int {
        lock.withLock { activePorts.count }
    }

    // MARK: - Tap lifecycle gates

    /// Creates a `CGEventTap` with active-tap tracking and reset/revocation gating.
    /// `.listenOnly` taps pass straight through untouched.
    func createTap(
        tap location: CGEventTapLocation,
        place: CGEventTapPlacement,
        options: CGEventTapOptions,
        eventsOfInterest mask: CGEventMask,
        callback: CGEventTapCallBack,
        userInfo: UnsafeMutableRawPointer?
    ) -> CFMachPort? {
        guard options == .defaultTap else {
            return makePort(location, place, options, mask, callback, userInfo)
        }
        guard allowsActiveTaps else { return nil }

        let port = makePort(location, place, options, mask, callback, userInfo)

        let outcome: (port: CFMachPort?, racedRejection: CFMachPort?, shouldProbeFailure: Bool) = lock.withLock {
            hasAttemptedActiveTap = true
            guard let port else {
                return (nil, nil, activeResetTokens.isEmpty && !revokedBySystem)
            }
            guard activeResetTokens.isEmpty && !revokedBySystem else {
                return (nil, port, false)
            }
            activePorts[ObjectIdentifier(port)] = port
            return (port, nil, false)
        }

        if let rejected = outcome.racedRejection {
            setPortEnabled(rejected, false)
            invalidatePort(rejected)
            return nil
        }
        if outcome.shouldProbeFailure {
            verifyLiveAccess(force: true)
        }
        return outcome.port
    }

    /// Removes a retired or invalidated active tap port from tracking.
    func unregisterActiveTap(_ port: CFMachPort?) {
        guard let port else { return }
        let key = ObjectIdentifier(port)
        lock.withLock {
            _ = activePorts.removeValue(forKey: key)
        }
    }

    /// Enables or disables an active tap port. Refuses `enable: true` whenever
    /// `allowsActiveTaps` is false and disables the port instead, defeating
    /// stale `AXIsProcessTrusted()` re-arm loops.
    func setEnabled(tap port: CFMachPort, enable: Bool) {
        if enable && !allowsActiveTaps {
            setPortEnabled(port, false)
            return
        }
        setPortEnabled(port, enable)
        // Re-check after enabling in case a reset or revocation landed mid-call.
        if enable && !allowsActiveTaps {
            setPortEnabled(port, false)
        }
    }

    /// Fast hot-path check called on non-notice events inside `.defaultTap`
    /// callbacks. Returns `false` when active taps are disallowed so the caller
    /// can fail open immediately. When tracked active ports are live, schedules
    /// coalesced background verification (with one trailing recheck for bursts)
    /// at zero idle cost when no events arrive.
    @discardableResult
    func noteActiveTapActivity() -> Bool {
        let now = clock()
        let plan: (
            allowed: Bool,
            shouldStartNow: Bool,
            cancelWork: DispatchWorkItem?,
            scheduleTrailing: DispatchWorkItem?
        ) = lock.withLock {
            guard activeResetTokens.isEmpty && !revokedBySystem else {
                return (false, false, nil, nil)
            }
            guard !activePorts.isEmpty else { return (true, false, nil, nil) }
            if !verificationInFlight && (now - lastVerifiedAt) >= verificationInterval {
                verificationInFlight = true
                let previousTrailing = trailingWork
                trailingWork = nil
                return (true, true, previousTrailing, nil)
            }
            if trailingWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    let shouldRun = self.lock.withLock { () -> Bool in
                        self.trailingWork = nil
                        return !self.activePorts.isEmpty && self.activeResetTokens.isEmpty && !self.revokedBySystem
                    }
                    if shouldRun {
                        self.verifyLiveAccess(force: true)
                    }
                }
                trailingWork = work
                return (true, false, nil, work)
            }
            return (true, false, nil, nil)
        }
        plan.cancelWork?.cancel()
        if let trailing = plan.scheduleTrailing {
            probeQueue.asyncAfter(deadline: .now() + trailingVerificationDelay, execute: trailing)
        }
        guard plan.allowed else { return false }
        if plan.shouldStartNow {
            probeQueue.async { [weak self] in self?.runVerificationLoop() }
        }
        return true
    }

    // MARK: - Reset latch & settling

    /// Latches active-tap creation/re-enable OFF until `endPermissionReset(_:)`
    /// is called for the returned token. Call on the main thread before tearing
    /// down tap owners for an in-app TCC reset.
    func beginPermissionReset() -> ResetToken {
        let token = ResetToken(id: UUID())
        let pendingTrailing = lock.withLock { () -> DispatchWorkItem? in
            activeResetTokens.insert(token.id)
            let work = trailingWork
            trailingWork = nil
            return work
        }
        pendingTrailing?.cancel()
        return token
    }

    /// Releases a reset token acquired from `beginPermissionReset()`.
    func endPermissionReset(_ token: ResetToken) {
        lock.withLock {
            _ = activeResetTokens.remove(token.id)
        }
    }

    /// Immediately disables every registered active tap port from any thread.
    /// `CGEvent.tapEnable(..., enable: false)` does no TCC check in WindowServer
    /// and unblocks input immediately even after revocation.
    func emergencyDisableAllActiveTaps() {
        let ports = snapshotActivePorts()
        for port in ports {
            setPortEnabled(port, false)
        }
    }

    /// Disables all registered active taps, flushes shared tap-owning run loops,
    /// and waits up to `timeout` for worker threads to invalidate their ports.
    /// Any port still valid when the timeout expires is disabled and invalidated
    /// directly so no live `.defaultTap` can survive into `tccutil reset`.
    func waitForActiveTapsToSettle(timeout: TimeInterval = 1.0) {
        emergencyDisableAllActiveTaps()
        settleOwners()

        let deadline = clock() + max(0, timeout)
        while true {
            let tracked = snapshotActivePorts()
            var remaining: [CFMachPort] = []
            var invalidKeys: [ObjectIdentifier] = []
            for port in tracked {
                if isPortValid(port) {
                    remaining.append(port)
                } else {
                    invalidKeys.append(ObjectIdentifier(port))
                }
            }
            if !invalidKeys.isEmpty {
                lock.withLock {
                    for key in invalidKeys { activePorts.removeValue(forKey: key) }
                }
            }
            if remaining.isEmpty {
                return
            }
            if clock() >= deadline {
                for port in remaining {
                    setPortEnabled(port, false)
                    invalidatePort(port)
                }
                lock.withLock {
                    for port in remaining {
                        activePorts.removeValue(forKey: ObjectIdentifier(port))
                    }
                }
                return
            }
            sleepSlice(0.01)
        }
    }

    // MARK: - Live Accessibility/PostEvent probing

    /// Schedules a live verification off-thread. When `force` is false, skips
    /// probing if a fresh verification completed within `verificationInterval`.
    func verifyLiveAccess(force: Bool = true, completion: ((Bool) -> Void)? = nil) {
        let now = clock()
        enum Action {
            case startNow(cancelWork: DispatchWorkItem?)
            case replyCached(Bool)
            case coalesced
        }
        let action: Action = lock.withLock {
            if !force && !verificationInFlight && (now - lastVerifiedAt) < verificationInterval {
                return .replyCached(!revokedBySystem)
            }
            if let completion {
                liveAccessWaiters.append(completion)
            }
            if verificationInFlight {
                needsRecheck = true
                return .coalesced
            }
            verificationInFlight = true
            let previousTrailing = trailingWork
            trailingWork = nil
            return .startNow(cancelWork: previousTrailing)
        }
        switch action {
        case .startNow(let cancelWork):
            cancelWork?.cancel()
            probeQueue.async { [weak self] in self?.runVerificationLoop() }
        case .replyCached(let granted):
            if let completion {
                mainDelivery { completion(granted) }
            }
        case .coalesced:
            break
        }
    }

    /// Synchronous live verification for background reset queues (never call on
    /// the main thread). Updates `revokedBySystem` before returning so callers
    /// can release a reset token without flickering `allowsActiveTaps` back on.
    /// When `tccutil reset` itself succeeded, treats access as revoked immediately
    /// rather than trusting a momentary stale cache before `tccd` settles.
    @discardableResult
    func verifyLiveAccessAfterReset(resetSucceeded: Bool) -> Bool {
        probeQueue.sync {
            if resetSucceeded {
                applyProbeResult(.revoked, waiters: [])
                return false
            }
            let outcome = probeLiveAccessibility()
            let effectiveGranted: Bool
            switch outcome {
            case .granted:
                effectiveGranted = true
            case .revoked:
                effectiveGranted = false
            case .deferred:
                effectiveGranted = lock.withLock { !revokedBySystem }
            }
            applyProbeResult(effectiveGranted ? .granted : .revoked, waiters: [])
            return effectiveGranted
        }
    }

    /// Evaluates current live Accessibility/PostEvent access without caching
    /// past TCC revocation. Runs only on `probeQueue`.
    func probeLiveAccessibility() -> ProbeOutcome {
        guard axIsProcessTrusted() else { return .revoked }
        let attempted = lock.withLock { hasAttemptedActiveTap }
        if !attempted {
            return preflightPostEventAccess() ? .granted : .revoked
        }
        guard sessionAllowsProbe() else { return .deferred }
        return probeWindowServerTap() ? .granted : .revoked
    }

    private func runVerificationLoop() {
        while true {
            let passWaiters = lock.withLock { () -> [(Bool) -> Void] in
                defer { liveAccessWaiters.removeAll() }
                return liveAccessWaiters
            }
            let outcome = probeLiveAccessibility()
            applyProbeResult(outcome, waiters: passWaiters)

            let repeatPass = lock.withLock { () -> Bool in
                if needsRecheck {
                    needsRecheck = false
                    return true
                }
                verificationInFlight = false
                return false
            }
            if !repeatPass { return }
        }
    }

    private func applyProbeResult(_ outcome: ProbeOutcome, waiters: [(Bool) -> Void]) {
        let now = clock()
        let transition: (
            portsToDisable: [CFMachPort],
            notifyRevoked: (() -> Void)?,
            notifyChanged: ((Bool) -> Void)?,
            grantedValue: Bool?
        ) = lock.withLock {
            switch outcome {
            case .granted:
                lastVerifiedAt = now
                revokedBySystem = false
                return ([], nil, liveAccessibilityHandler, true)
            case .revoked:
                lastVerifiedAt = now
                let newlyRevoked = !revokedBySystem
                revokedBySystem = true
                let ports = Array(activePorts.values)
                let needsTeardown = !ports.isEmpty || (newlyRevoked && hasAttemptedActiveTap)
                let revokedCallback = needsTeardown ? accessRevokedHandler : nil
                return (ports, revokedCallback, liveAccessibilityHandler, false)
            case .deferred:
                let currentGranted = !revokedBySystem
                return ([], nil, nil, currentGranted)
            }
        }

        // Disable every active tap on this high-priority background thread
        // immediately, before hopping to main for feature teardown.
        for port in transition.portsToDisable {
            setPortEnabled(port, false)
        }

        let hasMainWork = transition.notifyRevoked != nil
            || (transition.notifyChanged != nil && outcome != .deferred)
            || !waiters.isEmpty
        guard hasMainWork else { return }

        mainDelivery {
            if let notifyRevoked = transition.notifyRevoked {
                notifyRevoked()
            }
            if outcome != .deferred, let granted = transition.grantedValue {
                transition.notifyChanged?(granted)
            }
            if let granted = transition.grantedValue {
                for waiter in waiters {
                    waiter(granted)
                }
            }
        }
    }

    private func snapshotActivePorts() -> [CFMachPort] {
        lock.withLock { Array(activePorts.values) }
    }

    private func installSystemObservers() {
        let distributed = DistributedNotificationCenter.default()
        let axToken = distributed.addObserver(
            forName: Notification.Name("com.apple.accessibility.api"),
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.verifyLiveAccess(force: true)
        }
        let unlockToken = distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.verifyIfTrackingOrRevoked()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let wakeToken = workspace.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.verifyIfTrackingOrRevoked()
        }
        lock.withLock {
            observers = [
                (distributed, axToken),
                (distributed, unlockToken),
                (workspace, wakeToken),
            ]
        }
    }

    private func verifyIfTrackingOrRevoked() {
        let shouldVerify = lock.withLock { !activePorts.isEmpty || revokedBySystem }
        if shouldVerify {
            verifyLiveAccess(force: true)
        }
    }

    // MARK: - Live system probes

    private static func liveSessionAllowsProbe() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        guard SessionActivitySupport.isOnConsole(session) else { return false }
        if let locked = session?["CGSSessionScreenIsLocked"] as? Bool, locked { return false }
        if let locked = session?["CGSSessionScreenIsLocked"] as? NSNumber, locked.boolValue { return false }
        return true
    }

    /// Probes WindowServer's live `_XPlaceTap` PostEvent authorization check
    /// using a zero-mask `.defaultTap` that intercepts zero events and is
    /// immediately disabled and invalidated. Must only be called once
    /// `hasAttemptedActiveTap` is true (so `SLSTCCService::requestAccess` has
    /// already completed and will never prompt).
    private static func liveWindowServerProbe() -> Bool {
        guard let probe = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .defaultTap,
            eventsOfInterest: 0,
            callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
            userInfo: nil
        ) else {
            return false
        }
        CGEvent.tapEnable(tap: probe, enable: false)
        CFMachPortInvalidate(probe)
        return true
    }
}
