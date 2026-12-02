// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One device the Bluetooth menu bar item can list. Battery is optional
/// because a paired device often reports none until it connects.
struct BluetoothMenuDevice: Equatable, Identifiable {
    let id: String
    let name: String
    let kind: PeripheralBatteryKind
    let percent: Int?
    let isConnected: Bool
    /// The controller address, when the profiler reports one. Only devices with
    /// an address can be connected or disconnected from the menu.
    let address: String?
}

/// One line of the menu, already formatted so the menu code stays small.
struct BluetoothMenuRow: Equatable {
    let title: String
    let detail: String
    let isConnected: Bool
    let address: String?
}

enum BluetoothMenuSupport {
    /// Paired devices, connected first, then by name so the list keeps a
    /// stable order between refreshes.
    static func devices(fromSystemProfilerJSON data: Data) -> [BluetoothMenuDevice] {
        var seen = Set<String>()
        var devices: [BluetoothMenuDevice] = []
        for entry in PeripheralBatterySupport.bluetoothEntries(fromSystemProfilerJSON: data) {
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let address = PeripheralBatterySupport.string(from: entry.properties["device_address"])
            let id = address.map { "Bluetooth:\($0)" } ?? "BluetoothName:\(name.lowercased())"
            guard seen.insert(id).inserted else { continue }
            let minorType = PeripheralBatterySupport.string(from: entry.properties["device_minorType"])
            devices.append(BluetoothMenuDevice(
                id: id,
                name: name,
                kind: PeripheralBatterySupport.kind(product: name,
                                                    minorType: minorType,
                                                    primaryUsagePage: nil,
                                                    primaryUsage: nil,
                                                    usagePairs: []),
                percent: PeripheralBatterySupport.bluetoothPercent(in: entry.properties),
                isConnected: entry.connected,
                address: address))
        }
        return ordered(devices)
    }

    static func ordered(_ devices: [BluetoothMenuDevice]) -> [BluetoothMenuDevice] {
        devices.sorted { lhs, rhs in
            if lhs.isConnected != rhs.isConnected { return lhs.isConnected }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// Menu rows share one string table with the rest of the app, so the
    /// caller passes the label it already localizes.
    static func rows(_ devices: [BluetoothMenuDevice], disconnectedLabel: String) -> [BluetoothMenuRow] {
        ordered(devices).map { device in
            let detail = device.isConnected
                ? device.percent.map { "\($0)%" } ?? "—"
                : disconnectedLabel
            return BluetoothMenuRow(title: device.name,
                                    detail: detail,
                                    isConnected: device.isConnected,
                                    address: device.address)
        }
    }

    /// The click target of a row: its verb first, so a long device name never
    /// hides whether the click connects or disconnects.
    static func actionTitle(_ row: BluetoothMenuRow,
                            connect: String,
                            disconnect: String) -> String {
        let verb = row.isConnected ? disconnect : connect
        return "\(verb) \(row.title) — \(row.detail)"
    }

    /// A row that cannot act keeps the plain reading, so nothing promises a
    /// click it will not perform.
    static func menuTitle(_ row: BluetoothMenuRow,
                          connect: String,
                          disconnect: String,
                          canAct: Bool) -> String {
        guard canAct else { return "\(row.title) — \(row.detail)" }
        return actionTitle(row, connect: connect, disconnect: disconnect)
    }
}
