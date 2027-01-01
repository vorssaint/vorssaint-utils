// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import IOKit

/// Reports that the lid or the connected displays may have changed, for as
/// long as it exists. Nothing polls. Main thread only.
final class LidLockMonitor {
    /// AppKit announces a display change before the online list settles.
    private static let displaySettleDelay: TimeInterval = 0.35

    private let onChange: () -> Void
    private var port: IONotificationPortRef?
    private var notification: io_object_t = 0
    private var displayObserver: NSObjectProtocol?

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.displaySettleDelay) { self?.onChange() }
        }
        watchLid()
    }

    deinit {
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        if notification != 0 { IOObjectRelease(notification) }
        if let port { IONotificationPortDestroy(port) }
    }

    private func watchLid() {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return }
        defer { IOObjectRelease(root) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { context, _, _, _ in
            guard let context else { return }
            Unmanaged<LidLockMonitor>.fromOpaque(context).takeUnretainedValue().onChange()
        }, Unmanaged.passUnretained(self).toOpaque(), &notification)
    }
}
