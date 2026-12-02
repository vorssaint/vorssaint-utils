// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// The account's exact Go allowances from the OpenCode Console, read only
/// when the person turns the check on and pastes a Console API key. The key
/// lives in an owner-only file outside settings backups, never in a
/// preference, and the request carries nothing but the key itself.
enum AgentGoConsole {
    static let defaultEndpoint = "https://opencode.ai/zen/go/v1/usage"
    /// A reading this recent stands; a failed one is tried sooner.
    static let freshness: TimeInterval = 10 * 60
    static let retryAfter: TimeInterval = 60
    static let maximumSize = 64 * 1024

    enum Failure: Equatable {
        /// No key is saved yet, so nothing was asked.
        case missingKey
        /// The Console could not be reached, refused the key or answered
        /// something the parser does not recognize.
        case checkFailed
    }

    /// One allowance window as the Console reports it. The Console sends
    /// a used percent and a reset time; dollar caps travel only in the
    /// documented estimate shape, so both stay optional.
    struct Window: Equatable {
        var used: Double
        var limit: Double
        var percent: Double?
        var resetIn: TimeInterval?
        var resetAt: Date?
    }

    /// The three stacked windows, plus a per-model breakdown when the
    /// Console sends one.
    struct Reading: Equatable {
        var rolling: Window?
        var weekly: Window?
        var monthly: Window?
        var models: [String: Reading] = [:]
    }

    /// Window objects under the first key that holds one.
    private static func window(_ object: [String: Any], keys: [String]) -> [String: Any]? {
        for key in keys {
            if let found = object[key] as? [String: Any] { return found }
        }
        return nil
    }

    private static func number(_ object: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let value = object[key] as? NSNumber { return value.doubleValue }
            if let text = object[key] as? String, let value = Double(text) { return value }
        }
        return nil
    }

    private static let isoFractionalSeconds: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format
    }()

    private static let isoPlain: ISO8601DateFormatter = ISO8601DateFormatter()

    private static func resetDate(_ object: [String: Any]) -> Date? {
        guard let text = object["resetsAt"] as? String ?? object["resetAt"] as? String else { return nil }
        return isoFractionalSeconds.date(from: text) ?? isoPlain.date(from: text)
    }

    private static func parseWindow(_ object: [String: Any]?) -> Window? {
        guard let object else { return nil }
        let percent = number(object, keys: ["percent", "usedPercent", "usagePercent"])
        let limit = number(object, keys: ["limitDollars", "limit", "quota", "quotaDollars",
                                          "total", "totalDollars", "monthlyLimit"]) ?? 0
        guard percent != nil || limit > 0 else { return nil }
        let used = number(object, keys: ["usageDollars", "usage", "usedDollars", "used",
                                         "spent", "spentDollars", "consumed", "consumedDollars"]) ?? 0
        let resetIn = number(object, keys: ["resetInSec", "resetsIn", "resetSeconds", "resetIn",
                                            "resetAfterSec", "secondsUntilReset"])
        return Window(used: used, limit: limit, percent: percent,
                      resetIn: resetIn, resetAt: resetDate(object))
    }

    /// Reads the Console's shape tolerantly: window names, dollar fields
    /// and reset fields each come in several spellings, and unknown fields
    /// are ignored rather than failing the whole reading.
    static func decode(_ data: Data) -> Reading? {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        // The live route nests the windows under "usage".
        let object = (top["usage"] as? [String: Any]) ?? top
        let rolling = parseWindow(window(object, keys: ["rolling5h", "rolling_5h", "rolling",
                                                        "fiveHour", "five_hour", "5h"]))
        let weekly = parseWindow(window(object, keys: ["weekly", "week", "weekWindow", "7d"]))
        let monthly = parseWindow(window(object, keys: ["monthly", "month", "monthWindow", "30d"]))
        var models: [String: Reading] = [:]
        if let breakdown = window(object, keys: ["models", "allowances", "breakdown"]) {
            for (name, entry) in breakdown {
                guard let entry = entry as? [String: Any] else { continue }
                let reading = Reading(
                    rolling: parseWindow(window(entry, keys: ["rolling5h", "rolling_5h", "rolling",
                                                               "fiveHour", "five_hour", "5h"])),
                    weekly: parseWindow(window(entry, keys: ["weekly", "week", "weekWindow", "7d"])),
                    monthly: parseWindow(window(entry, keys: ["monthly", "month", "monthWindow", "30d"])))
                guard reading.rolling != nil || reading.weekly != nil || reading.monthly != nil else { continue }
                models[name] = reading
            }
        }
        guard rolling != nil || weekly != nil || monthly != nil else { return nil }
        return Reading(rolling: rolling, weekly: weekly, monthly: monthly, models: models)
    }

    /// The island's windows from a Console reading. The exact percent wins
    /// over the dollar math wherever the Console sends one.
    static func limits(_ reading: Reading, observed: Date) -> AgentLimits? {
        func window(_ window: Window?, id: String, kind: AgentLimitWindow.Kind, minutes: Int) -> AgentLimitWindow? {
            guard let window else { return nil }
            let percent: Double
            if let exact = window.percent {
                percent = min(100, max(0, exact))
            } else {
                guard window.limit > 0 else { return nil }
                percent = AgentGoSupport.usedFraction(used: window.used, quota: window.limit) * 100
            }
            let reset = window.resetAt ?? window.resetIn.map { observed.addingTimeInterval(max(0, $0)) }
            return AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: nil,
                                    usedPercent: percent, resetsAt: reset)
        }
        let windows = [
            window(reading.rolling, id: "opencode.go.console.rolling", kind: .session, minutes: 300),
            window(reading.weekly, id: "opencode.go.console.weekly", kind: .weekly, minutes: 7 * 24 * 60),
            window(reading.monthly, id: "opencode.go.console.monthly", kind: .other, minutes: 30 * 24 * 60),
        ].compactMap { $0 }
        guard !windows.isEmpty else { return nil }
        return AgentLimits(provider: .opencode, windows: windows, observedAt: observed, source: .account)
    }

    // MARK: Key storage

    static let keyFileName = "go-console-key"

    static func keyFileURL(container: URL? = PrivateFileStore.containerURL) -> URL? {
        container?.appendingPathComponent(keyFileName, isDirectory: false)
    }

    /// The saved key or nil; empty files read as no key.
    static func readKey(container: URL? = PrivateFileStore.containerURL) -> String? {
        guard let url = keyFileURL(container: container),
              let data = try? Data(contentsOf: url),
              let key = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }

    /// Saves the key owner-only; an empty key removes the file instead.
    @discardableResult
    static func saveKey(_ key: String, container: URL? = PrivateFileStore.containerURL) -> Bool {
        guard let url = keyFileURL(container: container) else { return false }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return true
        }
        guard PrivateFileStore.createDirectory(at: url.deletingLastPathComponent(), container: container),
              let data = trimmed.data(using: .utf8) else { return false }
        return PrivateFileStore.write(data, to: url)
    }

    /// The saved Console key is never sent to a user-configured origin.
    static let endpoint = URL(string: defaultEndpoint)!

    static func permitsRedirect(to url: URL?, from origin: URL = endpoint) -> Bool {
        guard let url, url.scheme?.lowercased() == "https",
              url.host?.lowercased() == origin.host?.lowercased() else { return false }
        return (url.port ?? 443) == (origin.port ?? 443)
    }
}

