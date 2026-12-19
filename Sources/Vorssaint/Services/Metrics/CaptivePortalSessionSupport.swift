// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The decisions behind the "time left on this network" line, kept apart from
/// the request and the view so they can be tested. The data comes from the
/// captive portal API of RFC 8908: the network announces an HTTPS address in
/// DHCP option 114 (RFC 8910), and that address answers with a small JSON
/// document. Hotel and venue networks that run it report how long the paid or
/// voucher session lasts in `seconds-remaining`.
///
/// Only the IPv4 form of the announcement is read. Networks that announce the
/// address only over IPv6 (DHCPv6 option 103, or option 37 of a router
/// advertisement) show no line, the same as a network with no portal API.
enum CaptivePortalSupport {
    /// DHCP option that carries the API address.
    static let dhcpOptionCode: UInt8 = 114

    /// The address is network-supplied, so it is bounded before it is used.
    static let maxURLBytes = 2048

    /// The real document is a few hundred bytes. Anything past this is not one.
    static let maxResponseBytes = 16 * 1024

    /// Venues count their session in hours; asking more often than this tells
    /// the line nothing new, and the countdown between answers is local.
    static let minimumRefreshInterval: Duration = .seconds(120)

    static let requestTimeout: TimeInterval = 8

    /// A session longer than this is a sentinel or a mistake, not a countdown.
    static let maxPlausibleSeconds: TimeInterval = 10 * 365 * 86_400

    /// What the request announces itself as. The default would carry the app's
    /// name and the macOS and CFNetwork versions to a server the network chose.
    static let userAgent = "captive-portal-client"

    /// Which network an answer belongs to. The address alone is not enough:
    /// a portal provider serves many venues from one address, and the answer
    /// is about whoever is asking from behind that venue's router.
    struct Network: Equatable {
        let serviceID: String
        let apiURL: URL
        let router: String?
        let address: String?
        /// When the DHCP lease was taken or last renewed. It is not part of what
        /// makes a network the same one: a lease is renewed every so often
        /// (half-way through its term) on the very same network. But a new lease
        /// is also what joining another venue of the same provider looks like
        /// when everything else matches, so a change in it is a reason to ask
        /// the venue again now (see `leaseChanged`).
        var leaseStart: Date? = nil
        /// The BSD name of the interface ("en0"), when the system gives one.
        var interfaceName: String? = nil

        static func == (lhs: Network, rhs: Network) -> Bool {
            lhs.serviceID == rhs.serviceID && lhs.apiURL == rhs.apiURL
                && lhs.router == rhs.router && lhs.address == rhs.address
        }
    }

    /// Whether the DHCP lease behind the same network was taken or renewed since
    /// the last look.
    static func leaseChanged(from last: Network?, to current: Network) -> Bool {
        guard let last, last == current else { return false }
        return last.leaseStart != current.leaseStart
    }

    /// One reading of the venue's answer, stamped with when it arrived so the
    /// countdown can keep running between answers. The stamp is a continuous
    /// clock reading: it is not moved by a change of the system clock and it
    /// keeps counting while the Mac sleeps, as the venue's session does.
    struct Reading: Equatable {
        let network: Network
        let secondsRemaining: TimeInterval
        let receivedAt: ContinuousClock.Instant
    }

    /// What asking the venue came to. Only a failure to ask leaves the line
    /// as it was; an answer that reports no session takes the line away.
    enum FetchResult: Equatable {
        case remaining(TimeInterval)
        case noSession
        case unavailable
    }

    // MARK: Address

    /// The API address from the raw bytes of DHCP option 114. Only a plain
    /// HTTPS address is accepted: the option also carries the "no captive
    /// portal" marker (`urn:ietf:params:capport:unrestricted`), and an
    /// address with credentials in it has no business being fetched.
    ///
    /// The host is deliberately not restricted to public addresses. A
    /// portal's API normally lives on the venue's own network, often on the
    /// gateway itself, so refusing private addresses would refuse the very
    /// networks this is for. The request is a bare GET and only a number is
    /// read from the answer.
    static func apiURL(fromOptionData data: Data) -> URL? {
        guard !data.isEmpty, data.count <= maxURLBytes,
              let text = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else { return nil }
        return url
    }

