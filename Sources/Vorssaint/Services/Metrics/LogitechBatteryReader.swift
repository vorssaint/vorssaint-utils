// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit.hid

/// Reads the battery of Logitech mice and keyboards that macOS cannot see:
/// devices behind a LIGHTSPEED or Unifying receiver, or plugged in by cable,
/// report their charge only over Logitech's HID++ protocol. The protocol rules
/// live in LogitechHIDPPSupport; this type only moves bytes.
///
/// Reads are throttled, and a device that stops answering (asleep, switched
/// off) keeps its last reading for a while, so a short nap does not make it
/// vanish from the menu bar.
final class LogitechBatteryReader {
    static let shared = LogitechBatteryReader()

    private struct SlotProfile {
        var batteryFeature: LogitechHIDPPSupport.Feature
        var batteryIndex: UInt8
        var name: String
        var kind: PeripheralBatteryKind
    }

    private let lock = NSLock()
    private let refreshInterval: TimeInterval = 60
    private let staleLimit: TimeInterval = 30 * 60
    private let transactionTimeout: TimeInterval = 0.3
    private var lastRefreshAt: TimeInterval = -.greatestFiniteMagnitude
    private var readings: [String: (device: PeripheralBatteryDevice, at: TimeInterval)] = [:]
    private var profiles: [String: SlotProfile] = [:]

    func devices(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> [PeripheralBatteryDevice] {
        lock.lock()
        defer { lock.unlock() }
        if now - lastRefreshAt >= refreshInterval {
            lastRefreshAt = now
            refresh(now: now)
        }
        readings = readings.filter { now - $0.value.at < staleLimit }
        return readings.values.map(\.device)
    }

    // MARK: - Discovery

    private func refresh(now: TimeInterval) {
        for device in hidppDevices() {
            let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String
            let location = (IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? NSNumber)?.intValue ?? 0
            let slots = LogitechHIDPPSupport.isReceiver(productName: product)
                ? LogitechHIDPPSupport.receiverSlots
                : [LogitechHIDPPSupport.directDeviceIndex]
            guard let channel = HIDPPChannel(device: device, timeout: transactionTimeout) else { continue }
            for slot in slots {
                let id = "Logitech:\(location):\(slot)"
                if let reading = read(slot: slot, id: id, fallbackName: product, over: channel) {
                    readings[id] = (reading, now)
                }
            }
            channel.close()
        }
    }

    private func hidppDevices() -> [IOHIDDevice] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: LogitechHIDPPSupport.vendorID] as CFDictionary)
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        // Only the vendor interface carrying the long HID++ report.
        return set.filter { device in
            let pairs = IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Any]] ?? []
            return pairs.contains {
                PeripheralBatterySupport.int(from: $0[kIOHIDDeviceUsagePageKey]) == LogitechHIDPPSupport.vendorUsagePage
                    && PeripheralBatterySupport.int(from: $0[kIOHIDDeviceUsageKey]) == 2
            }
        }
    }

    // MARK: - Per device

    private func read(slot: UInt8, id: String, fallbackName: String?,
                      over channel: HIDPPChannel) -> PeripheralBatteryDevice? {
        let profile: SlotProfile
        if let cached = profiles[id] {
            profile = cached
        } else {
            guard let fresh = makeProfile(slot: slot, fallbackName: fallbackName, over: channel) else { return nil }
            profiles[id] = fresh
            profile = fresh
        }
        let request = LogitechHIDPPSupport.request(
            deviceIndex: slot, featureIndex: profile.batteryIndex,
            function: profile.batteryFeature == .unifiedBattery ? 1 : 0)
        guard case .success(let payload)? = channel.send(request) else { return nil }
        let percent = profile.batteryFeature == .unifiedBattery
            ? LogitechHIDPPSupport.unifiedBatteryPercent(from: payload)
            : LogitechHIDPPSupport.batteryStatusPercent(from: payload)
        guard let percent else { return nil }
        return PeripheralBatteryDevice(id: id, name: profile.name, percent: percent, kind: profile.kind)
    }

    private func makeProfile(slot: UInt8, fallbackName: String?, over channel: HIDPPChannel) -> SlotProfile? {
        var battery: (LogitechHIDPPSupport.Feature, UInt8)?
        for feature in [LogitechHIDPPSupport.Feature.unifiedBattery, .batteryStatus] {
            // An empty slot or a sleeping device fails the first lookup; stop there.
            guard case .success(let payload)? = channel.send(
                LogitechHIDPPSupport.featureLookupRequest(deviceIndex: slot, feature: feature)) else { return nil }
            if let index = LogitechHIDPPSupport.featureIndex(from: payload) {
                battery = (feature, index)
                break
            }
        }
        guard let battery else { return nil }

        var name = fallbackName ?? "Logitech device"
        var kind = PeripheralBatterySupport.kind(product: name, primaryUsagePage: nil,
                                                 primaryUsage: nil, usagePairs: [])
        if case .success(let payload)? = channel.send(
            LogitechHIDPPSupport.featureLookupRequest(deviceIndex: slot, feature: .deviceName)),
           let nameIndex = LogitechHIDPPSupport.featureIndex(from: payload) {
            if let read = readName(slot: slot, featureIndex: nameIndex, over: channel) { name = read }
            if case .success(let type)? = channel.send(
                LogitechHIDPPSupport.request(deviceIndex: slot, featureIndex: nameIndex, function: 2)),
               let first = type.first {
                kind = LogitechHIDPPSupport.kind(fromDeviceType: first)
            }
        }
        return SlotProfile(batteryFeature: battery.0, batteryIndex: battery.1, name: name, kind: kind)
    }

    private func readName(slot: UInt8, featureIndex: UInt8, over channel: HIDPPChannel) -> String? {
        guard case .success(let count)? = channel.send(
            LogitechHIDPPSupport.request(deviceIndex: slot, featureIndex: featureIndex, function: 0)),
              let length = count.first.map(Int.init), length > 0 else { return nil }
        var chunks: [[UInt8]] = []
        var offset = 0
        while offset < length {
            guard case .success(let chunk)? = channel.send(LogitechHIDPPSupport.request(
                deviceIndex: slot, featureIndex: featureIndex, function: 1, params: [UInt8(offset)])),
                  !chunk.isEmpty else { break }
            chunks.append(chunk)
            offset += chunk.count
        }
        return LogitechHIDPPSupport.name(fromChunks: chunks, length: length)
    }
}

