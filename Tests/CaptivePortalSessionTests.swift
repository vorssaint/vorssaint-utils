// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Network

enum CaptivePortalSessionTests {
    static func run(expect: (Bool, String) -> Void) {
        addressTests(expect)
        responseTests(expect)
        countdownTests(expect)
        refreshPolicyTests(expect)
        serviceSelectionTests(expect)
        serviceTests(expect)
        lifecycleContractTests(expect)
        transportTests(expect)
    }

    // MARK: Which service

    private static func serviceSelectionTests(_ expect: (Bool, String) -> Void) {
        expect(CaptivePortalSupport.candidateServices(leased: ["WIFI", "ETH"], primary: "WIFI", primaryIsTunnel: false,
                                                      order: ["ETH", "WIFI"]) == ["WIFI"],
               "with a lease on the primary service only that one is asked, so a second interface cannot lend its venue's time")
        expect(CaptivePortalSupport.candidateServices(leased: ["WIFI"], primary: "VPN", primaryIsTunnel: true,
                                                      order: ["VPN", "WIFI"]) == ["WIFI"],
               "a VPN that took the default route does not hide the hotel's lease")
        expect(CaptivePortalSupport.candidateServices(leased: ["WIFI", "ETH"], primary: "VPN", primaryIsTunnel: true,
                                                      order: ["ETH", "WIFI"]) == ["ETH", "WIFI"],
               "with a tunnel as the primary service the user's service order decides")
        expect(CaptivePortalSupport.candidateServices(leased: ["B", "A"], primary: "VPN", primaryIsTunnel: true,
                                                      order: []) == ["A", "B"],
               "with no order to go on the choice is at least the same every time")
        expect(CaptivePortalSupport.candidateServices(leased: ["B", "A"], primary: "VPN", primaryIsTunnel: true,
                                                      order: ["B"]) == ["B", "A"],
               "a service the order does not list comes after the ones it does")
        expect(CaptivePortalSupport.candidateServices(leased: ["WIFI"], primary: "ETH", primaryIsTunnel: false,
                                                      order: ["ETH", "WIFI"]).isEmpty,
               "a hand-configured wired primary has no lease, but it is what the traffic uses: the Wi-Fi's venue is not asked for it")
        expect(CaptivePortalSupport.candidateServices(leased: ["WIFI"], primary: nil, primaryIsTunnel: false,
                                                      order: ["WIFI"]).isEmpty,
               "with no primary service nothing is in use, so nothing is asked")
        expect(CaptivePortalSupport.candidateServices(leased: [], primary: "WIFI", primaryIsTunnel: false,
                                                      order: ["WIFI"]).isEmpty,
               "no leases means nothing to ask")
        expect(["utun3", "ppp0", "ipsec0", "tun0", "tap1"].allSatisfy { CaptivePortalSupport.isTunnelInterface($0) },
               "the interfaces VPNs use are tunnels")
        expect(!["en0", "en7", "bridge0", "awdl0", ""].contains { CaptivePortalSupport.isTunnelInterface($0) }
               && !CaptivePortalSupport.isTunnelInterface(nil),
               "Wi-Fi, Ethernet and the like are not tunnels, and no name is not one either")
    }

    private static func data(_ text: String) -> Data { Data(text.utf8) }

    private static func network(router: String? = "10.0.0.1", address: String? = "10.0.0.20",
                                url: String = "https://portal.example/api",
                                service: String = "SVC-1",
                                lease: Date? = Date(timeIntervalSince1970: 1_000_000)) -> CaptivePortalSupport.Network {
        CaptivePortalSupport.Network(serviceID: service, apiURL: URL(string: url)!, router: router, address: address,
                                     leaseStart: lease)
    }

    // MARK: Address

