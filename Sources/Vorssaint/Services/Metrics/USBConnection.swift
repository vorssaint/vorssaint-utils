// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit

struct USBConnection {
    let device: ConnectedUSBDevice
    let output: Output?

    struct Output: Equatable {
        let watts: Double
        let approximate: Bool

        static func measured(volts: Double, amps: Double) -> Output? {
            guard volts > 0, volts < 60, amps > 0, amps < 6 else { return nil }
            return Output(watts: volts * amps, approximate: false)
        }

        static func estimate(port: Int, entries: [[String: Any]]) -> Output? {
            let matching = entries.filter { $0["PortIndex"] as? Int == port }
            guard matching.count == 1, let entry = matching.first,
                  let value = ["Watts", "FilteredPower"].compactMap({ entry[$0] as? Int })
                    .first(where: { $0 > 0 && $0 <= 240_000 }) else { return nil }
            return Output(watts: Double(value) / 1000, approximate: true)
        }
    }

    // Resolve only the arriving registry entry. Never infer ownership from
    // which ports are drawing power, even if there's only one.
    static func read(_ id: UInt64) async -> USBConnection? {
        do { try await Task.sleep(for: .milliseconds(350)) } catch { return nil }
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id))
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let device = USBDeviceSampler().parseDevice(entry) else { return nil }
        guard let path = directPortPath(entry), let index = portIndex(path) else {
            return USBConnection(device: device, output: nil)
        }
        var output = sample(path, index: index)
        if output == nil {
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return nil }
            guard directPortPath(entry) == path else { return nil }
            output = sample(path, index: index)
        }
        return USBConnection(device: device, output: output)
    }

    static func portIndex(_ path: String) -> Int? {
        guard path.hasPrefix("IOService:/"), let name = path.split(separator: "/").last,
              name.hasPrefix("Port-USB-C@"), let index = Int(name.dropFirst("Port-USB-C@".count)),
              index > 0 else { return nil }
        return index
    }

    private static func property(_ entry: io_registry_entry_t, _ name: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func directPortPath(_ entry: io_registry_entry_t) -> String? {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(parent) }
        // A hub's downstream port cannot identify an individual device's draw.
        guard IOObjectConformsTo(parent, "AppleUSBXHCIPort") != 0 else { return nil }
        return property(parent, "UsbIOPort") as? String
    }

    private static func sample(_ path: String, index: Int) -> Output? {
        let port = IORegistryEntryFromPath(kIOMainPortDefault, path)
        guard port != 0 else { return nil }
        defer { IOObjectRelease(port) }
        guard property(port, "ConnectionActive") as? Bool != false else { return nil }
        var controller: io_registry_entry_t = 0
        if IORegistryEntryGetParentEntry(port, kIOServicePlane, &controller) == KERN_SUCCESS {
            defer { IOObjectRelease(controller) }
            if let uuid = property(controller, "UUID") as? String,
               let identifier = UUID(uuidString: uuid), let smc = SMCClient() {
                let bytes = withUnsafeBytes(of: identifier.uuid) { Array($0) }
                for channel in 1...4 {
                    let prefix = "D\(channel)"
                    guard let key = smc.key(named: prefix + "UI"), smc.readBytes(key) == bytes else { continue }
                    // A mapped channel at zero overrides potentially stale registry data.
                    guard let volts = smc.key(named: prefix + "JV").flatMap(smc.readValue),
                          let amps = smc.key(named: prefix + "JI").flatMap(smc.readValue) else { return nil }
                    return Output.measured(volts: volts, amps: amps)
                }
            }
        }
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else { return nil }
        defer { IOObjectRelease(battery) }
        guard let entries = property(battery, "PowerOutDetails") as? [[String: Any]] else { return nil }
        return Output.estimate(port: index, entries: entries)
    }
}
