// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import IOKit
import IOKit.pwr_mgt

/// Serialized on the battery-control queue. The ownership lock also excludes
/// another installation of this helper, such as Developer beside Release.
final class BatteryController {
    private static let path = "/private/var/db/vorssaint-battery-control.json"

    private struct Change: Codable {
        let original: Int
        var expected: Int
        let prior: Int?
        var hold: BatteryChargeHold?
    }

    private let queue: DispatchQueue
    private let hardware = BatteryHardware()
    private var lock: Int32 = -1
    private var changes: [BatterySetting: Change] = [:]
    private var owner: UUID?
    private var limit: Int?
    private var usesPowerUI = false
    private var appliedNativeLimit: Int?
    private var extendedLimit = false
    private var chargeKeys: [BatterySetting] = []
    private var holding = false
    private var topUpActive = false
    private var thresholds = BatteryHeatThresholds.standard
    private var heatEnabled = false
    private var heatState: BatteryHeatState = .idle
    private var adapterKey: BatterySetting?
    private var dischargeDeadline: TimeInterval?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var failed = false
    private var sleeping = false
    private var timer: DispatchSourceTimer?
    private var powerPort: IONotificationPortRef?
    private var powerNotifier: io_object_t = 0
    private var rootPort: io_connect_t = 0

    var isBusy: Bool { owner != nil || lock >= 0 }
    var didBecomeIdle: (() -> Void)?

    init(queue: DispatchQueue) { self.queue = queue }

    func recoverIfNeeded() {
        guard FileManager.default.fileExists(atPath: Self.path), acquire() else { return }
        release()
    }

    func request(_ data: Data, from session: UUID, withdrawing: Bool) -> BatteryControlSnapshot {
        guard data.count <= 1024,
              let request = try? JSONDecoder().decode(BatteryControlRequest.self, from: data) else {
            return snapshot(rejected: true)
        }
        let canWrite = !withdrawing && !sleeping && (owner == nil || owner == session)
        switch request {
        case .status:
            return snapshot(rejected: owner != nil && owner != session)
        case .setLimit(let target):
            guard canWrite, dischargeDeadline == nil, !topUpActive else { return snapshot(rejected: true) }
            var needsHold = false
            if let target {
                let capabilities = detectChargeControl()
                guard capabilities.limits.contains(target), configure(session, capabilities) else {
                    return snapshot(rejected: true)
                }
                needsHold = capabilities.native && target < 80 && capabilities.extended
            }
            extendedLimit = needsHold
            limit = target
        case .setHeatProtection(let enabled):
            guard canWrite else { return snapshot(rejected: true) }
            if enabled {
                let capabilities = detectChargeControl()
                guard supportsHeat(capabilities), configure(session, capabilities) else {
                    return snapshot(rejected: true)
                }
            }
            heatEnabled = enabled
            if !enabled { heatState = .idle }
        case .configureHeat(let thresholds):
            guard canWrite, thresholds.isValid else { return snapshot(rejected: true) }
            let capabilities = detectChargeControl()
            guard supportsHeat(capabilities), configure(session, capabilities) else { return snapshot(rejected: true) }
            self.thresholds = thresholds
            heatEnabled = true
        case .setTopUp(let enabled):
            guard canWrite else { return snapshot(rejected: true) }
            if enabled {
                let capabilities = detectChargeControl()
                guard canStartTopUp(capabilities, reading: hardware.sample()),
                      configure(session, capabilities) else { return snapshot(rejected: true) }
            }
            topUpActive = enabled
        case .startDischarge(let target):
            guard canWrite, owner == session, dischargeDeadline == nil, !topUpActive,
                  dischargeTarget(hardware.sample()) == target else { return snapshot(rejected: true) }
            dischargeDeadline = now + BatteryControlPolicy.dischargeTimeout
        case .stopDischarge:
            guard canWrite else { return snapshot(rejected: true) }
            dischargeDeadline = nil
        }
        if limit != nil || heatEnabled || topUpActive {
            reconcile()
        } else {
            release()
        }
        return snapshot()
    }

    func disconnected(_ session: UUID) {
        if owner == session { release() }
    }

    @discardableResult
    func shutdown() -> Bool {
        release()
        return lock < 0
    }

    private struct Capabilities {
        var limits: [Int] = []
        var native = false
        var extended = false
        var keys: [BatterySetting] = []
        var adapter: BatterySetting?
    }

