// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

enum ExitCountryTests {
    static func run(_ suite: TestSuite) {
        func parse(_ text: String) -> ExitCountry? { ExitCountry(trace: Data(text.utf8)) }
        let country = parse("ip=192.0.2.1\r\ncolo=FRA\r\nloc=BY\r\n")
        suite.expect(country?.code == "BY" && country?.flag == "🇧🇾", "the flag uses loc, never colo or the IP")
        suite.expect(country?.name(in: .enUS) == "Belarus", "country names use the selected language")
        suite.expect(parse("loc=HK")?.flag == "🇭🇰", "a territory can have its own exit flag")
        for input in ["", "loc=XX", "loc=ZZ", "loc=T1", "loc=EU", "loc=EZ", "loc=UN", "loc=QO",
                      "loc=DE\nloc=FR", "loc=de", "loc=USA",
                      "otherloc=DE", "loc=DE ", "loc=ÜS", "loc=DE\n" + String(repeating: "X", count: 4096)] {
            suite.expect(parse(input) == nil, "invalid, ambiguous and oversized country fields fail closed")
        }
        for key in [DefaultsKey.networkExitCountry, DefaultsKey.menuBarExitCountry] {
            suite.expect(Defaults.registeredDefaults[key] as? Bool == false && SettingsBackupSupport.exportKeys().contains(key),
                         "\(key) is opt-in and portable")
        }

        var allowed = false
        var notify: ((Bool) -> Void)?
        var starts = 0
        var stops = 0
        var calls = 0
        let service = ExitCountryService(allowed: { allowed }, watchPath: { callback in
            starts += 1
            notify = callback
            return AnyCancellable { stops += 1 }
        }, lookup: {
            calls += 1
            return calls == 1 ? country : nil
        })
        let panel = UUID()
        service.setPinned(true)
        service.refresh()
        suite.expect(starts == 0 && calls == 0, "pinning alone never opts the user in")
        allowed = true
        service.setPinned(true)
        service.setPanel(panel, visible: true)
        notify?(true)
        notify?(false)
        suite.expect(service.state == .unavailable && starts == 1, "both surfaces share one path observer")
        suite.expect(!service.canRefresh, "there is no usable route for another request")
        notify?(true)
        waitForResult(service)
        suite.expect(service.state == country.map(ExitCountryService.State.known) && calls == 1,
                     "route churn is debounced and the new country is shown")
        service.setPanel(panel, visible: false)
        service.refresh()
        waitForResult(service)
        suite.expect(service.state == .unavailable && calls == 2, "failed manual refresh drops the old flag")
        suite.expect(service.canRefresh, "a failed lookup with a usable route can be retried")
        let oldRoute = notify
        notify?(true)
        service.setPinned(false)
        oldRoute?(true)
        suite.expect(stops == 1 && service.state == .idle, "closing the last consumer stops work and ignores late events")
        service.setPanel(panel, visible: true)
        oldRoute?(true)
        suite.expect(starts == 2 && service.state == .idle, "callbacks from the old route cannot start a lookup")
        allowed = false
        service.setPinned(false)
        suite.expect(stops == 2, "disabling lookup stops even an open panel")

        checkCancellation(suite)
        checkScheduledRefresh(suite)
    }

    private static func checkCancellation(_ suite: TestSuite) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PendingTrace.self]
        PendingTrace.started = false
        PendingTrace.stopped = false
        var finished = false
        let beforeStart = Task { @MainActor in
            let result = await ExitCountry.lookup(configuration: configuration)
            suite.expect(result == nil, "a cancelled lookup has no country")
            finished = true
        }
        beforeStart.cancel()
        suite.expect(waitUntil { finished } && !PendingTrace.started,
                     "cancellation before task creation returns without starting a request")

        finished = false
        let duringBody = Task { @MainActor in
            let result = await ExitCountry.lookup(configuration: configuration)
            suite.expect(result == nil, "an interrupted trace never publishes its partial result")
            finished = true
        }
        suite.expect(waitUntil { PendingTrace.started }, "the local trace starts streaming")
        duringBody.cancel()
        suite.expect(waitUntil { finished && PendingTrace.stopped },
                     "cancellation stops an unfinished response without waiting for the timeout")
    }

    private static func checkScheduledRefresh(_ suite: TestSuite) {
        let first = ExitCountry(trace: Data("loc=DE".utf8))
        let next = ExitCountry(trace: Data("loc=FR".utf8))
        var notify: ((Bool) -> Void)?
        var timer: CheckedContinuation<Void, Never>?
        var pending: CheckedContinuation<ExitCountry?, Never>?
        var lateReplyReturned = false
        var calls = 0
        let service = ExitCountryService(allowed: { true }, watchPath: { callback in
            notify = callback
            return AnyCancellable {}
        }, wait: { interval in
            if interval == .milliseconds(750) { return }
            suite.expect(interval == .seconds(300), "the automatic check waits five minutes")
            await withCheckedContinuation { timer = $0 }
        }, lookup: {
            calls += 1
            if calls == 2 {
                let result = await withCheckedContinuation { pending = $0 }
                lateReplyReturned = true
                return result
            }
            return calls == 1 ? first : next
        })
        defer {
            service.setPinned(false)
            timer?.resume()
            pending?.resume(returning: nil)
        }
        service.setPinned(true)
        notify?(true)
        suite.expect(waitUntil { timer != nil } && service.state == first.map(ExitCountryService.State.known),
                     "a successful check shows its flag until the next refresh")
        timer?.resume()
        timer = nil
        suite.expect(waitUntil { pending != nil } && service.state == .checking && !service.canRefresh,
                     "a scheduled check hides the previous flag and disables concurrent refresh")
        service.refresh()
        notify?(true)
        suite.expect(waitUntil { timer != nil } && calls == 3 && service.state == next.map(ExitCountryService.State.known),
                     "a route change replaces the pending scheduled check")
        pending?.resume(returning: first)
        pending = nil
        suite.expect(waitUntil { lateReplyReturned } && service.state == next.map(ExitCountryService.State.known),
                     "a late reply from the old route cannot replace the new flag")
    }

    private static func waitForResult(_ service: ExitCountryService) {
        _ = waitUntil { service.state != .checking }
    }

    private static func waitUntil(_ done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while !done() && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return done()
    }

    /// Deliver a valid country line but never finish the response.
    private final class PendingTrace: URLProtocol {
        static var started = false
        static var stopped = false

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "text/plain"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("loc=DE\n".utf8))
            DispatchQueue.main.async { Self.started = true }
        }

        override func stopLoading() {
            DispatchQueue.main.async { Self.stopped = true }
        }
    }
}
