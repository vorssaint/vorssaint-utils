// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Antigravity's account quota through its own command-line tool:
/// `agy -p /usage --output-format json`. The CLI keeps and refreshes its own
/// sign-in; this never reads a token, keychain item or credential. Every
/// check waits on one deadline, and a failure says why it failed so the
/// service can back off without interrupting the island.
enum AgentAntigravityServer {
    enum Failure: Error, Equatable {
        case missing, needsSignIn, rateLimited, outdated, unreadable, unreachable
    }

    struct Summary: Equatable {
        let limits: AgentLimits
    }

    static let timeout: TimeInterval = 25
    /// While the AI page is on screen a reading this old is asked again.
    static let freshness: TimeInterval = 60
    /// Otherwise Antigravity starts at most this often, as the Codex check does.
    static let backgroundFreshness: TimeInterval = 5 * 60
    static let retryAfter: TimeInterval = 5 * 60
    /// Only the person can install, update or sign in to Antigravity.
    static let settledRetry: TimeInterval = 30 * 60
    static let maximumOutput = 512 << 10

    /// How long after the last check Antigravity is asked again. A check that
    /// could not reach Google doubles its wait up to the one for what only
    /// the person can fix.
    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? freshness : backgroundFreshness
        case .unreachable?, .rateLimited?:
            return min(settledRetry, retryAfter * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?, .outdated?: return settledRetry
        case .unreadable?: return retryAfter
        }
    }

    /// Where the tool can be: its installer's folder, the CLI's own bin
    /// folder, Homebrew and the system's local bin, then along the app's PATH.
    static func candidates(home: URL, searchPath: String? = nil) -> [URL] {
        var folders: [String] = [home.appending(path: ".local/bin").path,
                                 home.appending(path: ".gemini/antigravity-cli/bin").path,
                                 "/opt/homebrew/bin", "/usr/local/bin"]
        folders += (searchPath ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return folders.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: "agy") }
    }

    static func executable(home: URL, searchPath: String? = nil) -> URL? {
        candidates(home: home, searchPath: searchPath).first { url in
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: url.path)
        }
    }

    /// A CLI started from Finder needs `PATH` for its helpers. Inherited
    /// credentials or provider overrides are left out, so a check is always
    /// the CLI's own local sign-in, as with the Claude and Codex checks.
    static func environment(for executable: URL, searchPath: String? = nil,
                            base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        let allowed = ["HOME", "USER", "LOGNAME", "TMPDIR", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY",
                       "http_proxy", "https_proxy", "all_proxy", "no_proxy", "SSL_CERT_FILE", "SSL_CERT_DIR",
                       "NODE_EXTRA_CA_CERTS", "DO_NOT_TRACK", "DISABLE_TELEMETRY"]
        var environment = base.filter { allowed.contains($0.key) }
        let folders = [executable.deletingLastPathComponent().path]
            + (searchPath.map { [$0] } ?? ["/opt/homebrew/bin", "/usr/local/bin"])
            + [base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]
        environment["PATH"] = folders.joined(separator: ":")
        environment["LANG"] = "en_US.UTF-8"
        return environment
    }

    // MARK: Parsing

    /// What went wrong, from the CLI's own words. Missing sign-in, a rate
    /// limit, an older CLI and an unreachable network all wait differently,
    /// so each is named rather than folded into one failure.
    static func failure(for message: String) -> Failure {
        let text = message.lowercased()
        if text.contains("resource_exhausted") || text.contains("rate limit") || text.contains("rate-limit")
            || text.contains("rate_limit") || text.contains("too many requests") || text.contains("429")
            || text.contains("quota exceeded") || text.contains("quota exhausted") || text.contains("limit reached") {
            return .rateLimited
        }
        if text.contains("not logged in") || text.contains("not signed in") || text.contains("sign in")
            || text.contains("login") || text.contains("unauthenticated") || text.contains("unauthorized")
            || text.contains("eligibility") || text.contains("oauth") || text.contains("credential") {
            return .needsSignIn
        }
        if text.contains("unknown") || text.contains("unsupported") || text.contains("unrecognized") {
            return .outdated
        }
        return .unreachable
    }

    /// Reads the CLI's output for the `--output-format json` envelope. The
    /// CLI also logs to stderr, which shares the pipe, so the JSON object is
    /// looked for among the output's lines and the text is only used to say
    /// why a check failed.
    static func parse(_ output: Data, status: Int32 = 0, observed: Date = Date()) -> Result<Summary, Failure> {
        let text = String(decoding: output, as: UTF8.self)
        if let object = envelope(in: text) {
            let error = errorText(object["error"]) ?? ""
            let state = ((object["status"] as? String) ?? "").uppercased()
            if !error.isEmpty || state == "ERROR" || state == "FAILED" {
                return .failure(failure(for: error.isEmpty ? text : error))
            }
            if let response = object["response"] as? String,
               case .success(let limits) = limits(fromResponse: response, observed: observed) {
                return .success(Summary(limits: limits))
            }
            if let response = object["response"] as? [String: Any] {
                if let windows = windows(fromJSON: response), !windows.isEmpty {
                    return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                                observedAt: observed, source: .account)))
                }
            }
            if let response = object["response"] as? [Any] {
                if let windows = windows(fromJSON: response), !windows.isEmpty {
                    return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                                observedAt: observed, source: .account)))
                }
            }
            // The CLI's own JSON envelope carries quota groups under
            // `command.data`, and some surfaces put buckets at the top level.
            if let windows = windows(fromJSON: object), !windows.isEmpty {
                return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                            observedAt: observed, source: .account)))
            }
            return .failure(.unreadable)
        }
        // Without the envelope, the answer may be the quota summary itself.
        if let data = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
           let value = try? JSONSerialization.jsonObject(with: data),
           let windows = windows(fromJSON: value), !windows.isEmpty {
            return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                        observedAt: observed, source: .account)))
        }
        return .failure(status == 0 ? .unreadable : failure(for: text))
    }

    private static func errorText(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let text = value as? String { return text.isEmpty ? nil : text }
        if let list = value as? [Any] {
            let texts = list.compactMap(errorText)
            return texts.isEmpty ? nil : texts.joined(separator: " ")
        }
        if let dict = value as? [String: Any], !dict.isEmpty {
            for key in ["message", "detail", "reason", "description", "error", "status"] {
                if let text = dict[key] as? String, !text.isEmpty { return text }
            }
            if let nested = dict["error"] as? [String: Any], let text = errorText(nested) { return text }
            if let data = try? JSONSerialization.data(withJSONObject: dict),
               let text = String(data: data, encoding: .utf8) { return text }
        }
        return nil
    }

    /// The `/usage` report: a JSON quota summary when the CLI emits one, or
    /// the lines it prints. Anything else is refused rather than guessed at.
    static func limits(fromResponse response: String, observed: Date) -> Result<AgentLimits, Failure> {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.unreadable) }
        if let data = trimmed.data(using: .utf8),
           let value = try? JSONSerialization.jsonObject(with: data),
           let windows = AgentAntigravityServer.windows(fromJSON: value), !windows.isEmpty {
            return .success(AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account))
        }
        let windows = AgentAntigravityServer.windows(fromText: trimmed, observed: observed)
        guard !windows.isEmpty else { return .failure(.unreadable) }
        return .success(AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account))
    }

    private static func envelope(in text: String) -> [String: Any]? {
        func object(_ text: String) -> [String: Any]? {
            guard let data = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["status"] != nil || object["response"] != nil || object["error"] != nil
            else { return nil }
            return object
        }
        if let whole = object(text) { return whole }
        for line in text.split(whereSeparator: \.isNewline).reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("{"), trimmed.hasSuffix("}"), let found = object(trimmed) else { continue }
            return found
        }
        return nil
    }

    /// Quota buckets anywhere in a JSON report: under `buckets`, `quotas` or
    /// `windows`, or a list of buckets itself. Each becomes a window by its
    /// remaining share (or used percentage) and renewal time.
    static func windows(fromJSON value: Any) -> [AgentLimitWindow]? {
        var buckets: [[String: Any]] = []
        func visit(_ node: Any) {
            if let dict = node as? [String: Any] {
                for key in ["buckets", "quotas", "windows"] {
                    if let list = dict[key] as? [[String: Any]] {
                        let found = list.filter(looksLikeBucket)
                        if !found.isEmpty { buckets += found }
                    }
                }
                for (key, child) in dict where !["buckets", "quotas", "windows"].contains(key) { visit(child) }
            } else if let list = node as? [Any] {
                if let dicts = list as? [[String: Any]], !dicts.isEmpty, dicts.allSatisfy(looksLikeBucket) {
                    buckets += dicts
                } else {
                    for child in list { visit(child) }
                }
            }
        }
        visit(value)
        guard !buckets.isEmpty else { return nil }
        var result: [AgentLimitWindow] = []
        for bucket in buckets {
            if let window = window(fromBucket: bucket, at: result.count) {
                result.append(relabel(window, id: uniqueID(window.id, among: result)))
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func looksLikeBucket(_ dict: [String: Any]) -> Bool {
        let keys: Set<String> = ["remaining_fraction", "remainingFraction",
                                 "used_percentage", "usedPercentage", "used_percent", "usedPercent",
                                 "remaining_amount", "remainingAmount", "bucket_id", "bucketId"]
        return keys.contains { dict[$0] != nil }
    }

    private static func window(fromBucket dict: [String: Any], at index: Int) -> AgentLimitWindow? {
        if dict["disabled"] as? Bool == true { return nil }
        var used: Double?
        if let fraction = double(dict["remaining_fraction"] ?? dict["remainingFraction"]) {
            used = (1 - min(1, max(0, fraction))) * 100
        } else if let percent = double(dict["used_percentage"] ?? dict["usedPercentage"]
                                        ?? dict["used_percent"] ?? dict["usedPercent"]) {
            used = min(100, max(0, percent))
        } else if let remaining = double(dict["remaining_amount"] ?? dict["remainingAmount"]),
                  let total = double(dict["total_amount"] ?? dict["totalAmount"]
                                     ?? dict["limit_amount"] ?? dict["limitAmount"]
                                     ?? dict["quota_amount"] ?? dict["quotaAmount"]
                                     ?? dict["total"] ?? dict["limit"]), total > 0 {
            used = (1 - min(1, max(0, remaining / total))) * 100
        }
        guard let used else { return nil }
        let label = ["display_name", "displayName", "name", "window", "refresh_window_label", "refreshWindowLabel"]
            .compactMap { dict[$0] as? String }.first { !$0.isEmpty } ?? ""
        let idText = ["bucket_id", "bucketId", "id", "key"].compactMap { dict[$0] as? String }.first { !$0.isEmpty }
            ?? label
        let words = ([label, dict["window"] as? String ?? "", dict["refresh_window_label"] as? String ?? "",
                      dict["refreshWindowLabel"] as? String ?? "", idText].joined(separator: " ")).lowercased()
        let (kind, minutes) = windowKind(in: words)
        let slug = idText.lowercased().filter { $0.isLetter || $0.isNumber }
        let id = "antigravity.\(slug.isEmpty ? "window-\(index)" : String(slug.prefix(40)))"
        let scope = ["scope", "model", "model_id", "modelId"].compactMap { dict[$0] as? String }.first { !$0.isEmpty }
        return AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: scope,
                                usedPercent: used, resetsAt: resetDate(dict["reset_time"] ?? dict["resetTime"]))
    }

    /// The lines `/usage` prints: a heading names the group, and each line
    /// with a share and a renewal names its window. Lines whose meaning
    /// (used or remaining, window length) cannot be told are left out.
    private static func windows(fromText text: String, observed: Date) -> [AgentLimitWindow] {
        var result: [AgentLimitWindow] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = strippingANSI(String(raw)).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard let percent = firstPercent(in: line) else { continue }
            let lower = line.lowercased()
            let remaining: Bool
            if lower.contains("remaining") || lower.contains("left") || lower.contains("available") {
                remaining = true
            } else if lower.contains("used") || lower.contains("spent") || lower.contains("utiliz") {
                remaining = false
            } else {
                continue
            }
            let (kind, minutes) = windowKind(in: lower)
            let label = stableTextLabel(in: line)
            let base = "antigravity.\(kind.rawValue)\(minutes.map { ".\($0)" } ?? "").\(label.isEmpty ? "window" : label)"
            let id = uniqueID(base, among: result)
            result.append(AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: nil,
                                           usedPercent: min(100, max(0, remaining ? 100 - percent : percent)),
                                           resetsAt: resetDate(in: line, now: observed)))
        }
        return result
    }

    private static func relabel(_ window: AgentLimitWindow, id: String) -> AgentLimitWindow {
        AgentLimitWindow(id: id, kind: window.kind, minutes: window.minutes, scope: window.scope,
                         usedPercent: window.usedPercent, resetsAt: window.resetsAt,
                         estimatedResetsAt: window.estimatedResetsAt)
    }

    private static func uniqueID(_ base: String, among windows: [AgentLimitWindow]) -> String {
        guard windows.contains(where: { $0.id == base }) else { return base }
        var suffix = 2
        while windows.contains(where: { $0.id == "\(base)-\(suffix)" }) { suffix += 1 }
        return "\(base)-\(suffix)"
    }

    /// A text report's label without changing percentages, resets or
    /// countdowns, so a window keeps its ID across refreshes.
    private static func stableTextLabel(in line: String) -> String {
        var text = strippingANSI(line).lowercased()
        let patterns = [
            #"\d{4}-\d{2}-\d{2}t[0-9:.+\-z]+"#,
            #"\d+(?:[.,]\d+)?\s*%"#,
            #"\b(?:resets?|renews?)\s+(?:at|in)\b"#,
            #"\bin\s+(?:\d+\s*[- ]?\s*(?:seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|w)\s*)+"#,
            #"(?:\d+\s*[- ]?\s*(?:seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|w)\b\s*)+"#,
        ]
        for pattern in patterns {
            text = text.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        let slug = text.filter { $0.isLetter || $0.isNumber }
        return String(slug.prefix(32))
    }

    private static func firstPercent(in line: String) -> Double? {
        guard let range = line.range(of: #"\d+(?:[.,]\d+)?\s*%"#, options: .regularExpression) else { return nil }
        let text = line[range].replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        return Double(text)
    }

    private static func windowKind(in text: String) -> (kind: AgentLimitWindow.Kind, minutes: Int?) {
        let lower = text.lowercased()
        if matches(lower, #"\b(?:week|weekly|7\s*[- ]?\s*(?:days?|d))\b"#) {
            return (.weekly, 10_080)
        }
        if matches(lower, #"\b(?:5\s*[- ]?\s*(?:hours?|hrs?|h)|five\s*[- ]?\s*hours?|session|hourly)\b"#) {
            return (.session, 300)
        }
        if matches(lower, #"\b(?:month|monthly)\b"#) { return (.other, 43_200) }
        if let minutes = minutes(in: lower) { return (AgentLogParser.kind(minutes: minutes), minutes) }
        if matches(lower, #"\b(?:day|daily)\b"#) { return (.other, 1_440) }
        return (.other, nil)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func minutes(in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*[- ]?\s*(hours?|hrs?|h|days?|d|weeks?|w)\b"#) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let value = Int(ns.substring(with: match.range(at: 1))) else { return nil }
        switch ns.substring(with: match.range(at: 2)).first {
        case "d": return value * 1_440
        case "w": return value * 10_080
        default: return value * 60
        }
    }

    private static func strippingANSI(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\u001B\[[0-9;]*[A-Za-z]"#) else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "")
    }

    private static func resetDate(_ value: Any?) -> Date? {
        if let text = value as? String { return AgentTimestamp.parse(text) }
        if let number = value as? NSNumber { return AgentLogParser.seconds(number) }
        if let dict = value as? [String: Any] {
            if let seconds = double(dict["seconds"]) ?? double(dict["second"]) {
                return Date(timeIntervalSince1970: seconds + (double(dict["nanos"]) ?? 0) / 1_000_000_000)
            }
            if let text = dict["value"] as? String { return AgentTimestamp.parse(text) }
        }
        return nil
    }

    private static func resetDate(in line: String, now: Date) -> Date? {
        if let range = line.range(of: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?(\.\d+)?(Z|[+-]\d{2}:?\d{2})"#,
                                  options: .regularExpression) {
            return AgentTimestamp.parse(String(line[range]))
        }
        guard let range = line.range(of: #"in\s+((\d+)\s*(days?|d|hours?|hrs?|h|minutes?|mins?|m)\s*)+"#,
                                     options: [.regularExpression, .caseInsensitive]) else { return nil }
        let fragment = String(line[range]).lowercased()
        var seconds: TimeInterval = 0
        if let regex = try? NSRegularExpression(pattern: #"(\d+)\s*(days?|d|hours?|hrs?|h|minutes?|mins?|m)"#) {
            let ns = fragment as NSString
            for match in regex.matches(in: fragment, range: NSRange(location: 0, length: ns.length)) {
                let value = Double(ns.substring(with: match.range(at: 1))) ?? 0
                switch ns.substring(with: match.range(at: 2)).first {
                case "d": seconds += value * 86_400
                case "h": seconds += value * 3_600
                default: seconds += value * 60
                }
            }
        }
        return seconds > 0 ? now.addingTimeInterval(seconds) : nil
    }

    private static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { let d = number.doubleValue; return d.isFinite ? d : nil }
        if let text = value as? String, let d = Double(text.trimmingCharacters(in: .whitespaces)) {
            return d.isFinite ? d : nil
        }
        return nil
    }

    // MARK: Running

    /// A cancellable, short-lived CLI run; pause or disabling stops it too.
    final class Request {
        private let lock = NSLock()
        private var cancelled = false
        private var cancellation: BoundedProcessCancellation?

        func cancel() {
            let active = lock.withLock { () -> BoundedProcessCancellation? in
                cancelled = true
                return cancellation
            }
            active?.cancel()
        }

        func run(_ executable: URL, environment: [String: String],
                 timeout: TimeInterval = AgentAntigravityServer.timeout) -> Result<Summary, Failure> {
            guard !lock.withLock({ cancelled }) else { return .failure(.unreachable) }
            let token = BoundedProcessCancellation()
            let accepted = lock.withLock { () -> Bool in
                guard !cancelled else { return false }
                cancellation = token
                return true
            }
            guard accepted else { return .failure(.unreachable) }
            defer { lock.withLock { cancellation = nil } }
            let result = BoundedProcessRunner.run(executable.path,
                                                  ["-p", "/usage", "--output-format", "json"],
                                                  timeout: timeout,
                                                  maxOutputBytes: AgentAntigravityServer.maximumOutput,
                                                  environment: environment, cancellation: token)
            guard !lock.withLock({ cancelled }), !result.timedOut else { return .failure(.unreachable) }
            return AgentAntigravityServer.parse(result.output, status: result.status, observed: Date())
        }
    }
}
