// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import IOKit.ps

/// Low Power Mode on demand: a shortcut and a quick toggle that switch it on
/// and off, and an option that switches it back on when the charger is
/// unplugged, plugged in, or both, as the user chooses. With one direction
/// chosen, the opposite change switches it off again. macOS leaves it off after the
/// user turned it off in Control Center, even across a power change.
///
/// Changing it needs root, so every write goes through the narrow
/// `LowPowerSudoers` rule. Nothing runs while the feature is unavailable: no
/// power-source source, no observer, no hotkey. The power-source watch lives
/// only while its option is on.
final class LowPowerModeService: ObservableObject {
    static let shared = LowPowerModeService()

    @Published private(set) var isEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var ruleInstalled = LowPowerSudoers.ruleFilePresent
    @Published private(set) var isAuthorizing = false
    @Published private(set) var shortcutRegistrationFailed = false

    private let hotkey = QuickToolHotkey(id: 13)
    /// `sudo` and `pmset` block for a moment; never on the main thread.
    private let queue = DispatchQueue(label: "com.vorssaint.utils.low-power-mode", qos: .userInitiated)
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var lastPowerSource: LowPowerModeSupport.PowerSource?
    private var stateObserver: NSObjectProtocol?
    /// nil until the first sync, so the launch itself never asks for a
    /// password; only a later switch to unavailable removes the rule.
    private var wasAvailable: Bool?

    private init() {
        hotkey.onPress = { [weak self] in self?.toggle() }
    }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let available = AppFeature.lowPowerMode.isAvailable
        shortcutRegistrationFailed = !hotkey.sync(
            enabled: available && defaults.bool(forKey: DefaultsKey.lowPowerModeShortcutEnabled),
            shortcut: GlobalShortcut.saved(for: DefaultsKey.lowPowerModeShortcut,
                                           fallback: .lowPowerModeDefault),
            storageKey: DefaultsKey.lowPowerModeShortcut)
        if available {
            startStateObserver()
        } else {
            stopStateObserver()
        }
        if available, defaults.bool(forKey: DefaultsKey.lowPowerModeAutoEnable) {
            startPowerSourceWatch()
        } else {
            stopPowerSourceWatch()
        }
        ruleInstalled = LowPowerSudoers.ruleFilePresent
        // Uninstalling the feature takes its permission along.
        if wasAvailable == true, !available, ruleInstalled {
            removeRule()
        }
        wasAvailable = available
    }

    // MARK: - Switching

    func toggle() {
        setEnabled(!ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    func setEnabled(_ on: Bool) {
        guard AppFeature.lowPowerMode.isAvailable else { return }
        queue.async { [weak self] in
            let ok = LowPowerSudoers.setLowPowerMode(on)
            DispatchQueue.main.async {
                let strings = FeatureStrings.lowPowerMode(L10n.shared.language)
                guard ok else {
                    QuickToolHUD.show(icon: "exclamationmark.triangle", message: strings.hudFailed)
                    return
                }
                self?.isEnabled = on
                QuickToolHUD.show(icon: on ? "leaf.fill" : "leaf",
                                  message: on ? strings.hudOn : strings.hudOff)
            }
        }
    }

    // MARK: - Permission

    /// Asks for the administrator password once and writes the rule.
    func installRule(completion: ((Bool) -> Void)? = nil) {
        guard !isAuthorizing else { completion?(false); return }
        isAuthorizing = true
        LowPowerSudoers.install { [weak self] ok in
            DispatchQueue.main.async {
                self?.isAuthorizing = false
                self?.ruleInstalled = LowPowerSudoers.ruleFilePresent
                completion?(ok)
            }
        }
    }

    func removeRule() {
        guard !isAuthorizing else { return }
        isAuthorizing = true
        LowPowerSudoers.remove { [weak self] _ in
            DispatchQueue.main.async {
                self?.isAuthorizing = false
                self?.ruleInstalled = LowPowerSudoers.ruleFilePresent
            }
        }
    }

    // MARK: - Low Power Mode state

    private func startStateObserver() {
        isEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard stateObserver == nil else { return }
        stateObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.isEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func stopStateObserver() {
        if let stateObserver {
            NotificationCenter.default.removeObserver(stateObserver)
        }
        stateObserver = nil
    }

    // MARK: - Power source

    /// IOKit calls back on the run loop the source is added to, here the
    /// main one, for every power-source change; no polling.
    private func startPowerSourceWatch() {
        guard powerSourceRunLoopSource == nil else { return }
        lastPowerSource = Self.currentPowerSource()
        // Unretained is safe: a single instance that lives as long as the app.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<LowPowerModeService>.fromOpaque(context).takeUnretainedValue().powerSourceChanged()
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = source
    }

    private func stopPowerSourceWatch() {
        guard let source = powerSourceRunLoopSource else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        CFRunLoopSourceInvalidate(source)
        powerSourceRunLoopSource = nil
        lastPowerSource = nil
    }

    private func powerSourceChanged() {
        let current = Self.currentPowerSource()
        let previous = lastPowerSource
        lastPowerSource = current
        let trigger = LowPowerModeSupport.Trigger.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.lowPowerModeAutoEnableTrigger))
        guard let target = LowPowerModeSupport.targetState(
            previous: previous, current: current,
            lowPowerModeOn: ProcessInfo.processInfo.isLowPowerModeEnabled,
            trigger: trigger)
        else { return }
        queue.async {
            _ = LowPowerSudoers.setLowPowerMode(target)
        }
    }

    private static func currentPowerSource() -> LowPowerModeSupport.PowerSource {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else {
            return .other
        }
        return LowPowerModeSupport.powerSource(providingType: type as String)
    }
}
