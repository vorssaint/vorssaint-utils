// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A parsed `vorssaint://` link. Pure and side-effect free: `DeepLinkRouter`
/// decides whether the feature is installed and whether a window can open;
/// the parser only says what the link asked for.
///
/// The routes are a closed list on purpose. Nothing here opens a file, runs a
/// script, launches an app or hands a URL back to the system, so a link from
/// another app or a web page can only reach a surface this app already offers.
enum DeepLink: Equatable {
    /// The bar, optionally with the field already filled.
    case commandBar(query: String?)
    /// The feature's own page or panel, chosen by the router.
    case feature(AppFeature)
    case clipboardHistory
    case screenshot
    case scratchpad
    case cameraPreview
    case keepAwakeToggle
    case colorPicker
    case screenOCR

    /// The installed app owns `vorssaint`; the Developer build registers a
    /// scheme of its own (build.sh rewrites the plist), so the two bundles can
    /// coexist without one of them answering the other's links.
    static var scheme: String {
        #if VORSSAINT_DEVELOPMENT
        return "vorssaint-dev"
        #else
        return "vorssaint"
        #endif
    }

    /// Long enough for a full command-bar query, short enough that a hostile
    /// link cannot make the parser work on an unbounded string.
    static let maximumURLLength = 2048
    /// What the bar's field can take. Anything longer is not a query somebody
    /// typed; it is refused with the rest of a malformed link.
    static let maximumQueryLength = 512

    /// The form an Apple Event delivers, before it becomes a URL.
    static func parse(_ string: String) -> DeepLink? {
        guard string.utf8.count <= maximumURLLength,
              let url = URL(string: string) else { return nil }
        return DeepLink(url: url)
    }

    init?(url: URL) {
        // The length limit applies to what actually arrives, not only to the
        // string a caller handed in.
        guard url.absoluteString.utf8.count <= Self.maximumURLLength,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == Self.scheme,
              // Nothing in `vorssaint://user:pass@host:1234/route` has a
              // meaning here, so accepting it would only invent one.
              components.user == nil,
              components.password == nil,
              components.port == nil,
              let host = components.host, !host.isEmpty,
              // A percent-encoded host is not a route anybody typed, and
              // `%2F` there would let a path smuggle itself into the host.
              !(components.percentEncodedHost ?? host).contains("%") else { return nil }

        // The host is the route. It has to be one of the plain names below:
        // no slashes a percent-decoded `%2F` could smuggle in, no percent
        // signs, no uppercase that would make two spellings of one route.
        let route = host.lowercased()
        guard route.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil else { return nil }

        // URLComponents already percent-decodes the path, so a segment may
        // arrive with spaces and non-ASCII letters intact; decoding it again
        // would rewrite text that was meant literally. A `+` stays a `+`
        // outside a form-encoded body, which this never is.
        let pathSegments = components.path.split(separator: "/").map(String.init)
        guard pathSegments.allSatisfy({ $0 != "." && $0 != ".." && Self.isPlain($0) }) else { return nil }

        // Only `q` is read. An absent or empty `q` opens the bar empty, which
        // is the same thing as no query at all; two `q` values are ambiguous,
        // so the whole link is refused.
        let queryItems = (components.queryItems ?? []).filter { $0.name == "q" }
        guard queryItems.count <= 1,
              queryItems.allSatisfy({
                  let value = $0.value ?? ""
                  return value.utf8.count <= Self.maximumQueryLength && Self.isPlain(value)
              }) else { return nil }
        let query = queryItems.first?.value.flatMap { $0.isEmpty ? nil : $0 }

        switch route {
        case "command-bar":
            guard pathSegments.isEmpty else { return nil }
            self = .commandBar(query: query)
        case "feature":
            guard pathSegments.count == 1, let feature = AppFeature(rawValue: pathSegments[0]) else { return nil }
            self = .feature(feature)
        case "clipboard":
            guard pathSegments.isEmpty else { return nil }
            self = .clipboardHistory
        case "screenshot":
            guard pathSegments.isEmpty else { return nil }
            self = .screenshot
        case "scratchpad":
            guard pathSegments.isEmpty else { return nil }
            self = .scratchpad
        case "camera":
            guard pathSegments.isEmpty else { return nil }
            self = .cameraPreview
        case "keep-awake":
            guard pathSegments == ["toggle"] else { return nil }
            self = .keepAwakeToggle
        case "color-picker":
            guard pathSegments.isEmpty else { return nil }
            self = .colorPicker
        case "ocr":
            guard pathSegments.isEmpty else { return nil }
            self = .screenOCR
        default:
            return nil
        }
    }

    /// Text with a NUL or another control character is not something a person
    /// typed into a field, and a link carrying one is malformed.
    private static func isPlain(_ value: String) -> Bool {
        !value.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }
}
