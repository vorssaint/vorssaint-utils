// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import SwiftUI

enum OpenRouterBudgetTests {
    static let example = #"{"data":{"effective_budget":{"scope":"member","limit_usd":50,"spend_usd":32.5,"remaining_usd":17.5,"resets_at":"2026-12-21T00:00:00Z"},"usage":9999}}"#

    static func run(_ suite: TestSuite) {
        mapping(suite)
        transport(suite)
        lifecycle(suite)
        cardVisibility(suite)
        MainActor.assumeIsolated { layout(suite) }
        let budget = NotchAgentSupport.tiles(cards: NotchAgentCard.allCases, providers: [], hasOpenRouterBudget: true)
        suite.expect(budget == [.openRouterBudget], "a budget-only setup renders one card without inventing agent activity")
        suite.expect(NotchAgentSupport.tiles(cards: [.live], providers: [], hasOpenRouterBudget: true).isEmpty,
                     "hiding Limits hides a standalone budget")
        let cursor = NotchAgentSupport.tiles(cards: [.limits, .live, .spend], providers: [.cursor], hasOpenRouterBudget: true)
        suite.expect(cursor.map(\.card) == [.limits, .live] && cursor.first?.isOpenRouterBudget == true,
                     "an activity-only Cursor setup can also show the independent budget")
        for language in AppLanguage.allCases {
            LocalizationTests.check(FeatureStrings.openRouterBudget(language), against: FeatureStrings.openRouterBudget(.enUS),
                                    name: "OpenRouter \(language.rawValue)", suite: suite)
        }
    }

