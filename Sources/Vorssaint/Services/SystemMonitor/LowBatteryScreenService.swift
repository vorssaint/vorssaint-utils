// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import IOKit.ps

/// Dims every display when the battery runs low, and at the lower level
/// blocks it until the charger is connected. Off by default. While off it
/// holds no power source observer and no timer; while on, macOS reports each
/// battery change and a slow timer only covers a missed notification.
/// Main thread only.
final class LowBatteryScreenService {
    static let shared = LowBatteryScreenService()

    private var policy = LowBatteryScreenPolicy()
    private let overlay = LowBatteryScreenOverlay()
    private var powerSource: CFRunLoopSource?
    private var timer: Timer?
    private var reading: LowBatteryScreenReading?
    private var preview: LowBatteryScreenStage?

    private init() {
        overlay.onDismiss = { [weak self] in self?.userDismissed() }
    }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: DefaultsKey.lowBatteryScreen)
            && defaults.bool(forKey: AppFeature.monitorPower.availabilityKey)
            && PowerSampler.hasInternalBattery
    }

    /// The setting and the Monitor's availability call this on every change.
    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let levels = LowBatteryScreenPolicy.sanitized(
            warn: defaults.integer(forKey: DefaultsKey.lowBatteryScreenWarnPercent),
            block: defaults.integer(forKey: DefaultsKey.lowBatteryScreenBlockPercent))
        policy.warnAt = levels.warn
        policy.blockAt = levels.block
        if Self.isEnabled(in: defaults) {
            start()
            refresh()
        } else {
            stop()
            reading = nil
            evaluate()
        }
    }

    /// Shows a stage once with sample levels, whether or not the option is on.
    /// A click, Esc or a hold dismisses it, as it would the real one.
    func showPreview(_ stage: LowBatteryScreenStage) {
        guard stage != .none else { return }
        overlay.hide()
        preview = stage
        evaluate()
    }

    private func start() {
        guard powerSource == nil else { return }
        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<LowBatteryScreenService>.fromOpaque(context).takeUnretainedValue().refresh()
        }, context)?.takeRetainedValue()
        if let powerSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes)
        }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        if let powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes)
            self.powerSource = nil
        }
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        reading = Self.read()
        evaluate()
    }

    private func evaluate() {
        let language = L10n.shared.language
        if let preview {
            overlay.show(stage: preview, percent: preview == .block ? 4 : 9, minutesLeft: nil, language: language)
            return
        }
        guard let reading else {
            overlay.hide()
            return
        }
        let stage = policy.stage(for: reading)
        if stage == .none {
            overlay.hide()
        } else {
            overlay.show(stage: stage, percent: reading.percent, minutesLeft: reading.minutesLeft, language: language)
        }
    }

    private func userDismissed() {
        if preview != nil {
            preview = nil
        } else if let reading {
            policy.dismiss(overlay.model.stage, at: reading.percent)
        }
        evaluate()
    }

    /// The internal battery, or nil on a Mac without one.
    private static func read() -> LowBatteryScreenReading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let capacity = info[kIOPSMaxCapacityKey] as? Int, capacity > 0
            else { continue }
            let minutes = info[kIOPSTimeToEmptyKey] as? Int
            return LowBatteryScreenReading(
                percent: Int((Double(current) / Double(capacity) * 100).rounded()),
                onBattery: info[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                minutesLeft: (minutes ?? -1) > 0 ? minutes : nil)
        }
        return nil
    }
}
