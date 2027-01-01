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
    }

    private let queue: DispatchQueue
    private let hardware = BatteryHardware()
    private var lock: Int32 = -1
    private var changes: [BatterySetting: Change] = [:]
    private var owner: UUID?
    private var limit: Int?
    private var usesPowerUI = false
    private var chargeKeys: [BatterySetting] = []
    private var holding = false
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
        switch request {
        case .status:
            return snapshot(rejected: owner != nil && owner != session)
        case .setLimit(let target):
            guard !withdrawing, !sleeping, owner == nil || owner == session else {
                return snapshot(rejected: true)
            }
            if let target {
                let capabilities = detectChargeControl()
                guard capabilities.limits.contains(target),
                      limit == nil || (usesPowerUI == capabilities.native && chargeKeys == capabilities.keys),
                      begin(session) else {
                    return snapshot(rejected: true)
                }
                usesPowerUI = capabilities.native
                chargeKeys = capabilities.keys
                limit = target
                reconcile()
            } else {
                release()
            }
            return snapshot()
        }
    }

    func disconnected(_ session: UUID) {
        if owner == session { release() }
    }

    @discardableResult
    func shutdown() -> Bool {
        if lock < 0, FileManager.default.fileExists(atPath: Self.path) {
            guard acquire() else { return false }
        }
        release()
        return lock < 0
    }

    private func detectChargeControl() -> (limits: [Int], native: Bool, keys: [BatterySetting]) {
        guard hardware.sample() != nil else { return ([], false, []) }
        let native = hardware.nativeLimits
        if !native.isEmpty { return (native, true, []) }
        let keys = hardware.chargeKeys
        return (keys.isEmpty ? [] : Array(50...100), false, keys)
    }

    private func snapshot(rejected: Bool = false) -> BatteryControlSnapshot {
        BatteryControlSnapshot(supportedLimits: detectChargeControl().limits, limit: limit,
                               failed: rejected || failed)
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
        guard owner != nil, !sleeping, let limit else { return }
        let succeeded: Bool
        if usesPowerUI {
            succeeded = apply(.powerUI, limit)
        } else if let reading = hardware.sample() {
            holding = BatteryControlPolicy.holdCharge(at: reading.percent, limit: limit, wasHolding: holding)
            succeeded = chargeKeys.allSatisfy { setting in
                holding ? apply(setting, setting.inhibitValue) : restore([setting])
            }
        } else {
            succeeded = restore(Set(chargeKeys))
            holding = false
        }
        if !succeeded {
            release()
            failed = true
        }
    }

    private func release() {
        owner = nil
        limit = nil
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
                  info.st_mode & 0o022 == 0, (1...16_384).contains(info.st_size),
                  let data = FileManager.default.contents(atPath: Self.path),
                  let journal = try? JSONDecoder().decode([BatterySetting: Change].self, from: data),
                  journal.allSatisfy({
                      $0.key.accepts($0.value.original) && $0.key.accepts($0.value.expected)
                          && ($0.value.prior.map($0.key.accepts) ?? true)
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
            return true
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
            if !restore(Set(changes.keys).subtracting([.powerUI])) {
                release()
                failed = true
            }
            holding = false
            IOAllowPowerChange(rootPort, token)
        case 0xE0000300: // kIOMessageSystemHasPoweredOn
            sleeping = false
            if owner != nil { reconcile() }
        default: break
        }
    }
}