    private static func addressTests(_ expect: (Bool, String) -> Void) {
        expect(CaptivePortalSupport.apiURL(fromOptionData: data("https://hotspot.example.com/?capportapi=1"))?.absoluteString
               == "https://hotspot.example.com/?capportapi=1",
               "the address a hotel network advertises is accepted as it is, query included")
        expect(CaptivePortalSupport.apiURL(fromOptionData: data("https://10.10.3.254/api"))?.host == "10.10.3.254",
               "a portal on the venue's own private address is accepted: that is where most of them live")
        expect(CaptivePortalSupport.apiURL(fromOptionData: data("  https://portal.example/api\0\n"))?.host == "portal.example",
               "padding and a trailing NUL around the option are ignored")
        expect(CaptivePortalSupport.apiURL(fromOptionData: data("HTTPS://Portal.Example/api")) != nil,
               "the scheme is matched without regard to case")
        expect(CaptivePortalSupport.apiURL(fromOptionData: data("http://portal.example/api")) == nil,
               "a plain HTTP address is never fetched")
        expect(CaptivePortalSupport.apiURL(fromOptionData: data("urn:ietf:params:capport:unrestricted")) == nil,
               "the marker for a network with no captive portal is not an address")
        expect(CaptivePortalSupport.apiURL(fromOptionData: data("https://user:secret@portal.example/api")) == nil,
               "an address that carries credentials is refused")
        expect(CaptivePortalSupport.apiURL(fromOptionData: data("https:///api")) == nil,
               "an address with no host is refused")
        expect(CaptivePortalSupport.apiURL(fromOptionData: Data()) == nil,
               "an empty option is refused")
        expect(CaptivePortalSupport.apiURL(fromOptionData: Data([0xFF, 0xFE, 0x00])) == nil,
               "bytes that are not text are refused")
        let long = "https://portal.example/" + String(repeating: "a", count: CaptivePortalSupport.maxURLBytes)
        expect(CaptivePortalSupport.apiURL(fromOptionData: data(long)) == nil,
               "an address longer than the bound is refused")
        expect(CaptivePortalSessionService.serviceIdentifier(fromKey: "State:/Network/Service/ABC-123/DHCP") == "ABC-123",
               "the service identifier is read out of a DHCP state key")
        expect(CaptivePortalSessionService.serviceIdentifier(fromKey: "State:/Network/Service/ABC-123/IPv4") == nil,
               "a state key for another entity is not a DHCP key")
    }

    // MARK: Response

    private static func responseTests(_ expect: (Bool, String) -> Void) {
        // The answer one hotel network gave, kept as received.
        let hotel = """
        {"captive":false,"user-portal-url":"https:\\/\\/hotspot.example.com:8443\\/index.php",
        "can-extend-session":true,"bytes-remaining":999998641149013,"seconds-remaining":44908,
        "venue-info-url":"https:\\/\\/venue.example\\/"}
        """
        expect(CaptivePortalSupport.decode(response: data(hotel)) == .remaining(44_908),
               "a hotel's answer gives the seconds left on the session")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":false,"seconds-remaining":0}"#)) == .remaining(0),
               "an expired session reads as zero, not as missing")