/// A response may update the island only while its request identity is current.
struct AgentGoConsoleRequestGate {
    private(set) var activeID: UUID?

    mutating func begin() -> UUID {
        let id = UUID()
        activeID = id
        return id
    }

    mutating func invalidate() { activeID = nil }

    func accepts(_ id: UUID) -> Bool { activeID == id }
}

extension Notification.Name {
    /// Posted on the main thread after the Console reading is stored or revoked.
    static let agentGoConsoleReadingDidChange = Notification.Name("agentGoConsoleReadingDidChange")
}

/// The Console's Go allowances for the AI page: checked when the page
/// shows, at most every few minutes, and only while the person keeps the
/// check on with a key saved.
final class AgentGoConsoleService: ObservableObject {
    static let shared = AgentGoConsoleService()

    @Published private(set) var limits: AgentLimits?
    @Published private(set) var reading: AgentGoConsole.Reading?
    @Published private(set) var failure: AgentGoConsole.Failure?
    @Published private(set) var checking = false

    private let readingLock = NSLock()
    private var cachedLimits: AgentLimits?
    private var cachedReading: AgentGoConsole.Reading?
    private var cachedRevision: UInt64 = 0
    private var attempted = Date.distantPast
    private var requestGate = AgentGoConsoleRequestGate()
    private var request: GoConsoleRequest?

    private init() {}

    var readingRevision: UInt64 { readingLock.withLock { cachedRevision } }

    /// Fresh enough to show: a reading younger than freshness, or nil.
    /// A missing key hides the last reading even before the next refresh clears it.
    func currentLimits(now: Date = Date()) -> AgentLimits? {
        guard NotchAgentSupport.goConsole(), AgentGoConsole.readKey() != nil else { return nil }
        let limits = readingLock.withLock { cachedLimits }
        guard let limits, NotchAgentSupport.goConsole(), AgentGoConsole.readKey() != nil,
              now.timeIntervalSince(limits.observedAt) < AgentGoConsole.freshness else { return nil }
        return limits
    }

