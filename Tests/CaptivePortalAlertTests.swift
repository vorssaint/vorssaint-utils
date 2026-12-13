// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum CaptivePortalAlertTests {
    static func run(expect: (Bool, String) -> Void) {
        leadTests(expect)
        trackerTests(expect)
        reconnectTests(expect)
        demandTests(expect)
        serviceTests(expect)
        stringTests(expect)
    }

    private static func venueNetwork(_ name: String = "A") -> CaptivePortalSupport.Network {
        CaptivePortalSupport.Network(serviceID: name, apiURL: URL(string: "https://portal.example/\(name)")!,
                                     router: "10.0.0.1", address: "10.0.0.2", interfaceName: "en0")
    }

    // MARK: Lead times

    private static func leadTests(_ expect: (Bool, String) -> Void) {
        expect(CaptivePortalAlertSupport.leads(from: nil) == [60, 15], "no stored choice gives the default warnings")
        expect(CaptivePortalAlertSupport.leads(from: "") == [],
               "an empty choice means no warning before the end: it is a choice the user can make")
        expect(CaptivePortalAlertSupport.leads(from: "5, 60,15,60") == [60, 15, 5],
               "choices are read with spaces, each once, longest first")
        expect(CaptivePortalAlertSupport.leads(from: "7,x,-5,0,999999,30") == [30],
               "only the offered times count: anything else is dropped")
        let all = CaptivePortalAlertSupport.leadChoices
        expect(CaptivePortalAlertSupport.leads(from: CaptivePortalAlertSupport.stored(all)) == all,
               "every offered time survives being stored and read back")
        expect(CaptivePortalAlertSupport.stored([5, 60, 60, 12]) == "60,5", "storing keeps the offered times once, longest first")
        expect(CaptivePortalAlertSupport.leadText(minutes: 240, locale: Locale(identifier: "en_US")) == "4h"
               && CaptivePortalAlertSupport.leadText(minutes: 15, locale: Locale(identifier: "en_US")) == "15m",
               "warning times are written as hours or minutes")
    }

    // MARK: Tracker

    private static func trackerTests(_ expect: (Bool, String) -> Void) {
        let a = venueNetwork("A"), b = venueNetwork("B")
        let leads = [60, 15]
        let min = 60.0

        var tracker = CaptivePortalAlertSupport.Tracker()
        expect(tracker.advance(network: nil, remaining: nil, ended: false, leads: leads) == nil, "no reading says nothing")
        expect(tracker.advance(network: a, remaining: 14 * 60 * min, ended: false, leads: leads) == nil,
               "a session far from its end says nothing")
        expect(tracker.advance(network: a, remaining: 59 * min, ended: false, leads: leads) == .warning(lead: 60, remaining: 59 * min),
               "crossing the first chosen time warns once, with the time actually left")
        expect(tracker.advance(network: a, remaining: 58 * min, ended: false, leads: leads) == nil, "the same warning is not repeated")
        expect(tracker.advance(network: a, remaining: 14 * min, ended: false, leads: leads) == .warning(lead: 15, remaining: 14 * min),
               "the next chosen time warns in its turn")
        expect(tracker.advance(network: a, remaining: 13 * min, ended: false, leads: leads) == nil, "and only once")

        // A sleep or a late start can cross several times at once.
        tracker = CaptivePortalAlertSupport.Tracker()
        expect(tracker.advance(network: a, remaining: 10 * min, ended: false, leads: leads) == .warning(lead: 15, remaining: 10 * min),
               "several chosen times reached at once give one warning, the most urgent")
        expect(tracker.advance(network: a, remaining: 9 * min, ended: false, leads: leads) == nil,
               "the longer one that was skipped over is not said afterwards")

        // A renewed session starts over.
        tracker = CaptivePortalAlertSupport.Tracker()
        _ = tracker.advance(network: a, remaining: 59 * min, ended: false, leads: leads)
        expect(tracker.advance(network: a, remaining: 3 * 60 * min, ended: false, leads: leads) == nil,
               "a session that was extended says nothing while it is long")
        expect(tracker.advance(network: a, remaining: 59 * min, ended: false, leads: leads) == .warning(lead: 60, remaining: 59 * min),
               "and is warned about again when it runs down again")

        // A countdown at zero is for the venue's answer to settle.
        tracker = CaptivePortalAlertSupport.Tracker()
        expect(tracker.advance(network: a, remaining: 0, ended: false, leads: leads) == nil,
               "a countdown that ran out is not a warning")

        // The end.
        tracker = CaptivePortalAlertSupport.Tracker()
        _ = tracker.advance(network: a, remaining: 59 * min, ended: false, leads: leads)
        expect(tracker.advance(network: nil, remaining: nil, ended: true, leads: leads) == .ended, "the venue ending the session is announced")
        expect(tracker.advance(network: nil, remaining: nil, ended: false, leads: leads) == nil, "and only once")
        expect(tracker.advance(network: a, remaining: 59 * min, ended: false, leads: leads) == .warning(lead: 60, remaining: 59 * min),
               "a new session after the end is warned about from the start")

        // Another network is another session.
        tracker = CaptivePortalAlertSupport.Tracker()
        _ = tracker.advance(network: a, remaining: 59 * min, ended: false, leads: leads)
        expect(tracker.advance(network: b, remaining: 40 * min, ended: false, leads: leads) == .warning(lead: 60, remaining: 40 * min),
               "what was said about one network does not silence the next")

        // No chosen times: the end is still announced.
        tracker = CaptivePortalAlertSupport.Tracker()
        expect(tracker.advance(network: a, remaining: 5 * min, ended: false, leads: []) == nil, "with no times chosen nothing warns")
        expect(tracker.advance(network: a, remaining: nil, ended: true, leads: []) == .ended, "but the end is still announced")
    }

    // MARK: Reconnect

    private static func reconnectTests(_ expect: (Bool, String) -> Void) {
        let now = ContinuousClock.now
        expect(!CaptivePortalAlertSupport.shouldReconnect(enabled: false, lastReconnect: nil, now: now),
               "switched off, it never reconnects")
        expect(CaptivePortalAlertSupport.shouldReconnect(enabled: true, lastReconnect: nil, now: now), "the first end reconnects")
        expect(!CaptivePortalAlertSupport.shouldReconnect(enabled: true, lastReconnect: now - .seconds(60), now: now),
               "a venue that keeps saying the session is over does not keep cycling the radio")
        expect(CaptivePortalAlertSupport.shouldReconnect(enabled: true, lastReconnect: now - .seconds(601), now: now),
               "after the gap it may reconnect again")

        // The note kept while the app has the radio off.
        let written = Date(timeIntervalSince1970: 1_800_000_000)
        let note = CaptivePortalAlertSupport.marker(interface: "en0", at: written)
        expect(CaptivePortalAlertSupport.interface(fromMarker: note, now: written.addingTimeInterval(30)) == "en0",
               "a fresh note names the interface the app switched off")
        expect(CaptivePortalAlertSupport.interface(fromMarker: note, now: written.addingTimeInterval(601)) == nil,
               "an old note is no longer the app's doing: the radio is not touched on its account")
        expect(CaptivePortalAlertSupport.interface(fromMarker: nil, now: written) == nil
               && CaptivePortalAlertSupport.interface(fromMarker: "garbage", now: written) == nil
               && CaptivePortalAlertSupport.interface(fromMarker: "|1800000000", now: written) == nil
               && CaptivePortalAlertSupport.interface(fromMarker: "en0|soon", now: written) == nil,
               "a missing or malformed note names nothing")
        expect(CaptivePortalAlertSupport.interface(fromMarker: note, now: written.addingTimeInterval(-3600)) == nil,
               "a note from the future, after the clock was set back, is not believed either")
    }

    // MARK: Shared reader

    /// The card and the alert share one reader: it keeps going while either needs it.
    private static func demandTests(_ expect: (Bool, String) -> Void) {
        let started = Counter(), cancelled = Counter()
        let service = CaptivePortalSessionService(readNetwork: { venueNetwork() }, fetch: { _ in
            started.bump()
            while !Task.isCancelled { try? await Task.sleep(nanoseconds: 5_000_000) }
            cancelled.bump()
            return .remaining(900)
        })
        service.setDemand("card", true)
        service.setDemand("alert", true)
        service.refresh()
        expect(spin(until: { started.count == 1 }), "with two owners the request starts")
        service.setDemand("card", false)
        spin()
        expect(cancelled.count == 0, "one owner leaving does not stop a request the other still needs")
        service.setDemand("alert", false)
        expect(spin(until: { cancelled.count == 1 }), "the last owner leaving stops the request on its way")
        service.setDemand("alert", false)
        service.setDemand("never-asked", false)
        spin()
        expect(cancelled.count == 1, "leaving twice, or leaving without having asked, changes nothing")
    }

    // MARK: Service

    private final class Counter {
        private let lock = NSLock()
        private var value = 0
        func bump() { lock.lock(); value += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return value }
    }

    private static func spin(until condition: () -> Bool, timeout: TimeInterval = 3) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !condition(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return condition()
    }

    private static func spin(_ seconds: TimeInterval = 0.1) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func serviceTests(_ expect: (Bool, String) -> Void) {
        // The fake venue's answer is read at the moment it is asked, from the box.
        final class Venue { var answer: CaptivePortalSupport.FetchResult = .remaining(4000) }

        func make(_ network: CaptivePortalSupport.Network = venueNetwork("A"), venue: Venue, fetches: Counter,
                  preferences: @escaping () -> CaptivePortalAlertService.Preferences,
                  posts: @escaping (String, String) -> Void,
                  reconnect: @escaping (String?, @escaping (Bool) -> Void) -> Void,
                  permission: @escaping (@escaping () -> Void) -> Void = { $0() },
                  currentNetwork: (() -> CaptivePortalSupport.Network)? = nil) -> (CaptivePortalAlertService, CaptivePortalSessionService) {
            let session = CaptivePortalSessionService(readNetwork: { currentNetwork?() ?? network }, fetch: { _ in
                fetches.bump()
                return venue.answer
            })
            let service = CaptivePortalAlertService(environment: .init(
                preferences: preferences, session: session, post: posts, reconnect: reconnect,
                strings: { .enUS }, locale: { Locale(identifier: "en_US") },
                requestNotificationPermission: permission))
            return (service, session)
        }

        // A warning is posted once, with the time that is actually left.
        do {
            let venue = Venue(), fetches = Counter()
            var posts: [(String, String)] = []
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [60, 15], reconnect: false) },
                                          posts: { posts.append(($0, $1)) }, reconnect: { _, done in done(true) })
            service.tick()
            expect(spin(until: { session.reading != nil }), "the first look asks the venue")
            service.tick()
            expect(posts.isEmpty, "a session of more than an hour, with 60 and 15 chosen, says nothing yet")
            service.tick(now: .now + .seconds(500))
            expect(posts.count == 1 && posts[0].0 == "Network session ending soon" && posts[0].1.contains("58m"),
                   "an hour before the end it warns, naming the time left")
            service.tick(now: .now + .seconds(560))
            expect(posts.count == 1, "the same warning is not repeated on the next look")
            service.tick(now: .now + .seconds(3200))
            expect(posts.count == 2 && posts[1].1.contains("13m"), "the second chosen time warns in its turn")
        }

        // The end: announced once, and Wi-Fi is cycled only when asked for.
        for (reconnectOn, radio, expectedBody, expectedCycles) in [
            (false, true, "The network says your session is over. Sign in again to get back online.", 0),
            (true, true, "The network says your session is over. Reconnecting Wi-Fi so the login page can appear.", 1),
            (true, false, "The network says your session is over. Sign in again to get back online.", 1),
        ] {
            let venue = Venue(), fetches = Counter()
            var posts: [(String, String)] = []
            var cycled: [String?] = []
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: reconnectOn) },
                                          posts: { posts.append(($0, $1)) },
                                          reconnect: { name, done in cycled.append(name); done(radio) })
            service.tick()
            _ = spin(until: { session.reading != nil })
            venue.answer = .noSession
            session.refresh(now: .now + .seconds(300))
            _ = spin(until: { session.reading == nil })
            service.tick(now: .now + .seconds(301))
            expect(posts.count == 1 && posts[0].0 == "Network session ended" && posts[0].1 == expectedBody,
                   "the end is announced, wording the reconnect only when the radio was really cycled (reconnect \(reconnectOn), radio \(radio))")
            expect(cycled.count == expectedCycles && (cycled.first ?? "en0") == "en0",
                   "Wi-Fi is cycled on the interface the portal was reached on, and only when asked (reconnect \(reconnectOn))")
            service.tick(now: .now + .seconds(330))
            expect(posts.count == 1, "the end is announced once")
        }

        // A second end soon after a reconnect does not cycle the radio again.
        do {
            let venue = Venue(), fetches = Counter()
            var posts: [(String, String)] = []
            var cycles = 0
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: true) },
                                          posts: { posts.append(($0, $1)) }, reconnect: { _, done in cycles += 1; done(true) })
            func endOnce(at seconds: Int64) {
                venue.answer = .remaining(4000)
                session.refresh(now: .now + .seconds(seconds), force: true)
                _ = spin(until: { session.reading != nil })
                venue.answer = .noSession
                session.refresh(now: .now + .seconds(seconds + 50), force: true)
                _ = spin(until: { session.reading == nil })
                service.tick(now: .now + .seconds(seconds + 51))
            }
            service.tick()
            endOnce(at: 0)
            endOnce(at: 200)
            expect(cycles == 1 && posts.count == 2,
                   "a portal that keeps ending the session does not make the radio cycle again within the gap, but each end is still announced")
            endOnce(at: 900)
            expect(cycles == 2 && posts.count == 3, "once the gap has passed the next end cycles the radio again")
        }

        // A countdown that ran out asks the venue at once instead of at the next slot.
        do {
            let venue = Venue(), fetches = Counter()
            venue.answer = .remaining(5)
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: false) },
                                          posts: { _, _ in }, reconnect: { _, done in done(true) })
            service.tick()
            _ = spin(until: { session.reading != nil })
            venue.answer = .unavailable
            let before = fetches.count
            service.tick(now: .now + .seconds(20))
            expect(spin(until: { fetches.count == before + 1 }), "a countdown at zero is checked with the venue without waiting out the interval")
            service.tick(now: .now + .seconds(25))
            spin()
            expect(fetches.count == before + 1, "and only once for that reading")
        }

        // Off means off: nothing is asked and nothing is requested.
        do {
            let venue = Venue(), fetches = Counter()
            var permission = 0
            let (service, _) = make(venue: venue, fetches: fetches,
                                    preferences: { .init(enabled: false, leads: [60], reconnect: true) },
                                    posts: { _, _ in }, reconnect: { _, done in done(true) },
                                    permission: { permission += 1; $0() })
            service.syncWithPreferences()
            service.tick()
            spin()
            expect(fetches.count == 0 && permission == 0, "with the alert off the venue is not asked and no permission is requested")
        }

        // Turning it on asks for permission first, and starts watching only once that is answered.
        do {
            let venue = Venue(), fetches = Counter()
            var enabled = true
            var answer: (() -> Void)?
            var permission = 0
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: enabled, leads: [60], reconnect: false) },
                                          posts: { _, _ in }, reconnect: { _, done in done(true) },
                                          permission: { permission += 1; answer = $0 })
            service.syncWithPreferences()
            service.syncWithPreferences()
            spin()
            expect(permission == 1 && fetches.count == 0 && session.onSessionEnded == nil,
                   "switching it on asks once and, while the question is open, watches nothing: a warning posted then would be dropped")
            answer?()
            expect(spin(until: { session.reading != nil }) && session.onSessionEnded != nil,
                   "once it is answered the alert starts reading the venue and listening for the end")
            enabled = false
            service.syncWithPreferences()
            expect(session.onSessionEnded == nil, "switching it off stops listening for the end")
        }

        // Switched off while the question is still open: nothing starts afterwards.
        do {
            let venue = Venue(), fetches = Counter()
            var enabled = true
            var answer: (() -> Void)?
            let (service, _) = make(venue: venue, fetches: fetches,
                                    preferences: { .init(enabled: enabled, leads: [60], reconnect: false) },
                                    posts: { _, _ in }, reconnect: { _, done in done(true) }, permission: { answer = $0 })
            service.syncWithPreferences()
            enabled = false
            service.syncWithPreferences()
            answer?()
            spin()
            expect(fetches.count == 0, "an answer that arrives after the alert was switched off starts nothing")
        }

        // A venue that keeps answering "zero" is checked once, not on every look.
        do {
            let venue = Venue(), fetches = Counter()
            venue.answer = .remaining(5)
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: false) },
                                          posts: { _, _ in }, reconnect: { _, done in done(true) })
            service.tick()
            _ = spin(until: { session.reading != nil })
            venue.answer = .remaining(0)
            service.tick(now: .now + .seconds(20))
            _ = spin(until: { fetches.count == 2 })
            for step in 2...7 {
                service.tick(now: .now + .seconds(Int64(20 + 10 * step)))
                spin(0.05)
            }
            expect(fetches.count == 2, "answers of zero do not keep re-arming the check: one look at the run-down, then the usual interval")
            venue.answer = .remaining(1)
            session.refresh(now: .now + .seconds(300), force: true)
            _ = spin(until: { (session.reading?.secondsRemaining ?? 0) == 1 })
            let before = fetches.count
            service.tick(now: .now + .seconds(320))
            expect(spin(until: { fetches.count == before + 1 }),
                   "a session that was renewed and runs down again is checked again at zero")
        }

        // A renewal that comes and goes between two looks still gets its check.
        do {
            let venue = Venue(), fetches = Counter()
            venue.answer = .remaining(5)
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: false) },
                                          posts: { _, _ in }, reconnect: { _, done in done(true) })
            service.tick()
            _ = spin(until: { session.reading != nil })
            service.tick(now: .now + .seconds(20))
            _ = spin(until: { fetches.count == 2 })
            // Renewed for five seconds and gone again before the next look, which never sees time left.
            venue.answer = .remaining(5)
            session.refresh(now: .now + .seconds(100), force: true)
            _ = spin(until: { fetches.count == 3 })
            spin(0.1)
            service.tick(now: .now + .seconds(130))
            expect(spin(until: { fetches.count == 4 }),
                   "a renewed session that runs out between two looks is checked at zero as well")
        }

        // The check at zero is per network: one network's spent check does not block the next one's.
        do {
            let venue = Venue(), fetches = Counter()
            venue.answer = .remaining(5)
            var current = venueNetwork("A")
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: false) },
                                          posts: { _, _ in }, reconnect: { _, done in done(true) },
                                          currentNetwork: { current })
            service.tick()
            _ = spin(until: { session.reading != nil })
            venue.answer = .remaining(0)
            service.tick(now: .now + .seconds(20))
            _ = spin(until: { fetches.count == 2 })
            current = venueNetwork("B")
            venue.answer = .remaining(5)
            session.refresh(now: .now + .seconds(100))
            _ = spin(until: { session.reading?.network == current && (session.reading?.secondsRemaining ?? 0) == 5 })
            let before = fetches.count
            service.tick(now: .now + .seconds(130))
            expect(spin(until: { fetches.count == before + 1 }),
                   "a second network that runs out between two looks is checked at zero too, whatever happened on the first")
        }

        // A venue that answers "zero" after the end is not a renewal: the end is still announced.
        do {
            let venue = Venue(), fetches = Counter()
            var posts: [(String, String)] = []
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: false) },
                                          posts: { posts.append(($0, $1)) }, reconnect: { _, done in done(true) })
            service.tick()
            _ = spin(until: { session.reading != nil })
            venue.answer = .noSession
            session.refresh(now: .now + .seconds(300), force: true)
            _ = spin(until: { session.reading == nil })
            venue.answer = .remaining(0)
            session.refresh(now: .now + .seconds(310), force: true)
            _ = spin(until: { session.reading != nil })
            service.tick(now: .now + .seconds(311))
            expect(posts.count == 1 && posts[0].0 == "Network session ended",
                   "an answer of zero seconds after the end does not count as a renewal: the end is still announced")
        }

        // Switching the alert off and on again does not hand the venue another look at the same run-down.
        do {
            let venue = Venue(), fetches = Counter()
            venue.answer = .remaining(5)
            var enabled = true
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: enabled, leads: [], reconnect: false) },
                                          posts: { _, _ in }, reconnect: { _, done in done(true) })
            service.syncWithPreferences()
            _ = spin(until: { session.reading != nil })
            venue.answer = .remaining(0)
            service.tick(now: .now + .seconds(20))
            _ = spin(until: { fetches.count == 2 })
            enabled = false
            service.syncWithPreferences()
            enabled = true
            service.syncWithPreferences()
            spin(0.2)
            expect(fetches.count == 2, "off and on again within the wait does not force another look at a run-down already checked")
            enabled = false
            service.syncWithPreferences()
        }

        // The same end is said once, even if the venue wavers between "no session" and "zero".
        do {
            let venue = Venue(), fetches = Counter()
            var posts: [(String, String)] = []
            var cycles = 0
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: true) },
                                          posts: { posts.append(($0, $1)) }, reconnect: { _, done in cycles += 1; done(true) })
            func answer(_ result: CaptivePortalSupport.FetchResult, at seconds: Int64) {
                venue.answer = result
                session.refresh(now: .now + .seconds(seconds), force: true)
                spin(0.1)
            }
            service.tick()
            _ = spin(until: { session.reading != nil })
            answer(.noSession, at: 100)
            service.tick(now: .now + .seconds(101))
            answer(.remaining(0), at: 200)
            service.tick(now: .now + .seconds(201))
            answer(.noSession, at: 300)
            service.tick(now: .now + .seconds(301))
            expect(posts.count == 1 && cycles == 1, "a venue that goes from no session to zero and back to no session has ended once")
            answer(.remaining(4000), at: 400)
            service.tick(now: .now + .seconds(401))
            answer(.noSession, at: 500)
            service.tick(now: .now + .seconds(501))
            expect(posts.count == 2, "a session that had time left again, and then ended, is a new end")
        }

        // The network that ended is no longer the one the Mac is on: nothing is said, the radio is left alone.
        do {
            let venue = Venue(), fetches = Counter()
            var posts: [(String, String)] = []
            var cycles = 0
            var current = venueNetwork("A")
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: true) },
                                          posts: { posts.append(($0, $1)) },
                                          reconnect: { _, done in cycles += 1; done(true) },
                                          currentNetwork: { current })
            service.tick()
            _ = spin(until: { session.reading != nil })
            venue.answer = .noSession
            session.refresh(now: .now + .seconds(300), force: true)
            _ = spin(until: { session.reading == nil })
            current = venueNetwork("B")
            service.tick(now: .now + .seconds(301))
            expect(posts.isEmpty && cycles == 0,
                   "an end on a network the Mac has since left says nothing and does not cycle the radio of the one it joined")
        }

        // The session was renewed before the alert looked: the end it was told about is history.
        do {
            let venue = Venue(), fetches = Counter()
            var posts: [(String, String)] = []
            var cycles = 0
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: true, leads: [], reconnect: true) },
                                          posts: { posts.append(($0, $1)) }, reconnect: { _, done in cycles += 1; done(true) })
            service.tick()
            _ = spin(until: { session.reading != nil })
            venue.answer = .noSession
            session.refresh(now: .now + .seconds(300), force: true)
            _ = spin(until: { session.reading == nil })
            venue.answer = .remaining(4000)
            session.refresh(now: .now + .seconds(310), force: true)
            _ = spin(until: { session.reading != nil })
            service.tick(now: .now + .seconds(311))
            expect(posts.isEmpty && cycles == 0,
                   "an end followed by a renewed session before the next look is not announced and the radio is left alone")
        }

        // Switched off while the radio is being cycled: the notice is not posted.
        do {
            let venue = Venue(), fetches = Counter()
            var posts: [(String, String)] = []
            var enabled = true
            var finish: ((Bool) -> Void)?
            let (service, session) = make(venue: venue, fetches: fetches,
                                          preferences: { .init(enabled: enabled, leads: [], reconnect: true) },
                                          posts: { posts.append(($0, $1)) },
                                          reconnect: { _, done in finish = done })
            service.tick()
            _ = spin(until: { session.reading != nil })
            venue.answer = .noSession
            session.refresh(now: .now + .seconds(300), force: true)
            _ = spin(until: { session.reading == nil })
            service.tick(now: .now + .seconds(301))
            enabled = false
            finish?(true)
            expect(posts.isEmpty, "a notice for an alert that was switched off while the radio was cycling is not posted")
        }
    }

    // MARK: Strings

    private static func stringTests(_ expect: (Bool, String) -> Void) {
        for language in AppLanguage.allCases {
            let text = FeatureStrings.networkSessionAlert(language)
            let all = [text.alertTitle, text.leadsHeading, text.leadsNone, text.reconnectOption, text.reconnectCaption,
                       text.caption, text.warnTitle, text.warnBodyFormat, text.endedTitle, text.endedBody, text.endedReconnectBody]
            expect(all.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
                   "every session alert string exists in \(language)")
            expect(text.warnBodyFormat.components(separatedBy: "%@").count == 2,
                   "the warning in \(language) has exactly one place for the time left")
            if language != .enUS {
                expect(text.warnTitle != FeatureStrings.networkSessionAlert(.enUS).warnTitle,
                       "the warning title in \(language) is translated")
            }
        }
    }
}
