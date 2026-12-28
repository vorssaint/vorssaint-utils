// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation
import Network

/// Shared flag and Network state contains only the country. The popover
/// can read the address separately from the same short-lived response.
struct ExitCountry: Equatable {
    let code: String

    private static func field(_ prefix: String, in trace: Data) -> String? {
        guard trace.count <= limit, let text = String(data: trace, encoding: .utf8) else { return nil }
        let fields = text.split(whereSeparator: \.isNewline).filter { $0.hasPrefix(prefix) }
        guard fields.count == 1, let field = fields.first else { return nil }
        return String(field.dropFirst(prefix.count))
    }

    init?(trace: Data) {
        guard let code = Self.field("loc=", in: trace),
              code.utf8.count == 2, code.utf8.allSatisfy({ (65...90).contains($0) }) else { return nil }
        // Foundation also lists groups of countries such as EU, EZ and UN.
        let region = Locale.Region(code)
        guard Locale.Region.isoRegions.contains(region), region.subRegions.isEmpty else { return nil }
        self.code = code
    }

    static func publicIP(in trace: Data) -> String? {
        // Accept only a bare literal. System parsers also allow scope IDs,
        // abbreviated IPv4 addresses and octets with ambiguous leading zeros.
        guard let value = field("ip=", in: trace), value.utf8.count <= 45,
              value.allSatisfy({ $0.isASCII && ($0.isHexDigit || $0 == "." || $0 == ":") }) else { return nil }
        if value.contains(".") {
            // An IPv6 literal may end in a dotted IPv4 address.
            let octets = value.split(separator: ":").last?.split(separator: ".", omittingEmptySubsequences: false) ?? []
            guard octets.count == 4, octets.allSatisfy({ part in
                guard let byte = UInt8(part) else { return false }
                return String(byte) == part
            }) else { return nil }
            if !value.contains(":") { return value }
        }
        return IPv6Address(value) == nil ? nil : value
    }

    var flag: String {
        String(String.UnicodeScalarView(code.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }))
    }

    func name(in language: AppLanguage) -> String {
        Locale(identifier: language.rawValue).localizedString(forRegionCode: code) ?? code
    }

    static let limit = 4096

    static func lookup(configuration: URLSessionConfiguration = .ephemeral) async -> Data? {
        guard !Task.isCancelled else { return nil }
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 8
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let url = URL(string: "https://speed.cloudflare.com/cdn-cgi/trace")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        do {
            // URLSession handles task cancellation, including while reading the
            // body. Invalidating the session on cancellation can race creation
            // of the data task and raise an Objective-C exception.
            let (bytes, response) = try await session.bytes(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, response.mimeType == "text/plain",
                  response.expectedContentLength <= limit else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit, !Task.isCancelled else { return nil }
                data.append(byte)
            }
            return data
        } catch {
            return nil
        }
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

/// Both panels and the standalone status item share one lookup. Everything
/// here runs on the main queue except the request itself. The path monitor
/// is scoped to the lifetime of the visible consumers.
final class ExitCountryService: ObservableObject {
    static let shared = ExitCountryService()
    static let refreshMinutes = 5

    enum State: Equatable {
        case idle, checking, unavailable
        case known(ExitCountry)
    }

    @Published private(set) var state = State.idle
    @Published private(set) var publicIP: String?
    private var addressVisible = false
    private var pinned = false
    private var panels = Set<UUID>()
    private var monitor: AnyCancellable?
    private var work: Task<Void, Never>?
    private var reachable = false
    private var generation = 0

    typealias WatchPath = (@escaping (Bool) -> Void) -> AnyCancellable
    private let watchPath: WatchPath
    private let lookup: @MainActor () async -> Data?
    private let wait: @MainActor (Duration) async -> Void
    private let allowed: () -> Bool

    init(allowed: @escaping () -> Bool = {
        AppFeature.monitorNetwork.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.networkExitCountry)
    }, watchPath: @escaping WatchPath = { notify in
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { notify($0.status == .satisfied) }
        monitor.start(queue: .main)
        // A tunnel may reconnect to a different exit during sleep without
        // changing the local path. Reuse the same debounce as a route change.
        let wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { _ in notify(monitor.currentPath.status == .satisfied) }
        return AnyCancellable {
            wake.cancel()
            monitor.cancel()
        }
    }, wait: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) },
         lookup: @escaping @MainActor () async -> Data? = { await ExitCountry.lookup() }) {
        self.allowed = allowed
        self.watchPath = watchPath
        self.wait = wait
        self.lookup = lookup
    }

    func setPinned(_ value: Bool) {
        pinned = value
        sync()
    }

    /// Called by the pinned flag while its address row is visible. A path
    /// check already in progress supplies both fields without a second call.
    func setAddressVisible(_ visible: Bool) {
        let show = visible && pinned && allowed()
        guard show != addressVisible else { return }
        addressVisible = show
        if show { refresh() } else { clearAddress() }
    }

    private func clearAddress() {
        if publicIP != nil { publicIP = nil }
    }

    func setPanel(_ id: UUID, visible: Bool) {
        if visible { panels.insert(id) } else { panels.remove(id) }
        sync()
    }

    private func sync() {
        let active = (pinned || !panels.isEmpty) && allowed()
        if !active || !pinned { setAddressVisible(false) }
        guard active else {
            generation &+= 1
            monitor = nil
            reachable = false
            work?.cancel()
            work = nil
            if state != .idle { state = .idle }
            return
        }
        guard monitor == nil else { return }
        let current = generation
        monitor = watchPath { [weak self] reachable in
            guard let self, self.generation == current else { return }
            self.reachable = reachable
            self.work?.cancel()
            // Never keep the previous exit flag through a VPN switch. Give
            // a burst of route changes time to settle before connecting.
            if reachable {
                self.check(debounce: true)
            } else {
                self.clearAddress()
                self.state = .unavailable
            }
        }
    }

    var canRefresh: Bool {
        reachable && state != .checking && state != .idle
    }

    func refresh() {
        guard canRefresh else { return }
        check(debounce: false)
    }

    private func beginCheck() {
        clearAddress()
        if state != .checking { state = .checking }
    }

    // Keep the raw trace scoped to this call, outside the five-minute sleep.
    @MainActor private func readTrace() async {
        let trace = await lookup()
        guard !Task.isCancelled, allowed() else { return }
        guard let trace else {
            state = .unavailable
            return
        }
        // A valid address can have no country assignment, and vice versa.
        if addressVisible { publicIP = ExitCountry.publicIP(in: trace) }
        state = ExitCountry(trace: trace).map(State.known) ?? .unavailable
    }

    private func check(debounce: Bool) {
        work?.cancel()
        beginCheck()
        work = Task { @MainActor [weak self, wait] in
            if debounce { await wait(.milliseconds(750)) }
            while !Task.isCancelled, self?.allowed() == true {
                if self?.state != .checking { self?.beginCheck() }
                await self?.readTrace()
                guard !Task.isCancelled, self?.allowed() == true else { return }
                // Some VPNs change exit nodes without changing the local path.
                await wait(.seconds(Self.refreshMinutes * 60))
            }
        }
    }
}
