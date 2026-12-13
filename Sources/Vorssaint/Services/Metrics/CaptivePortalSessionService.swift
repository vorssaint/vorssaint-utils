// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation
import SystemConfiguration
import SystemConfiguration.SCDynamicStoreCopyDHCPInfo

/// Reads how long the current network's session lasts from the captive portal
/// API the network itself announces (RFC 8908 / RFC 8910). The one request goes
/// to the address the network advertised, and only while something the user
/// turned on in Settings needs it: the Network card's line while the card is on
/// screen, or the session-ending alert. Those two share this one reader through
/// `setDemand`; when neither is left it stops any request on its way. Call
/// every method from the main thread.
final class CaptivePortalSessionService: ObservableObject {
    /// The reader the Network card uses. It outlives the card: the panel shows
    /// one section at a time, so the card is rebuilt whenever the user comes back
    /// to it, and a reader the card owned would forget its wait at every visit.
    static let shared = CaptivePortalSessionService()

    @Published private(set) var reading: CaptivePortalSupport.Reading?

    /// Counts the answers that reported a session with time left. An end belongs
    /// to the count it was seen at: a venue that wavers between "no session" and
    /// "zero seconds" does not start a new session, so does not start a new end.
    private(set) var sessionEpoch = 0

    /// Called when the venue answers that the session it was counting is over.
    /// Not called when there was no reading to lose, or when the network changed.
    var onSessionEnded: ((CaptivePortalSupport.Network) -> Void)?

    typealias NetworkReader = () -> CaptivePortalSupport.Network?
    typealias Fetcher = (URL) async -> CaptivePortalSupport.FetchResult

    private let readNetwork: NetworkReader
    private let fetch: Fetcher
    private var lastAttempt: ContinuousClock.Instant?
    private var lastNetwork: CaptivePortalSupport.Network?
    private var task: Task<Void, Never>?
    private var generation = 0
    private var demands = Set<String>()

    /// The two seams are the system lookups, so a test can stand in for a
    /// venue without a network.
    init(readNetwork: @escaping NetworkReader = CaptivePortalSessionService.readCurrentNetwork,
         fetch: @escaping Fetcher = CaptivePortalSessionService.fetchSession) {
        self.readNetwork = readNetwork
        self.fetch = fetch
    }

    /// The network the Mac is on at this moment, as `refresh` would see it.
    var currentNetwork: CaptivePortalSupport.Network? { readNetwork() }

    /// Records that `owner` needs the reading, or no longer does. When the last
    /// owner leaves, a request on its way is stopped; what was read and the time
    /// of the last attempt are kept, as for `cancel`.
    func setDemand(_ owner: String, _ needed: Bool) {
        if needed {
            demands.insert(owner)
        } else if demands.remove(owner) != nil, demands.isEmpty {
            cancel()
        }
    }

    /// Re-reads the advertised address and asks the venue when it is time.
    /// Cheap enough to call on every snapshot: the address is a local lookup,
    /// and the request itself is throttled. `force` skips that wait, for a
    /// caller that needs the answer now.
    func refresh(now: ContinuousClock.Instant = .now, force: Bool = false) {
        guard let network = readNetwork() else {
            // No portal API on this network, or no network at all.
            resetNetwork()
            return
        }
        if let lastNetwork, lastNetwork != network {
            // A different network: what is shown and what is still in flight
            // both belong to the old one.
            generation &+= 1
            task?.cancel()
            task = nil
            lastAttempt = nil
            if reading != nil { reading = nil }
        }
        // A renewed or new lease on the same network: the answer may now be
        // another venue's, so it is asked for at once, once per lease.
        let leaseChanged = CaptivePortalSupport.leaseChanged(from: lastNetwork, to: network)
        guard CaptivePortalSupport.shouldFetch(current: network, last: lastNetwork, lastAttempt: lastAttempt,
                                               now: now, inFlight: task != nil,
                                               force: force || leaseChanged) else { return }
        lastNetwork = network
        lastAttempt = now
        generation &+= 1
        let ticket = generation
        let fetch = self.fetch
        task = Task { @MainActor [weak self] in
            // The request runs off the main thread; only the result lands here.
            let result = await fetch(network.apiURL)
            guard let self, self.generation == ticket else { return }
            self.task = nil
            switch result {
            case .remaining(let seconds):
                if seconds > 0 { self.sessionEpoch &+= 1 }
                self.reading = CaptivePortalSupport.Reading(network: network, secondsRemaining: seconds,
                                                            receivedAt: .now)
            case .noSession:
                // The venue answered and reports no session: the line goes, and
                // if there was a session being counted it has just ended.
                if self.reading != nil {
                    self.reading = nil
                    self.onSessionEnded?(network)
                }
            case .unavailable:
                // Could not ask, or the answer was not the API's. The previous
                // reading keeps counting down; the next attempt replaces it.
                break
            }
        }
    }

