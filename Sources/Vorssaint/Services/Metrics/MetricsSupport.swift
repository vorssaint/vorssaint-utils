// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// Consolidated feature-local declarations. Bodies moved verbatim from the
// former one-topic files (Phase B file-count reduction; imports collected at
// the top). The TEST_SOURCES list in build.sh tracks one path per file.

import Combine
import Darwin
import Foundation
import SystemConfiguration
import VMStatisticsCompat

// MARK: - Battery power

/// How the power connection is read for display. Kept apart from the views and
/// the menu bar renderer so the states they have to tell apart can be checked
/// without AppKit.
enum BatteryPowerSupport {
    /// What the Mac is running on, as the panel reports it.
    enum State: Equatable {
        /// On the adapter, with the battery taking a charge.
        case charging
        /// On the adapter with the charge stopped: full, or held at a limit.
        case externalPower
        case onBattery
        /// No battery and no adapter reading to describe.
        case unavailable
    }

    /// A charge in progress is named first because it already implies external
    /// power. The menu bar glyph has always drawn the bolt for a charge, so
    /// reading the adapter first would let the two describe one reading
    /// differently if a source ever reported a charge without the adapter.
    static func state(isCharging: Bool, externalConnected: Bool, hasBattery: Bool) -> State {
        if isCharging { return .charging }
        if externalConnected { return .externalPower }
        return hasBattery ? .onBattery : .unavailable
    }

    /// The bolt belongs to external power, not to a charge in progress. A Mac
    /// held at a charge limit, and a Mac sitting at full on its adapter, both
    /// report `isCharging` false while still running off the adapter, so a
    /// plain battery there is indistinguishable from an unplugged one.
    ///
    /// A charge in progress keeps the bolt on its own, so an adapter the system
    /// has not reported yet still reads as external power rather than dropping
    /// back to a level.
    static func menuBarSymbol(percent: Int, isCharging: Bool, externalConnected: Bool) -> String {
        if isCharging || externalConnected { return "battery.100.bolt" }
        switch percent {
        case 85...: return "battery.100"
        case 60..<85: return "battery.75"
        case 35..<60: return "battery.50"
        case 10..<35: return "battery.25"
        default: return "battery.0"
        }
    }
}



// MARK: - Battery time

enum BatteryTimeSupport {
    static func remainingSeconds(timeToEmptyMinutes: Int?,
                                 externalConnected: Bool,
                                 isCharging: Bool) -> TimeInterval? {
        guard !externalConnected,
              !isCharging,
              let minutes = timeToEmptyMinutes,
              (1..<(7 * 24 * 60)).contains(minutes) else { return nil }
        return TimeInterval(minutes * 60)
    }

    static func formatted(seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds > 0, seconds / 60 < Double(Int.max) else { return nil }
        let totalMinutes = max(1, Int(seconds / 60))
        return "\(totalMinutes / 60)h \(totalMinutes % 60)m"
    }
}


/// Decides when a reading over its limit deserves a notification.
///
/// A single sample proves nothing: a short burst can push the hottest core
/// sensor or the CPU load past the limit and be gone again before the panel
/// is even open. The alert waits for the reading to hold across separate
/// samples, one gate per metric.

// MARK: - Sustained alert gate

struct SustainedAlertGate {
    /// How long the reading has to hold.
    static let sustainedSeconds: TimeInterval = 12

    private var heldSince: TimeInterval?
    private var lastReadingAt: TimeInterval?

    /// `readAt` is when the metric was actually read. The monitor keeps
    /// serving the last reading in between reads, and counting those repeats
    /// would let one burst age into an alert on its own. It comes from the
    /// system uptime clock, which stops while the Mac sleeps, so a sleep in
    /// the middle cannot pass for a long sustained stretch either.
    mutating func shouldAlert(reading: Double?,
                              threshold: Double,
                              readAt: TimeInterval?) -> Bool {
        guard let reading, let readAt, reading >= threshold else {
            reset()
            return false
        }
        guard readAt != lastReadingAt else { return false }
        lastReadingAt = readAt
        guard let since = heldSince else {
            heldSince = readAt
            return false
        }
        return readAt - since >= Self.sustainedSeconds
    }

