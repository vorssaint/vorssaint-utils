// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Whether the headset behind a USB wireless dongle can be heard. The dongle
/// stays a Core Audio device either way, so only the dongle can say.
enum DongleHeadsetReading: Equatable {
    case present
    case absent
}

/// A wireless headset whose USB dongle answers a query about the headset.
/// Each profile documents the hardware it was verified on. An answer the
/// profile does not recognize never counts as absent: a firmware change can
/// at worst leave the headset selectable, not hide it.
enum DongleHeadsetProfile: CaseIterable, Equatable {
    /// HyperX Cloud III S Wireless, 2.4 GHz dongle. Verified on a dongle
    /// with PID 0x02CC (bcdDevice 0x4122). PID 0x06BE is the same product
    /// as reported in Sapd/HeadsetControl#486, which documents this protocol;
    /// it has not been tested here.
    case hyperXCloudIIISWireless

    var name: String {
        switch self {
        case .hyperXCloudIIISWireless: return "HyperX Cloud III S Wireless"
        }
    }

    var vendorID: Int {
        switch self {
        case .hyperXCloudIIISWireless: return 0x03F0
        }
    }

    var productIDs: [Int] {
        switch self {
        case .hyperXCloudIIISWireless: return [0x02CC, 0x06BE]
        }
    }

    /// The HID collection that carries the query. A dongle can expose several
    /// HID devices; only the one with this usage page is asked.
    var usagePage: Int {
        switch self {
        case .hyperXCloudIIISWireless: return 0x01C0
        }
    }

    /// The output report that asks the dongle about the headset, report ID first.
    var query: [UInt8] {
        switch self {
        case .hyperXCloudIIISWireless:
            // Vendor collection 0x01C0, report 0x0C, 64 bytes: a read of the
            // battery level (operation 0x06).
            var report = [UInt8](repeating: 0, count: 64)
            report[0...5] = [0x0C, 0x02, 0x03, 0x01, 0x00, 0x06]
            return report
        }
    }

    /// How often the dongle is asked. Each query is one small USB transfer.
    var pollInterval: TimeInterval {
        switch self {
        case .hyperXCloudIIISWireless: return 2
        }
    }

    /// The reading in one input report, or nil when it does not answer the query.
    func reading(reportID: Int, bytes: [UInt8]) -> DongleHeadsetReading? {
        switch self {
        case .hyperXCloudIIISWireless:
            // Byte 4 is not matched; only the report, command and operation are.
            guard reportID == 0x0C, bytes.count >= 7, Array(bytes[0...3]) == [0x0C, 0x02, 0x03, 0x01],
                  bytes[5] == 0x06 else { return nil }
            // The dongle answers 0xFF itself when the headset is out of reach;
            // a level would come from the headset.
            if bytes[6] == 0xFF { return .absent }
            return bytes[6] <= 100 ? .present : nil
        }
    }

    /// What a query that got no recognized answer within one interval means.
    var unansweredReading: DongleHeadsetReading {
        switch self {
        // With the headset on, the answer is relayed from the headset and
        // macOS does not deliver it to clients (the HID device still counts it
        // as an input report). Only the dongle's own answer arrives, and only
        // when the headset is unreachable.
        case .hyperXCloudIIISWireless: return .present
        }
    }

    static func matching(vendorID: Int, productID: Int) -> DongleHeadsetProfile? {
        allCases.first { $0.vendorID == vendorID && $0.productIDs.contains(productID) }
    }
}

/// Turns one reading per poll into a state that changes only after the same
/// reading repeats, so a single lost or late answer does not switch devices.
struct DongleHeadsetPresenceFilter {
    static let confirmations = 2

    private(set) var state: DongleHeadsetReading?
    private var candidate: DongleHeadsetReading?
    private var count = 0

    /// Returns the new state when it changes, including the first one.
    mutating func consume(_ reading: DongleHeadsetReading) -> DongleHeadsetReading? {
        if reading == candidate { count += 1 } else { candidate = reading; count = 1 }
        guard count >= Self.confirmations, state != reading else { return nil }
        state = reading
        return reading
    }
}

enum DongleHeadsetAudioDevice {
    /// The USB serial number inside a Core Audio UID such as
    /// `AppleUSBAudioEngine:HP, Inc:HyperX Cloud III S Wireless:C1V62900HJ:1`.
    /// Fields are read from the end, since only the manufacturer and product
    /// come from the device.
    static func serial(inUID uid: String) -> String? {
        guard uid.hasPrefix("AppleUSBAudioEngine:") else { return nil }
        let fields = uid.split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count >= 5 else { return nil }
        let serial = String(fields[fields.count - 2])
        return serial.isEmpty ? nil : serial
    }

    /// The output and microphone UIDs of one dongle. Without a serial number
    /// the product name is the only link, so it is used only when exactly one
    /// such dongle is attached.
    static func uids(serial: String?, product: String, dongleCount: Int, among uids: [String]) -> [String] {
        uids.filter { uid in
            guard uid.hasPrefix("AppleUSBAudioEngine:") else { return false }
            if let serial, !serial.isEmpty {
                return Self.serial(inUID: uid)?.caseInsensitiveCompare(serial) == .orderedSame
            }
            return dongleCount == 1 && uid.contains(":\(product):")
        }.sorted()
    }
}