    private func detectChargeControl() -> Capabilities {
        guard let reading = hardware.sample() else { return Capabilities() }
        let adapter = reading.physicalPower != nil ? hardware.adapterKey : nil
        let native = hardware.nativeLimits
        if !native.isEmpty {
            let limits = BatteryControlPolicy.supportedLimits(native: native, supportsHold: hardware.supportsChargeHold)
            return Capabilities(limits: limits, native: true, extended: limits != native, adapter: adapter)
        }
        let keys = hardware.chargeKeys
        return Capabilities(limits: keys.isEmpty ? [] : Array(50...100), keys: keys, adapter: adapter)
    }

    private func supportsHeat(_ capabilities: Capabilities) -> Bool {
        (!capabilities.keys.isEmpty || capabilities.adapter != nil) && hardware.temperature() != nil
    }

    private func configure(_ session: UUID, _ capabilities: Capabilities) -> Bool {
        if owner == session {
            guard usesPowerUI == capabilities.native, chargeKeys == capabilities.keys else { return false }
            if adapterKey == nil { adapterKey = capabilities.adapter }
            return true
        }
        guard begin(session) else { return false }
        usesPowerUI = capabilities.native
        chargeKeys = capabilities.keys
        adapterKey = capabilities.adapter
        return true
    }

    private func snapshot(rejected: Bool = false) -> BatteryControlSnapshot {
        let capabilities = detectChargeControl()
        let reading = hardware.sample()
        return BatteryControlSnapshot(supportedLimits: capabilities.limits, limit: limit,
                                      failed: rejected || failed, supportsHeatProtection: supportsHeat(capabilities),
                                      heatUsesBattery: capabilities.keys.isEmpty, heatEnabled: heatEnabled,
                                      heatState: heatState, supportsDischarge: capabilities.adapter != nil,
                                      dischargeActive: dischargeDeadline != nil,
                                      dischargeTarget: dischargeTarget(reading), topUpActive: topUpActive,
                                      canTopUp: canStartTopUp(capabilities, reading: reading),
                                      thresholds: thresholds, percent: reading?.percent,
                                      temperature: hardware.temperature())
    }

    private func canStartTopUp(_ capabilities: Capabilities, reading: BatteryHardware.Reading?) -> Bool {
        guard !topUpActive, capabilities.limits.contains(100), limit != 100,
              capabilities.native || limit != nil, heatState != .holding else { return false }
        return BatteryControlPolicy.topUpAllowed(percent: reading?.percent,
                                                 connected: reading?.pluggedIn == true && reading?.physicalPower != false,
                                                 discharging: dischargeDeadline != nil)
    }

    private func dischargeTarget(_ reading: BatteryHardware.Reading?) -> Int? {
        guard dischargeDeadline == nil, !topUpActive, !sleeping, let adapterKey, let limit,
              reading?.pluggedIn == true, hardware.read(adapterKey) == 0,
              BatteryControlPolicy.canDischarge(to: limit, percent: reading?.percent,
                                                physicallyPluggedIn: reading?.physicalPower == true,
                                                heatState: heatState, remaining: BatteryControlPolicy.dischargeTimeout)
        else { return nil }
        return limit
    }

    private func begin(_ session: UUID) -> Bool {
        if owner == session { return true }
        guard lock < 0, acquire() else { return false }
        guard restore(Set(changes.keys)), observeSleep() else {
            release()
            return false
        }
        owner = session
        failed = false
        startTimer()
        return true
    }

    private func reconcile() {
        guard owner != nil, !sleeping else { return }
        let reading = hardware.sample()
        if topUpActive {
            let connected = reading?.physicalPower ?? (reading?.pluggedIn == true)
            if !BatteryControlPolicy.topUpAllowed(percent: reading?.percent, connected: connected,
                                                 discharging: dischargeDeadline != nil) {
                topUpActive = false
                if limit == nil && !heatEnabled {
                    release()
                    return
                }
            }
        }
        if heatEnabled, let reading {
            let connected = chargeKeys.isEmpty
                ? reading.physicalPower == true && (reading.pluggedIn || heatState != .idle)
                : reading.pluggedIn
            heatState = BatteryControlPolicy.heatProtection(previous: heatState, temperature: hardware.temperature(),
                                                            percent: reading.percent, connected: connected,
                                                            thresholds: thresholds)
        } else {
            heatState = .idle
        }
        if let limit, let reading, !usesPowerUI, !topUpActive {
            holding = BatteryControlPolicy.holdCharge(at: reading.percent, limit: limit, wasHolding: holding)
        } else {
            holding = false
        }
        if let deadline = dischargeDeadline, let limit,
           !BatteryControlPolicy.canDischarge(to: limit, percent: reading?.percent,
                                              physicallyPluggedIn: reading?.physicalPower == true,
                                              heatState: heatState, remaining: deadline - now) {
            dischargeDeadline = nil
        }
        let wantsAdapterOff = dischargeDeadline != nil || (heatState == .holding && chargeKeys.isEmpty)
        let inhibitCharge = holding || heatState == .holding
        let adapterOK: Bool
        if let adapterKey, wantsAdapterOff {
            adapterOK = apply(adapterKey, adapterKey.inhibitValue)
        } else {
            adapterOK = restore(Set(BatterySetting.adapterKeys))
        }
        let chargeOK = inhibitCharge
            ? chargeKeys.allSatisfy { apply($0, $0.inhibitValue) }
            : restore(Set(chargeKeys))
        let limitOK = reconcileNativeLimit()
        if !adapterOK || !chargeOK || !limitOK {
            release()
            failed = true
        }
    }

