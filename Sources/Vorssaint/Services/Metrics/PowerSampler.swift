// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit
import IOKit.ps

/// One power reading. Every field is optional: a Mac mini has no battery, a
/// desktop may expose no SMC power key, so the UI shows only what is real.
struct PowerReading {
    var systemWatts: Double?       // total the Mac is consuming (SMC PSTR)
    var adapterWatts: Double?      // adapter input, including connected devices (SMC PDTR or desktop PD0R)
    var adapterMaxWatts: Double?   // the charger's rated wattage
    var batteryWatts: Double?      // + charging, - discharging
    var chargePercent: Int?        // current charge level
    var timeRemainingSeconds: TimeInterval? // system estimate while discharging
    var healthPercent: Double?     // max capacity vs design (battery health)
    var cycleCount: Int?
    var isCharging = false
    var externalConnected = false
    var hasBattery = false

    var isEmpty: Bool {
        systemWatts == nil && adapterWatts == nil && adapterMaxWatts == nil
            && batteryWatts == nil && !hasBattery
    }
}

/// Reads power without any special permission. Total system power and adapter
/// input come from the SMC (the same sensors Activity Monitor's energy tab is
/// built on); battery flow and the charger's rating come from AppleSmartBattery.
/// Anything the hardware does not expose stays nil.
final class PowerSampler {
    /// Internal-battery presence is immutable for the lifetime of a Mac boot.
    /// Resolve it once so desktops do not keep probing a service they cannot have.
    static var hasInternalBattery: Bool { batteryPresence.installed }

