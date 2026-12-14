// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit.hid

/// Asks the USB dongles of known wireless headsets (`DongleHeadsetProfile`)
/// whether their headset is on, and reports it to `AudioDevicePresence`, so
/// audio priority falls back while the dongle stays plugged in. Runs only
/// while audio priority is on. Opening the dongle shares it with macOS and
/// needs no permission; anything unreadable leaves the headset selectable.
final class DongleHeadsetMonitor {
    static let shared = DongleHeadsetMonitor()

    private final class Dongle {
        let device: IOHIDDevice
        let profile: DongleHeadsetProfile
        let key: String
        let serial: String?
        let buffer: UnsafeMutablePointer<UInt8>
        let bufferSize: Int
        var filter = DongleHeadsetPresenceFilter()
        var answer: DongleHeadsetReading?
        var asked = false
        var publishedUIDs: [String]?
        var timer: Timer?

        init(device: IOHIDDevice, profile: DongleHeadsetProfile, key: String, serial: String?, bufferSize: Int) {
            self.device = device
            self.profile = profile
            self.key = key
            self.serial = serial
            self.bufferSize = bufferSize
            buffer = .allocate(capacity: bufferSize)
        }

        deinit { buffer.deallocate() }
    }

    private var manager: IOHIDManager?
    private var dongles: [String: Dongle] = [:]
    /// Output reports are synchronous USB transfers; keep them off the main thread.
    private let writes = DispatchQueue(label: "com.vorssaint.dongle-headset", qos: .utility)

    private init() {}

    func setActive(_ active: Bool) {
        active ? start() : stop()
    }

    private func start() {
        guard manager == nil else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching = DongleHeadsetProfile.allCases.flatMap { profile in
            profile.productIDs.map { [kIOHIDVendorIDKey: profile.vendorID, kIOHIDProductIDKey: $0] as CFDictionary }
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        // The monitor is a process-lifetime singleton, so the context outlives the manager.
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context else { return }
            Unmanaged<DongleHeadsetMonitor>.fromOpaque(context).takeUnretainedValue().attach(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            Unmanaged<DongleHeadsetMonitor>.fromOpaque(context).takeUnretainedValue().detach(device)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager
    }

    private func stop() {
        guard let manager else { return }
        self.manager = nil
        for dongle in dongles.values { release(dongle) }
        dongles.removeAll()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        AudioDevicePresence.shared.removeAll()
    }

    private func attach(_ device: IOHIDDevice) {
        guard let vendorID = property(device, kIOHIDVendorIDKey) as? Int,
              let productID = property(device, kIOHIDProductIDKey) as? Int,
              let profile = DongleHeadsetProfile.matching(vendorID: vendorID, productID: productID),
              Self.usagePages(of: device).contains(profile.usagePage) else { return }
        let serial = (property(device, kIOHIDSerialNumberKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let location = property(device, kIOHIDLocationIDKey) as? Int ?? 0
        let key = "\(profile.name)#\(serial.flatMap { $0.isEmpty ? nil : $0 } ?? String(location))"
        guard dongles[key] == nil else { return }
        let size = max(property(device, kIOHIDMaxInputReportSizeKey) as? Int ?? 0, 64)
        let dongle = Dongle(device: device, profile: profile, key: key, serial: serial, bufferSize: size)
        dongles[key] = dongle
        IOHIDDeviceRegisterInputReportCallback(device, dongle.buffer, size, { context, _, _, _, reportID, report, length in
            guard let context else { return }
            let dongle = Unmanaged<Dongle>.fromOpaque(context).takeUnretainedValue()
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            if let reading = dongle.profile.reading(reportID: Int(reportID), bytes: bytes) {
                dongle.answer = reading
            }
        }, Unmanaged.passUnretained(dongle).toOpaque())
        let timer = Timer(timeInterval: profile.pollInterval, repeats: true) { [weak self, weak dongle] _ in
            guard let self, let dongle else { return }
            self.poll(dongle)
        }
        RunLoop.main.add(timer, forMode: .common)
        dongle.timer = timer
        poll(dongle)
    }

    private func detach(_ device: IOHIDDevice) {
        guard let (key, dongle) = dongles.first(where: { $0.value.device === device }) else { return }
        dongles.removeValue(forKey: key)
        release(dongle)
        AudioDevicePresence.shared.remove(key: key)
    }

    private func release(_ dongle: Dongle) {
        dongle.timer?.invalidate()
        dongle.timer = nil
        IOHIDDeviceRegisterInputReportCallback(dongle.device, dongle.buffer, dongle.bufferSize, nil, nil)
    }

    /// Settles the interval that just ended, then asks again.
    private func poll(_ dongle: Dongle) {
        if dongle.asked {
            _ = dongle.filter.consume(dongle.answer ?? dongle.profile.unansweredReading)
            publish(dongle)
        }
        dongle.answer = nil
        dongle.asked = true
        let device = dongle.device
        let query = dongle.profile.query
        writes.async {
            // A failed write gets no answer, the same as an unanswered query.
            _ = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(query[0]), query, query.count)
        }
    }

    /// Reports the settled state with the dongle's current Core Audio
    /// devices, which can appear after the dongle itself.
    private func publish(_ dongle: Dongle) {
        guard let state = dongle.filter.state else { return }
        let siblings = dongles.values.filter { $0.profile == dongle.profile }.count
        let audioUIDs = AppVolumeMixer.shared.outputDevices.map(\.uid)
            + AudioInputDeviceManager.shared.inputDevices.map(\.uid)
        let uids = DongleHeadsetAudioDevice.uids(serial: dongle.serial, product: dongle.profile.name,
                                                 dongleCount: siblings, among: audioUIDs)
        let present = state == .present
        if dongle.publishedUIDs == uids, AudioDevicePresence.shared.isPresent(key: dongle.key) == present { return }
        dongle.publishedUIDs = uids
        AudioDevicePresence.shared.update(key: dongle.key, name: dongle.profile.name, uids: uids, present: present)
    }

    private func property(_ device: IOHIDDevice, _ key: String) -> Any? {
        IOHIDDeviceGetProperty(device, key as CFString)
    }

    private static func usagePages(of device: IOHIDDevice) -> Set<Int> {
        var pages = Set<Int>()
        if let page = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int {
            pages.insert(page)
        }
        if let pairs = IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Any]] {
            for pair in pairs {
                if let page = pair[kIOHIDDeviceUsagePageKey] as? Int { pages.insert(page) }
            }
        }
        return pages
    }
}
