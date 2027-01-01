// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit

/// Pure maths for the clock speed, kept apart from IOReport so tests need no hardware.
enum CPUClock {
    /// Reads a `voltage-states*-sram` property: (frequency, voltage) UInt32 pairs.
    /// Returns the frequencies in MHz, lowest first, or nil if the data is not a
    /// plausible CPU table (other power domains have zero or unordered entries).
    static func table(from data: Data) -> [Double]? {
        let pairs = data.count / 8
        let raw = (0..<pairs).map { offset in Double(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset * 8, as: UInt32.self) }) }
        // Newer chips store kHz, older ones Hz.
        let toMHz = (raw.max() ?? 0) >= 100_000_000 ? 1e-6 : 1e-3
        let mhz = raw.map { $0 * toMHz }
        guard let first = mhz.first, first > 0, mhz == mhz.sorted() else { return nil }
        return mhz
    }

    /// Average clock while running: each step's MHz weighted by the time spent in it.
    /// `residency` has one entry per table step, lowest first; nil if nothing ran.
    static func averageMHz(residency: [Int64], table: [Double]) -> Double? {
        let active = residency.reduce(0, +)
        guard residency.count == table.count, active > 0 else { return nil }
        return zip(residency, table).reduce(0) { $0 + Double($1.0) * $1.1 } / Double(active)
    }
}

/// Average clock speed of each core class (Super, Performance, Efficiency),
/// fastest class first, which is the order of `CPUCoreTopology.groups`.
///
/// IOReport says, per core, how long it spent in each frequency step. The step
/// count picks the DVFS table (from the `pmgr` device) that gives each step's
/// MHz. It needs no privileges, but libIOReport is private, so every failure
/// ends in nil and the caller shows no clock. Called only from the monitor's
/// serial queue.
final class CPUClockSampler {
    private typealias CopyChannels = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64)
        -> Unmanaged<CFMutableDictionary>?
    private typealias Subscribe = @convention(c) (UnsafeRawPointer?, CFMutableDictionary,
        UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, UnsafeRawPointer?) -> UnsafeRawPointer?
    private typealias Snapshot = @convention(c) (UnsafeRawPointer, CFMutableDictionary?, UnsafeRawPointer?)
        -> Unmanaged<CFDictionary>?
    private typealias Delta = @convention(c) (CFDictionary, CFDictionary, UnsafeRawPointer?)
        -> Unmanaged<CFDictionary>?
    private typealias Iterate = @convention(c) (CFDictionary, @convention(block) (CFDictionary) -> Int32) -> Void
    private typealias ChannelName = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias StateCount = @convention(c) (CFDictionary) -> Int32
    private typealias StateName = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?
    private typealias StateResidency = @convention(c) (CFDictionary, Int32) -> Int64

    private let subscription: UnsafeRawPointer
    private let channels: CFMutableDictionary
    private let snapshot: Snapshot
    private let delta: Delta
    private let iterate: Iterate
    private let channelName: ChannelName
    private let stateCount: StateCount
    private let stateName: StateName
    private let stateResidency: StateResidency
    /// DVFS tables keyed by step count.
    private let tables: [Int: [Double]]
    private var previous: CFDictionary?

    /// Nil when this Mac does not expose the IOReport channels or the DVFS tables.
    init?() {
        guard let lib = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func symbol<T>(_ name: String, as _: T.Type) -> T? {
            dlsym(lib, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let copyChannels = symbol("IOReportCopyChannelsInGroup", as: CopyChannels.self),
              let subscribe = symbol("IOReportCreateSubscription", as: Subscribe.self),
              let snapshot = symbol("IOReportCreateSamples", as: Snapshot.self),
              let delta = symbol("IOReportCreateSamplesDelta", as: Delta.self),
              let iterate = symbol("IOReportIterate", as: Iterate.self),
              let channelName = symbol("IOReportChannelGetChannelName", as: ChannelName.self),
              let stateCount = symbol("IOReportStateGetCount", as: StateCount.self),
              let stateName = symbol("IOReportStateGetNameForIndex", as: StateName.self),
              let stateResidency = symbol("IOReportStateGetResidency", as: StateResidency.self),
              let wanted = copyChannels("CPU Stats" as CFString, "CPU Core Performance States" as CFString, 0, 0, 0)?
                  .takeRetainedValue()
        else { return nil }
        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let subscription = subscribe(nil, wanted, &subscribed, 0, nil),
              let channels = subscribed?.takeRetainedValue(),
              let tables = Self.readTables(), !tables.isEmpty
        else { return nil }
        self.subscription = subscription
        self.channels = channels
        self.snapshot = snapshot
        self.delta = delta
        self.iterate = iterate
        self.channelName = channelName
        self.stateCount = stateCount
        self.stateName = stateName
        self.stateResidency = stateResidency
        self.tables = tables
    }

    /// Average MHz per core class, fastest first. Empty until two snapshots exist.
    func sample() -> [Double?] {
        guard let current = snapshot(subscription, channels, nil)?.takeRetainedValue() else { return [] }
        defer { previous = current }
        guard let previous, let diff = delta(previous, current, nil)?.takeRetainedValue() else { return [] }

        // Time per frequency step, summed over the cores of each class. Channels
        // are named after their class and core, such as PCPU0 or MCPU12.
        var classes: [String: [Int64]] = [:]
        iterate(diff) { [self] channel in
            let name = channelName(channel)?.takeUnretainedValue() as String? ?? ""
            // A core's states are DOWN, IDLE, then one "V<n>P<m>" per frequency step.
            let steps = (0..<stateCount(channel)).filter {
                (stateName(channel, $0)?.takeUnretainedValue() as String?)?.hasPrefix("V") == true
            }
            guard name.contains("CPU"), !steps.isEmpty else { return 0 }
            let residency = steps.map { stateResidency(channel, $0) }
            let key = String(name.prefix(4))
            classes[key] = zip(classes[key] ?? residency.map { _ in 0 }, residency).map(+)
            return 0
        }

        return classes.values
            .compactMap { residency -> (top: Double, mhz: Double?)? in
                guard let table = tables[residency.count] else { return nil }
                return (table.last ?? 0, CPUClock.averageMHz(residency: residency, table: table))
            }
            .sorted { $0.top > $1.top }
            .map(\.mhz)
    }

    /// Drops the baseline, so the first sample after a pause only sets a new one.
    func reset() {
        previous = nil
    }

    /// CPU frequency tables from the `pmgr` device, keyed by step count. A count
    /// shared by two different tables is ambiguous and left out.
    private static func readTables() -> [Int: [Double]]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("pmgr"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = properties?.takeRetainedValue() as? [String: Any]
        else { return nil }
        var byCount: [Int: [[Double]]] = [:]
        for (key, value) in dict where key.hasPrefix("voltage-states") && key.hasSuffix("-sram") {
            guard let data = value as? Data, let table = CPUClock.table(from: data) else { continue }
            byCount[table.count, default: []].append(table)
        }
        return byCount.compactMapValues { same in same.allSatisfy { $0 == same[0] } ? same[0] : nil }
    }
}
