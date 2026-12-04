// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import EventKit
import Foundation

/// EventKit can wait for calaccessd. Keep that wait off the main thread and
/// collapse refreshes during a stalled read into one fresh status check.
final class CalendarPermissionReader {
    private let queue = DispatchQueue(label: "com.vorssaint.calendar-permission", qos: .utility)
    private let readStatus: () -> EKAuthorizationStatus
    private var reading = false
    private var pending: ((EKAuthorizationStatus) -> Void)?

    init(readStatus: @escaping () -> EKAuthorizationStatus = { EKEventStore.authorizationStatus(for: .event) }) {
        self.readStatus = readStatus
    }

    /// Called on the main thread. Only the latest requested result is published.
    func refresh(_ publish: @escaping (EKAuthorizationStatus) -> Void) {
        guard !reading else { pending = publish; return }
        reading = true
        queue.async {
            let status = self.readStatus()
            DispatchQueue.main.async {
                self.reading = false
                if let pending = self.pending {
                    self.pending = nil
                    self.refresh(pending)
                } else {
                    publish(status)
                }
            }
        }
    }
}