    // MARK: Which service

    /// The services to ask, in order, among those that hold a DHCP lease. The
    /// primary service is the one in use: when it has a lease only it is asked,
    /// so a second connected interface cannot lend its venue's time to this
    /// one. When the primary service has none because it is a tunnel (a VPN that
    /// took over the default route), the services that do are tried in the order
    /// the user set, so the hotel's answer is still found. Any other primary
    /// without a lease (a wired link set up by hand, say) is what the traffic
    /// uses, so nothing else is asked on its behalf.
    static func candidateServices(leased: Set<String>, primary: String?, primaryIsTunnel: Bool,
                                  order: [String]) -> [String] {
        if let primary, leased.contains(primary) { return [primary] }
        guard primary != nil, primaryIsTunnel else { return [] }
        return leased.sorted {
            let (a, b) = (order.firstIndex(of: $0) ?? Int.max, order.firstIndex(of: $1) ?? Int.max)
            return a != b ? a < b : $0 < $1
        }
    }

    /// Whether an interface name is a tunnel's, as a VPN's is.
    static func isTunnelInterface(_ name: String?) -> Bool {
        guard let name else { return false }
        return ["utun", "ppp", "ipsec", "tun", "tap"].contains { name.hasPrefix($0) }
    }

    // MARK: Response

    /// What the venue's answer says. A document that is the portal API's
    /// (a JSON object with the required `captive` flag) either reports a
    /// session or does not: still behind the portal (`captive` is true, so no
    /// session has started), no `seconds-remaining`, or a value that is
    /// negative, not finite or absurdly large all mean there is none. Anything
    /// that is not such a document says nothing either way.
    static func decode(response data: Data) -> FetchResult {
        guard data.count <= maxResponseBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let captive = boolean(object["captive"]) else { return .unavailable }
        guard !captive else { return .noSession }
        guard let number = object["seconds-remaining"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return .noSession }
        let seconds = number.doubleValue
        guard seconds.isFinite, seconds >= 0, seconds <= maxPlausibleSeconds else { return .noSession }
        return .remaining(seconds)
    }

    /// A JSON `true` or `false` and nothing else. Foundation lets the numbers 0
    /// and 1 pass for a Bool, but a document that says `"captive": 1` is not one
    /// this API's.
    private static func boolean(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    /// A response worth decoding: a 200 whose type is the portal API's JSON.
    static func isAcceptableResponse(status: Int, contentType: String?) -> Bool {
        guard status == 200, let type = contentType?.lowercased() else { return false }
        let mime = type.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return mime == "application/captive+json" || mime == "application/json"
    }

    // MARK: Countdown

    static func remaining(_ reading: Reading, at now: ContinuousClock.Instant) -> TimeInterval {
        let elapsed = seconds(reading.receivedAt.duration(to: now))
        return max(0, reading.secondsRemaining - max(0, elapsed))
    }

    static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    /// "12h 28m", "2d 3h", "45m", in the app's language.
    static func remainingText(_ seconds: TimeInterval, locale: Locale) -> String {
        let value = max(0, seconds.isFinite ? seconds : 0)
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = value >= 86_400 ? [.day, .hour] : [.hour, .minute]
        formatter.zeroFormattingBehavior = .dropLeading
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: value) ?? ""
    }

    // MARK: Refresh policy

    /// Whether to ask the venue again now. A different network means the old
    /// answer is no use, so the wait is skipped; so is it when the caller has a
    /// reason to know now (`force`), but never for a request already on its way.
    static func shouldFetch(current: Network, last: Network?, lastAttempt: ContinuousClock.Instant?,
                            now: ContinuousClock.Instant, inFlight: Bool, force: Bool = false) -> Bool {
        if inFlight { return false }
        if force { return true }
        guard let last, last == current, let lastAttempt else { return true }
        return lastAttempt.duration(to: now) >= minimumRefreshInterval
    }
}
