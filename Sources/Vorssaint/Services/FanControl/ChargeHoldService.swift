// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit.ps
import ServiceManagement

/// Holds the battery at its current charge by setting the native charge limit
/// to that charge through the fan helper. Turning it off writes back the
/// user's own limit exactly as it was saved.
final class ChargeHoldService: ObservableObject {
    static let shared = ChargeHoldService()

    @Published private(set) var supported = false
    @Published private(set) var isOn = false
    @Published private(set) var limit: Int?
    @Published private(set) var busy = false
    @Published private(set) var failed = false

    private var onAC = ChargeHoldService.powerSource().onAC
    private var powerSourceLoop: CFRunLoopSource?

    private init() {}

    static func savedSetting() -> ChargeHoldSetting? {
        UserDefaults.standard.data(forKey: DefaultsKey.chargeHoldSaved)
            .flatMap { ChargeHoldPolicy.decode(ChargeHoldSetting.self, $0) }
    }

    /// A saved limit that can't be read must never count as "nothing to restore".
    static var savedIsUnreadable: Bool {
        UserDefaults.standard.data(forKey: DefaultsKey.chargeHoldSaved) != nil && savedSetting() == nil
    }

    static func forgetSaved() { UserDefaults.standard.removeObject(forKey: DefaultsKey.chargeHoldSaved) }

    /// Complete uninstall runs off the main thread: write the user's own limit
    /// back before the helper, the only process that can write it, is removed.
    static func restoreForRemoval() -> Bool {
        guard let saved = savedSetting() else { return !savedIsUnreadable }
        guard SMAppService.daemon(plistName: FanControlIdentifiers.plistName).status == .enabled else { return false }
        let connection = NSXPCConnection(machServiceName: FanControlIdentifiers.helperID, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: FanControlXPCProtocol.self)
        connection.setCodeSigningRequirement(FanControlIdentifiers.helperCodeRequirement)
        connection.activate()
        let done = DispatchSemaphore(value: 0)
        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in done.signal() } as? FanControlXPCProtocol
        proxy?.setChargeHold(ChargeHoldPolicy.encode(saved)) { data in
            if ChargeHoldPolicy.decode(ChargeHoldState.self, data)?.setting == saved { forgetSaved() }
            done.signal()
        }
        if proxy != nil { _ = done.wait(timeout: .now() + 5) }
        connection.invalidate()
        return savedSetting() == nil
    }

    func restoreSaved(then completion: @escaping (Bool) -> Void) {
        guard !busy else { return completion(false) }
        guard let saved = Self.savedSetting() else { return completion(!Self.savedIsUnreadable) }
        busy = true
        FanControlService.shared.chargeHold(saved) { state in
            let restored = state?.setting == saved && state?.error == nil
            if restored { Self.forgetSaved() }
            self.finish(state, failed: !restored)
            completion(restored)
        }
    }

    static func resumeObservationIfNeeded() {
        if savedSetting() != nil, AppFeature.fanControl.isAvailable { shared.observePowerSource() }
    }

    /// Reads state once when the panel opens; no polling.
    func refresh() {
        guard !busy else { return }
        FanControlService.shared.chargeHold(nil) { [weak self] state in self?.apply(state) }
        observePowerSource()
    }

    func setEnabled(_ on: Bool) {
        guard !busy else { return }
        if !on {
            restoreSaved { _ in }
            return
        }
        guard AppFeature.fanControl.isAvailable else { return }
        busy = true
        FanControlService.shared.chargeHold(nil) { [weak self] state in
            guard let self else { return }
            guard let current = state?.setting, state?.supported == true else { return self.finish(state) }
            guard let charge = Self.powerSource().charge, AppFeature.fanControl.isAvailable else {
                return self.finish(state, failed: true)
            }
            guard !Self.savedIsUnreadable else { return self.finish(state, failed: true) }
            if Self.savedSetting() == nil {
                UserDefaults.standard.set(ChargeHoldPolicy.encode(current), forKey: DefaultsKey.chargeHoldSaved)
            }
            let target = ChargeHoldPolicy.holding(at: charge)
            FanControlService.shared.chargeHold(target) { [weak self] written in
                self?.finish(written, failed: written?.setting != target)
            }
        }
    }

    private func finish(_ state: ChargeHoldState?, failed: Bool = false) {
        busy = false
        apply(state)
        self.failed = failed || state == nil || state?.error != nil
    }

    private func apply(_ state: ChargeHoldState?) {
        if let state { supported = state.supported }
        limit = state?.setting?.feature == 1 ? state?.setting?.limit : nil
        // A failed reply can follow a successful write. Keep Off available
        // while the app still owes the user their saved setting.
        isOn = Self.savedSetting() != nil
    }

    // The battery drains while unplugged, so a replug moves the hold to the new
    // charge instead of letting macOS charge back up to the old one.
    private func observePowerSource() {
        guard powerSourceLoop == nil else { return }
        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        powerSourceLoop = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let service = Unmanaged<ChargeHoldService>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { service.powerSourceChanged() }
        }, context)?.takeRetainedValue()
        if let powerSourceLoop { CFRunLoopAddSource(CFRunLoopGetMain(), powerSourceLoop, .defaultMode) }
    }

    private func powerSourceChanged() {
        let nowAC = Self.powerSource().onAC
        defer { onAC = nowAC }
        guard nowAC, !onAC, AppFeature.fanControl.isAvailable, Self.savedSetting() != nil else { return }
        setEnabled(true)
    }

    private static func powerSource() -> (onAC: Bool, charge: Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return (false, nil) }
        let onAC = (IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?) == kIOPMACPowerKey
        let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return (onAC, current * 100 / maximum)
        }
        return (onAC, nil)
    }
}