    mutating func reset() {
        heldSince = nil
        lastReadingAt = nil
    }
}



// MARK: - VM statistics

struct VMStatisticsSnapshot: Equatable {
    let wiredPages: UInt64
    let purgeablePages: UInt64
    let compressorPages: UInt64
    let externalPages: UInt64
    let internalPages: UInt64
    let tagStoragePages: UInt64
}

enum VMStatisticsDecoder {
    static let rev1Count = mach_msg_type_number_t(VORSSAINT_HOST_VM_INFO64_REV1_COUNT)
    static let rev2Count = mach_msg_type_number_t(VORSSAINT_HOST_VM_INFO64_REV2_COUNT)
    static let rev3Count = mach_msg_type_number_t(VORSSAINT_HOST_VM_INFO64_REV3_COUNT)

    static func read() -> VMStatisticsSnapshot? {
        var raw = vorssaint_vm_statistics64_rev3_t()
        var returnedCount = mach_msg_type_number_t()
        guard vorssaint_read_vm_statistics64(&raw, &returnedCount) == KERN_SUCCESS else { return nil }
        return decode(raw, returnedCount: returnedCount)
    }

    static func decode(_ raw: vorssaint_vm_statistics64_rev3_t,
                       returnedCount: mach_msg_type_number_t) -> VMStatisticsSnapshot? {
        guard returnedCount >= rev1Count else { return nil }
        let returnedTaggedStorageFields = returnedCount >= rev3Count
        return VMStatisticsSnapshot(
            wiredPages: UInt64(raw.wire_count),
            purgeablePages: UInt64(raw.purgeable_count),
            compressorPages: UInt64(raw.compressor_page_count),
            externalPages: UInt64(raw.external_page_count),
            internalPages: UInt64(raw.internal_page_count),
            tagStoragePages: returnedTaggedStorageFields ? raw.total_tag_storage_pages : 0)
    }

    static func validatedTagStoragePages(_ pages: UInt64,
                                         totalBytes: UInt64,
                                         pageSize: UInt64) -> UInt64 {
        guard pageSize > 0, pages <= totalBytes / pageSize else { return 0 }
        return pages
    }
}


/// View-owned. Every reading comes from the local interface list, so no
/// request leaves the machine and there is no provider to name.

// MARK: - Network address

final class NetworkAddressService: ObservableObject {
    @Published private(set) var localAddresses: [String] = []

    func refreshLocalAddresses() {
        let addresses = Self.readLocalAddresses()
        guard addresses != localAddresses else { return }
        localAddresses = addresses
    }

    func cancel() {
        localAddresses = []
    }

    static func includesLocalAddress(name: String, flags: UInt32, family: Int32) -> Bool {
        family == AF_INET && flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING)
            && MetricFormat.includeNetworkInterface(name)
    }

    static func readLocalAddresses() -> [String] {
        let names = connectionNames()
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var addresses = Set<String>()
        var current = first
        while let entry = current?.pointee {
            defer { current = entry.ifa_next }
            guard let address = entry.ifa_addr else { continue }
            let name = String(cString: entry.ifa_name)
            guard includesLocalAddress(name: name, flags: entry.ifa_flags,
                                       family: Int32(address.pointee.sa_family)) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            // The system knows en0 as "Wi-Fi"; the BSD name means nothing on screen.
            addresses.insert(names[name].map { "\(ip) (\($0))" } ?? ip)
        }
        return addresses.sorted()
    }

    /// The system's own name per interface ("Wi-Fi", "Ethernet"), keyed by BSD
    /// name. An interface the system has no name for keeps no tag.
    private static func connectionNames() -> [String: String] {
        var names: [String: String] = [:]
        for interface in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let bsd = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let display = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?
            else { continue }
            names[bsd] = display
        }
        return names
    }
}

