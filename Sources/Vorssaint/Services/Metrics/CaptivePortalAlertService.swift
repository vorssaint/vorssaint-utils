// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Optional notifications about the venue's session: a warning at the times the
/// user chose before it ends, and a notice when the venue says it is over, with
/// Wi-Fi optionally turned off and on so the login page can come back.
///
/// Off by default. While it is on it keeps the shared session reader running,
/// so the venue's portal is asked in the background, once every two minutes at
/// most, whether or not the Network card is open. Turning it off, or turning
/// the Network feature off, stops all of it.
final class CaptivePortalAlertService {
    /// How often the countdown is looked at. The venue itself is asked far less
    /// often (`CaptivePortalSupport.minimumRefreshInterval`).
    static let tickInterval: TimeInterval = 30

    private static let demandOwner = "session-alert"

    struct Preferences: Equatable {
        var enabled: Bool
        var leads: [Int]
        var reconnect: Bool

        static func read(from defaults: UserDefaults, networkAvailable: Bool) -> Preferences {
            Preferences(enabled: defaults.bool(forKey: DefaultsKey.monitorAlertNetSession) && networkAvailable,
                        leads: CaptivePortalAlertSupport.leads(
                            from: defaults.string(forKey: DefaultsKey.monitorAlertNetSessionLeads)),
                        reconnect: defaults.bool(forKey: DefaultsKey.monitorAlertNetSessionReconnect))
        }
    }

    /// What the alert needs from its surroundings, so a test can stand in for
    /// the venue, the notifications and the radio.
    struct Environment {
        var preferences: () -> Preferences
        var session: CaptivePortalSessionService
        var post: (_ title: String, _ body: String) -> Void
        var reconnect: (_ interfaceName: String?, _ completion: @escaping (Bool) -> Void) -> Void
        var strings: () -> NetworkSessionAlertStrings
        var locale: () -> Locale
        /// Asks for notification permission and calls back once it is answered.
        var requestNotificationPermission: (_ answered: @escaping () -> Void) -> Void
    }

    private let environment: Environment
    private var timer: Timer?
    private var tracker = CaptivePortalAlertSupport.Tracker()
    private var endedNetwork: CaptivePortalSupport.Network?
    private var endedEpoch = 0
    /// The session epoch whose end was last announced.
    private var announcedEpoch: Int?
    private var lastReconnect: ContinuousClock.Instant?
    /// The reading whose running out the venue has already been asked about.
    private var zeroCheckedReading: ContinuousClock.Instant?
    private var wasEnabled = false

    init(environment: Environment) {
        self.environment = environment
    }

    /// Starts or stops the watching to match the preferences. Call from the
    /// main thread whenever they or the Network feature change.
    func syncWithPreferences() {
        let enabled = environment.preferences().enabled
        guard enabled != wasEnabled else { return }
        wasEnabled = enabled
        if enabled {
            // Watching starts once the permission question is answered: a
            // warning posted while it is open would be dropped, and the
            // warning's time would be spent.
            environment.requestNotificationPermission { [weak self] in self?.beginWatching() }
        } else {
            timer?.invalidate()
            timer = nil
            environment.session.setDemand(Self.demandOwner, false)
            environment.session.onSessionEnded = nil
            tracker = CaptivePortalAlertSupport.Tracker()
            endedNetwork = nil
        }
    }

    private func beginWatching() {
        guard wasEnabled, timer == nil, environment.preferences().enabled else { return }
        environment.session.setDemand(Self.demandOwner, true)
        listenForEnd()
        tick()
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// One look at the countdown. Internal so tests can drive it.
    func tick(now: ContinuousClock.Instant = .now) {
        let preferences = environment.preferences()
        guard preferences.enabled else {
            syncWithPreferences()
            return
        }
        let session = environment.session
        listenForEnd()
        session.refresh(now: now)
        // A countdown that ran out is checked with the venue at once, rather
        // than at the next two-minute slot. Once per reading that the venue
        // reported with time left, whether or not a look saw it in between; a
        // venue that keeps answering "zero" is never asked again for it.
        if let reading = session.reading, reading.secondsRemaining > 0,
           CaptivePortalSupport.remaining(reading, at: now) <= 0,
           zeroCheckedReading != reading.receivedAt {
            zeroCheckedReading = reading.receivedAt
            session.refresh(now: now, force: true)
        }
        var ended = endedNetwork
        endedNetwork = nil
        let reading = session.reading
        // A session that has time left again was renewed since the venue said it
        // was over: that end is history and nothing is to be said or cycled for it.
        // A reading of zero is not a renewal.
        if let reading, CaptivePortalSupport.remaining(reading, at: now) > 0 { ended = nil }
        // The same end is said once: an answer of "zero" in between does not make
        // a new session, so a second "no session" after it is the old end again.
        if ended != nil, endedEpoch == announcedEpoch { ended = nil }
        let remaining = reading.map { CaptivePortalSupport.remaining($0, at: now) }
        let event = tracker.advance(network: reading?.network ?? ended, remaining: remaining,
                                    ended: ended != nil, leads: preferences.leads)
        switch event {
        case .warning(_, let left)?:
            let strings = environment.strings()
            let text = CaptivePortalSupport.remainingText(left, locale: environment.locale())
            environment.post(strings.warnTitle, String(format: strings.warnBodyFormat, text))
        case .ended?:
            announcedEpoch = endedEpoch
            // Said only while still on the network that ended: after moving on
            // there is nothing to tell, and the radio now belongs to another one.
            guard let ended, session.currentNetwork == ended else { return }
            announceEnd(on: ended, reconnect: preferences.reconnect, now: now)
        case nil:
            break
        }
    }

    /// Idempotent: the session reader calls this back when the venue ends the
    /// session it was counting.
    private func listenForEnd() {
        environment.session.onSessionEnded = { [weak self] network in
            guard let self else { return }
            self.endedNetwork = network
            self.endedEpoch = self.environment.session.sessionEpoch
        }
    }

    private func announceEnd(on network: CaptivePortalSupport.Network?, reconnect: Bool,
                             now: ContinuousClock.Instant) {
        let strings = environment.strings()
        guard CaptivePortalAlertSupport.shouldReconnect(enabled: reconnect, lastReconnect: lastReconnect, now: now) else {
            environment.post(strings.endedTitle, strings.endedBody)
            return
        }
        // Counted as soon as it is tried, so a failing radio is not retried in a loop.
        lastReconnect = now
        environment.reconnect(network?.interfaceName) { [weak self] cycled in
            // The radio is back on either way; only the notice depends on the
            // alert still being switched on.
            guard let self, self.environment.preferences().enabled else { return }
            let strings = self.environment.strings()
            self.environment.post(strings.endedTitle, cycled ? strings.endedReconnectBody : strings.endedBody)
        }
    }
}