    /// The fresh raw reading behind the limits, with its dollars, or nil.
    func currentReading(now: Date = Date()) -> (reading: AgentGoConsole.Reading, observed: Date)? {
        guard NotchAgentSupport.goConsole(), AgentGoConsole.readKey() != nil else { return nil }
        let cached = readingLock.withLock { (cachedLimits, cachedReading) }
        guard let limits = cached.0, let reading = cached.1,
              NotchAgentSupport.goConsole(), AgentGoConsole.readKey() != nil,
              now.timeIntervalSince(limits.observedAt) < AgentGoConsole.freshness else { return nil }
        return (reading, limits.observedAt)
    }

    @MainActor
    func refreshIfStale(now: Date = Date()) {
        guard NotchAgentSupport.goConsole() else {
            invalidateRequest()
            NotificationCenter.default.post(name: .agentGoConsoleReadingDidChange, object: nil)
            return
        }
        let settled = failure != .checkFailed
        guard now.timeIntervalSince(attempted) >= (settled ? AgentGoConsole.freshness : AgentGoConsole.retryAfter) else { return }
        refresh()
    }

    /// The AI page appearing asks once; a preview never touches the network.
    @MainActor
    func pageDidAppear(preview: Bool = false) {
        if !preview { refreshIfStale() }
    }

    @MainActor
    func refresh() {
        guard NotchAgentSupport.goConsole() else {
            invalidateRequest()
            NotificationCenter.default.post(name: .agentGoConsoleReadingDidChange, object: nil)
            return
        }
        guard !checking else { return }
        guard let key = AgentGoConsole.readKey() else {
            let requestID = requestGate.begin()
            set(requestID: requestID, failure: .missingKey, limits: nil, reading: nil)
            return
        }
        let requestID = requestGate.begin()
        checking = true
        attempted = Date()
        let activeRequest = GoConsoleDownload.get(AgentGoConsole.endpoint, key: key) { [weak self] data in
            guard let self else { return }
            guard let data, let reading = AgentGoConsole.decode(data),
                  let limits = AgentGoConsole.limits(reading, observed: Date()) else {
                DispatchQueue.main.async {
                    self.set(requestID: requestID, failure: .checkFailed, limits: nil, reading: nil)
                }
                return
            }
            DispatchQueue.main.async {
                self.set(requestID: requestID, failure: nil, limits: limits, reading: reading)
            }
        }
        guard requestGate.accepts(requestID) else {
            activeRequest.cancel()
            return
        }
        request = activeRequest
    }

    /// Called whenever Go mode, OpenCode, the Console switch or the saved key changes.
    @MainActor
    func authorizationDidChange() {
        invalidateRequest()
        NotificationCenter.default.post(name: .agentGoConsoleReadingDidChange, object: nil)
        guard NotchAgentSupport.goConsole() else { return }
        refresh()
    }

    @MainActor
    private func invalidateRequest() {
        requestGate.invalidate()
        request?.cancel()
        request = nil
        checking = false
        attempted = .distantPast
        limits = nil
        reading = nil
        readingLock.withLock {
            cachedLimits = nil
            cachedReading = nil
            cachedRevision &+= 1
        }
        failure = nil
    }

    @MainActor
    private func set(requestID: UUID, failure: AgentGoConsole.Failure?,
                     limits: AgentLimits?, reading: AgentGoConsole.Reading? = nil) {
        guard requestGate.accepts(requestID) else { return }
        request = nil
        requestGate.invalidate()
        readingLock.withLock {
            cachedLimits = limits
            cachedReading = reading
            cachedRevision &+= 1
        }
        self.failure = failure
        self.limits = limits
        self.reading = reading
        checking = false
        NotificationCenter.default.post(name: .agentGoConsoleReadingDidChange, object: nil)
    }
}

/// Holds the task and session separately from the delegate to avoid a retain
/// cycle while keeping cancellation available to the settings owner.
private final class GoConsoleRequest {
    private let session: URLSession
    private let task: URLSessionDataTask

    init(session: URLSession, task: URLSessionDataTask) {
        self.session = session
        self.task = task
    }

    func cancel() {
        task.cancel()
        session.invalidateAndCancel()
    }
}

/// One bounded request with the Console key and no cookies or cache, like
/// the price download: the key is the only thing sent.
private final class GoConsoleDownload: NSObject, URLSessionDataDelegate {
    private let limit: Int
    private let origin: URL
    private var data = Data()
    private var status = 0
    private let completion: (Data?) -> Void

    private init(limit: Int, origin: URL, completion: @escaping (Data?) -> Void) {
        self.limit = limit
        self.origin = origin
        self.completion = completion
    }

    static func get(_ url: URL, key: String, completion: @escaping (Data?) -> Void) -> GoConsoleRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Vorssaint/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let delegate = GoConsoleDownload(limit: AgentGoConsole.maximumSize, origin: url, completion: completion)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let task = session.dataTask(with: request)
        let handle = GoConsoleRequest(session: session, task: task)
        task.resume()
        session.finishTasksAndInvalidate()
        return handle
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(AgentGoConsole.permitsRedirect(to: request.url, from: origin) ? request : nil)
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
