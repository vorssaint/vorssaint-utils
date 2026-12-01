// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LogitechHIDPPTests {
    typealias HIDPP = LogitechHIDPPSupport

    static func run(_ suite: TestSuite) {
        framing(suite)
        replies(suite)
        battery(suite)
        identity(suite)
    }

    private static func framing(_ suite: TestSuite) {
        let lookup = HIDPP.featureLookupRequest(deviceIndex: 1, feature: .unifiedBattery)
        suite.expect(lookup.count == 20, "requests use the 20-byte long report")
        suite.expect(Array(lookup.prefix(6)) == [0x11, 0x01, 0x00, 0x0A, 0x10, 0x04],
                     "a root lookup names the feature big-endian with our software id")
        let status = HIDPP.request(deviceIndex: 1, featureIndex: 6, function: 1)
        suite.expect(status[3] == 0x1A, "the function sits in the high nibble")
        let long = HIDPP.request(deviceIndex: 1, featureIndex: 6, function: 1,
                                 params: [UInt8](repeating: 7, count: 40))
        suite.expect(long.count == 20, "oversized params are cut to the report length")
    }

    private static func replies(_ suite: TestSuite) {
        let request = HIDPP.request(deviceIndex: 1, featureIndex: 6, function: 1)
        // Recorded from a G502 X LIGHTSPEED at 90%, full level, discharging.
        let recorded: [UInt8] = [0x11, 0x01, 0x06, 0x1A, 90, 8, 0, 0] + [UInt8](repeating: 0, count: 12)
        suite.expect(HIDPP.reply(to: request, from: recorded) == .success([90, 8, 0, 0] + [UInt8](repeating: 0, count: 12)),
                     "a matching long report is the reply payload")
        suite.expect(HIDPP.reply(to: request, from: [0x11, 0x02, 0x06, 0x1A, 90]) == nil,
                     "another slot's report is not our reply")
        suite.expect(HIDPP.reply(to: request, from: [0x11, 0x01, 0x06, 0x1B, 90]) == nil,
                     "another program's software id is not our reply")
        suite.expect(HIDPP.reply(to: request, from: [0x11, 0x01, 0xFF, 0x06, 0x1A, 0x05]) == .error(5),
                     "HID++ 2.0 errors are recognised")
        suite.expect(HIDPP.reply(to: request, from: [0x10, 0x01, 0x8F, 0x06, 0x1A, 0x09, 0]) == .error(9),
                     "receiver errors for an offline slot are recognised")
        suite.expect(HIDPP.reply(to: request, from: [0x10, 0x01, 0x8F, 0x00, 0x0A, 0x09, 0]) == nil,
                     "a receiver error for another request is ignored")
        suite.expect(HIDPP.featureIndex(from: [0, 0, 0]) == nil && HIDPP.featureIndex(from: [6]) == 6,
                     "feature index 0 means unsupported")
    }

    private static func battery(_ suite: TestSuite) {
        suite.expect(HIDPP.unifiedBatteryPercent(from: [90, 8, 0, 0]) == 90, "fuel gauge percent wins")
        suite.expect(HIDPP.unifiedBatteryPercent(from: [0, 2, 0, 0]) == 20, "level-only devices map low to 20%")
        suite.expect(HIDPP.unifiedBatteryPercent(from: [0, 8, 0, 0]) == 100, "level-only full maps to 100%")
        suite.expect(HIDPP.unifiedBatteryPercent(from: [0, 0, 0, 0]) == nil, "no gauge and no level is no reading")
        suite.expect(HIDPP.unifiedBatteryPercent(from: [200, 0]) == nil, "an out-of-range percent is rejected")
        suite.expect(HIDPP.batteryStatusPercent(from: [55, 30, 0]) == 55, "Battery Status reads the discharge level")
        suite.expect(HIDPP.batteryStatusPercent(from: [0, 0, 0]) == nil, "Battery Status 0 is no reading")
    }

    private static func identity(_ suite: TestSuite) {
        suite.expect(HIDPP.kind(fromDeviceType: 3) == .mouse, "type 3 is a mouse")
        suite.expect(HIDPP.kind(fromDeviceType: 0) == .keyboard, "type 0 is a keyboard")
        suite.expect(HIDPP.kind(fromDeviceType: 12) == .device, "unknown types stay generic")
        let chunks: [[UInt8]] = [Array("G502 X LIGHTSPEE".utf8), Array("D".utf8) + [0, 0, 0]]
        suite.expect(HIDPP.name(fromChunks: chunks, length: 17) == "G502 X LIGHTSPEED",
                     "name chunks join and stop at the advertised length")
        suite.expect(HIDPP.name(fromChunks: [[0, 0]], length: 2) == nil, "an empty name is no name")
        suite.expect(HIDPP.isReceiver(productName: "USB Receiver")
                     && !HIDPP.isReceiver(productName: "G502 X"), "receivers are told apart from direct devices")
    }
}