    /// Apple silicon desktops publish the battery service too, with
    /// BatteryInstalled false: it reports the power connection, not a battery.
    private static let batteryPresence: (service: Bool, installed: Bool) = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                  IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return (false, false) }
        defer { IOObjectRelease(service) }
        let installed = IORegistryEntryCreateCFProperty(service, "BatteryInstalled" as CFString,
                                                        kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (true, (installed as? Bool) != false)
    }()

    private let smc: SMCClient?
    private var systemKey: SMCClient.Key?
    private var adapterKey: SMCClient.Key?
    private var dcInRailKey: SMCClient.Key?
    private var resolvedKeys = false
    private var batteryService: io_service_t = 0

    /// `PSTR` = System Total Power. `PDTR` = DC-In (adapter) Total Power.
    /// They stay separate because adapter input can include connected devices.
    /// `PD0R` is the DC-In rail. The Mac Studio (Mac17,15) reports 0 W for PDTR,
    /// so a Mac without a battery can use the rail as an adapter-input fallback.
    private static let systemPowerKey = "PSTR"
    private static let adapterPowerKey = "PDTR"
    private static let dcInRailPowerKey = "PD0R"

    init(smc: SMCClient?) {
        self.smc = smc
    }

    deinit {
        if batteryService != 0 {
            IOObjectRelease(batteryService)
        }
    }

    /// One off-main read for a plug-in banner, independent of monitor cadence.
    static func adapterInputOnConnect() async -> Double? {
        guard let smc = SMCClient() else { return nil }
        return PowerSampler(smc: smc).plausibleWatts(smc.key(named: adapterPowerKey))
    }

    func sample() -> PowerReading {
        var reading = PowerReading()
        var dcInRailWatts: Double?

        if let smc {
            if !resolvedKeys {
                resolvedKeys = true
                systemKey = smc.key(named: Self.systemPowerKey)
                adapterKey = smc.key(named: Self.adapterPowerKey)
                if !Self.hasInternalBattery {
                    dcInRailKey = smc.key(named: Self.dcInRailPowerKey)
                }
            }
            reading.systemWatts = plausibleWatts(systemKey)
            reading.adapterWatts = plausibleWatts(adapterKey)
            if reading.adapterWatts == nil {
                dcInRailWatts = plausibleWatts(dcInRailKey)
            }
        }

        let props = batteryProperties()
        if let props {
            reading.externalConnected = (props["ExternalConnected"] as? Bool) ?? false
            if let adapter = props["AdapterDetails"] as? [String: Any],
               let rated = adapter["Watts"] as? Int, rated > 0 {
                reading.adapterMaxWatts = Double(rated)
            }
        }
        if Self.hasInternalBattery, let props {
            reading.hasBattery = true
            reading.isCharging = (props["IsCharging"] as? Bool) ?? false
            reading.timeRemainingSeconds = BatteryTimeSupport.remainingSeconds(
                timeToEmptyMinutes: timeToEmptyMinutes(),
                externalConnected: reading.externalConnected,
                isCharging: reading.isCharging)

            let voltageMv = (props["Voltage"] as? Int) ?? 0
            let amperageMa = (props["Amperage"] as? Int) ?? (props["InstantAmperage"] as? Int) ?? 0
            if voltageMv > 0, amperageMa != 0 {
                // Power = V x I, signed by the amperage (negative while discharging).
                reading.batteryWatts = (Double(voltageMv) / 1000.0) * (Double(amperageMa) / 1000.0)
            }

            if let capacity = props["CurrentCapacity"] as? Int,
               let maxCapacity = props["MaxCapacity"] as? Int, maxCapacity > 0 {
                reading.chargePercent = Int((Double(capacity) / Double(maxCapacity) * 100).rounded())
            }
            if let cycles = props["CycleCount"] as? Int { reading.cycleCount = cycles }
            if let design = batteryInt("DesignCapacity", in: props), design > 0 {
                // Fallback estimate from IORegistry: a full-charge capacity over
                // design. NominalChargeCapacity is the smoothed value (closest of
                // the raw fields); fall back to AppleRawMaxCapacity when absent.
                let fullCharge = batteryInt("NominalChargeCapacity", in: props)
                    ?? batteryInt("FullChargeCapacity", in: props)
                    ?? batteryInt("AppleRawMaxCapacity", in: props)
                if let fullCharge, fullCharge > 0 {
                    reading.healthPercent = min(100, Double(fullCharge) / Double(design) * 100)
                }
            }
            // Prefer the exact "Maximum Capacity" macOS shows in System Information
            // (a smoothed value no raw ratio reproduces). Cached + off the hot path;
            // the ratio above stands in until the first reading lands or when macOS
            // doesn't expose the field.
            MaxCapacityProbe.shared.refreshIfStale()
            if let exact = MaxCapacityProbe.shared.percent {
                reading.healthPercent = Double(exact)
            }
        }

        reading.adapterWatts = MetricFormat.adapterPowerWatts(
            measured: reading.adapterWatts,
            dcInRailWatts: dcInRailWatts,
            hasInternalBattery: Self.hasInternalBattery,
            externalConnected: reading.externalConnected)
        reading.systemWatts = MetricFormat.systemPowerWatts(
            measured: reading.systemWatts,
            batteryWatts: reading.batteryWatts,
            externalConnected: reading.externalConnected)

        return reading
    }

    private func plausibleWatts(_ key: SMCClient.Key?) -> Double? {
        guard let key, let smc, let watts = smc.readValue(key), watts > 0, watts < 1000 else { return nil }
        return watts
    }

    private func batteryProperties() -> [String: Any]? {
        let service = resolvedBatteryService()
        guard service != 0 else { return nil }

        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == kIOReturnSuccess,
              let dict = properties?.takeRetainedValue() as? [String: Any]
        else {
            IOObjectRelease(service)
            batteryService = 0
            return nil
        }
        return dict
    }

    /// Uses the same public power-source field as the established battery
    /// monitor users are likely to compare against. A negative value means the
    /// system is still calculating, so the UI keeps that state instead of
    /// substituting a more volatile private estimate.
    private func timeToEmptyMinutes() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue()
        else { return nil }
        let sources = list as [CFTypeRef]
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any],
                  description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                  let minutes = intValue(description[kIOPSTimeToEmptyKey]) else { continue }
            return minutes
        }
        return nil
    }

    private func batteryInt(_ key: String, in props: [String: Any]) -> Int? {
        if let value = intValue(props[key]) {
            return value
        }
        if let batteryData = props["BatteryData"] as? [String: Any] {
            return intValue(batteryData[key])
        }
        return nil
    }

    private func intValue(_ value: Any?) -> Int? {
        switch value {
        case let value as Int:
            return value
        case let value as NSNumber:
            let int64 = value.int64Value
            guard int64 >= Int64(Int.min), int64 <= Int64(Int.max) else { return nil }
            return Int(int64)
        case let value as String:
            return Int(value)
        default:
            return nil
        }
    }

    private func resolvedBatteryService() -> io_service_t {
        guard Self.batteryPresence.service else { return 0 }
        if batteryService != 0 { return batteryService }
        batteryService = IOServiceGetMatchingService(kIOMainPortDefault,
                                                     IOServiceMatching("AppleSmartBattery"))
        return batteryService
    }
}
