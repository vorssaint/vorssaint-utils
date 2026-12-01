// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import UniformTypeIdentifiers

enum URLCleaning {
    private static let trackedParameters: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
        "utm_id", "utm_name", "utm_reader", "utm_viz_id", "utm_pubreferrer",
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid",
        "mc_cid", "mc_eid", "igshid", "twclid", "ttclid", "li_fat_id",
        "mkt_tok", "_hsenc", "_hsmi", "__twitter_impression",
        "fb_action_ids", "fb_action_types", "fb_source", "mibextid",
    ]

    /// Trackers that only one site uses. A global list cannot hold these: `si`
    /// is a share token on YouTube but a real parameter elsewhere, and `t` is a
    /// tracker on X while it is the playback position on YouTube. Matching on
    /// the host is what keeps removing one from breaking the other.
    ///
    /// Keys match the host itself or any subdomain of it.
    private static let hostParameters: [String: Set<String>] = [
        "youtube.com": ["si", "pp", "feature", "kw"],
        "youtu.be": ["si", "pp", "feature", "kw"],
        "twitter.com": ["s", "t", "cn", "src", "refsrc", "ref_src", "ref_url"],
        "x.com": ["s", "t", "cn", "src", "refsrc", "ref_src", "ref_url"],
        "instagram.com": ["igsh"],
        "spotify.com": ["si"],
        // Reddit's share sheet routes through branch.io, whose deep link fields
        // start with a literal `$`. Links often carry them percent-encoded as
        // `%24…`, but only the decoded spelling is listed: `decodedName` decodes
        // the name half of each pair before the rules see it. ClearURLs lists
        // both because it matches the raw query with regex.
        "reddit.com": [
            "correlation_id", "ref_campaign", "ref_source", "rdt", "share_id",
            "_branch_match_id", "$deep_link", "$3p", "$original_url",
        ],
        "tiktok.com": [
            "u_code", "preview_pb", "_d", "_t", "_r", "timestamp", "user_id",
            "share_app_name", "share_iid",
        ],
        "bilibili.com": [
            "spm_id_from", "from_spmid", "from_source", "share_source", "share_from",
            "share_medium", "share_plat", "share_tag", "share_session_id", "msource",
            "refer_from", "seid", "unique_k", "vd_source", "plat_id", "buvid", "bbid",
            "up_id", "is_story_h5", "timestamp", "ts", "visit_id", "session_id",
            "broadcast_type", "is_room_feed",
        ],
        "xiaohongshu.com": [
            "xhsshare", "author_share", "xsec_source", "share_from_user_hidden",
            "shareredid", "share_id", "exsource", "app_version", "app_platform",
            "apptime", "appuid",
        ],
        // Search and list pages. Product pages go further, see
        // `amazonProduct`. Affiliate fields (`tag`, `linkcode`, `camp`,
        // `creative`, `ascsubtag`) are here too, as in ClearURLs and AdGuard.
        amazonSite: [
            "tag", "linkcode", "linkid", "camp", "creative", "creativeasin", "ascsubtag",
            "ref", "ref_", "qid", "sr", "sprefix", "crid", "dib", "dib_tag", "content-id",
            "pd_rd_i", "pd_rd_r", "pd_rd_w", "pd_rd_wg",
            "pf_rd_i", "pf_rd_m", "pf_rd_p", "pf_rd_r", "pf_rd_s", "pf_rd_t", "_encoding",
        ],
    ]

    /// One key for every Amazon storefront, since `amazon.de` and
    /// `amazon.co.jp` cannot share a suffix key.
    static let amazonSite = "amazon.*"

    private static let amazonStorefronts: Set<String> = [
        "com", "ca", "com.mx", "com.br", "co.uk", "ie", "de", "fr", "it", "es", "nl",
        "se", "pl", "com.be", "com.tr", "ae", "sa", "eg", "in", "co.jp", "com.au",
        "sg", "cn", "co.za",
    ]

    /// What a product page needs besides its ASIN: the variant, the
    /// condition and the seller. Everything else in its query is decoration
    /// Amazon keeps adding to, so it is not worth listing name by name.
    private static let amazonProductParameters: Set<String> = ["th", "psc", "smid"]

    /// A cleaned link and the names taken out of it, so every surface that
    /// cleans can say what it removed instead of only that something changed.
    struct Result: Equatable {
        let url: String
        let removed: [String]
    }

    /// What the user changed about the tables above: names they added, and
    /// built-in names they switched off. Stored as a difference rather than a
    /// copy of the tables, so names added in a later version of the app still
    /// reach someone who has already edited their rules.
    ///
    /// Both maps are keyed the way `hostParameters` is, with `allSites` for
    /// the rules that apply everywhere.
    struct Rules: Equatable {
        var added: [String: Set<String>] = [:]
        var disabled: [String: Set<String>] = [:]

        static let none = Rules()
    }

    /// One row of a site's rules, as Settings shows it.
    struct RuleGroup: Identifiable, Equatable {
        let site: String
        let entries: [Entry]

        var id: String { site }
        var enabledCount: Int { entries.filter(\.isEnabled).count }

        struct Entry: Identifiable, Equatable {
            let name: String
            let isBuiltIn: Bool
            let isEnabled: Bool

            var id: String { name }
        }
    }

    /// The key the global rules live under. Empty so a stored token reads as
    /// `|ref` for a global name and `youtube.com|si` for a site one.
    static let allSites = ""

    /// The single row standing for every `utm_` name. The cleaner matches the
    /// prefix, so listing `utm_source` and its siblings separately would show
    /// rows that cannot be switched off on their own.
    static let utmWildcard = "utm_*"

    /// The global list as Settings shows it: the wildcard row, then the names
    /// the prefix does not already cover.
    static var globalBuiltInNames: [String] {
        [utmWildcard] + trackedParameters.filter { !$0.hasPrefix("utm_") }.sorted()
    }

    /// What a surface says after cleaning. The choice lives here so the
    /// Settings page, the menu panel and the Command Bar action cannot drift
    /// apart, and so it can be pinned without a view.
    enum Outcome: Equatable {
        case notAURL
        case unchanged
        case rewritten
        case removed([String])
    }

    static func outcome(for result: Result?, input: String) -> Outcome {
        guard let result else { return .notAURL }
        guard result.removed.isEmpty else { return .removed(result.removed) }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.url == trimmed ? .unchanged : .rewritten
    }

    /// Reads the three stored strings into one value. The global additions
    /// keep the plain comma-separated key they have always used, so nothing
    /// has to be migrated when site rules arrive.
    static func rules(globalNames: String?, siteNames: String?, disabledNames: String?) -> Rules {
        var added = tokens(from: siteNames)
        added[allSites] = customParameters(from: globalNames)
        added = added.filter { !$0.value.isEmpty }
        return Rules(added: added, disabled: tokens(from: disabledNames).filter { !$0.value.isEmpty })
    }

    static func clean(_ text: String, rules: Rules = .none) -> Result? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace),
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host,
              components.url != nil else {
            return nil
        }

        // URLComponents validates the link and supplies its host, but can
        // re-encode existing escapes when a query also contains literal Unicode.
        // Slice the original text by scalars so combining marks cannot hide
        // a query delimiter inside a Character.
        let scalars = trimmed.unicodeScalars
        let fragmentStart = scalars.firstIndex(of: "#") ?? scalars.endIndex
        if let product = amazonProduct(scalars, fragmentStart: fragmentStart,
                                       components: components, host: host, rules: rules) {
            return product
        }
        guard let queryStart = scalars[..<fragmentStart].firstIndex(of: "?") else {
            return Result(url: trimmed, removed: [])
        }
        let query = scalars[scalars.index(after: queryStart)..<fragmentStart]
        var removed: [String] = []
        let matcher = Self.matcher(for: host, rules: rules)
        let kept = query.split(separator: "&", omittingEmptySubsequences: false)
            .filter { pair in
                let name = Self.decodedName(ofRawPair: pair)
                guard matcher.matches(name) else { return true }
                if !removed.contains(name) { removed.append(name) }
                return false
            }
        guard !removed.isEmpty else {
            return Result(url: trimmed, removed: [])
        }

        let survivingQuery = kept.map { String($0) }.joined(separator: "&")
        let url = String(scalars[..<queryStart])
            + (kept.isEmpty ? "" : "?" + survivingQuery)
            + String(scalars[fragmentStart...])
        return Result(url: url, removed: removed)
    }

    /// A product page reduced to `/dp/ASIN`. The title slug goes with the
    /// rest of the path, apart from a language prefix such as `/-/en/`. The
    /// saved rules come first, as on any other page: a name switched off for
    /// all sites or for Amazon stays, and a name added to clean goes. Only
    /// what they don't mention falls back to `amazonProductParameters`. With
    /// every Amazon name switched off the link is left to the ordinary rules.
    private static func amazonProduct(_ scalars: String.UnicodeScalarView,
                                      fragmentStart: String.UnicodeScalarView.Index,
                                      components: URLComponents, host: String,
                                      rules: Rules) -> Result? {
        guard isAmazonStorefront(host) else { return nil }
        let disabled = rules.disabled[amazonSite] ?? []
        guard !(hostParameters[amazonSite] ?? []).isSubset(of: disabled),
              let asin = amazonASIN(inPath: components.percentEncodedPath),
              let schemeEnd = scalars.firstIndex(of: ":") else {
            return nil
        }
        let authorityStart = scalars.index(schemeEnd, offsetBy: 3)
        let pathStart = scalars[authorityStart..<fragmentStart]
            .firstIndex { $0 == "/" || $0 == "?" } ?? fragmentStart
        let queryStart = scalars[pathStart..<fragmentStart].firstIndex(of: "?")

        let matcher = Self.matcher(for: host, rules: rules)
        let disabledGlobally = rules.disabled[allSites] ?? []
        let switchedOff = siteKeys(matching: host, rules: rules)
            .reduce(disabledGlobally) { $0.union(rules.disabled[$1] ?? []) }
        // The `/ref=…` segment is the same field as `ref` in the query, so it
        // stays when that name is switched off.
        let keepsRef = !matcher.matches("ref") && switchedOff.contains("ref")
        let pathSegments = components.percentEncodedPath.split(separator: "/")
        let refSegment = pathSegments.first { $0.lowercased().hasPrefix("ref=") }
        // `/-/en/` picks the page language on a storefront, so it stays.
        var language = ""
        if pathSegments.count > 1, pathSegments[0] == "-", isAmazonLanguage(pathSegments[1]) {
            language = "/-/" + String(pathSegments[1])
        }
        var removed: [String] = []
        if refSegment != nil, !keepsRef {
            removed.append("ref")
        }
        var kept: [Substring.UnicodeScalarView] = []
        if let queryStart {
            let query = scalars[scalars.index(after: queryStart)..<fragmentStart]
            for pair in query.split(separator: "&") {
                // Compared in lowercase like the rules, but named as the link
                // spells it, as on the search page.
                let name = decodedName(ofRawPair: pair)
                let lowered = name.lowercased()
                let keptUTM = lowered.hasPrefix("utm_") && disabledGlobally.contains(utmWildcard)
                let wanted = switchedOff.contains(lowered) || amazonProductParameters.contains(lowered) || keptUTM
                if wanted, !matcher.matches(lowered) {
                    kept.append(pair)
                } else if !name.isEmpty, !removed.contains(name) {
                    removed.append(name)
                }
            }
        }

        var url = String(scalars[..<pathStart])
        url += language + "/dp/" + asin
        if keepsRef, let refSegment {
            url += "/" + String(refSegment)
        }
        if !kept.isEmpty {
            url += "?" + kept.map { String($0) }.joined(separator: "&")
        }
        url += String(scalars[fragmentStart...])
        return Result(url: url, removed: removed)
    }

    /// The `en` in `/-/en/`, or a regional form such as `zh_TW`.
    private static func isAmazonLanguage(_ segment: Substring) -> Bool {
        guard (2...5).contains(segment.count), !["dp", "gp"].contains(segment.lowercased()) else {
            return false
        }
        return segment.allSatisfy { $0.isASCII && ($0.isLetter || $0 == "_") }
    }

    private static func isAmazonStorefront(_ host: String) -> Bool {
        let normalized = host.lowercased()
        return amazonStorefronts.contains { suffix in
            normalized == "amazon." + suffix || normalized.hasSuffix(".amazon." + suffix)
        }
    }

    /// The ASIN after `/dp/`, `/gp/product/` or the mobile `/gp/aw/d/`.
    private static func amazonASIN(inPath path: String) -> String? {
        let segments = path.split(separator: "/").map { $0.lowercased() }
        for index in segments.indices {
            let rest = segments[index...]
            let width: Int
            if rest.starts(with: ["dp"]) {
                width = 1
            } else if rest.starts(with: ["gp", "product"]) {
                width = 2
            } else if rest.starts(with: ["gp", "aw", "d"]) {
                width = 3
            } else {
                continue
            }
            guard index + width < segments.count else { continue }
            let candidate = segments[index + width].uppercased()
            if candidate.count == 10, candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                return candidate
            }
        }
        return nil
    }

    static func ruleGroups(rules: Rules) -> [RuleGroup] {
        let sites = Set(hostParameters.keys)
            .union(rules.added.keys)
            .union(rules.disabled.keys)
            .subtracting([allSites])
        let groups = [group(for: allSites, builtIn: globalBuiltInNames, rules: rules)]
            + sites.sorted().map {
                group(for: $0, builtIn: (hostParameters[$0] ?? []).sorted(), rules: rules)
            }
        return groups.filter { !$0.entries.isEmpty }
    }

    /// Comma-separated names, the format the global custom list has always
    /// been stored in.
    static func customParameters(from storedValue: String?) -> Set<String> {
        Set(split(storedValue).map { $0.lowercased() })
    }

    static func storageValue(forNames names: Set<String>) -> String {
        names.sorted().joined(separator: ", ")
    }

    /// `host|name` tokens, used by both the site additions and the switched
    /// off built-ins.
    static func tokens(from storedValue: String?) -> [String: Set<String>] {
        var map: [String: Set<String>] = [:]
        for token in split(storedValue) {
            let parts = token.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let name = String(parts[1]).lowercased()
            guard !name.isEmpty else { continue }
            map[String(parts[0]).lowercased(), default: []].insert(name)
        }
        return map
    }

    static func storageValue(forTokens map: [String: Set<String>]) -> String {
        map.keys.sorted()
            .flatMap { site in (map[site] ?? []).sorted().map { "\(site)|\($0)" } }
            .joined(separator: ",")
    }

    /// Accepts what someone is likely to paste into the site field — a bare
    /// host, a `www.` host or a whole link — and answers with the host key the
    /// rules are stored under, or nil when it is not a host at all.
    static func siteKey(from text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = value.range(of: "://") {
            value = String(value[scheme.upperBound...])
        }
        if let end = value.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
            value = String(value[..<end])
        }
        // `URLComponents.host` carries neither a login nor a port, so a key
        // that kept them would never match the link it was written for.
        if let login = value.lastIndex(of: "@") {
            value = String(value[value.index(after: login)...])
        }
        // Colons inside a bracketed IPv6 host belong to the address.
        let portSearchStart = value.hasPrefix("[")
            ? value.firstIndex(of: "]") ?? value.endIndex
            : value.startIndex
        if let port = value[portSearchStart...].firstIndex(of: ":") {
            value = String(value[..<port])
        }
        if value.hasPrefix("www.") {
            value = String(value.dropFirst(4))
        }
        guard value.contains("."), !value.hasPrefix("."), !value.hasSuffix("."),
              value.allSatisfy({ !$0.isWhitespace && $0 != "|" && $0 != "," }) else {
            return nil
        }
        return value
    }

    /// A name is a single query parameter, so anything a query cannot carry as
    /// one name is rejected rather than silently stored.
    static func parameterName(from text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty,
              value.allSatisfy({ !$0.isWhitespace && $0 != "|" && $0 != "," && $0 != "&" && $0 != "=" }) else {
            return nil
        }
        return value
    }

    /// The name half of one percent-encoded `name=value` pair, decoded so a
    /// tracker a link spells as `%75tm_source` or `%24deep_link` is still the
    /// name the rules list. A pair carrying no `=` is a bare flag, so the
    /// whole pair is its name and is matched like any other: a lone
    /// `utm_source` goes, which is what the link dropping the pair meant. Only
    /// an escape that will not decode at all falls back to the raw text, and
    /// even that is matched as written — `utm_%ff` still answers to the
    /// `utm_` prefix.
    private static func decodedName(ofRawPair pair: String.UnicodeScalarView.SubSequence) -> String {
        let raw = String(pair.prefix { $0 != "=" })
        guard raw.contains("%") else { return raw }
        return raw.removingPercentEncoding ?? raw
    }

    private struct Matcher {
        let names: Set<String>
        let matchesUTMPrefix: Bool

        func matches(_ name: String) -> Bool {
            let normalized = name.lowercased()
            return names.contains(normalized) || (matchesUTMPrefix && normalized.hasPrefix("utm_"))
        }
    }

    private static func matcher(for host: String, rules: Rules) -> Matcher {
        let disabledGlobally = rules.disabled[allSites] ?? []
        var names = trackedParameters.filter {
            !$0.hasPrefix("utm_") && !disabledGlobally.contains($0)
        }
        names.formUnion((rules.added[allSites] ?? []).subtracting(disabledGlobally))
        for site in siteKeys(matching: host, rules: rules) {
            let disabled = rules.disabled[site] ?? []
            names.formUnion((hostParameters[site] ?? []).filter { !disabled.contains($0) })
            names.formUnion((rules.added[site] ?? []).subtracting(disabled))
        }
        return Matcher(names: names, matchesUTMPrefix: !disabledGlobally.contains(utmWildcard))
    }

    /// Site rules are additive: `open.spotify.com` picks up the `spotify.com`
    /// set, and a host that matches nothing keeps only the global rules.
    private static func siteKeys(matching host: String, rules: Rules) -> [String] {
        let normalized = host.lowercased()
        let isAmazon = isAmazonStorefront(normalized)
        return Set(hostParameters.keys).union(rules.added.keys).union(rules.disabled.keys)
            .filter {
                !$0.isEmpty && (normalized == $0 || normalized.hasSuffix("." + $0)
                    || ($0 == amazonSite && isAmazon))
            }
            .sorted()
    }

    private static func group(for site: String, builtIn: [String], rules: Rules) -> RuleGroup {
        let disabled = rules.disabled[site] ?? []
        let added = (rules.added[site] ?? []).subtracting(builtIn)
        let entries = builtIn.map {
            RuleGroup.Entry(name: $0, isBuiltIn: true, isEnabled: !disabled.contains($0))
        } + added.sorted().map {
            RuleGroup.Entry(name: $0, isBuiltIn: false, isEnabled: !disabled.contains($0))
        }
        return RuleGroup(site: site, entries: entries)
    }

    private static func split(_ storedValue: String?) -> [String] {
        (storedValue ?? "")
            .split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    // MARK: - Automatic rewrite

    /// Whether the clipboard can be rewritten with a cleaned link without
    /// losing anything the user copied. The rewrite keeps the text, the URL
    /// and a supported link preview. Other types must be text, a link, or an
    /// app's private note about the copy. Refuse a pasteboard that also carries
    /// content of its own: a picture, a file or a
    /// promise to deliver one, a document. A link next to such content is only
    /// its textual fallback (a browser's "Copy Image" also carries the image
    /// URL as text). A copy an app marked concealed or transient is not an
    /// ordinary copy either, and is left alone.
    static func canRewritePasteboard(types: [String]) -> Bool {
        guard !types.isEmpty else { return false }
        return types.allSatisfy(typeSurvivesRewrite)
    }

    private static let plainPasteboardTypes: Set<String> = [
        "public.utf8-plain-text", "public.url", "public.url-name",
        "NSStringPboardType", "NSURLPboardType",
    ]

    /// Marks from the nspasteboard.org convention: concealed is a password
    /// manager handing over a secret, transient is content about to be put
    /// back by whoever placed it.
    private static let untouchablePasteboardTypes: Set<String> = [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
    ]

    /// A file being copied or promised, under the names that are not types
    /// the system knows and would otherwise pass as private notes.
    private static let filePasteboardTypes: Set<String> = [
        "NSFilenamesPboardType",
        "com.apple.NSFilePromiseItemMetaData",
        "Apple files promise pasteboard type",
    ]

    private static func typeSurvivesRewrite(_ rawValue: String) -> Bool {
        if plainPasteboardTypes.contains(rawValue) { return true }
        // Safari's preview is declared data, not text or a URL. Its navigation
        // addresses are rewritten separately before the copy is replaced.
        if rawValue == "com.apple.linkpresentation.metadata" { return true }
        if untouchablePasteboardTypes.contains(rawValue) || filePasteboardTypes.contains(rawValue) {
            return false
        }
        // Unknown to the system, or a dynamic stand-in for a legacy name: an
        // app's private note about the copy, such as a browser's source page
        // or a messaging app's reference to the message. The text does not
        // depend on it, and real content always comes with a type of its own
        // next to it.
        guard let type = UTType(rawValue), type.isDeclared else { return true }
        if type.conforms(to: .fileURL) { return false }
        // Formatted text of the same link: dropped by the rewrite, and
        // nothing is lost that the cleaned link does not say better. An RTFD
        // with an attachment would put an attachment mark in the plain text,
        // which is then no longer a link to clean.
        return type.conforms(to: .text) || type.conforms(to: .url)
            || type.conforms(to: .rtfd) || type.conforms(to: .flatRTFD)
    }
}
