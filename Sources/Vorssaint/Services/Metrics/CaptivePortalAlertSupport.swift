// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The decisions behind the "session ending" alert, kept apart from the timer,
/// the notifications and Wi-Fi so they can be tested. The inputs are the
/// readings of `CaptivePortalSupport`: how long the venue says the session
/// lasts, and whether it has said the session is over.
enum CaptivePortalAlertSupport {
    /// The warning times offered in Settings, in minutes before the end.
    static let leadChoices = [240, 120, 60, 30, 15, 10, 5]

    static let defaultLeads = "60,15"

    /// Once the venue reports the session over and Wi-Fi was turned off and on
    /// for it, do not do that again for this long, whatever the venue says: a
    /// portal that keeps answering "no session" must not keep cycling the radio.
    static let minimumReconnectGap: Duration = .seconds(600)

    // MARK: Lead times

    /// The warning times in a stored preference: a comma list of minutes. Only
    /// the offered choices count, each once, longest first. A missing value is
    /// the default; a present value that names none of them means no warning
    /// before the end, which is a choice the user can make.
    static func leads(from stored: String?) -> [Int] {
        guard let stored else { return leads(from: defaultLeads) }
        let minutes = Set(stored.split(separator: ",").compactMap {
            Int($0.trimmingCharacters(in: .whitespaces))
        })
        return leadChoices.filter(minutes.contains)
    }

    static func stored(_ leads: [Int]) -> String {
        let minutes = Set(leads)
        return leadChoices.filter(minutes.contains).map(String.init).joined(separator: ",")
    }

    /// "4h", "30m", "1h 30m", in the app's language: a unit that is zero is left out.
    static func leadText(minutes: Int, locale: Locale) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.hour, .minute]
        formatter.zeroFormattingBehavior = .dropAll
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: TimeInterval(minutes) * 60) ?? ""
    }

    // MARK: Tracker

    /// What the alert has already said about the session it is watching, so each
    /// warning is said once and a session that is renewed starts over.
    struct Tracker: Equatable {
        enum Event: Equatable {
            /// `lead` is the chosen time that was reached, `remaining` how long
            /// is actually left: the two differ after a sleep or a late start.
            case warning(lead: Int, remaining: TimeInterval)
            case ended
        }

        private var network: CaptivePortalSupport.Network?
        private var fired: Set<Int> = []

        /// One step. `remaining` is the countdown of the venue's last reading, or
        /// nil when there is none; `ended` is true when the venue has just said
        /// the session it was counting is over.
        mutating func advance(network: CaptivePortalSupport.Network?, remaining: TimeInterval?,
                              ended: Bool, leads: [Int]) -> Event? {
            if network != self.network {
                // Another network is another session: nothing said about the
                // old one applies, and nothing is carried to the new one.
                self.network = network
                fired = []
            }
            if ended {
                fired = []
                return .ended
            }
            // A countdown that ran out says nothing to warn about: the venue's
            // answer, which the caller is asking for, decides what happened.
            guard let remaining, remaining > 0 else { return nil }
            // A lead the session is no longer inside (it was renewed or
            // extended) can be said again when it is reached again.
            fired = fired.filter { TimeInterval($0) * 60 >= remaining }
            let due = leads.filter { TimeInterval($0) * 60 >= remaining && !fired.contains($0) }
            // Several can be due at once after a sleep or a late start. Only the
            // most urgent is worth saying, and the longer ones count as said.
            guard let urgent = due.min() else { return nil }
            fired.formUnion(due)
            return .warning(lead: urgent, remaining: remaining)
        }
    }

    // MARK: Interrupted reconnect

    /// How long a note that the app switched Wi-Fi off stays believable. After
    /// that the radio is whatever the user made it, and is not touched.
    static let markerLifetime: TimeInterval = 600

    /// The note kept while the app has the radio off: the interface and when.
    static func marker(interface: String, at date: Date) -> String {
        "\(interface)|\(Int(date.timeIntervalSince1970))"
    }

    /// The interface a note names, if it is well formed and recent enough to
    /// still be the app's doing; nil otherwise.
    static func interface(fromMarker marker: String?, now: Date) -> String? {
        guard let marker, let bar = marker.lastIndex(of: "|"),
              let written = TimeInterval(marker[marker.index(after: bar)...]) else { return nil }
        let name = String(marker[..<bar])
        let age = now.timeIntervalSince1970 - written
        return !name.isEmpty && age >= -60 && age <= markerLifetime ? name : nil
    }

    // MARK: Reconnect

    /// Whether to turn Wi-Fi off and on after the venue ended the session.
    static func shouldReconnect(enabled: Bool, lastReconnect: ContinuousClock.Instant?,
                                now: ContinuousClock.Instant) -> Bool {
        guard enabled else { return false }
        guard let lastReconnect else { return true }
        return lastReconnect.duration(to: now) >= minimumReconnectGap
    }
}