/// One open HID++ interface. Replies arrive through an input-report callback
/// serviced on a private run loop mode of the calling thread, so a request
/// waits at most `timeout` without blocking other run loop sources.
private final class HIDPPChannel {
    private static let mode = "com.vorssaint.logitech-hidpp" as CFString

    private let device: IOHIDDevice
    private let timeout: TimeInterval
    private let runLoop: CFRunLoop
    private let buffer: UnsafeMutablePointer<UInt8>
    private let bufferLength = 64
    private var reports: [[UInt8]] = []
    private var closed = false

    init?(device: IOHIDDevice, timeout: TimeInterval) {
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        self.device = device
        self.timeout = timeout
        self.runLoop = CFRunLoopGetCurrent()
        self.buffer = .allocate(capacity: bufferLength)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferLength, { context, result, _, _, reportID, report, length in
            guard result == kIOReturnSuccess, let context, length > 0 else { return }
            let channel = Unmanaged<HIDPPChannel>.fromOpaque(context).takeUnretainedValue()
            var bytes = Array(UnsafeBufferPointer(start: report, count: length))
            // Keep the report id in front, as the protocol helper expects.
            if bytes.first != UInt8(truncatingIfNeeded: reportID) {
                bytes.insert(UInt8(truncatingIfNeeded: reportID), at: 0)
            }
            channel.reports.append(bytes)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, runLoop, Self.mode)
    }

    deinit { close(); buffer.deallocate() }

    func send(_ request: [UInt8]) -> LogitechHIDPPSupport.Reply? {
        guard !closed else { return nil }
        reports.removeAll()
        let status = request.withUnsafeBufferPointer { pointer in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(request[0]),
                                 pointer.baseAddress!, pointer.count)
        }
        guard status == kIOReturnSuccess else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            _ = CFRunLoopRunInMode(CFRunLoopMode(Self.mode), 0.02, true)
            while !reports.isEmpty {
                if let reply = LogitechHIDPPSupport.reply(to: request, from: reports.removeFirst()) {
                    return reply
                }
            }
        }
        return nil
    }

    func close() {
        guard !closed else { return }
        closed = true
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferLength, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(device, runLoop, Self.mode)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }
}
