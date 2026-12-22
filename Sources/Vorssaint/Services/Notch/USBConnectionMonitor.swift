// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit

/// Owned by the shared accessory service. Registration, cancellation and
/// delivery are serialized on the main queue. Sensor reads run off that queue.
final class USBConnectionMonitor {
    private var port: IONotificationPortRef?
    private var matches: io_iterator_t = 0
    private var removals: io_iterator_t = 0
    private var pending: USBConnectionDelivery?

    func start(_ deliver: @escaping (UInt64, USBConnection?) -> Void) {
        guard port == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        for event in [kIOTerminatedNotification, kIOFirstMatchNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(port, event, IOServiceMatching("IOUSBHostDevice"),
                { context, iterator in
                    guard let context else { return }
                    Unmanaged<USBConnectionMonitor>.fromOpaque(context).takeUnretainedValue().drain(iterator)
                }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
            guard result == KERN_SUCCESS else {
                if iterator != 0 { IOObjectRelease(iterator) }
                stop()
                return
            }
            if event == kIOFirstMatchNotification { matches = iterator } else { removals = iterator }
            drain(iterator) // Arm silently before enabling delivery, also on wake.
        }
        pending = USBConnectionDelivery(deliver: deliver)
    }

    func stop() {
        pending?.cancelAll()
        pending = nil
        if matches != 0 { IOObjectRelease(matches); matches = 0 }
        if removals != 0 { IOObjectRelease(removals); removals = 0 }
        if let port { IONotificationPortDestroy(port); self.port = nil }
    }

    private func drain(_ iterator: io_iterator_t) {
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            var id: UInt64 = 0
            guard let pending, IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS else { continue }
            if iterator == removals { pending.remove(id) }
            if iterator == matches { pending.insert(id) }
        }
    }
}

/// Keep pending reads scoped to one monitoring session. A registry ID identifies
/// one attachment, even when identical devices share a product name.
final class USBConnectionDelivery {
    private var tasks: [UInt64: Task<Void, Never>] = [:]
    private let read: (UInt64) async -> USBConnection?
    private let deliver: (UInt64, USBConnection?) -> Void

    init(read: @escaping (UInt64) async -> USBConnection? = USBConnection.read,
         deliver: @escaping (UInt64, USBConnection?) -> Void) {
        self.read = read
        self.deliver = deliver
    }

    func insert(_ id: UInt64) {
        guard tasks[id] == nil else { return }
        tasks[id] = Task { @MainActor [weak self, read] in
            guard !Task.isCancelled else { return }
            let connection = await read(id)
            guard !Task.isCancelled, let self else { return }
            self.tasks[id] = nil
            if let connection { self.deliver(id, connection) }
        }
    }

    func remove(_ id: UInt64) {
        tasks.removeValue(forKey: id)?.cancel()
        deliver(id, nil)
    }

    func cancelAll() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
    }
}
