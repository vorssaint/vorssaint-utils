// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Where currency rates come from: a daily reference table for the base
/// currency someone typed, fetched at most once a day and kept on this Mac so
/// the bar still answers offline with the provider's own date beside it.
///
/// The bar schedules a lookup only when a conversion was actually typed, the
/// way a saved script is run only once its name is typed. One request serves
/// every pair that shares the base, so the next conversion costs nothing, and a
/// failed fetch keeps the last good table instead of replacing it with nothing.
///
/// The request carries no account, identifier or query: only the currency code
/// the table is indexed by leaves this Mac.
final class CommandBarExchangeRates {
    static let shared = CommandBarExchangeRates()

    /// Reference rates move about once a day, so this is the whole refresh
    /// policy. After a failure the next attempt waits a little, not a day, so
    /// a Mac that just came back online answers soon.
    static let refreshInterval: TimeInterval = 86_400
    static let retryInterval: TimeInterval = 1_800
    /// How long the query has to sit still before a request goes out. Typing
    /// "100 usd to eur" one letter at a time must not fetch six tables.
    static let debounce: TimeInterval = 0.25
    /// A whole table is tens of kilobytes; anything far beyond that is not one.
    static let maximumSize = 512 * 1024
    static let host = "api.frankfurter.dev"
    static let remote = URL(string: "https://api.frankfurter.dev/v2/rates")!

    /// Called on the main thread when a table lands, so the bar can redraw the
    /// answer that was waiting for it.
    var onResult: (() -> Void)?

    /// One fetched table. `fetchedAt` is this Mac's clock and decides when to
    /// refresh; `date` is the provider's day and is what the person is shown.
    private struct Stored: Codable {
        var base: String
        var date: String
        var quotes: [String: Double]
        var fetchedAt: Double

        init(rates: CommandBarCurrency.Rates, fetchedAt: Double) {
            base = rates.base
            date = rates.date
            quotes = rates.quotes
            self.fetchedAt = fetchedAt
        }
    }

    private struct File: Codable {
        var tables: [String: Stored] = [:]
    }

    /// How many bases are worth keeping on disk. One is enough for a session;
    /// a few cover someone who converts between two or three currencies.
    private static let keptBases = 6
    private static let fileName = "currency-rates.json"

    private var tables: [String: Stored] = [:]
    private var hasLoaded = false
    private var pending: DispatchWorkItem?
    private var inFlight: Set<String> = []
    private var retryAfter: [String: TimeInterval] = [:]

    /// The last table for this base, fresh or not. Its date travels with it, so
    /// a day-old answer is shown as one rather than withheld.
    func cached(base: String) -> CommandBarCurrency.Rates? {
        loadIfNeeded()
        guard let table = tables[base] else { return nil }
        return CommandBarCurrency.Rates(base: table.base, date: table.date, quotes: table.quotes)
    }

    /// Asks for a table when the one in hand is stale, missing, or was never
    /// fetched. Refreshing, in-flight and recently failed bases are skipped.
    func schedule(base: String) {
        loadIfNeeded()
        let now = Date().timeIntervalSince1970
        if let table = tables[base], now - table.fetchedAt < Self.refreshInterval { return }
        if inFlight.contains(base) { return }
        if let until = retryAfter[base], until > now { return }
        pending?.cancel()
        let workItem = DispatchWorkItem { [weak self] in self?.fetch(base: base) }
        pending = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounce, execute: workItem)
    }

    /// A query that stopped naming a conversion must not leave its delayed
    /// request behind.
    func cancelPending() {
        pending?.cancel()
        pending = nil
    }

    /// A fetch is waiting out the debounce or is on the wire.
    var isAwaiting: Bool { pending != nil || !inFlight.isEmpty }

    // MARK: - Fetching

    private func fetch(base: String) {
        pending = nil
        guard !inFlight.contains(base) else { return }
        inFlight.insert(base)
        var components = URLComponents(url: Self.remote, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "base", value: base.lowercased())]
        guard let url = components?.url else {
            inFlight.remove(base)
            return
        }
        let requestedAt = Date().timeIntervalSince1970
        RateDownload.start(url, limit: Self.maximumSize) { [weak self] data in
            let rows = data.flatMap { try? JSONDecoder().decode([CommandBarCurrency.Quote].self, from: $0) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight.remove(base)
                guard let rates = rows.flatMap({ CommandBarCurrency.table(named: base, from: $0) })
                else {
                    self.retryAfter[base] = Date().timeIntervalSince1970 + Self.retryInterval
                    return
                }
                self.tables[base] = Stored(rates: rates, fetchedAt: requestedAt)
                self.retryAfter[base] = nil
                self.save()
                self.onResult?()
            }
        }
    }

    // MARK: - Disk

    private var fileURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    private func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data)
        else { return }
        tables = file.tables
    }

    /// Written off the main thread: a table is small, but the bar is redrawing
    /// while it lands.
    private func save() {
        let kept = tables.sorted { $0.value.fetchedAt > $1.value.fetchedAt }
            .prefix(Self.keptBases)
        let file = File(tables: Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) }))
        guard let data = try? JSONEncoder().encode(file),
              let container = PrivateFileStore.containerURL,
              let url = fileURL else { return }
        DispatchQueue.global(qos: .utility).async {
            guard PrivateFileStore.createDirectory(at: container) else { return }
            PrivateFileStore.write(data, to: url)
        }
    }
}

/// One bounded request without cookies or cache that follows no redirect off
/// its own host. The same shape as the app's other public lookups, so a rate
/// table cannot quietly come from somewhere else.
private final class RateDownload: NSObject, URLSessionDataDelegate {
    private let limit: Int
    private let host: String?
    private var data = Data()
    private var status = 0
    private let completion: (Data?) -> Void

    private init(limit: Int, host: String?, completion: @escaping (Data?) -> Void) {
        self.limit = limit
        self.host = host
        self.completion = completion
    }

    static func start(_ url: URL, limit: Int, completion: @escaping (Data?) -> Void) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Vorssaint/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let delegate = RateDownload(limit: limit, host: url.host, completion: completion)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        session.dataTask(with: request).resume()
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let sameHost = request.url?.scheme == "https" && request.url?.host == host
        completionHandler(sameHost ? request : nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        status = (response as? HTTPURLResponse)?.statusCode ?? 0
        completionHandler(status == 200 ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        data.append(chunk)
        if data.count > limit { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        completion(error == nil && status == 200 && data.count <= limit ? data : nil)
    }
}
