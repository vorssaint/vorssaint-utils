// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

enum ExitCountryTests {
    static func run(_ suite: TestSuite) {
        func parse(_ text: String) -> ExitCountry? { ExitCountry(trace: Data(text.utf8)) }
        let trace = Data("ip=192.0.2.1\r\ncolo=FRA\r\nloc=BY\r\n".utf8)
        let country = ExitCountry(trace: trace)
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

        for language in AppLanguage.allCases {
            suite.expect(ExitCountryStrings.supportedCodes.contains(language.rawValue)
                         && ExitFlagStrings.supportedCodes.contains(language.rawValue),
                         "both country catalogs cover \(language.rawValue)")
            let strings = ExitCountryStrings.localized(language)
            suite.expect(TestFormat.parse(strings.captionFormat)?.conversions == ["d"]
                         && strings.caption.contains("Cloudflare") && strings.caption.contains("5"),
                         "the country lookup identifies the provider and five-minute interval in \(language)")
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
            return calls == 1 ? trace : nil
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

        checkAddresses(suite)
        checkMenu(suite)
        checkCancellation(suite)
        checkScheduledRefresh(suite)
    }

    private static func checkAddresses(_ suite: TestSuite) {
        for literal in ["192.0.2.1", "2001:db8::42", "::ffff:198.51.100.2",
                        "2001:0DB8:0000:0000:0000:0000:0000:0001"] {
            let trace = Data("loc=DE\r\nip=\(literal)\r\n".utf8)
            suite.expect(ExitCountry.publicIP(in: trace) == literal, "a bare IPv4 or IPv6 address is copied intact")
        }
        for value in ["", "192.0.2.3\nip=192.0.2.3", "192.0.2.3:443", "192.0.2.3\0suffix", "127.1", "1",
                      "192.0.02.3", "256.1.1.1", "0x7f.0.0.1", " 192.0.2.3", "2001:db8:::1", "fe80::1%en0",
                      "[2001:db8::1]", "2001:db8::1/64", "::ffff:198.51.100.02", "example.org"] {
            let trace = Data("loc=DE\nip=\(value)".utf8)
            suite.expect(ExitCountry.publicIP(in: trace) == nil && ExitCountry(trace: trace)?.code == "DE",
                         "malformed or ambiguous addresses do not affect the country")
        }
    }

    private static func checkMenu(_ suite: TestSuite) {
        var trace = Data("loc=DE\nip=192.0.2.1".utf8)
        var notify: ((Bool) -> Void)?
        var calls = 0
        let service = ExitCountryService(allowed: { true }, watchPath: { callback in
            notify = callback
            return AnyCancellable {}
        }, lookup: {
            calls += 1
            return trace
        })
        let panel = UUID()
        service.setPanel(panel, visible: true)
        service.setAddressVisible(true)
        service.setPinned(true)
        notify?(true)
        waitForResult(service)
        suite.expect(calls == 1 && service.publicIP == nil, "background checks and Network never retain the address")
        service.setAddressVisible(true)
        service.setAddressVisible(true)
        waitForResult(service)
        suite.expect(calls == 2 && service.publicIP == "192.0.2.1", "opening the address row requests one fresh trace")
        service.setAddressVisible(false)
        suite.expect(service.publicIP == nil && service.canRefresh, "closing the menu immediately clears the address")
        service.refresh()
        service.setAddressVisible(true)
        waitForResult(service)
        suite.expect(calls == 3 && service.publicIP == "192.0.2.1", "revealing during refresh reuses that check")
        trace = Data("loc=XX\nip=2001:db8::1".utf8)
        service.refresh()
        waitForResult(service)
        suite.expect(service.state == .unavailable && service.canRefresh && service.publicIP == "2001:db8::1",
                     "an unknown country drops the old flag but leaves a valid new address available for copying")
        notify?(false)
        suite.expect(service.publicIP == nil, "losing the route clears the address")
        trace = Data("loc=DE\nip=192.0.2.1".utf8)
        notify?(true)
        waitForResult(service)
        suite.expect(service.publicIP == "192.0.2.1", "reconnecting refreshes an open menu")
        service.setPinned(false)
        suite.expect(service.publicIP == nil && service.canRefresh, "unpinning clears the address even with Network open")
        service.setPanel(panel, visible: false)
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
        let first = Data("loc=DE\nip=192.0.2.1".utf8)
        let next = Data("loc=FR\nip=2001:db8::1".utf8)
        let known = { (trace: Data) in ExitCountry(trace: trace).map(ExitCountryService.State.known) }
        var notify: ((Bool) -> Void)?
        var timer: CheckedContinuation<Void, Never>?
        var pending: CheckedContinuation<Data?, Never>?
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
        service.setAddressVisible(true)
        suite.expect(waitUntil { timer != nil } && service.state == known(first) && service.publicIP == "192.0.2.1",
                     "a successful check shows its flag and address until the next refresh")
        timer?.resume()
        timer = nil
        suite.expect(waitUntil { pending != nil } && service.state == .checking && !service.canRefresh
                     && service.publicIP == nil, "a scheduled check clears old details and disables concurrent refresh")
        service.refresh()
        notify?(true)
        suite.expect(waitUntil { timer != nil } && calls == 3 && service.state == known(next),
                     "a route change replaces the pending scheduled check")
        pending?.resume(returning: first)
        pending = nil
        suite.expect(waitUntil { lateReplyReturned } && service.state == known(next) && service.publicIP == "2001:db8::1",
                     "a late reply from the old route cannot replace the new flag or address")
        service.refresh()
        timer?.resume()
        timer = nil
        suite.expect(service.publicIP == nil, "manual refresh clears the address immediately")
        service.setAddressVisible(false)
        suite.expect(waitUntil { timer != nil } && calls == 4 && service.publicIP == nil,
                     "a response arriving after the menu closes cannot restore the address")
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
