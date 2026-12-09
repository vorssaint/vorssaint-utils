// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit
import IOKit.ps

@_silgen_name("VorssaintBatteryReadLimit")
private func readPowerUILimit(_ choices: UnsafeMutablePointer<Int32>, _ capacity: Int32) -> Int32
@_silgen_name("VorssaintBatteryWriteLimit")
private func writePowerUILimit(_ limit: Int32) -> Int32

// Fixed allowlist for both live writes and crash recovery.
enum BatterySetting: String, Codable, CaseIterable {
    case powerUI
    case ch0b = "CH0B"
    case ch0c = "CH0C"
    case chte = "CHTE"

    var inhibitValue: Int {
        switch self {
        case .powerUI: return 100
        case .ch0b, .ch0c: return 2
        case .chte: return 1
        }
    }

    func accepts(_ value: Int) -> Bool {
        self == .powerUI ? (50...100).contains(value) : (value == 0 || value == inhibitValue)
    }
}

final class BatteryHardware {
    private lazy var smc = SMCClient()

    struct Reading {
        let percent: Int
        let pluggedIn: Bool
    }

    func sample() -> Reading? {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [AnyObject]
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let percent = info[kIOPSCurrentCapacityKey] as? Int,
                  (0...100).contains(percent) else { continue }
            return Reading(percent: percent, pluggedIn: info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    var chargeKeys: [BatterySetting] {
        if read(.ch0b) != nil, read(.ch0c) != nil { return [.ch0b, .ch0c] }
        if read(.chte) != nil { return [.chte] }
        return []
    }

    var nativeLimits: [Int] { nativeState()?.limits ?? [] }

    func read(_ setting: BatterySetting) -> Int? {
        if setting == .powerUI { return nativeState()?.current }
        guard let smc, let key = smc.key(named: setting.rawValue),
              key.dataSize == (setting == .chte ? 4 : 1),
              let bytes = smc.readBytes(key), let first = bytes.first,
              bytes.dropFirst().allSatisfy({ $0 == 0 }),
              setting.accepts(Int(first)) else { return nil }
        return Int(first)
    }

    func write(_ setting: BatterySetting, _ value: Int) -> Bool {
        guard setting.accepts(value) else { return false }
        if setting == .powerUI {
            guard nativeState()?.limits.contains(value) == true else { return false }
            return writePowerUILimit(Int32(value)) != 0
        }
        guard let smc, let key = smc.key(named: setting.rawValue),
              key.dataSize == (setting == .chte ? 4 : 1) else { return false }
        let payload = setting == .chte ? [UInt8(value), 0, 0, 0] : [UInt8(value)]
        do { try smc.writeBytes(payload, to: key); return true }
        catch { return false }
    }

    private func nativeState() -> (current: Int, limits: [Int])? {
        guard #available(macOS 26.4, *) else { return nil }
        var choices = Array(repeating: Int32(0), count: 21)
        let current = choices.withUnsafeMutableBufferPointer {
            readPowerUILimit($0.baseAddress!, Int32($0.count))
        }
        guard (50...100).contains(current) else { return nil }
        let limits = Set(choices.filter { (50...100).contains($0) }.map(Int.init) + [100]).sorted()
        guard limits.count > 1 else { return nil }
        return (Int(current), limits)
    }
}
