// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum USBPowerNoticeTests {
    static func run(_ suite: TestSuite) {
        delivery(suite)
        let delays = NotchAccessorySupport.adapterReadDelaysMS
        suite.expect((delays.first ?? 0) >= 1000 && delays.count >= 2
            && Double(delays.reduce(0, +)) < NotchEvent.battery.duration * 1000,
            "Allow negotiation and refresh input before the original banner expires")
        let details = [nil, 0.8, 39.2, nil].map {
            NotchAccessorySupport.adapterDetail(watts: $0, percent: "72%")
        }
        suite.expect(details == ["72%", "↓ " + MetricFormat.watts(0.8) + " · 72%",
            "↓ " + MetricFormat.watts(39.2) + " · 72%", "72%"],
            "Adapter input replaces a transient value and clears stale watts without losing battery level")
        suite.expect(NotchAccessorySupport.adapterDetail(watts: 30, percent: "") == "↓ " + MetricFormat.watts(30),
                     "Input without battery percentage has no trailing separator")
        typealias Output = USBConnection.Output
        suite.expect(USBConnection.portIndex("IOService:/controller/Port-USB-C@2") == 2,
                     "USB power follows the physical controller path")
        for path in ["IOService:/Port-MagSafe 3@1", "IOService:/Port-USB-C@0",
                     "IOService:/Port-USB-C@2/USB3", "Port-USB-C@1", ""] {
            suite.expect(USBConnection.portIndex(path) == nil, "Ignore ambiguous port path: \(path)")
        }
        suite.expect(Output.measured(volts: 5, amps: 1.5) == Output(watts: 7.5, approximate: false),
                     "Live output uses volts times amps")
        suite.expect(Output.measured(volts: .nan, amps: 1) == nil
            && Output.measured(volts: 5, amps: -1) == nil
            && Output.measured(volts: 5, amps: 0) == nil
            && Output.measured(volts: 5, amps: .infinity) == nil, "Reject invalid or inactive sensors")
        let ports = [["PortIndex": 1, "Watts": 9000], ["PortIndex": 2, "Watts": 0, "FilteredPower": 1500]]
        suite.expect(Output.estimate(port: 2, entries: ports) == Output(watts: 1.5, approximate: true),
                     "Fallback is marked approximate and uses only the requested port")
        suite.expect(Output.estimate(port: 3, entries: ports) == nil
            && Output.estimate(port: 1, entries: ports + ports) == nil
            && Output.estimate(port: 1, entries: [["PortIndex": 1, "Watts": -1]]) == nil,
                     "Missing, duplicate or invalid port data cannot supply a reading")
    }

    private final class DeliveryState {
        weak var pending: USBConnectionDelivery?
        var reads: [UInt64] = []
        var notices: [UInt64] = []
        var removed: [UInt64] = []
    }

    private static func delivery(_ suite: TestSuite) {
        let device = ConnectedUSBDevice(id: "phone", name: "Phone", vendorName: nil,
                                        vendorId: 1, productId: 2, locationId: 0)
        let state = DeliveryState()
        let pending = USBConnectionDelivery(read: { id in
            await MainActor.run {
                state.reads.append(id)
                // A hardware read can still finish after unplug or suspension.
                if id == 3 { state.pending?.remove(id) }
                if id == 4 { state.pending?.cancelAll() }
            }
            return id == 5 ? nil : USBConnection(device: device, output: nil)
        }, deliver: { id, connection in
            if connection == nil { state.removed.append(id) } else { state.notices.append(id) }
        })
        state.pending = pending
        defer { pending.cancelAll() }
        func wait(_ done: () -> Bool) {
            let deadline = Date().addingTimeInterval(2)
            while !done(), Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            suite.expect(done(), "USB delivery completed within the test deadline")
        }

        pending.insert(1)
        pending.remove(1)
        pending.insert(2)
        pending.insert(2)
        wait { state.notices.contains(2) }
        suite.expect(state.reads == [2] && state.notices == [2] && state.removed == [1],
                     "A rapid reconnect drops the old read and coalesces duplicate arrivals")
        pending.insert(3)
        wait { state.removed.contains(3) }
        pending.insert(4)
        wait { state.reads.contains(4) }
        pending.insert(5)
        pending.insert(6)
        wait { state.reads.contains(5) && state.notices.contains(6) }
        suite.expect(state.notices == [2, 6] && state.removed == [1, 3],
                     "Late and missing readings stay silent, and a new connection still works")
    }
}