    private static func mapping(_ suite: TestSuite) {
        func read(_ json: String) -> OpenRouterBudgetReading? { try? OpenRouterBudgetReader.decode(Data(json.utf8)) }
        let budget = read(example)
        suite.expect(budget?.scope == .member && budget?.spentUSD == Decimal(string: "32.5")
                        && budget?.remainingUSD == Decimal(string: "17.5") && budget?.usedFraction == 0.65,
                     "the effective scoped budget takes precedence over lifetime key usage")
        suite.expect(budget?.resetsAt == AgentTimestamp.parse("2026-12-21T00:00:00Z"), "a reported reset retains its timestamp")
        let rolling = read(#"{"data":{"limit":100,"limit_reset":"monthly","usage":9999,"usage_monthly":12.25}}"#)
        suite.expect(rolling?.spentUSD == Decimal(string: "12.25") && rolling?.remainingUSD == Decimal(string: "87.75")
                        && rolling?.resetsAt == nil, "rolling key limits use matching usage and never invent a reset date")
        let reported = read(#"{"data":{"limit":100,"limit_remaining":27,"limit_reset":"future-period","usage":9000}}"#)
        suite.expect(reported?.spentUSD == 73 && reported?.remainingUSD == 27,
                     "reported remaining credit binds to its limit even with an unknown reset interval")
        let unknown = read(#"{"data":{"limit":100,"limit_reset":"future-period","usage":9000}}"#)
        suite.expect(unknown != nil && unknown?.spentUSD == nil && unknown?.remainingUSD == nil,
                     "an unsupported period leaves amounts unknown rather than using lifetime spend")
        let byok = read(#"{"data":{"limit":50,"limit_reset":"weekly","usage_weekly":10,"byok_usage_weekly":5,"include_byok_in_limit":true}}"#)
        suite.expect(byok?.spentUSD == 15, "BYOK is included only when the provider says it counts against the cap")
        let missingByok = read(#"{"data":{"limit":50,"usage":10,"include_byok_in_limit":true}}"#)
        suite.expect(missingByok?.spentUSD == nil, "missing BYOK usage is unknown, not a fabricated zero")
        let uncapped = read(#"{"data":{"limit":null,"usage":0}}"#)
        suite.expect(uncapped?.spentUSD == 0 && uncapped?.limitUSD == nil && uncapped?.remainingUSD == nil
                        && uncapped?.usedFraction == nil, "an uncapped zero-spend key has no percentage or remaining allowance")
        suite.expect(read(#"{"data":{"limit":null,"limit_remaining":0,"usage":1}}"#)?.remainingUSD == nil,
                     "a missing allowance never becomes a reported zero remaining")
        let zero = read(#"{"data":{"limit":0,"limit_remaining":0}}"#)
        suite.expect(zero?.limitUSD == 0 && zero?.remainingUSD == 0 && zero?.usedFraction == nil,
                     "zero allowance remains visible without dividing by zero")
        let over = read(#"{"data":{"limit":10,"limit_remaining":-2.5}}"#)
        suite.expect(over?.spentUSD == Decimal(string: "12.5") && over?.remainingUSD == Decimal(string: "-2.5")
                        && over?.usedFraction == 1, "an over-budget value is preserved while the meter is bounded")
        for json in [#"{}"#, #"{"data":{}}"#, #"{"data":{"limit":-1}}"#,
                     #"{"data":{"limit":10,"limit_remaining":20}}"#,
                     #"{"data":{"usage":"secret-key"}}"#,
                     example.replacingOccurrences(of: "2026-12-21T00:00:00Z", with: "invalid")] {
            suite.expect(read(json) == nil, "malformed budget metadata is rejected")
        }
        for field in ["is_management_key", "is_provisioning_key"] {
            do {
                _ = try OpenRouterBudgetReader.decode(Data("{\"data\":{\"\(field)\":true,\"usage\":10}}".utf8))
                suite.expect(false, "management credentials are rejected")
            } catch { suite.expect(error as? OpenRouterBudgetError == .managementKey, "management keys receive actionable rejection") }
        }
        suite.expect(OpenRouterBudgetReader.normalizedKey("  test-key\n") == "test-key"
                        && OpenRouterBudgetReader.normalizedKey("test\nkey") == nil
                        && OpenRouterBudgetReader.normalizedKey(String(repeating: "a", count: 4097)) == nil,
                     "keys are trimmed, bounded and cannot inject headers")
        let now = Date()
        let old = try? OpenRouterBudgetReader.decode(Data(example.utf8), observedAt: now.addingTimeInterval(-601))
        suite.expect(old?.isStale(at: now) == true, "a missed pair of refreshes dims the last reading without changing it")
    }

    private final class Response: URLProtocol, @unchecked Sendable {
        static var status = 200
        static var body = Data(example.utf8)
        static var headers: [String: String] = [:]
        static var requests: [URLRequest] = []
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.requests.append(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil,
                                           headerFields: Self.headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.body)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    private static func transport(_ suite: TestSuite) {
        for (status, expected) in [(200, nil), (401, OpenRouterBudgetError.invalidKey), (403, .invalidKey),
                                   (429, .rateLimited(120)), (500, .unavailable), (302, .unavailable)] {
            Response.status = status; Response.body = Data(example.utf8); Response.headers = ["Retry-After": "120"]
            Response.requests = []
            var done = false
            let task = Task { @MainActor in
                let configuration = URLSessionConfiguration.ephemeral
                configuration.protocolClasses = [Response.self]
                do {
                    let result = try await OpenRouterBudgetReader.fetch(key: "synthetic-key", configuration: configuration)
                    suite.expect(expected == nil && result.spentUSD == Decimal(string: "32.5"), "metadata request decodes a valid reply")
                } catch { suite.expect(error as? OpenRouterBudgetError == expected, "HTTP \(status) maps to a safe error") }
                done = true
            }
            wait { done }; task.cancel()
            suite.expect(done && Response.requests.count == 1, "metadata HTTP \(status) finishes once")
            let request = Response.requests.first
            suite.expect(request?.url == OpenRouterBudgetReader.endpoint && request?.httpMethod == "GET"
                            && request?.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-key"
                            && request?.httpBody == nil, "only the fixed metadata endpoint receives the key, without a prompt")
        }
        Response.status = 200; Response.body = Data(repeating: 32, count: OpenRouterBudgetReader.maximumBytes + 1)
        var done = false
        let task = Task { @MainActor in
            let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [Response.self]
            do {
                _ = try await OpenRouterBudgetReader.fetch(key: "synthetic-key", configuration: configuration)
                suite.expect(false, "oversized response must fail")
            } catch { suite.expect(error as? OpenRouterBudgetError == .invalidResponse, "oversized streamed response stops at the bound") }
            done = true
        }
        wait { done }; task.cancel()
        suite.expect(done, "oversized response terminates")
    }

    private final class Credentials: OpenRouterBudgetCredentialStore {
        var key: String?
        var saves = 0
        var fails = false
        func load() throws -> String? { key }
        func save(_ key: String) throws {
            if fails { throw OpenRouterBudgetError.storage }
            self.key = key; saves += 1
        }
        func delete() throws { key = nil }
    }

    private static func lifecycle(_ suite: TestSuite) {
        let credentials = Credentials()
        var eligible = true, calls = 0, hold = false
        var error: OpenRouterBudgetError?
        var release: CheckedContinuation<OpenRouterBudgetReading, Error>?
        let value = try! OpenRouterBudgetReader.decode(Data(example.utf8))
        let service = OpenRouterBudgetService(credentials: credentials, eligible: { eligible }) { _ in
            calls += 1
            if hold { return try await withCheckedThrowingContinuation { release = $0 } }
            if let error { throw error }
            return value
        }
        defer { service.pause() }
        service.pageDidAppear(preview: true)
        suite.expect(calls == 0 && service.timer == nil && !service.connected, "an unconfigured preview neither polls nor connects")
        service.connect("synthetic-key"); wait { !service.checking }
        suite.expect(service.connected && credentials.key == "synthetic-key" && credentials.saves == 1 && calls == 1,
                     "only a successful metadata test persists the connection")
        service.pageDidAppear(); service.refresh(); service.refresh()
        suite.expect(calls == 1 && service.timer != nil, "opening and repeated refresh ticks reuse the cached reading")
        error = .rateLimited(600)
        service.refresh(force: true); wait { !service.checking }
        suite.expect(service.failure == error && service.reading == value, "a refresh failure preserves the reading and original timestamp")
        service.refresh(now: Date().addingTimeInterval(301))
        suite.expect(calls == 2, "rate limiting delays the next automatic request")
        eligible = false; service.synchronize(); service.refresh(force: true); service.connect("other-key")
        suite.expect(calls == 2 && service.timer == nil, "hidden or disabled features stop timers and requests")
        eligible = true; error = nil; hold = true
        service.connect("replacement-key"); wait { release != nil }
        service.cancelConnection()
        release?.resume(returning: value); release = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        suite.expect(credentials.key == "synthetic-key" && credentials.saves == 1 && !service.checking,
                     "a cancelled connection cannot overwrite the old credential even if its reader finishes late")
        service.pageDidAppear(); service.refresh(force: true); wait { release != nil }
        service.disconnect()
        release?.resume(returning: value); release = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        suite.expect(credentials.key == nil && !service.connected && service.reading == nil && service.timer == nil,
                     "disconnect removes credentials, clears readings and rejects late results")
        hold = false; credentials.fails = true
        service.connect("another-key"); wait { !service.checking }
        suite.expect(!service.connected && service.failure == .storage && credentials.key == nil,
                     "failed Keychain storage does not report a successful connection")
        let before = calls
        service.connect("cancel-before-start"); service.cancelConnection()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        suite.expect(calls == before, "cancelling before the task starts makes no metadata request")
    }

    private static func cardVisibility(_ suite: TestSuite) {
        let credentials = Credentials(); credentials.key = "synthetic-key"
        var eligible = true, calls = 0
        let value = try! OpenRouterBudgetReader.decode(Data(example.utf8))
        let service = OpenRouterBudgetService(credentials: credentials, eligible: { eligible }) { _ in
            calls += 1
            return value
        }
        defer { service.pause() }
        service.pageDidAppear(); wait { !service.checking }
        suite.expect(calls == 1 && service.timer != nil, "a visible budget starts polling")
        eligible = false; service.synchronize()
        suite.expect(calls == 1 && service.timer == nil, "hiding Limits stops its polling")
        eligible = true; service.synchronize()
        suite.expect(calls == 1 && service.timer != nil,
                     "restoring Limits resumes polling without a page reappearance or unnecessary request")
        service.refresh(force: true); wait { !service.checking }
        suite.expect(calls == 2, "a restored card accepts refresh without reopening the AI page")
        service.pause(); service.synchronize(); service.refresh(force: true)
        suite.expect(calls == 2 && service.timer == nil, "an actually closed page stays paused after preference changes")
    }

    @MainActor private static func layout(_ suite: TestSuite) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: 190, height: 116),
                              styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let credentials = Credentials(); credentials.key = "synthetic-key"
        let data = example.replacingOccurrences(of: "50,", with: "1000000,")
            .replacingOccurrences(of: "32.5,", with: "250000.25,")
            .replacingOccurrences(of: "17.5,", with: "749999.75,")
        let value = try! OpenRouterBudgetReader.decode(Data(data.utf8))
        var failure: OpenRouterBudgetError?
        let service = OpenRouterBudgetService(credentials: credentials, eligible: { true }) { _ in
            if let failure { throw failure }
            return value
        }
        service.pageDidAppear(); wait { !service.checking }
        defer { service.pause() }
        for language in [AppLanguage.enUS, .ptBR, .de] {
            for width: CGFloat in [190, 400] {
                let card = OpenRouterBudgetCard(service: service, now: value.observedAt, display: .remaining,
                                                language: language, preview: true)
                let host = NSHostingView(rootView: card.frame(width: width).fixedSize(horizontal: false, vertical: true))
                suite.expect(host.fittingSize.height <= NotchAgentSupport.accountCardHeight + 1,
                             "large OpenRouter amounts fit the existing card height at \(width) pt in \(language.rawValue)")
                let capture = NSHostingView(rootView: card.frame(width: width, height: NotchAgentSupport.accountCardHeight)
                    .background(Color.black).environment(\.colorScheme, .dark)
                    .environment(\.locale, language.formattingLocale()))
                window.contentView = capture
                window.setContentSize(CGSize(width: width, height: NotchAgentSupport.accountCardHeight))
                capture.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                let bitmap = capture.bitmapImageRepForCachingDisplay(in: capture.bounds)
                if let bitmap { capture.cacheDisplay(in: capture.bounds, to: bitmap) }
                suite.expect(bitmap != nil, "native budget card renders in \(language.rawValue)")
                if width == 190, let png = bitmap?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "/tmp/vorssaint-openrouter-card-\(language.rawValue).png"))
                }
            }
        }
        failure = .unavailable
        service.refresh(force: true); wait { !service.checking }
        for language in [AppLanguage.enUS, .ptBR, .de] {
            let card = OpenRouterBudgetCard(service: service, now: value.observedAt, display: .remaining,
                                            language: language, preview: true)
            let host = NSHostingView(rootView: card.frame(width: 190).fixedSize(horizontal: false, vertical: true))
            suite.expect(host.fittingSize.height <= NotchAgentSupport.accountCardHeight + 1,
                         "a failed-refresh caption and retained reading fit the paired card in \(language.rawValue)")
        }
    }
}
