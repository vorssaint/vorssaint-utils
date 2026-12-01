// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A rule that names links by a pattern instead of one site: a wildcard for
/// shapes a site rule cannot say (`jira.*`, `https://meet.google.com/*`), or a
/// regular expression for anything beyond that.
struct BrowserPickerPattern: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Hashable {
        case wildcard
        case regularExpression
    }

    enum Problem: Equatable {
        case empty
        /// A wildcard without a host part, such as `/docs/*`.
        case missingHost
        case invalidRegularExpression
    }

    var kind: Kind
    var text: String

    /// How long one rule may search while routing a link or while the editor
    /// checks a test link. A slow expression must not stall the picker or the
    /// app.
    private static let matchingBudget: TimeInterval = 0.01
    /// A longer subject makes a backtracking expression expensive. Such a link
    /// is offered to the picker instead of being handed to an expression.
    private static let maxRegularExpressionLinkLength = 4096
    /// Compiling an expression is unbounded work in the editor, so a pattern
    /// longer than this cannot be saved.
    private static let maxRegularExpressionLength = 512

    /// Why the pattern cannot be saved, or nil when it can.
    var problem: Problem? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .empty }
        switch kind {
        case .wildcard:
            return Self.wildcardParts(text.lowercased()).host.isEmpty ? .missingHost : nil
        case .regularExpression:
            return Self.regularExpression(text) == nil ? .invalidRegularExpression : nil
        }
    }

    func matches(_ url: URL) -> Bool {
        guard problem == nil, let link = Link(url) else { return false }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .wildcard: return Self.wildcardMatches(text, link)
        case .regularExpression: return Self.regularExpressionMatches(text, link)
        }
    }

    // MARK: - Link

    /// A web link in the parts a pattern looks at. The host has the same form
    /// a site rule stores, so both kinds of rule see one host. Query and
    /// fragment are kept apart from the path so a wildcard in the path can
    /// describe it without also describing tracking parameters.
    struct Link {
        let scheme: String
        let host: String
        let hostWithPort: String
        /// The percent-encoded path, "/" when the link has none.
        let path: String
        /// The percent-encoded query and fragment, without their delimiters.
        let query: String?
        let fragment: String?
        /// Path, query and fragment.
        let pathAndLater: String

        var full: String { "\(scheme)://\(hostWithPort)\(pathAndLater)" }

        init?(_ url: URL) {
            guard let host = BrowserPickerRules.host(of: url),
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let scheme = components.scheme?.lowercased() else { return nil }
            self.scheme = scheme
            self.host = host
            hostWithPort = components.port.map { "\(host):\($0)" } ?? host
            let path = components.percentEncodedPath
            self.path = path.isEmpty ? "/" : path
            query = components.percentEncodedQuery
            fragment = components.percentEncodedFragment
            var later = self.path
            if let query = self.query { later += "?" + query }
            if let fragment = self.fragment { later += "#" + fragment }
            pathAndLater = later
        }
    }

    // MARK: - Wildcards

    /// A wildcard reads as `[scheme://]host[/path…][\?query][#fragment]`.
    ///
    /// - The host part follows a site rule: `github.com` also takes its
    ///   subdomains, and `*.zoom.us` takes `zoom.us` itself as well. With a
    ///   wildcard elsewhere (`jira.*`) it is matched as written, anchored at
    ///   both ends. A port in the pattern must match; without one any port does.
    /// - A scheme, when given, must match: `http://*` takes only plain http.
    /// - In the path, `*` stands for any text and `?` for one character. The
    ///   path is matched against the link's path alone, so a tracking query
    ///   never breaks `example.com/p?ge` matching `/page?ref=mail`.
    /// - `\?` is a literal query delimiter and starts a query pattern, such as
    ///   `example.com/a\?tab=*`. `#` starts a fragment pattern. Both are
    ///   matched against their own part of the link and require that part to
    ///   be present, so `example.com/a\?*` takes `a?` but not `a`; `*` and `?`
    ///   remain wildcards there. A backslash escapes the next character
    ///   everywhere.
    static func wildcardMatches(_ text: String, _ link: Link) -> Bool {
        let parts = wildcardParts(text)
        guard !parts.host.isEmpty else { return false }
        if let scheme = parts.scheme, !glob(scheme, link.scheme) { return false }
        guard hostMatches(parts.host, link) else { return false }
        guard !parts.rest.isEmpty else { return true }

        let suffixes = wildcardSuffixes(parts.rest)
        guard glob(suffixes.path, link.path, ignoringCase: false) else { return false }
        if let query = suffixes.query {
            guard let linkQuery = link.query,
                  glob(query, linkQuery, ignoringCase: false) else { return false }
        }
        if let fragment = suffixes.fragment {
            guard let linkFragment = link.fragment,
                  glob(fragment, linkFragment, ignoringCase: false) else { return false }
        }
        return true
    }

    /// Splits a wildcard into its scheme, host and the rest. Scheme and host
    /// are lowercased, the rest keeps its case.
    static func wildcardParts(_ text: String) -> (scheme: String?, host: String, rest: String) {
        var remainder = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        var scheme: String?
        if let mark = remainder.range(of: "://") {
            scheme = remainder[..<mark.lowerBound].lowercased()
            remainder = remainder[mark.upperBound...]
        }
        let end = remainder.firstIndex(of: "/") ?? remainder.endIndex
        var host = remainder[..<end].lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        return (scheme, host, String(remainder[end...]))
    }

    /// Splits what follows the host into path, query and fragment patterns.
    /// An unescaped `?` is part of the path and a one-character wildcard; a
    /// `\?` is the literal query delimiter. A `#` is the fragment delimiter
    /// unless it is escaped.
    private static func wildcardSuffixes(_ rest: String) -> (path: String, query: String?, fragment: String?) {
        let text = String(rest)
        let queryMark = text.range(of: "\\?")
        var fragmentMark: Range<String.Index>?
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "#" {
                let unescaped = index == text.startIndex || text[text.index(before: index)] != "\\"
                if unescaped {
                    fragmentMark = index..<text.index(after: index)
                    break
                }
            }
            index = text.index(after: index)
        }
        let end = text.endIndex
        let pathEnd = min(queryMark?.lowerBound ?? end, fragmentMark?.lowerBound ?? end)
        let path = String(text[..<pathEnd])
        var query: String?
        if let queryMark = queryMark, queryMark.lowerBound == pathEnd {
            let queryEnd = fragmentMark?.lowerBound ?? end
            query = queryMark.upperBound == queryEnd ? "" : String(text[queryMark.upperBound..<queryEnd])
        }
        let fragment = fragmentMark.map { mark in
            mark.upperBound == end ? "" : String(text[mark.upperBound...])
        }
        return (path, query, fragment)
    }

    private static func hostMatches(_ pattern: String, _ link: Link) -> Bool {
        let host = pattern.contains(":") ? link.hostWithPort : link.host
        if pattern.hasPrefix("*.") {
            let base = String(pattern.dropFirst(2))
            if !base.isEmpty, !base.contains("*"), !base.contains("?") {
                return host == base || host.hasSuffix("." + base)
            }
        }
        if pattern.contains("*") || pattern.contains("?") { return glob(pattern, host) }
        return host == pattern || host.hasSuffix("." + pattern)
    }

    /// Anchored glob: `*` is any run of characters, slashes included, `?` is
    /// one character, and a backslash makes the next character literal, so
    /// `\?` matches a question mark and `\*` matches an asterisk.
    static func glob(_ pattern: String, _ text: String, ignoringCase: Bool = true) -> Bool {
        var expression = "^"
        var iterator = pattern.makeIterator()
        while let character = iterator.next() {
            if character == "\\" {
                if let escaped = iterator.next() {
                    expression += NSRegularExpression.escapedPattern(for: String(escaped))
                } else {
                    expression += NSRegularExpression.escapedPattern(for: "\\")
                }
                continue
            }
            switch character {
            case "*": expression += ".*"
            case "?": expression += "."
            default: expression += NSRegularExpression.escapedPattern(for: String(character))
            }
        }
        expression += "$"
        guard let regex = try? NSRegularExpression(pattern: expression,
                                                   options: ignoringCase ? [.caseInsensitive] : [])
        else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    // MARK: - Regular expressions

    /// A regular expression is searched for in the whole link, such as
    /// `https://example.com/page?x=1`, ignoring case. It matches anywhere
    /// unless it anchors itself with `^` or `$`. Matching is time-bounded and
    /// very long links are refused, so a slow expression cannot hold up
    /// routing or the rule editor.
    static func regularExpressionMatches(_ text: String, _ link: Link) -> Bool {
        guard let expression = regularExpression(text) else { return false }
        let full = link.full
        guard full.utf8.count <= maxRegularExpressionLinkLength else { return false }
        let deadline = Date().addingTimeInterval(matchingBudget)
        var matched = false
        expression.enumerateMatches(in: full, options: [.reportProgress],
                                    range: NSRange(full.startIndex..., in: full)) { result, _, stop in
            if result != nil { matched = true }
            if matched || Date() > deadline { stop.pointee = true }
        }
        return matched
    }

    private static func regularExpression(_ text: String) -> NSRegularExpression? {
        guard text.utf8.count <= maxRegularExpressionLength else { return nil }
        return try? NSRegularExpression(pattern: text, options: [.caseInsensitive])
    }
}
