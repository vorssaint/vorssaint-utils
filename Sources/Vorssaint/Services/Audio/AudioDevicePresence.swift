// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Audio devices Core Audio still lists although nothing is there to hear
/// them, such as a USB dongle whose headset is switched off. Audio priority
/// treats them as disconnected. Main thread only.
final class AudioDevicePresence {
    static let shared = AudioDevicePresence()

    private struct Entry {
        let name: String
        let uids: [String]
        let present: Bool
    }

    private(set) var absentUIDs: Set<String> = []
    private var entries: [String: Entry] = [:]

    private init() {}

    /// Records a headset's state under a key for its dongle. The first state
    /// a key reports is a baseline: a headset already on when monitoring
    /// starts is not announced.
    func update(key: String, name: String, uids: [String], present: Bool) {
        let previous = entries[key]
        entries[key] = Entry(name: name, uids: uids, present: present)
        publish()
        guard let previous, previous.present != present else { return }
        if present {
            NotchAccessoryService.shared.announceConnected(name: name)
        } else {
            NotchAccessoryService.shared.announceDisconnected(name: name)
        }
    }

    func isPresent(key: String) -> Bool? { entries[key]?.present }

    /// Forgets a dongle that went away or is no longer monitored, which makes
    /// its devices count as present again.
    func remove(key: String) {
        guard entries.removeValue(forKey: key) != nil else { return }
        publish()
    }

    func removeAll() {
        guard !entries.isEmpty else { return }
        entries.removeAll()
        publish()
    }

    private func publish() {
        let absent = Set(entries.values.filter { !$0.present }.flatMap(\.uids))
        guard absent != absentUIDs else { return }
        absentUIDs = absent
        AudioPriorityService.shared.devicePresenceChanged()
    }
}
