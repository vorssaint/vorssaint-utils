// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum PeripheralBatteryKind: String, Comparable {
    case keyboard, mouse, trackpad, audio, device

    var menuLabel: String {
        switch self {
        case .keyboard: return "KBD"
        case .mouse: return "MOU"
        case .trackpad: return "TRK"
        case .audio: return "AUD"
        case .device: return "PER"
        }
    }

    static func < (lhs: PeripheralBatteryKind, rhs: PeripheralBatteryKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct PeripheralBatteryDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let percent: Int
    let kind: PeripheralBatteryKind
}

struct BluetoothBatteryReading: Equatable {
    let id: String
    let name: String
    let percent: Int
}

enum PeripheralBatterySupport {
    static let percentKeys = [
        "BatteryPercent",
        "BatteryPercentRemaining",
        "BatteryLevel",
        "Battery Level",
        "Battery",
    ]

    static func percent(from value: Any?) -> Int? {
        let raw: Double?
        switch value {
        case let number as NSNumber:
            raw = number.doubleValue
        case let int as Int:
            raw = Double(int)
        case let double as Double:
            raw = double
        case let float as Float:
            raw = Double(float)
        case let string as String:
            let cleaned = string
                .replacingOccurrences(of: "%", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            raw = Double(cleaned)
        default:
            raw = nil
        }
        guard let raw, raw.isFinite else { return nil }
        // Failable, not clamping: a value past Int.max is a device lying, not a
        // 0...100 reading, so it returns nil like every other unusable input.
        guard let rounded = Int(exactly: raw.rounded()) else { return nil }
        guard (0...100).contains(rounded) else { return nil }
        return rounded
    }

    static func percent(in properties: [String: Any]) -> Int? {
        for key in percentKeys {
            if let percent = percent(from: properties[key]) {
                return percent
            }
        }
        return nil
    }

    static func bool(from value: Any?) -> Bool {
        switch value {
        case let number as NSNumber:
            return number.boolValue
        case let string as String:
            let normalized = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return ["1", "true", "yes", "y"].contains(normalized)
        default:
            return false
        }
    }

    static func int(from value: Any?) -> Int? {
        switch value {
        case let number as NSNumber:
            return number.intValue
        case let int as Int:
            return int
        case let string as String:
            return Int(string.trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            return nil
        }
    }

    static func string(from value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func name(in properties: [String: Any]) -> String? {
        for key in ["Product", "ProductName", "DeviceName", "IOProviderClass"] {
            if let name = string(from: properties[key]) {
                return name
            }
        }
        return nil
    }

    static func isBuiltIn(_ properties: [String: Any]) -> Bool {
        for key in ["Built-In", "BuiltIn", "Builtin", "built-in"] {
            if bool(from: properties[key]) {
                return true
            }
        }
        return false
    }

    static func usagePairs(from value: Any?) -> [[String: Any]] {
        guard let pairs = value as? [Any] else { return [] }
        return pairs.compactMap { pair in
            if let dict = pair as? [String: Any] {
                return dict
            }
            if let dict = pair as? NSDictionary {
                return dict as? [String: Any]
            }
            return nil
        }
    }

    static func kind(product: String,
                     minorType: String? = nil,
                     primaryUsagePage: Int?,
                     primaryUsage: Int?,
                     usagePairs: [[String: Any]]) -> PeripheralBatteryKind {
        let normalized = [product, minorType]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
        if normalized.contains("keyboard") { return .keyboard }
        if normalized.contains("mouse") { return .mouse }
        if normalized.contains("trackpad") || normalized.contains("track pad") { return .trackpad }
        if normalized.contains("airpods")
            || normalized.contains("headphone")
            || normalized.contains("headset")
            || normalized.contains("buds") {
            return .audio
        }

        var usages: [(page: Int, usage: Int)] = []
        if let primaryUsagePage, let primaryUsage {
            usages.append((primaryUsagePage, primaryUsage))
        }
        for pair in usagePairs {
            let page = int(from: pair["DeviceUsagePage"])
                ?? int(from: pair["PrimaryUsagePage"])
                ?? int(from: pair["UsagePage"])
            let usage = int(from: pair["DeviceUsage"])
                ?? int(from: pair["PrimaryUsage"])
                ?? int(from: pair["Usage"])
            if let page, let usage {
                usages.append((page, usage))
            }
        }

        if usages.contains(where: { $0.page == 1 && $0.usage == 2 }) {
            return .mouse
        }
        if usages.contains(where: { ($0.page == 1 && $0.usage == 6) || $0.page == 7 }) {
            return .keyboard
        }
        if usages.contains(where: { $0.page == 13 && $0.usage == 5 }) {
            return .trackpad
        }
        return .device
    }

    static func shouldInclude(name: String?, isBuiltIn: Bool, percent: Int?) -> Bool {
        guard let name, !name.isEmpty, percent != nil else { return false }
        return !isBuiltIn
    }

    static func bluetoothDevices(fromSystemProfilerJSON data: Data) -> [PeripheralBatteryDevice] {
        var devices: [PeripheralBatteryDevice] = []
        for (name, properties) in connectedBluetoothEntries(from: data) {
            guard let percent = bluetoothPercent(in: properties) else { continue }
            let minorType = string(from: properties["device_minorType"])
            let kind = kind(product: name,
                            minorType: minorType,
                            primaryUsagePage: nil,
                            primaryUsage: nil,
                            usagePairs: [])
            let id = string(from: properties["device_address"])
                .map { "Bluetooth:\($0)" }
                ?? "BluetoothName:\(name.lowercased())"
            devices.append(PeripheralBatteryDevice(id: id,
                                                   name: name,
                                                   percent: percent,
                                                   kind: kind))
        }
        return sorted(devices)
    }

    static func bluetoothKindsByName(fromSystemProfilerJSON data: Data) -> [String: PeripheralBatteryKind] {
        var result: [String: PeripheralBatteryKind] = [:]
        for (name, properties) in connectedBluetoothEntries(from: data) {
            let minorType = string(from: properties["device_minorType"])
            result[normalizedBluetoothName(name)] = kind(product: name,
                                                         minorType: minorType,
                                                         primaryUsagePage: nil,
                                                         primaryUsage: nil,
                                                         usagePairs: [])
        }
        return result
    }

    /// Accessories listed by `pmset -g accps -xml`, one property list per
    /// power source. The same output also describes the Mac's own battery and
    /// any UPS, so a source counts only when it carries an accessory
    /// identifier and is not typed as either. A source without a readable
    /// name and percentage is skipped rather than guessed at. Parts of one
    /// device (AirPods buds and case) share a group identifier and report the
    /// lowest part, matching the Bluetooth route's combined reading.
    static func accessoryDevices(fromPowerSourceXML data: Data,
                                 knownKinds: [String: PeripheralBatteryKind] = [:]) -> [PeripheralBatteryDevice] {
        guard !data.isEmpty else { return [] }
        var byID: [String: PeripheralBatteryDevice] = [:]
        for plist in powerSourcePlists(from: data) {
            guard let device = accessoryDevice(fromPowerSource: plist,
                                               knownKinds: knownKinds) else { continue }
            if let existing = byID[device.id], existing.percent <= device.percent { continue }
            byID[device.id] = device
        }
        return sorted(Array(byID.values))
    }

    /// `pmset -xml` concatenates one complete property list per source
    /// instead of emitting an array, so each document is parsed on its own.
    /// A truncated or malformed document is dropped without affecting the
    /// others.
    private static func powerSourcePlists(from data: Data) -> [[String: Any]] {
        String(decoding: data, as: UTF8.self).components(separatedBy: "<?xml").compactMap { chunk in
            guard !chunk.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let xml = ("<?xml" + chunk).data(using: .utf8),
                  let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil)
            else { return nil }
            return plist as? [String: Any]
        }
    }

    private static func accessoryDevice(fromPowerSource plist: [String: Any],
                                        knownKinds: [String: PeripheralBatteryKind])
        -> PeripheralBatteryDevice? {
        let type = string(from: plist["Type"])
        guard type != "UPS", type != "InternalBattery",
              let name = string(from: plist["Name"]),
              let percent = accessoryPercent(capacity: int(from: plist["Current Capacity"]),
                                             maximum: int(from: plist["Max Capacity"])),
              let identifier = identifier(from: plist["Group Identifier"])
                ?? identifier(from: plist["Accessory Identifier"])
        else { return nil }
        let normalized = normalizedBluetoothName(name)
        guard !normalized.isEmpty else { return nil }
        let category = string(from: plist["Accessory Category"])
        let kind = knownKinds[normalized] ?? kind(product: name,
                                                  minorType: category,
                                                  primaryUsagePage: nil,
                                                  primaryUsage: nil,
                                                  usagePairs: [])
        return PeripheralBatteryDevice(id: "Accessory:\(identifier)",
                                       name: name,
                                       percent: percent,
                                       kind: kind)
    }

    /// A power source may report its capacities in percent or in mAh, so the
    /// percentage is derived the same way `pmset` does. Apple's accessory
    /// sources report a maximum of 100, which leaves the reading unchanged.
    private static func accessoryPercent(capacity: Int?, maximum: Int?) -> Int? {
        guard let capacity else { return nil }
        guard let maximum, maximum > 0 else { return percent(from: capacity) }
        return percent(from: Double(capacity) * 100 / Double(maximum))
    }

    private static func identifier(from value: Any?) -> String? {
        if let string = string(from: value) { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    static func mergingBluetoothReadings(_ readings: [BluetoothBatteryReading],
                                         into devices: [PeripheralBatteryDevice],
                                         knownKinds: [String: PeripheralBatteryKind]) -> [PeripheralBatteryDevice] {
        var result = devices
        var seenIDs = Set(devices.map(\.id))
        var seenNames = Set(devices.map { normalizedBluetoothName($0.name) })

        for reading in readings {
            let normalizedName = normalizedBluetoothName(reading.name)
            let id = "BluetoothGATT:\(reading.id)"
            guard !normalizedName.isEmpty,
                  (0...100).contains(reading.percent),
                  seenIDs.insert(id).inserted,
                  seenNames.insert(normalizedName).inserted else {
                continue
            }
            let kind = knownKinds[normalizedName]
                ?? kind(product: reading.name,
                        primaryUsagePage: nil,
                        primaryUsage: nil,
                        usagePairs: [])
            result.append(PeripheralBatteryDevice(id: id,
                                                  name: reading.name,
                                                  percent: reading.percent,
                                                  kind: kind))
        }
        return sorted(result)
    }

    /// Adds the accessory readings the Bluetooth route did not supply. A
    /// device the profiler already reported keeps its reading, so the fallback
    /// only fills gaps instead of replacing richer data.
    static func mergingAccessoryDevices(_ accessories: [PeripheralBatteryDevice],
                                        into devices: [PeripheralBatteryDevice]) -> [PeripheralBatteryDevice] {
        var result = devices
        var seenIDs = Set(devices.map(\.id))
        var seenNames = Set(devices.map { normalizedBluetoothName($0.name) })
        for accessory in accessories {
            let name = normalizedBluetoothName(accessory.name)
            guard !name.isEmpty,
                  seenNames.insert(name).inserted,
                  seenIDs.insert(accessory.id).inserted else { continue }
            result.append(accessory)
        }
        return sorted(result)
    }

    private static func connectedBluetoothEntries(from data: Data) -> [(String, [String: Any])] {
        guard !data.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [Any] else {
            return []
        }

        var entries: [(String, [String: Any])] = []
        for controllerValue in controllers {
            guard let controller = dictionary(from: controllerValue),
                  let connected = controller["device_connected"] as? [Any] else {
                continue
            }
            for entryValue in connected {
                guard let entry = dictionary(from: entryValue) else { continue }
                for (name, propertiesValue) in entry {
                    guard let properties = dictionary(from: propertiesValue) else { continue }
                    entries.append((name, properties))
                }
            }
        }
        return entries
    }

    private static func normalizedBluetoothName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func bluetoothPercent(in properties: [String: Any]) -> Int? {
        for key in ["device_batteryLevelMain", "device_batteryLevel"] {
            if let percent = percent(from: properties[key]) {
                return percent
            }
        }

        let partKeys = [
            "device_batteryLevelLeft",
            "device_batteryLevelRight",
            "device_batteryLevelCase",
        ]
        var values = partKeys.compactMap { percent(from: properties[$0]) }
        let knownKeys = Set(partKeys + ["device_batteryLevelMain", "device_batteryLevel"])
        values += properties
            .filter { key, _ in key.hasPrefix("device_batteryLevel") && !knownKeys.contains(key) }
            .compactMap { percent(from: $0.value) }
        return values.min()
    }

    private static func dictionary(from value: Any) -> [String: Any]? {
        if let dictionary = value as? [String: Any] {
            return dictionary
        }
        if let dictionary = value as? NSDictionary {
            return dictionary as? [String: Any]
        }
        return nil
    }

    static func sorted(_ devices: [PeripheralBatteryDevice]) -> [PeripheralBatteryDevice] {
        devices.sorted {
            if $0.percent != $1.percent { return $0.percent < $1.percent }
            if $0.kind != $1.kind { return $0.kind < $1.kind }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    static func menuBarMetric(for devices: [PeripheralBatteryDevice]) -> (label: String, value: String)? {
        let devices = sorted(devices)
        guard let first = devices.first else { return nil }
        let extra = devices.count > 1 ? "+\(min(9, devices.count - 1))" : ""
        return (first.kind.menuLabel, "\(first.percent)%\(extra)")
    }
}

/// A cache keeps the time of its observation, including per-device sources:
/// refreshing HID does not make a cached Bluetooth percentage current.
struct PeripheralBatterySample: Equatable {
    var devices: [PeripheralBatteryDevice] = []
    var observedAt: [String: TimeInterval] = [:]
}

enum PeripheralBatteryRefreshPolicy {
    static func shouldStartBluetoothRefresh(now: TimeInterval,
                                            lastStartedAt: TimeInterval,
                                            lastFinishedAt: TimeInterval,
                                            isRunning: Bool,
                                            interval: TimeInterval) -> Bool {
        guard !isRunning else { return false }
        let lastAttempt = max(lastStartedAt, lastFinishedAt)
        return now - lastAttempt >= interval
    }
}