        // The venue answered and reports no session: the line must go.
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":false}"#)) == .noSession,
               "an answer with no time left in it reports no session: not every venue gives one")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":true,"seconds-remaining":600,"user-portal-url":"https://p.example/"}"#)) == .noSession,
               "behind the portal no session has started, so there is no time to show")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":false,"seconds-remaining":-5}"#)) == .noSession,
               "a negative time reports no session")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":false,"seconds-remaining":"600"}"#)) == .noSession,
               "a time sent as text reports no session")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":false,"seconds-remaining":true}"#)) == .noSession,
               "a boolean is not a number of seconds")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":false,"seconds-remaining":99999999999}"#)) == .noSession,
               "a time longer than any session is a sentinel, not a countdown")

        // Not the portal API's document: it says nothing either way, so the line stays as it was.
        expect(CaptivePortalSupport.decode(response: data(#"{"seconds-remaining":600}"#)) == .unavailable,
               "a document without the required captive flag is not the portal API's")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":1,"seconds-remaining":600}"#)) == .unavailable,
               "a captive flag sent as the number 1 is not a boolean, so not the portal API's")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":0,"seconds-remaining":600}"#)) == .unavailable,
               "a captive flag sent as the number 0 is not a boolean either, and must not publish a countdown")
        expect(CaptivePortalSupport.decode(response: data(#"{"captive":"false","seconds-remaining":600}"#)) == .unavailable,
               "a captive flag sent as text is not a boolean")
        expect(CaptivePortalSupport.decode(response: data("not json")) == .unavailable,
               "text that is not JSON says nothing")
        expect(CaptivePortalSupport.decode(response: data("[1,2,3]")) == .unavailable,
               "JSON that is not an object says nothing")
        let padded = #"{"captive":false,"seconds-remaining":60,"x":""#
            + String(repeating: "a", count: CaptivePortalSupport.maxResponseBytes) + #""}"#
        expect(CaptivePortalSupport.decode(response: data(padded)) == .unavailable,
               "an answer past the size bound says nothing")

        expect(CaptivePortalSupport.isAcceptableResponse(status: 200, contentType: "application/captive+json"),
               "the portal API's own type is accepted")
        expect(CaptivePortalSupport.isAcceptableResponse(status: 200, contentType: "application/captive+json; charset=utf-8"),
               "a charset after the type is allowed")
        expect(CaptivePortalSupport.isAcceptableResponse(status: 200, contentType: "application/json"),
               "plain JSON is accepted from portals that do not use the dedicated type")
        expect(!CaptivePortalSupport.isAcceptableResponse(status: 200, contentType: "text/html"),
               "a login page is not an answer")
        expect(!CaptivePortalSupport.isAcceptableResponse(status: 302, contentType: "application/captive+json"),
               "a redirect is not an answer")
        expect(!CaptivePortalSupport.isAcceptableResponse(status: 200, contentType: nil),
               "an answer with no type is refused")
    }

    // MARK: Countdown

    private static func countdownTests(_ expect: (Bool, String) -> Void) {
        let start = ContinuousClock.now
        let reading = CaptivePortalSupport.Reading(network: network(), secondsRemaining: 44_908, receivedAt: start)
        expect(CaptivePortalSupport.remaining(reading, at: start) == 44_908, "the countdown starts at the reported time")
        expect(CaptivePortalSupport.remaining(reading, at: start + .seconds(908)) == 44_000,
               "it runs down with the clock between answers")
        expect(CaptivePortalSupport.remaining(reading, at: start + .seconds(50_000)) == 0,
               "it stops at zero instead of going negative")
        expect(CaptivePortalSupport.remaining(reading, at: start + .seconds(-3600)) == 44_908,
               "an instant before the answer never stretches the session")

        let english = Locale(identifier: "en-US")
        let hours = CaptivePortalSupport.remainingText(44_908, locale: english)
        expect(hours.contains("12") && hours.contains("28"), "12 h 28 m reads with both its hours and minutes (\(hours))")
        let days = CaptivePortalSupport.remainingText(2 * 86_400 + 3 * 3600 + 1200, locale: english)
        expect(days.contains("2") && days.contains("3") && !days.contains("20"),
               "a multi-day session reads in days and hours (\(days))")
        expect(!CaptivePortalSupport.remainingText(45 * 60, locale: english).isEmpty, "minutes alone still read")
        expect(!CaptivePortalSupport.remainingText(10, locale: english).isEmpty, "under a minute still reads")
        expect(CaptivePortalSupport.remainingText(.infinity, locale: english) == CaptivePortalSupport.remainingText(0, locale: english),
               "a non-finite time reads as none left")
    }

    // MARK: Refresh policy

    private static func refreshPolicyTests(_ expect: (Bool, String) -> Void) {
        let a = network(router: "10.0.0.1")
        let sameURLOtherRouter = network(router: "192.168.8.1")
        let now = ContinuousClock.now
        expect(CaptivePortalSupport.shouldFetch(current: a, last: nil, lastAttempt: nil, now: now, inFlight: false),
               "the first look at a network asks straight away")
        expect(!CaptivePortalSupport.shouldFetch(current: a, last: a, lastAttempt: now - .seconds(30), now: now, inFlight: false),
               "the same network is not asked again within the wait")
        expect(CaptivePortalSupport.shouldFetch(current: a, last: a, lastAttempt: now - .seconds(121), now: now, inFlight: false),
               "the same network is asked again once the wait is over")
        expect(CaptivePortalSupport.shouldFetch(current: sameURLOtherRouter, last: a, lastAttempt: now - .seconds(5),
                                                now: now, inFlight: false),
               "a different router behind the same portal address is a different network and is asked at once")
        let renewed = network(router: "10.0.0.1", lease: Date(timeIntervalSince1970: 2_000_000))
        expect(renewed == a, "a renewed lease is the same network: it happens every so often on the very same one")
        expect(CaptivePortalSupport.leaseChanged(from: a, to: renewed), "but a changed lease start is noticed")
        expect(!CaptivePortalSupport.leaseChanged(from: a, to: a) && !CaptivePortalSupport.leaseChanged(from: nil, to: a)
               && !CaptivePortalSupport.leaseChanged(from: a, to: sameURLOtherRouter),
               "an unchanged lease, a first look and a different network are not a lease change")
        expect(CaptivePortalSupport.shouldFetch(current: a, last: a, lastAttempt: now - .seconds(5), now: now, inFlight: false, force: true)
               && !CaptivePortalSupport.shouldFetch(current: a, last: a, lastAttempt: now - .seconds(5), now: now, inFlight: true, force: true),
               "a forced look skips the wait but never doubles up on a request that is still out")
        expect(!CaptivePortalSupport.shouldFetch(current: a, last: nil, lastAttempt: nil, now: now, inFlight: true),
               "nothing is sent while a request is still out")
    }

    // MARK: Service

    /// Holds a fake venue's answer back until the test lets it through.
    private final class Gate {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Never>?
        private var opened = false
        func wait() async {
            await withCheckedContinuation { (next: CheckedContinuation<Void, Never>) in
                lock.lock()
                if opened { lock.unlock(); next.resume() } else { continuation = next; lock.unlock() }
            }
        }
        func open() {
            lock.lock(); opened = true
            let pending = continuation; continuation = nil
            lock.unlock()
            pending?.resume()
        }
    }

    private final class Counter {
        private let lock = NSLock()
        private var value = 0
        func bump() { lock.lock(); value += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return value }
    }

    /// Lets the main run loop run, where the service lands its results.
    private static func spin(for seconds: TimeInterval = 0.15) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func spin(until condition: () -> Bool, timeout: TimeInterval = 3) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !condition(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return condition()
    }

    private static func serviceTests(_ expect: (Bool, String) -> Void) {
        let t0 = ContinuousClock.now

        // A fetched answer is published, and the wait stops a second request.
        do {
            let fetches = Counter()
            var current: CaptivePortalSupport.Network? = network()
            let service = CaptivePortalSessionService(readNetwork: { current }, fetch: { _ in
                fetches.bump(); return .remaining(3600)
            })
            service.refresh(now: t0)
            expect(spin(until: { service.reading != nil }), "an answer from the venue is published as the reading")
            expect(service.reading?.secondsRemaining == 3600 && service.reading?.network == current,
                   "the reading carries the seconds reported and the network they belong to")
            service.refresh(now: t0 + .seconds(10))
            spin()
            expect(fetches.count == 1, "a second look within the wait sends nothing")
            service.refresh(now: t0 + .seconds(130))
            expect(spin(until: { fetches.count == 2 }), "a look after the wait asks again")

            current = nil
            service.refresh(now: t0 + .seconds(140))
            expect(service.reading == nil, "a network that announces no portal API clears the line")
        }

        // The venue answering "no session" takes the line away; failing to ask does not.
        do {
            var next: CaptivePortalSupport.FetchResult = .remaining(1800)
            let service = CaptivePortalSessionService(readNetwork: { network() }, fetch: { _ in next })
            service.refresh(now: t0)
            _ = spin(until: { service.reading != nil })
            next = .unavailable
            service.refresh(now: t0 + .seconds(200))
            spin()
            expect(service.reading?.secondsRemaining == 1800,
                   "a failed or unreadable answer keeps the line counting down")
            next = .noSession
            service.refresh(now: t0 + .seconds(400))
            expect(spin(until: { service.reading == nil }),
                   "an answer that reports no session takes the line away instead of leaving a stale time")
        }

        // Cancelling stops the request on its way and keeps what was read and the wait.
        do {
            let started = Counter()
            let cancelled = Counter()
            let service = CaptivePortalSessionService(readNetwork: { network() }, fetch: { _ in
                started.bump()
                // Stands in for a transfer: it ends only when the task is cancelled.
                while !Task.isCancelled { try? await Task.sleep(nanoseconds: 5_000_000) }
                cancelled.bump()
                return .remaining(900)
            })
            service.refresh(now: t0)
            expect(spin(until: { started.count == 1 }), "the request starts")
            service.cancel()
            expect(spin(until: { cancelled.count == 1 }), "cancel reaches the request that is on its way")
            spin()
            expect(service.reading == nil, "an answer that arrives after cancel is not published")
            service.refresh(now: t0 + .seconds(10))
            spin()
            expect(started.count == 1,
                   "coming back within the wait does not ask the venue again: hiding and showing the card is not a way round the interval")
            service.refresh(now: t0 + .seconds(130))
            expect(spin(until: { started.count == 2 }), "after the wait it asks again")
            service.cancel()
            _ = spin(until: { cancelled.count == 2 })
        }

        // What was read survives a cancel: the countdown runs on its own clock.
        do {
            let service = CaptivePortalSessionService(readNetwork: { network() }, fetch: { _ in .remaining(4000) })
            service.refresh(now: t0)
            _ = spin(until: { service.reading != nil })
            service.cancel()
            expect(service.reading?.secondsRemaining == 4000, "hiding the line keeps the reading, so it is there when the card returns")
        }

        // A different network discards what is shown and what is in flight, even behind the same portal address.
        do {
            let gate = Gate()
            let fetches = Counter()
            var current = network(router: "10.0.0.1")
            let service = CaptivePortalSessionService(readNetwork: { current }, fetch: { _ in
                fetches.bump()
                if fetches.count == 1 { await gate.wait(); return .remaining(111) }
                return .remaining(222)
            })
            service.refresh(now: t0)
            // The first request must really be out before the network changes: which answer a request gets is
            // decided by its place in the order, and two tasks are not guaranteed to start in the order made.
            _ = spin(until: { fetches.count == 1 })
            current = network(router: "192.168.8.1")
            service.refresh(now: t0 + .seconds(5))
            expect(spin(until: { service.reading?.secondsRemaining == 222 }),
                   "the new network is asked at once and its answer is shown")
            gate.open()
            spin()
            expect(service.reading?.secondsRemaining == 222 && service.reading?.network == current,
                   "the old network's late answer does not replace the new network's")

            current = network(router: "172.16.0.1")
            service.refresh(now: t0 + .seconds(10))
            expect(service.reading == nil,
                   "a reading is dropped the moment the network changes, before the new answer is in")

            // Same portal address, router and client address, but a new lease: possibly another venue of the same
            // provider, so the venue is asked at once; the reading stays meanwhile, as on a plain renewal.
            _ = spin(until: { service.reading != nil })
            let count = fetches.count
            current = network(router: "172.16.0.1", lease: Date(timeIntervalSince1970: 2_000_000))
            service.refresh(now: t0 + .seconds(20))
            expect(service.reading != nil, "a renewed lease does not blank the line")
            expect(spin(until: { fetches.count == count + 1 }),
                   "a changed lease asks the venue at once, without waiting out the interval")
        }
    }

    // MARK: Lifecycle

    /// The panel shows one section at a time, so the Network card is built again
    /// each time the user comes back to it. The wait between requests must not
    /// live in the card, or switching tabs would ask the venue again every time.
    private static func lifecycleContractTests(_ expect: (Bool, String) -> Void) {
        let card = (try? String(contentsOfFile: "Sources/Vorssaint/UI/MenuPanel/NetworkSection.swift",
                                encoding: .utf8)) ?? ""
        let panel = (try? String(contentsOfFile: "Sources/Vorssaint/UI/MenuPanel/MenuPanelView.swift",
                                 encoding: .utf8)) ?? ""
        expect(card.contains("CaptivePortalSessionService.shared") && !card.contains("CaptivePortalSessionService()")
               && !card.contains("@StateObject private var session"),
               "the card reads the one shared reader instead of owning one that is rebuilt with it")
        expect(panel.contains("section(for: activeSection, collapsible: false)"),
               "the panel still shows one section at a time, which is why the reader must outlive the card")
        expect(CaptivePortalSessionService.shared === CaptivePortalSessionService.shared,
               "there is a single shared reader")
    }

    // MARK: Transport

    /// A web server on the loopback address that records what it is sent, so the
    /// real request can be checked: its headers, its cookies, whether it follows
    /// a redirect, and whether it stops reading a reply that is too long.
    private final class LocalServer {
        enum Reply: Equatable {
            case json(String, cookie: Bool)
            case status(Int)
            case redirect(String)
            case html
            /// A JSON reply whose body never ends.
            case endless
            /// The same, but of a type the portal API does not use.
            case endlessHTML
            /// Headers of a JSON reply, then nothing at all.
            case hang
        }

        private let listener: NWListener
        private let queue = DispatchQueue(label: "captive-portal-test-server")
        private let lock = NSLock()
        private var heads: [String] = []
        private var streamsEnded = 0
        private var routes: [String: Reply] = [:]
        private(set) var port: UInt16 = 0

        init?() {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
            guard let listener = try? NWListener(using: parameters) else { return nil }
            self.listener = listener
            let ready = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
            listener.newConnectionHandler = { [unowned self] in self.handle($0) }
            listener.start(queue: queue)
            guard ready.wait(timeout: .now() + 3) == .success, let port = listener.port?.rawValue else { return nil }
            self.port = port
        }

        func stop() { listener.cancel() }

        func route(_ path: String, _ reply: Reply) {
            lock.lock(); routes[path] = reply; lock.unlock()
        }

        func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }

        /// The heads of the requests received, lower-cased.
        var requests: [String] { lock.lock(); defer { lock.unlock() }; return heads }
        var streamsStopped: Int { lock.lock(); defer { lock.unlock() }; return streamsEnded }

        private func handle(_ connection: NWConnection) {
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [unowned self] data, _, _, _ in
                guard let data, let head = String(data: data, encoding: .utf8) else { return connection.cancel() }
                self.lock.lock()
                self.heads.append(head.lowercased())
                let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                let reply = self.routes[path] ?? .status(404)
                self.lock.unlock()
                self.send(reply, on: connection)
            }
        }

        private func send(_ reply: Reply, on connection: NWConnection) {
            func response(_ status: String, _ headers: [String], _ body: String) -> Data {
                var text = "HTTP/1.1 \(status)\r\n" + headers.joined(separator: "\r\n")
                text += "\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n" + body
                return Data(text.utf8)
            }
            let type = "Content-Type: application/captive+json"
            switch reply {
            case .json(let body, let cookie):
                let extra = cookie ? ["Set-Cookie: session=abc; Path=/"] : []
                connection.send(content: response("200 OK", [type] + extra, body), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            case .status(let code):
                connection.send(content: response("\(code) Status", [type], "{}"), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            case .redirect(let target):
                connection.send(content: response("302 Found", ["Location: \(target)"], ""), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            case .html:
                connection.send(content: response("200 OK", ["Content-Type: text/html"], #"{"captive":false,"seconds-remaining":60}"#),
                                completion: .contentProcessed { _ in connection.cancel() })
            case .hang:
                let head = Data("HTTP/1.1 200 OK\r\n\(type)\r\nContent-Length: 100\r\n\r\n".utf8)
                connection.send(content: head, completion: .contentProcessed { _ in })
            case .endless, .endlessHTML:
                let contentType = reply == .endlessHTML ? "Content-Type: text/html" : type
                let head = Data("HTTP/1.1 200 OK\r\n\(contentType)\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n".utf8)
                connection.send(content: head, completion: .contentProcessed { [unowned self] _ in self.stream(on: connection) })
            }
        }

        /// Sends 1 KB chunks until the other side goes away, and notes when it does.
        private func stream(on connection: NWConnection) {
            let body = String(repeating: "x", count: 1024)
            let chunk = Data("400\r\n\(body)\r\n".utf8)
            connection.send(content: chunk, completion: .contentProcessed { [unowned self] error in
                if error != nil {
                    self.lock.lock(); self.streamsEnded += 1; self.lock.unlock()
                    connection.cancel()
                } else {
                    self.queue.asyncAfter(deadline: .now() + 0.002) { self.stream(on: connection) }
                }
            })
        }
    }

    private static func fetch(_ url: URL) -> CaptivePortalSupport.FetchResult? {
        var result: CaptivePortalSupport.FetchResult?
        Task { result = await CaptivePortalSessionService.fetchSession(from: url) }
        return spin(until: { result != nil }, timeout: 8) ? result : nil
    }

    /// Starts the real fetch, cancels its task after `delay`, and reports how long it took to give up.
    private static func fetchCancelled(_ url: URL, after delay: TimeInterval) -> (CaptivePortalSupport.FetchResult?, TimeInterval) {
        var result: CaptivePortalSupport.FetchResult?
        let task = Task { result = await CaptivePortalSessionService.fetchSession(from: url) }
        spin(for: delay)
        let cancelledAt = Date()
        task.cancel()
        _ = spin(until: { result != nil }, timeout: 4)
        return (result, Date().timeIntervalSince(cancelledAt))
    }

    private static func transportTests(_ expect: (Bool, String) -> Void) {
        guard let server = LocalServer() else {
            expect(false, "a local web server can be started for the transport checks")
            return
        }
        defer { server.stop() }
        let good = #"{"captive":false,"seconds-remaining":1234}"#

        // What the request is and says.
        server.route("/api", .json(good, cookie: false))
        expect(fetch(server.url("/api")) == .remaining(1234), "the real request reads the seconds from a portal answer")
        let head = server.requests.first ?? ""
        expect(head.hasPrefix("get /api "), "the request is a plain GET of the advertised path")
        expect(head.contains("user-agent: captive-portal-client\r\n"),
               "the request names itself with the generic user agent, not the app or the system")
        expect(head.contains("accept: application/captive+json\r\n"), "the request asks for the portal API's media type")
        expect(!head.contains("cookie:") && !head.contains("authorization:"), "the request carries no cookie or credential")

        // Nothing the venue sets is kept for the next request.
        server.route("/cookie", .json(good, cookie: true))
        _ = fetch(server.url("/cookie"))
        _ = fetch(server.url("/cookie"))
        let cookieRequests = server.requests.filter { $0.hasPrefix("get /cookie ") }
        expect(cookieRequests.count == 2 && cookieRequests.allSatisfy { !$0.contains("cookie:") },
               "a cookie the venue sets is not sent back on the next request")

        // A redirect is not followed, wherever it points.
        server.route("/redirect", .redirect(server.url("/target").absoluteString))
        server.route("/target", .json(good, cookie: false))
        expect(fetch(server.url("/redirect")) == .unavailable, "a redirect is an answer that says nothing")
        expect(!server.requests.contains { $0.hasPrefix("get /target ") }, "the place a redirect points at is never requested")

        // Replies that are not the portal API's.
        server.route("/html", .html)
        expect(fetch(server.url("/html")) == .unavailable, "a reply of another type says nothing, even with the right words in it")
        expect(fetch(server.url("/missing")) == .unavailable, "an error status says nothing")

        // A reply that never ends is cut off, and the transfer with it.
        server.route("/endless", .endless)
        expect(fetch(server.url("/endless")) == .unavailable, "a reply longer than the limit says nothing")
        expect(spin(until: { server.streamsStopped == 1 }, timeout: 3),
               "the transfer of a reply cut off for its length ends with the request instead of running on in the background")
        // Cancelling the task reaches the real request: it gives up at once instead of waiting out its timeout.
        server.route("/hang", .hang)
        let (hung, took) = fetchCancelled(server.url("/hang"), after: 0.4)
        expect(hung == .unavailable && took < 2,
               "cancelling the task ends a real request that is waiting for a reply that never comes, well inside the timeout")
        server.route("/endless-html", .endlessHTML)
        expect(fetch(server.url("/endless-html")) == .unavailable, "an endless reply of the wrong type says nothing")
        expect(spin(until: { server.streamsStopped == 2 }, timeout: 3),
               "the transfer of a reply turned away for its type ends with the request too")
    }
}
