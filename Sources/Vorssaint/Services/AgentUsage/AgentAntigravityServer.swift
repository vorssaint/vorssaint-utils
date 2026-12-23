// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import Foundation

/// Reads Antigravity's account quota through its own command-line tool in an
/// isolated temporary `--gemini_dir`:
/// `agy --gemini_dir <tmp> --app_data_dir isolated --log-file <tmp>/cli.log -p /usage --output-format json --print-timeout 20s`.
/// The CLI keeps and refreshes its own sign-in (via macOS Keychain); Vorssaint
/// never reads a token, keychain item or credential. The empty temporary config
/// root and working directory ensure no user MCP servers, hooks, plugins or
/// workspace files are loaded and no logs are left behind, and
/// `AGY_CLI_DISABLE_AUTO_UPDATE=true` prevents background self-updates. Every
/// check is version-gated (`>= 1.1.11`) and bounded by one deadline, and
/// failures say why they failed so the service backs off cleanly.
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
    /// Otherwise Antigravity starts at most this often, matching Claude and Codex.
    static let backgroundFreshness: TimeInterval = 5 * 60
    static let retryAfter: TimeInterval = 5 * 60
    /// Only the person can install, update or sign in to Antigravity.
    static let settledRetry: TimeInterval = 30 * 60
    static let maximumOutput = 512 << 10
    static let minimumVersion = [1, 1, 11]
    static let appBundleIdentifiers = [
        "com.google.antigravity",
        "com.google.antigravity-ide",
        "com.google.antigravity.ide",
    ]

    private struct VersionKey: Hashable {
        let path: String
        let inode: UInt64
        let size: UInt64
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
    }

    private static let versionLock = NSLock()
    private static var versionCache: [VersionKey: Result<Void, Failure>] = [:]

    /// How long after the last check Antigravity is asked again. Unreachable or
    /// rate-limited checks double their wait up to the settled retry interval.
    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        switch failure {
        case nil: return pageVisible ? freshness : backgroundFreshness
        case .unreachable?, .rateLimited?:
            return min(settledRetry, retryAfter * Double(1 << min(3, max(0, repeated - 1))))
        case .missing?, .needsSignIn?, .outdated?: return settledRetry
        case .unreadable?: return retryAfter
        }
    }

    /// Expires each window without inventing zero usage after a reset. Idle
    /// windows without a scheduled reset expire after their window length (or five hours).
    static func current(_ reading: AgentLimits?, now: Date) -> AgentLimits? {
        guard var reading else { return nil }
        let age = now.timeIntervalSince(reading.observedAt)
        reading.windows.removeAll { window in
            if let resets = window.resetsAt { return resets <= now }
            return age >= max(5 * 3_600, Double(window.minutes ?? 300) * 60)
        }
        return reading.windows.isEmpty ? nil : reading
    }

    static func parseVersion(_ text: String) -> [Int]? {
        // Accept the CLI's bare version or its named banner. A dependency
        // version in an error or diagnostic must never authorize print mode.
        var version = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["Antigravity CLI ", "agy "] where version.hasPrefix(prefix) {
            version.removeFirst(prefix.count)
            break
        }
        guard let token = version.split(separator: " ").first else { return nil }
        let release = token.hasPrefix("v") ? token.dropFirst() : token[...]
        let parts = release.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let major = Int(parts[0]), let minor = Int(parts[1]), let patch = Int(parts[2]) else { return nil }
        return [major, minor, patch]
    }

    static func isSupportedVersion(_ version: [Int]) -> Bool {
        guard !version.isEmpty else { return false }
        let count = max(version.count, minimumVersion.count)
        let lhs = version + Array(repeating: 0, count: count - version.count)
        let rhs = minimumVersion + Array(repeating: 0, count: count - minimumVersion.count)
        return !lhs.lexicographicallyPrecedes(rhs)
    }

    /// Where `agy` can live: its own installer folders, Homebrew, PATH,
    /// version-manager shims and installed Antigravity app bundles.
    static func candidates(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           searchPath: String? = nil,
                           appURLs: [URL]? = nil) -> [URL] {
        var urls: [URL] = []
        var seen = Set<String>()
        func add(_ candidate: URL) {
            let path = candidate.standardizedFileURL.path
            if seen.insert(path).inserted { urls.append(URL(fileURLWithPath: path)) }
        }

        for relative in [".gemini/bin/agy", ".local/bin/agy", ".gemini/antigravity-cli/bin/agy",
                         ".gemini/antigravity/bin/agy", ".antigravity/bin/agy", "bin/agy"] {
            add(home.appending(path: relative))
        }
        for fixed in ["/opt/homebrew/bin/agy", "/usr/local/bin/agy"] {
            add(URL(fileURLWithPath: fixed))
        }
        for folder in (searchPath ?? "").split(separator: ":").map(String.init) where folder.hasPrefix("/") {
            add(URL(fileURLWithPath: folder, isDirectory: true).appending(path: "agy"))
        }
        let managed = AgentClaudeServer.searchPath(after: "", home: home)
            .split(separator: ":").map(String.init).filter { !$0.isEmpty && $0.hasPrefix("/") }
        for folder in managed {
            add(URL(fileURLWithPath: folder, isDirectory: true).appending(path: "agy"))
        }
        let bundles = appURLs ?? appBundleIdentifiers.compactMap {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }
        for bundle in bundles {
            add(bundle.appending(path: "Contents/Resources/app/bin/agy"))
            add(bundle.appending(path: "Contents/Resources/bin/agy"))
        }
        return urls
    }

    static func executable(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           searchPath: String? = nil,
                           appURLs: [URL]? = nil) -> URL? {
        candidates(home: home, searchPath: searchPath, appURLs: appURLs).first { url in
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: url.path)
        }
    }

    /// A CLI started from Finder needs `PATH` for its helpers. Inherited
    /// credentials or provider overrides are left out so every check uses the
    /// CLI's own local sign-in, as with Claude and Codex checks.
    static func environment(for executable: URL,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            searchPath: String? = nil,
                            base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        let allowed = ["HOME", "USER", "LOGNAME", "TMPDIR", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY",
                       "http_proxy", "https_proxy", "all_proxy", "no_proxy", "SSL_CERT_FILE", "SSL_CERT_DIR",
                       "NODE_EXTRA_CA_CERTS", "DO_NOT_TRACK", "DISABLE_TELEMETRY"]
        var environment = base.filter { allowed.contains($0.key) }
        if environment["HOME"] == nil { environment["HOME"] = home.path }
        let folders = [executable.deletingLastPathComponent().path]
            + (searchPath.map { [$0] } ?? ["/opt/homebrew/bin", "/usr/local/bin"])
            + [base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]
        environment["PATH"] = folders.joined(separator: ":")
        environment["LANG"] = "en_US.UTF-8"
        environment["NO_COLOR"] = "1"
        environment["TERM"] = "dumb"
        environment["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        return environment
    }

    // MARK: Parsing

    /// Classifies CLI failure messages so each cause gets its own backoff and status text.
    static func failure(for message: String) -> Failure {
        let text = message.lowercased()
        if text.contains("resource_exhausted") || text.contains("rate limit") || text.contains("rate-limit")
            || text.contains("rate_limit") || text.contains("too many requests") || text.contains("429")
            || text.contains("quota exceeded") || text.contains("quota exhausted") || text.contains("limit reached") {
            return .rateLimited
        }
        if text.contains("not logged in") || text.contains("not signed in") || text.contains("signed out")
            || text.contains("sign in") || text.contains("log in") || text.contains("login")
            || text.contains("authentication required") || text.contains("unauthenticated")
            || text.contains("unauthorized") || text.contains("eligibility") || text.contains("oauth")
            || text.contains("credential") {
            return .needsSignIn
        }
        if text.contains("unknown option") || text.contains("unknown flag")
            || text.contains("flag provided") || text.contains("flags provided")
            || text.contains("not defined") || text.contains("--output-format")
            || text.contains("--print-timeout") || text.contains("--gemini_dir")
            || text.contains("--app_data_dir") || text.contains("unknown command")
            || text.contains("unknown") || text.contains("unsupported") || text.contains("unrecognized") {
            return .outdated
        }
        return .unreachable
    }

    /// Reads the CLI's `--output-format json` envelope. Prefers structured
    /// `command.data.groups` over the flat `response` text so exact fractions,
    /// disabled buckets and per-group scopes (`Gemini Models` vs `Claude and GPT models`)
    /// are preserved, while still falling back to JSON/text `response` envelopes.
    static func parse(_ output: Data, status: Int32 = 0, observed: Date = Date()) -> Result<Summary, Failure> {
        let text = String(decoding: output, as: UTF8.self)
        if let object = envelope(in: text) {
            let error = errorText(object["error"]) ?? ""
            let state = ((object["status"] as? String) ?? "").uppercased()
            if !error.isEmpty || state == "ERROR" || state == "FAILED"
                || state.contains("UNAUTH") || state.contains("SIGN") || state.contains("LOGIN") {
                return .failure(failure(for: error.isEmpty ? (state.isEmpty ? text : state + " " + text) : error))
            }
            if !state.isEmpty, state != "SUCCESS", state != "OK" {
                return .failure(failure(for: state + " " + text))
            }
            // Structured `command.data.groups` carries full-precision fractions,
            // disabled flags and group names; prefer it over the tab-separated text summary.
            if let windows = windows(fromCommand: object, observed: observed), !windows.isEmpty {
                return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                            observedAt: observed, source: .account)))
            }
            if let response = object["response"] as? [String: Any],
               let windows = windows(fromJSON: response, observed: observed), !windows.isEmpty {
                return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                            observedAt: observed, source: .account)))
            }
            if let response = object["response"] as? [Any],
               let windows = windows(fromJSON: response, observed: observed), !windows.isEmpty {
                return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                            observedAt: observed, source: .account)))
            }
            if let response = object["response"] as? String,
               case .success(let limits) = limits(fromResponse: response, observed: observed) {
                return .success(Summary(limits: limits))
            }
            if let windows = windows(fromJSON: object, observed: observed), !windows.isEmpty {
                return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                            observedAt: observed, source: .account)))
            }
            return .failure(.unreadable)
        }
        // Without the envelope, the answer may be the quota summary itself.
        if let data = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
           let value = try? JSONSerialization.jsonObject(with: data),
           let windows = windows(fromJSON: value, observed: observed), !windows.isEmpty {
            return .success(Summary(limits: AgentLimits(provider: .antigravity, windows: windows,
                                                        observedAt: observed, source: .account)))
        }
        return .failure(status == 0 ? .unreadable : failure(for: text))
    }

    /// Parses the `/usage` response string: JSON when the CLI emits one, or
    /// formatted text lines otherwise.
    static func limits(fromResponse response: String, observed: Date) -> Result<AgentLimits, Failure> {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.unreadable) }
        if let data = trimmed.data(using: .utf8),
           let value = try? JSONSerialization.jsonObject(with: data),
           let windows = windows(fromJSON: value, observed: observed), !windows.isEmpty {
            return .success(AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account))
        }
        let windows = windows(fromText: trimmed, observed: observed)
        guard !windows.isEmpty else { return .failure(.unreadable) }
        return .success(AgentLimits(provider: .antigravity, windows: windows, observedAt: observed, source: .account))
    }

    private static func windows(fromCommand object: [String: Any], observed: Date) -> [AgentLimitWindow]? {
        guard let command = object["command"] as? [String: Any],
              command["name"] as? String == "usage",
              let dataObj = command["data"] as? [String: Any],
              let groups = dataObj["groups"] as? [[String: Any]] else { return nil }
        return windows(fromGroups: groups, observed: observed)
    }

    private static func windows(fromGroups groups: [[String: Any]], observed: Date) -> [AgentLimitWindow]? {
        var result: [AgentLimitWindow] = []
        for group in groups {
            if group["disabled"] as? Bool == true || group["enabled"] as? Bool == false { continue }
            let groupName = (group["name"] as? String ?? group["display_name"] as? String
                             ?? group["displayName"] as? String ?? group["id"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let identity = groupIdentity(groupName)
            let buckets = (group["buckets"] ?? group["quotas"] ?? group["windows"]) as? [[String: Any]] ?? []
            for bucket in buckets {
                if let window = window(fromBucket: bucket, groupScope: identity.scope, groupSlug: identity.slug,
                                       at: result.count, observed: observed) {
                    result.append(relabel(window, id: uniqueID(window.id, among: result)))
                }
            }
        }
        return result.isEmpty ? nil : result
    }

    /// Quota buckets anywhere in a JSON report: grouped under `groups`, or
    /// under `buckets`, `quotas`, `windows`, or a list of buckets itself.
    static func windows(fromJSON value: Any, observed: Date = Date()) -> [AgentLimitWindow]? {
        if let dict = value as? [String: Any], let groups = dict["groups"] as? [[String: Any]],
           let grouped = windows(fromGroups: groups, observed: observed) {
            return grouped
        }
        var found: [(bucket: [String: Any], scope: String?, slug: String)] = []
        func visit(_ node: Any, scope: String?, slug: String) {
            if let dict = node as? [String: Any] {
                if dict["disabled"] as? Bool == true || dict["enabled"] as? Bool == false { return }
                let localName = (dict["name"] as? String ?? dict["display_name"] as? String
                                 ?? dict["displayName"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let childIdentity: (scope: String?, slug: String)
                if !localName.isEmpty, dict["buckets"] != nil || dict["quotas"] != nil || dict["windows"] != nil {
                    childIdentity = groupIdentity(localName)
                } else {
                    childIdentity = (scope, slug)
                }
                for key in ["buckets", "quotas", "windows"] {
                    if let list = dict[key] as? [[String: Any]] {
                        for item in list where looksLikeBucket(item) {
                            found.append((item, childIdentity.scope, childIdentity.slug))
                        }
                    }
                }
                for (key, child) in dict where !["buckets", "quotas", "windows"].contains(key) {
                    visit(child, scope: childIdentity.scope, slug: childIdentity.slug)
                }
            } else if let list = node as? [Any] {
                if let dicts = list as? [[String: Any]], !dicts.isEmpty, dicts.allSatisfy(looksLikeBucket) {
                    for item in dicts { found.append((item, scope, slug)) }
                } else {
                    for child in list { visit(child, scope: scope, slug: slug) }
                }
            }
        }
        visit(value, scope: nil, slug: "window")
        guard !found.isEmpty else { return nil }
        var result: [AgentLimitWindow] = []
        for entry in found {
            if let window = window(fromBucket: entry.bucket, groupScope: entry.scope, groupSlug: entry.slug,
                                   at: result.count, observed: observed) {
                result.append(relabel(window, id: uniqueID(window.id, among: result)))
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func looksLikeBucket(_ dict: [String: Any]) -> Bool {
        let keys: Set<String> = ["remaining_fraction", "remainingFraction",
                                 "used_percentage", "usedPercentage", "used_percent", "usedPercent",
                                 "utilization", "remaining_amount", "remainingAmount", "bucket_id", "bucketId"]
        return keys.contains { dict[$0] != nil }
    }

    private static func window(fromBucket dict: [String: Any], groupScope: String?, groupSlug: String,
                               at index: Int, observed: Date) -> AgentLimitWindow? {
        if dict["disabled"] as? Bool == true || dict["enabled"] as? Bool == false { return nil }
        var used: Double?
        if let fraction = double(dict["remaining_fraction"] ?? dict["remainingFraction"]) {
            used = (1 - min(1, max(0, fraction))) * 100
        } else if let percent = double(dict["used_percentage"] ?? dict["usedPercentage"]
                                        ?? dict["used_percent"] ?? dict["usedPercent"]
                                        ?? dict["utilization"]) {
            used = min(100, max(0, percent))
        } else if let remaining = double(dict["remaining_amount"] ?? dict["remainingAmount"]),
                  let total = double(dict["total_amount"] ?? dict["totalAmount"]
                                     ?? dict["limit_amount"] ?? dict["limitAmount"]
                                     ?? dict["quota_amount"] ?? dict["quotaAmount"]
                                     ?? dict["total"] ?? dict["limit"]), total > 0 {
            used = (1 - min(1, max(0, remaining / total))) * 100
        }
        guard let used else { return nil }

        let rawReset = dict["reset_time"] ?? dict["resetTime"] ?? dict["resets_at"] ?? dict["resetsAt"]
        let resetsAt: Date?
        if rawReset == nil || rawReset is NSNull || (rawReset as? String)?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            resetsAt = nil
        } else if let parsed = resetDate(rawReset), parsed > observed {
            resetsAt = parsed
        } else {
            return nil
        }

        let label = ["display_name", "displayName", "name", "window", "refresh_window_label", "refreshWindowLabel"]
            .compactMap { dict[$0] as? String }.first { !$0.isEmpty } ?? ""
        let idText = ["bucket_id", "bucketId", "id", "key"].compactMap { dict[$0] as? String }.first { !$0.isEmpty }
            ?? label
        let rawWindow = (dict["window"] as? String ?? dict["kind"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let words = ([rawWindow, label, dict["refresh_window_label"] as? String ?? "",
                      dict["refreshWindowLabel"] as? String ?? "", idText].joined(separator: " ")).lowercased()
        let (kind, minutes) = windowKind(in: words)
        let slug = slugify(idText, fallback: "\(groupSlug)-\(index)")
        let id = "antigravity.\(String(slug.prefix(40)))"
        let explicitScope = ["scope", "model", "model_id", "modelId"]
            .compactMap { dict[$0] as? String }.first { !$0.isEmpty }
        return AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: explicitScope ?? groupScope,
                                usedPercent: used, resetsAt: resetsAt)
    }

    /// Parses text `/usage` output, including tab-separated rows like
    /// `Claude and GPT models\tWeekly Limit Remaining\t0%\t2026-12-24T13:24:58Z`
    /// and heading-grouped plain text lines.
    private static func windows(fromText text: String, observed: Date) -> [AgentLimitWindow] {
        var result: [AgentLimitWindow] = []
        var headingScope: String?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = strippingANSI(String(raw)).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: .whitespaces)
            }
            let rowScope: String?
            let metricText: String
            if columns.count >= 3, !columns[0].isEmpty {
                rowScope = groupIdentity(columns[0]).scope
                metricText = columns.dropFirst().joined(separator: " ")
            } else {
                if firstPercent(in: line) == nil {
                    if !line.lowercased().contains("disabled") {
                        headingScope = groupIdentity(line).scope
                    }
                    continue
                }
                rowScope = headingScope
                metricText = line
            }
            guard let percent = firstPercent(in: metricText) else { continue }
            let lower = metricText.lowercased()
            let remaining: Bool
            if lower.contains("remaining") || lower.contains("left") || lower.contains("available") {
                remaining = true
            } else if lower.contains("used") || lower.contains("spent") || lower.contains("utiliz") {
                remaining = false
            } else {
                continue
            }
            let resetsAt = resetDate(in: metricText, now: observed)
            if let resetsAt, resetsAt <= observed { continue }
            let (kind, minutes) = windowKind(in: lower)
            let label = stableTextLabel(in: line)
            let base = "antigravity.\(kind.rawValue)\(minutes.map { ".\($0)" } ?? "").\(label.isEmpty ? "window" : label)"
            let id = uniqueID(base, among: result)
            result.append(AgentLimitWindow(id: id, kind: kind, minutes: minutes, scope: rowScope,
                                           usedPercent: min(100, max(0, remaining ? 100 - percent : percent)),
                                           resetsAt: resetsAt))
        }
        return result
    }

    private static func groupIdentity(_ groupName: String) -> (scope: String?, slug: String) {
        let lower = groupName.lowercased()
        if lower.contains("claude") && lower.contains("gpt") {
            return ("Claude/GPT", "claude-gpt")
        }
        var shortened = groupName
        if shortened.lowercased().hasSuffix(" models") {
            shortened = String(shortened.dropLast(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if shortened.isEmpty || shortened.lowercased() == "gemini" {
            return (nil, "gemini")
        }
        return (shortened, slugify(shortened, fallback: "other"))
    }

    private static func slugify(_ text: String, fallback: String) -> String {
        var slug = ""
        var previousDash = false
        for scalar in text.lowercased().unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                slug.unicodeScalars.append(scalar)
                previousDash = false
            } else if !slug.isEmpty, !previousDash {
                slug.append("-")
                previousDash = true
            }
        }
        if slug.hasSuffix("-") { slug.removeLast() }
        return slug.isEmpty ? fallback : slug
    }

    private static func envelope(in text: String) -> [String: Any]? {
        func object(_ text: String) -> [String: Any]? {
            guard let data = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["status"] != nil || object["response"] != nil || object["error"] != nil || object["command"] != nil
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
        if matches(lower, #"\b(?:week|weekly|7\s*[- ]?\s*(?:days?|d)|seven_day)\b"#) {
            return (.weekly, 10_080)
        }
        if matches(lower, #"\b(?:5\s*[- ]?\s*(?:hours?|hrs?|h)|five\s*[- _]?\s*hours?|five_hour|session|hourly)\b"#) {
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

    /// Bounded duration-to-minutes conversion so a huge value from the CLI
    /// can never overflow `Int`.
    private static func minutes(in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"\b(\d+)\s*[- ]?\s*(hours?|hrs?|h|days?|d|weeks?|w|minutes?|mins?|m)\b"#) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let value = Int(ns.substring(with: match.range(at: 1))), value > 0 else { return nil }
        switch ns.substring(with: match.range(at: 2)).first {
        case "w": return value <= 52 ? value * 10_080 : nil
        case "d": return value <= 365 ? value * 1_440 : nil
        case "h": return value <= 720 ? value * 60 : nil
        case "m": return value <= 100_800 ? value : nil
        default: return nil
        }
    }

    private static func strippingANSI(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\u001B\[[0-9;]*[A-Za-z]"#) else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "")
    }

    private static func resetDate(_ value: Any?) -> Date? {
        if let text = value as? String { return AgentTimestamp.parse(text) }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return AgentLogParser.seconds(number)
        }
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
                guard let value = Int(ns.substring(with: match.range(at: 1))), value > 0 else { continue }
                switch ns.substring(with: match.range(at: 2)).first {
                case "d": if value <= 365 { seconds += Double(value) * 86_400 }
                case "h": if value <= 720 { seconds += Double(value) * 3_600 }
                default: if value <= 100_800 { seconds += Double(value) * 60 }
                }
            }
        }
        return seconds > 0 ? now.addingTimeInterval(seconds) : nil
    }

    private static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            let d = number.doubleValue
            return d.isFinite ? d : nil
        }
        if let text = value as? String, let d = Double(text.trimmingCharacters(in: .whitespaces)) {
            return d.isFinite ? d : nil
        }
        return nil
    }

    private static func versionKey(for executable: URL) -> VersionKey? {
        var info = stat()
        guard stat(executable.path, &info) == 0 else { return nil }
        return VersionKey(path: executable.path, inode: UInt64(info.st_ino),
                          size: UInt64(max(0, info.st_size)),
                          modifiedSeconds: info.st_mtimespec.tv_sec,
                          modifiedNanoseconds: info.st_mtimespec.tv_nsec)
    }

    // MARK: Running

    /// A cancellable, bounded CLI invocation; pause or disabling stops it immediately.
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

        private func execute(_ executable: URL, arguments: [String], environment: [String: String],
                             workingDirectory: URL? = nil,
                             timeout: TimeInterval, maxOutputBytes: Int) -> BoundedProcessRunner.Result? {
            let token = BoundedProcessCancellation()
            let accepted = lock.withLock { () -> Bool in
                guard !cancelled else { return false }
                cancellation = token
                return true
            }
            guard accepted else { return nil }
            defer { lock.withLock { cancellation = nil } }
            return BoundedProcessRunner.run(executable.path, arguments, timeout: timeout,
                                            maxOutputBytes: maxOutputBytes, environment: environment,
                                            workingDirectory: workingDirectory,
                                            standardInputNull: true,
                                            cancellation: token)
        }

        func run(_ executable: URL, environment: [String: String],
                 timeout: TimeInterval = AgentAntigravityServer.timeout) -> Result<Summary, Failure> {
            guard !lock.withLock({ cancelled }) else { return .failure(.unreachable) }
            let deadline = Date().addingTimeInterval(max(0.1, timeout))

            // Verify `agy >= 1.1.11` before running print-mode `/usage`.
            let key = AgentAntigravityServer.versionKey(for: executable)
            let cached = key.flatMap { k in AgentAntigravityServer.versionLock.withLock { AgentAntigravityServer.versionCache[k] } }
            if let cached {
                if case .failure(let failure) = cached { return .failure(failure) }
            } else {
                guard let probe = execute(executable, arguments: ["--version"], environment: environment,
                                          timeout: min(5, max(0.1, deadline.timeIntervalSinceNow)),
                                          maxOutputBytes: 16 << 10),
                      !lock.withLock({ cancelled }), !probe.timedOut else { return .failure(.unreachable) }
                let banner = String(decoding: probe.output, as: UTF8.self)
                if let parsed = AgentAntigravityServer.parseVersion(banner) {
                    if !AgentAntigravityServer.isSupportedVersion(parsed) {
                        if let key {
                            AgentAntigravityServer.versionLock.withLock {
                                AgentAntigravityServer.versionCache[key] = .failure(.outdated)
                            }
                        }
                        return .failure(.outdated)
                    }
                    guard probe.status == 0 else { return .failure(.unreachable) }
                    if let key {
                        AgentAntigravityServer.versionLock.withLock {
                            AgentAntigravityServer.versionCache[key] = .success(())
                        }
                    }
                } else {
                    let reason = AgentAntigravityServer.failure(for: banner)
                    if reason == .outdated || banner.lowercased().contains("--version") {
                        if let key {
                            AgentAntigravityServer.versionLock.withLock {
                                AgentAntigravityServer.versionCache[key] = .failure(.outdated)
                            }
                        }
                        return .failure(.outdated)
                    }
                    return .failure(.unreachable)
                }
            }

            // Isolate the CLI in an empty owner-only temp directory so it never
            // reads the user's `mcp_config.json`, `hooks.json`, plugins,
            // workspace files, or leaves log files behind in `~/.gemini`.
            let rawScratch = FileManager.default.temporaryDirectory
                .appending(path: "vorssaint-antigravity-\(UUID().uuidString)", directoryHint: .isDirectory)
            do {
                try FileManager.default.createDirectory(at: rawScratch, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
            } catch { return .failure(.unreachable) }
            let scratch = rawScratch.resolvingSymlinksInPath()
            defer { try? FileManager.default.removeItem(at: scratch) }

            let remaining = deadline.timeIntervalSinceNow
            let arguments = [
                "--gemini_dir", scratch.path,
                "--app_data_dir", "isolated",
                "--log-file", scratch.appending(path: "cli.log").path,
                "-p", "/usage",
                "--output-format", "json",
                "--print-timeout", "20s",
            ]
            guard !lock.withLock({ cancelled }), remaining > 0,
                  let result = execute(executable,
                                       arguments: arguments,
                                       environment: environment,
                                       workingDirectory: scratch,
                                       timeout: remaining,
                                       maxOutputBytes: AgentAntigravityServer.maximumOutput),
                  !lock.withLock({ cancelled }), !result.timedOut else { return .failure(.unreachable) }
            return AgentAntigravityServer.parse(result.output, status: result.status, observed: Date())
        }
    }
}
