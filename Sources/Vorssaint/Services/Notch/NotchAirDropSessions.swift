// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Keeps every AirDrop send alive until its own delegate callback. A second
/// drop while the first recipient picker is open must not replace the first:
/// its late completion or cancellation would otherwise release the second.
final class NotchAirDropSessions<Service: AnyObject> {
    private var active: [ObjectIdentifier: Service] = [:]

    var count: Int { active.count }

    func retain(_ service: Service) { active[ObjectIdentifier(service)] = service }

    /// Releases only the service that finished; any other send stays retained.
    func release(_ service: Service) { active[ObjectIdentifier(service)] = nil }

    func contains(_ service: Service) -> Bool { active[ObjectIdentifier(service)] != nil }
}
