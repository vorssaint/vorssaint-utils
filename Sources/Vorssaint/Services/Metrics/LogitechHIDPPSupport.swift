// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure HID++ 2.0 framing for Logitech devices behind a LIGHTSPEED or Unifying
/// receiver, or plugged in by cable. Nothing here touches IOKit, so every byte
/// rule can be tested without hardware. See LogitechBatteryReader for the I/O.
enum LogitechHIDPPSupport {
    static let vendorID = 0x046D
    static let vendorUsagePage = 0xFF00
    static let shortReportID: UInt8 = 0x10
    static let longReportID: UInt8 = 0x11
    static let longReportLength = 20
    /// Software id stamped in the low nibble of every request so replies to
    /// another program (G HUB, Solaar) are not taken for ours.
    static let softwareID: UInt8 = 0x0A
    /// Index that addresses a device plugged in directly rather than through a receiver.
    static let directDeviceIndex: UInt8 = 0xFF
    static let receiverSlots: [UInt8] = Array(1...6)

    enum Feature: UInt16 {
        case root = 0x0000
        case deviceName = 0x0005
        case batteryStatus = 0x1000
        case unifiedBattery = 0x1004
    }

    enum Reply: Equatable {
        /// Payload bytes after the four header bytes.
        case success([UInt8])
        case error(UInt8)
    }

    static func request(deviceIndex: UInt8, featureIndex: UInt8, function: UInt8,
                        params: [UInt8] = []) -> [UInt8] {
        var bytes = [longReportID, deviceIndex, featureIndex, (function << 4) | softwareID]
        bytes += params.prefix(longReportLength - bytes.count)
        bytes += [UInt8](repeating: 0, count: longReportLength - bytes.count)
        return bytes
    }

    static func featureLookupRequest(deviceIndex: UInt8, feature: Feature) -> [UInt8] {
        request(deviceIndex: deviceIndex, featureIndex: 0, function: 0,
                params: [UInt8(feature.rawValue >> 8), UInt8(feature.rawValue & 0xFF)])
    }

    /// Matches an incoming report against the request it answers. Returns nil
    /// for reports that belong to someone else, so the caller keeps waiting.
    static func reply(to request: [UInt8], from report: [UInt8]) -> Reply? {
        guard request.count >= 4, report.count >= 4, report[1] == request[1] else { return nil }
        // HID++ 1.0 error from the receiver, e.g. an empty slot or a device
        // that is switched off: [0x10, index, 0x8F, subID, address, code].
        if report[0] == shortReportID, report[2] == 0x8F {
            guard report.count >= 6, report[3] == request[2], report[4] == request[3] else { return nil }
            return .error(report[5])
        }
        guard report[0] == longReportID else { return nil }
        // HID++ 2.0 error: [0x11, index, 0xFF, featureIndex, fn|sw, code].
        if report[2] == 0xFF {
            guard report.count >= 6, report[3] == request[2], report[4] == request[3] else { return nil }
            return .error(report[5])
        }
        guard report[2] == request[2], report[3] == request[3] else { return nil }
        return .success(Array(report.dropFirst(4)))
    }

    /// A root-feature lookup answers 0 when the device lacks the feature.
    static func featureIndex(from payload: [UInt8]) -> UInt8? {
        guard let index = payload.first, index != 0 else { return nil }
        return index
    }

    /// Unified Battery (0x1004) function 1: [percent, level flags, charging, external power].
    /// Devices without a fuel gauge leave percent at 0 and report only a level.
    static func unifiedBatteryPercent(from payload: [UInt8]) -> Int? {
        guard payload.count >= 2 else { return nil }
        let percent = Int(payload[0])
        if (1...100).contains(percent) { return percent }
        let level = payload[1]
        if level & 0x08 != 0 { return 100 }
        if level & 0x04 != 0 { return 50 }
        if level & 0x02 != 0 { return 20 }
        if level & 0x01 != 0 { return 5 }
        return nil
    }

    /// Battery Status (0x1000) function 0: [discharge level, next level, status].
    static func batteryStatusPercent(from payload: [UInt8]) -> Int? {
        guard let percent = payload.first.map(Int.init), (1...100).contains(percent) else { return nil }
        return percent
    }

    /// Device Name (0x0005) function 2 device types.
    static func kind(fromDeviceType type: UInt8) -> PeripheralBatteryKind {
        switch type {
        case 0, 2: return .keyboard          // keyboard, numpad
        case 3, 5: return .mouse             // mouse, trackball
        case 4: return .trackpad
        case 8: return .audio                // headset
        default: return .device
        }
    }

    /// Device Name chunks are NUL padded; join, trim and cap at the advertised length.
    static func name(fromChunks chunks: [[UInt8]], length: Int) -> String? {
        let bytes = Array(chunks.joined().prefix(max(0, length))).prefix { $0 != 0 }
        guard let name = String(bytes: bytes, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return name
    }

    static func isReceiver(productName: String?) -> Bool {
        productName?.lowercased().contains("receiver") ?? false
    }
}