    private func reconcileNativeLimit() -> Bool {
        if extendedLimit, !topUpActive, let limit {
            return reconcileLowerLimit(limit)
        }
        guard removeHold() else { return false }
        return applyNativeLimit(topUpActive ? 100 : limit)
    }

    private func applyNativeLimit(_ requested: Int?) -> Bool {
        guard usesPowerUI, let limit = requested else {
            appliedNativeLimit = nil
            return restore([.powerUI])
        }
        if let previous = appliedNativeLimit {
            guard hardware.read(.powerUI) == previous else { return false }
            if previous == limit { return true }
        }
        guard apply(.powerUI, limit) else { return false }
        appliedNativeLimit = limit
        return true
    }

    private func reconcileLowerLimit(_ requested: Int) -> Bool {
        let previous = changes[.powerUI]?.hold
        if let previous {
            guard previous.isApplied else { return false }
        } else if !applyNativeLimit(80) {
            return false
        }
        // A heat hold or explicit discharge may already own the adapter.
        guard let reading = hardware.sample(), reading.pluggedIn, !sleeping,
              reading.percent < 100, changes[.chie] == nil else { return true }
        let target = BatteryControlPolicy.holdTarget(limit: requested, percent: reading.percent,
                                                      previous: previous?.target)
        if previous?.target == target { return true }
        guard hardware.supportsChargeHold, hardware.read(.chie) == 0,
              let hold = BatteryChargeHold.prepare(target: target, replacing: previous) else { return false }
        let original = changes[.powerUI]
        var record = original ?? Change(original: 80, expected: 80, prior: nil)
        record.hold = hold
        changes[.powerUI] = record
        guard persist() else { changes[.powerUI] = original; return false }
        guard hold.install(), refreshAdapter(), hold.isApplied else { return false }
        changes[.powerUI]?.hold = BatteryChargeHold(original: hold.original, target: target, prior: nil)
        return persist()
    }

    /// Newer firmware re-evaluates the hold on a power-source transition.
    /// Use the same write-ahead recovery and readback as manual discharge.
    private func refreshAdapter() -> Bool {
        guard hardware.read(.chie) == 0 else { return false }
        let inhibited = apply(.chie, BatterySetting.chie.inhibitValue)
        if inhibited { Thread.sleep(forTimeInterval: 0.5) }
        let restored = restore([.chie])
        return inhibited && restored
    }

    private func removeHold() -> Bool {
        guard var record = changes[.powerUI], let hold = record.hold else { return true }
        guard hold.restore() else { return false }
        record.hold = nil
        changes[.powerUI] = record
        guard persist() else { changes[.powerUI]?.hold = hold; return false }
        guard !sleeping, hardware.sample()?.pluggedIn == true, changes[.chie] == nil else { return true }
        return refreshAdapter()
    }

    private func release() {
        owner = nil
        extendedLimit = false
        topUpActive = false
        appliedNativeLimit = nil
        limit = nil
        heatEnabled = false
        heatState = .idle
        dischargeDeadline = nil
        holding = false
        guard lock >= 0 else { failed = false; return }
        guard restore(Set(changes.keys)) else {
            failed = true
            startTimer()
            return
        }
        failed = false
        Darwin.close(lock)
        lock = -1
        timer?.cancel()
        timer = nil
        didBecomeIdle?()
    }

    /// Write ahead, verify the result and preserve settings changed by macOS
    /// or another program while this helper owned the previous value.
    private func apply(_ setting: BatterySetting, _ value: Int) -> Bool {
        guard let current = hardware.read(setting) else { return false }
        if let change = changes[setting] {
            guard current == change.expected else { return false }
        } else if setting != .powerUI, current != 0 {
            return false
        }
        if current == value { return true }
        let previous = changes[setting]
        changes[setting] = Change(original: previous?.original ?? current,
                                  expected: value, prior: previous?.expected)
        guard persist() else { changes[setting] = previous; return false }
        guard hardware.write(setting, value), verified(setting, value) else { return false }
        changes[setting] = Change(original: previous?.original ?? current, expected: value, prior: nil)
        if !persist() {
            changes[setting] = Change(original: previous?.original ?? current, expected: value,
                                      prior: previous?.expected)
            return false
        }
        return true
    }

