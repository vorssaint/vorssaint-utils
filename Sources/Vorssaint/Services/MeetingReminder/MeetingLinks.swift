// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A video call link found in an event, and the service that hosts it.
struct MeetingLink: Equatable, Sendable {
    let url: URL
    let service: String
    /// Bundle identifiers of the service's own Mac app, newest first, for its icon.
    var apps: [String] = []
}

/// Finds the call link of an event. Only https links on a known call host
/// count, matched on the exact host or a subdomain of it, so a look-alike
/// such as `evil.example/zoom.us/j/1` is never offered as a Join button.
enum MeetingLinks {
    private struct Service {
        let name: String
        let hosts: [String]
        /// Path a link must start with on that host; empty accepts any path.
        let pathPrefixes: [String]
        /// Path a link may end with instead of starting with a prefix.
        var pathSuffix: String?
        var apps: [String] = []
    }

    private static let services: [Service] = [
        Service(name: "Zoom", hosts: ["zoom.us", "zoomgov.com"], pathPrefixes: ["/j/", "/my/", "/w/", "/wc/", "/s/"],
                apps: ["us.zoom.xos"]),
        Service(name: "Google Meet", hosts: ["meet.google.com"], pathPrefixes: []),
        Service(name: "Microsoft Teams", hosts: ["teams.microsoft.com", "teams.live.com"],
                pathPrefixes: ["/l/meetup-join/", "/meet/", "/v2"],
                apps: ["com.microsoft.teams2", "com.microsoft.teams"]),
        // Webex puts the site name first: /acme/j.php?MTID=…, or /meet/ and /join/ for personal rooms.
        Service(name: "Webex", hosts: ["webex.com"], pathPrefixes: ["/meet/", "/join/"], pathSuffix: "/j.php",
                apps: ["Cisco-Systems.Spark", "com.webex.meetingmanager"]),
        Service(name: "FaceTime", hosts: ["facetime.apple.com"], pathPrefixes: ["/join"], apps: ["com.apple.FaceTime"]),
        Service(name: "Whereby", hosts: ["whereby.com"], pathPrefixes: []),
        Service(name: "Jitsi Meet", hosts: ["meet.jit.si"], pathPrefixes: []),
        Service(name: "Amazon Chime", hosts: ["chime.aws"], pathPrefixes: [], apps: ["com.amazon.Amazon-Chime"]),
        Service(name: "Slack", hosts: ["app.slack.com"], pathPrefixes: ["/huddle/"], apps: ["com.tinyspeck.slackmacgap"]),
        Service(name: "Discord", hosts: ["discord.com"], pathPrefixes: ["/invite/", "/channels/"], apps: ["com.hnc.Discord"]),
        Service(name: "Discord", hosts: ["discord.gg"], pathPrefixes: [], apps: ["com.hnc.Discord"]),
    ]

    /// The event URL first, then the location, then the notes: organizers
    /// put the call where Calendar shows it, and notes often hold older or
    /// dial-in links further down.
    static func find(url: URL?, location: String, notes: String) -> MeetingLink? {
        if let url, let link = link(from: url) { return link }
        for text in [location, notes] {
            if let link = links(in: text).first { return link }
        }
        return nil
    }

    static func links(in text: String) -> [MeetingLink] {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap { $0.url.flatMap(link(from:)) }
    }

    static func link(from url: URL) -> MeetingLink? {
        let url = unwrapped(url)
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return nil }
        for service in services where service.hosts.contains(where: { matches(host, $0) }) {
            let path = url.path.lowercased()
            let accepted = service.pathPrefixes.isEmpty && service.pathSuffix == nil
                || service.pathPrefixes.contains(where: path.hasPrefix)
                || service.pathSuffix.map(path.hasSuffix) == true
            guard accepted else {
                continue
            }
            // A bare host is the service's home page, not a call.
            guard path.count > 1 else { continue }
            return MeetingLink(url: url, service: service.name, apps: service.apps)
        }
        return nil
    }

    /// The same call as a link the service's Mac app opens directly, so
    /// Join skips the browser page that hands over to the app. Only Zoom and
    /// Teams document such links; every other service keeps its https link.
    static func appURL(for url: URL) -> URL? {
        guard let host = url.host?.lowercased(),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = url.path
        if matches(host, "zoom.us") || matches(host, "zoomgov.com"), path.lowercased().hasPrefix("/j/") {
            let meeting = path.dropFirst(3).prefix { $0.isNumber }
            guard !meeting.isEmpty else { return nil }
            let password = components.queryItems?.first { $0.name == "pwd" }
            components.scheme = "zoommtg"
            components.path = "/join"
            components.queryItems = [URLQueryItem(name: "action", value: "join"),
                                     URLQueryItem(name: "confno", value: String(meeting))]
                + (password.map { [$0] } ?? [])
            return components.url
        }
        if host == "teams.microsoft.com", path.lowercased().hasPrefix("/l/meetup-join/") {
            // msteams: replaces the scheme and host and keeps the rest as sent.
            let absolute = url.absoluteString
            guard let range = absolute.range(of: "/l/", options: .caseInsensitive) else { return nil }
            return URL(string: "msteams:" + absolute[range.lowerBound...])
        }
        return nil
    }

    private static func matches(_ host: String, _ domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    /// Outlook Safe Links and Google redirects wrap the real link in a query
    /// parameter. One level is unwrapped; the result is checked like any link.
    static func unwrapped(_ url: URL) -> URL {
        guard let host = url.host?.lowercased(),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return url }
        let parameter: String?
        if matches(host, "safelinks.protection.outlook.com") {
            parameter = "url"
        } else if (host == "www.google.com" || host == "google.com") && url.path == "/url" {
            parameter = "q"
        } else {
            parameter = nil
        }
        guard let parameter,
              let value = items.first(where: { $0.name == parameter })?.value,
              let inner = URL(string: value) else { return url }
        return inner
    }
}
