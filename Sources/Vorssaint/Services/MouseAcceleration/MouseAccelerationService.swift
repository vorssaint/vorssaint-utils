// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import HIDEventSystem

/// Applies macOS's per-device linear pointer mode to ordinary mouse devices.
/// Trackpads are deliberately excluded.
final class MouseAccelerationService {
    static let shared = MouseAccelerationService()

    private let defaults = UserDefaults.standard
    private var client: IOHIDEventSystemClient?
    private var deviceObservation: MouseServiceObservation?
    private var reapplySchedule = MouseAccelerationReapplySchedule()
    private var reapplyWork: DispatchWorkItem?
    private var recoveryGuard: MouseAccelerationGuard.Handle?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var sessionIsActive = false
    private var systemIsAwake = true

    private init() {}

    static func recoverPendingAtLaunch() {
        guard MouseAccelerationRecovery.hasPendingEntries() else { return }
        _ = shared.pauseAndRestore()
    }

    func syncWithPreferences() {
        guard featureWanted else {
            stop()
            return
        }
        installLifecycleObservers()
        startIfAllowed()
    }

    /// Restores every value owned by this feature before its process goes away.
    @discardableResult
    func stop() -> Bool {
        removeLifecycleObservers()
        return pauseAndRestore()
    }

    private var featureWanted: Bool {
        AppFeature.mouseAcceleration.isAvailable
            && defaults.bool(forKey: DefaultsKey.mouseAccelerationDisabled)
    }

    private func startIfAllowed() {
        guard featureWanted, sessionIsActive, systemIsAwake else {
            pauseAndRestore()
            return
        }
        start()
    }

    private func start() {
        if client != nil {
            applyLinearMode()
            return
        }
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        _ = MouseAccelerationRecovery.restorePending(using: client)
        self.client = client
        startDeviceObservation()
        applyLinearMode()
        scheduleDeviceReapplication()
    }

    @discardableResult
    private func pauseAndRestore() -> Bool {
        stopDeviceObservation()
        if let client {
            _ = MouseAccelerationRecovery.restorePending(using: client)
        } else if MouseAccelerationRecovery.hasPendingEntries() {
            _ = MouseAccelerationRecovery.restorePending()
        }
        client = nil
        if let recoveryGuard {
            _ = recoveryGuard.stop()
            self.recoveryGuard = nil
        }
        let hasPendingRecovery = MouseAccelerationRecovery.hasPendingEntries()
        if hasPendingRecovery {
            recoveryGuard = MouseAccelerationGuard.start()
        }
        return !hasPendingRecovery
    }

    private func applyLinearMode() {
        guard let client,
              let services = MouseAccelerationRecovery.services(using: client),
              var journal = MouseAccelerationRecovery.journalForMutation() else {
            return
        }

        for service in services where MouseAccelerationRecovery.isMouse(service) {
            guard let id = MouseAccelerationRecovery.registryID(of: service),
                  let identity = MouseAccelerationRecovery.identity(of: service) else { continue }

            let entry: MouseAccelerationRecoveryEntry
            if let existing = journal.entry(registryID: id, identity: identity) {
                entry = existing
            } else {
                let unresolvedIdentity = identity.canMatchAcrossRegistryIDs
                    && journal.entries.contains { $0.identity.matches(identity) }
                guard !journal.entries.contains(where: { $0.registryID == id }),
                      !unresolvedIdentity,
                      ensureRecoveryGuard(),
                      let captured = MouseAccelerationRecovery.captureEntry(
                          for: service,
                          registryID: id,
                          identity: identity
                      ),
                      MouseAccelerationRecovery.record(captured, in: &journal) else {
                    continue
                }
                entry = captured
            }

            guard ensureRecoveryGuard() else {
                pauseAndRestore()
                return
            }
            guard MouseAccelerationRecovery.applyTarget(for: entry, to: service) else {
                if MouseAccelerationRecovery.restore(entry, on: service) {
                    _ = MouseAccelerationRecovery.remove(registryID: id, from: &journal)
                }
                continue
            }
        }

        if journal.entries.isEmpty, let recoveryGuard {
            _ = recoveryGuard.stop()
            self.recoveryGuard = nil
        }
    }

    private func ensureRecoveryGuard() -> Bool {
        if recoveryGuard != nil { return true }
        recoveryGuard = MouseAccelerationGuard.start()
        return recoveryGuard != nil
    }

    // MARK: - Device lifecycle

    private func scheduleDeviceReapplication() {
        guard client != nil, featureWanted, sessionIsActive, systemIsAwake else { return }
        reapplyWork?.cancel()
        scheduleDeviceReapplication(for: reapplySchedule.restart())
    }

    private func scheduleDeviceReapplication(for token: UUID) {
        guard let delay = reapplySchedule.nextDelay(for: token) else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.reapplySchedule.isCurrent(token) else { return }
            self.reapplyWork = nil
            guard self.client != nil, self.featureWanted,
                  self.sessionIsActive, self.systemIsAwake else { return }
            // The service can appear before its settings settle. Query it afresh.
            let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
            self.client = client
            _ = MouseAccelerationRecovery.restorePending(using: client,
                                                          preservingConnectedEntries: true)
            self.applyLinearMode()
            self.scheduleDeviceReapplication(for: token)
        }
        reapplyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func startDeviceObservation() {
        guard deviceObservation == nil else { return }
        deviceObservation = MouseServiceObservation { [weak self] in
            self?.scheduleDeviceReapplication()
        }
    }

    private func stopDeviceObservation() {
        deviceObservation = nil
        reapplyWork?.cancel()
        reapplyWork = nil
        reapplySchedule.cancel()
    }

    // MARK: - Session and sleep lifecycle

    private func installLifecycleObservers() {
        guard lifecycleObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        lifecycleObservers = [
            center.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.sessionIsActive = false
                self?.pauseAndRestore()
            },
            center.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.sessionIsActive = true
                self?.startIfAllowed()
            },
            center.addObserver(forName: NSWorkspace.willSleepNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.systemIsAwake = false
                self?.pauseAndRestore()
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.systemIsAwake = true
                self?.startIfAllowed()
            },
        ]
        sessionIsActive = Self.currentSessionIsActive()
    }

    private func removeLifecycleObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in lifecycleObservers { center.removeObserver(observer) }
        lifecycleObservers = []
    }

    private static func currentSessionIsActive() -> Bool {
        SessionActivitySupport.isOnConsole(
            CGSessionCopyCurrentDictionary() as? [String: Any])
    }
}