    // Restore the adapter before other writes once adapter control is present.
    private func restore(_ settings: Set<BatterySetting>) -> Bool {
        var success = true
        for setting in BatterySetting.allCases where settings.contains(setting) {
            if setting == .powerUI, !removeHold() { success = false; continue }
            guard let change = changes[setting] else { continue }
            guard let current = hardware.read(setting) else { success = false; continue }
            if BatteryControlPolicy.shouldRestore(current: current, original: change.original,
                                                   expected: change.expected, prior: change.prior) {
                guard hardware.write(setting, change.original), verified(setting, change.original) else {
                    success = false
                    continue
                }
            }
            changes.removeValue(forKey: setting)
            if !persist() { changes[setting] = change; success = false }
        }
        return success
    }

    private func verified(_ setting: BatterySetting, _ value: Int) -> Bool {
        if hardware.read(setting) == value { return true }
        if setting == .powerUI { Thread.sleep(forTimeInterval: 0.15) }
        return hardware.read(setting) == value
    }

    private func acquire() -> Bool {
        let descriptor = Darwin.open("/private/var/db/vorssaint-battery-control.lock",
                                     O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard descriptor >= 0 else { return false }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == 0, info.st_nlink == 1,
              (info.st_mode & S_IFMT) == S_IFREG, info.st_mode & 0o022 == 0,
              flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            Darwin.close(descriptor)
            return false
        }
        if lstat(Self.path, &info) == 0 {
            guard info.st_uid == 0, info.st_nlink == 1, (info.st_mode & S_IFMT) == S_IFREG,
                  info.st_mode & 0o022 == 0, (1...131_072).contains(info.st_size),
                  let data = FileManager.default.contents(atPath: Self.path),
                  let journal = try? JSONDecoder().decode([BatterySetting: Change].self, from: data),
                  journal.allSatisfy({
                      $0.key.accepts($0.value.original) && $0.key.accepts($0.value.expected)
                          && ($0.value.prior.map($0.key.accepts) ?? true)
                          && ($0.value.hold == nil || ($0.key == .powerUI && $0.value.hold?.valid == true))
                  }) else {
                Darwin.close(descriptor)
                return false
            }
            changes = journal
        } else if errno != ENOENT {
            Darwin.close(descriptor)
            return false
        }
        lock = descriptor
        return true
    }

    private func persist() -> Bool {
        if changes.isEmpty { return unlink(Self.path) == 0 || errno == ENOENT }
        guard let bytes = try? JSONEncoder().encode(changes) else { return false }
        do {
            try bytes.write(to: URL(fileURLWithPath: Self.path), options: .atomic)
            return chmod(Self.path, 0o600) == 0
        } catch { return false }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 3, repeating: 3, leeway: .milliseconds(250))
        timer.setEventHandler { [weak self] in
            guard let self, !self.sleeping else { return }
            if self.owner == nil { self.release() }
            else { self.reconcile() }
        }
        self.timer = timer
        timer.resume()
    }

    private func observeSleep() -> Bool {
        if rootPort != 0 { return true }
        let callback: IOServiceInterestCallback = { context, _, message, argument in
            guard let context else { return }
            let controller = Unmanaged<BatteryController>.fromOpaque(context).takeUnretainedValue()
            controller.powerEvent(message, token: Int(bitPattern: argument))
        }
        rootPort = IORegisterForSystemPower(Unmanaged.passUnretained(self).toOpaque(),
                                            &powerPort, callback, &powerNotifier)
        guard rootPort != 0, let powerPort else { return false }
        IONotificationPortSetDispatchQueue(powerPort, queue)
        return true
    }

    private func powerEvent(_ message: UInt32, token: Int) {
        switch message {
        case 0xE0000270: // kIOMessageCanSystemSleep
            IOAllowPowerChange(rootPort, token)
        case 0xE0000280: // kIOMessageSystemWillSleep
            sleeping = true
            if topUpActive {
                topUpActive = false
                if limit == nil && !heatEnabled { release() }
                else if !reconcileNativeLimit() {
                    release()
                    failed = true
                }
            }
            dischargeDeadline = nil
            if !restore(Set(changes.keys).subtracting([.powerUI])) {
                release()
                failed = true
            }
            holding = false
            heatState = .idle
            IOAllowPowerChange(rootPort, token)
        case 0xE0000300: // kIOMessageSystemHasPoweredOn
            sleeping = false
            if owner != nil { reconcile() }
        default: break
        }
    }
}