    /// Stops any request on its way, so a hidden or collapsed line costs nothing.
    /// What was read, the network it belongs to and the time of the last attempt
    /// are kept: coming back sooner than the refresh interval must not ask the
    /// venue again, and the countdown stays right on its own clock. A network
    /// that changed meanwhile is noticed by the next `refresh`.
    func cancel() {
        generation &+= 1
        task?.cancel()
        task = nil
    }

    private func resetNetwork() {
        generation &+= 1
        task?.cancel()
        task = nil
        lastNetwork = nil
        lastAttempt = nil
        if reading != nil { reading = nil }
    }

    // MARK: Advertised address

    private static let store = SCDynamicStoreCreate(nil, "com.vorssaint.utils.captive-portal" as CFString, nil, nil)

    /// The network the Mac is using, if it advertises a portal API in DHCP
    /// option 114. Which service to ask is `CaptivePortalSupport.candidateServices`.
    static func readCurrentNetwork() -> CaptivePortalSupport.Network? {
        guard let store else { return nil }
        let keys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/[^/]+/DHCP" as CFString) as? [String] ?? []
        let leased = Set(keys.compactMap(serviceIdentifier(fromKey:)))
        guard !leased.isEmpty else { return nil }
        let primary = primaryService(in: store)
        let candidates = CaptivePortalSupport.candidateServices(
            leased: leased, primary: primary.id,
            primaryIsTunnel: CaptivePortalSupport.isTunnelInterface(primary.interface),
            order: serviceOrder(in: store))
        for identifier in candidates {
            guard let info = SCDynamicStoreCopyDHCPInfo(store, identifier as CFString),
                  let data = DHCPInfoGetOptionData(info, CaptivePortalSupport.dhcpOptionCode),
                  let url = CaptivePortalSupport.apiURL(fromOptionData: data as Data) else { continue }
            let ipv4 = SCDynamicStoreCopyValue(store, "State:/Network/Service/\(identifier)/IPv4" as CFString)
                as? [String: Any]
            // The device name is part of the service's setup, not of its state.
            let interface = SCDynamicStoreCopyValue(store, "Setup:/Network/Service/\(identifier)/Interface" as CFString)
                as? [String: Any]
            return CaptivePortalSupport.Network(serviceID: identifier, apiURL: url,
                                                router: ipv4?["Router"] as? String,
                                                address: (ipv4?["Addresses"] as? [String])?.first,
                                                leaseStart: DHCPInfoGetLeaseStartTime(info) as Date?,
                                                interfaceName: interface?["DeviceName"] as? String)
        }
        return nil
    }

    private static func primaryService(in store: SCDynamicStore) -> (id: String?, interface: String?) {
        let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        return (global?["PrimaryService"] as? String, global?["PrimaryInterface"] as? String)
    }

    private static func serviceOrder(in store: SCDynamicStore) -> [String] {
        (SCDynamicStoreCopyValue(store, "Setup:/Network/Global/IPv4" as CFString) as? [String: Any])?["ServiceOrder"] as? [String] ?? []
    }

    /// "State:/Network/Service/<id>/DHCP" -> "<id>".
    static func serviceIdentifier(fromKey key: String) -> String? {
        let parts = key.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 5, parts[0] == "State:", parts[4] == "DHCP" else { return nil }
        return String(parts[3])
    }

    // MARK: Request

    /// One GET with no cookies, no cache, no redirects and a bounded body, under
    /// a fixed generic User-Agent. The address is supplied by whatever network
    /// the Mac joined, so nothing is stored from the exchange and nothing the
    /// network points at is followed. The request adds no identifier of its own,
    /// but the server it reaches still sees what any connection shows it: the
    /// address the request comes from (on the venue's network that is the Mac's
    /// address there; for an address outside it, the address the Mac reaches the
    /// internet through, VPN included) and when it was made. The advertised
    /// address is requested as announced, apart from any `#fragment`, which a
    /// request never carries, and a network may have put an identifier of its own
    /// in it, as RFC 8908 allows.
    static func fetchSession(from url: URL) async -> CaptivePortalSupport.FetchResult {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = CaptivePortalSupport.requestTimeout
        configuration.timeoutIntervalForResource = CaptivePortalSupport.requestTimeout * 2
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        // Cancel, not "finish": a reply turned away for its type or its size is
        // abandoned while its body may still be arriving, and that transfer ends
        // here with the request.
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url)
        request.setValue("application/captive+json", forHTTPHeaderField: "Accept")
        request.setValue(CaptivePortalSupport.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: RefuseRedirects())
            guard let http = response as? HTTPURLResponse,
                  CaptivePortalSupport.isAcceptableResponse(status: http.statusCode,
                                                            contentType: http.value(forHTTPHeaderField: "Content-Type"))
            else { return .unavailable }
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count > CaptivePortalSupport.maxResponseBytes { return .unavailable }
            }
            return CaptivePortalSupport.decode(response: body)
        } catch {
            return .unavailable
        }
    }

    private final class RefuseRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
