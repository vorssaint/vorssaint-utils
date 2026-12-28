// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation
import Network

/// Read only the country attributed to the request. The trace also contains
/// an IP address and a data center code, neither of which belongs in the UI.
struct ExitCountry: Equatable {
    let code: String

    init?(trace: Data) {
        guard trace.count <= Self.limit, let text = String(data: trace, encoding: .utf8) else { return nil }
        let fields = text.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("loc=") }
        guard fields.count == 1, let field = fields.first else { return nil }
        let code = String(field.dropFirst(4))
        guard code.utf8.count == 2, code.utf8.allSatisfy({ (65...90).contains($0) }) else { return nil }
        // Foundation also lists groups of countries such as EU, EZ and UN.
        let region = Locale.Region(code)
        guard Locale.Region.isoRegions.contains(region), region.subRegions.isEmpty else { return nil }
        self.code = code
    }

    var flag: String {
        String(String.UnicodeScalarView(code.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }))
    }

    func name(in language: AppLanguage) -> String {
        Locale(identifier: language.rawValue).localizedString(forRegionCode: code) ?? code
    }

    static let limit = 4096

    static func lookup(configuration: URLSessionConfiguration = .ephemeral) async -> ExitCountry? {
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
            return ExitCountry(trace: data)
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

    enum State: Equatable {
        case idle, checking, unavailable
        case known(ExitCountry)
    }

    @Published private(set) var state = State.idle
    private var pinned = false
    private var panels = Set<UUID>()
    private var monitor: AnyCancellable?
    private var work: Task<Void, Never>?
    private var reachable = false
    private var generation = 0

    typealias WatchPath = (@escaping (Bool) -> Void) -> AnyCancellable
    private let watchPath: WatchPath
    private let lookup: @MainActor () async -> ExitCountry?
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
         lookup: @escaping @MainActor () async -> ExitCountry? = { await ExitCountry.lookup() }) {
        self.allowed = allowed
        self.watchPath = watchPath
        self.wait = wait
        self.lookup = lookup
    }

    func setPinned(_ value: Bool) {
        pinned = value
        sync()
    }

    func setPanel(_ id: UUID, visible: Bool) {
        if visible { panels.insert(id) } else { panels.remove(id) }
        sync()
    }

    private func sync() {
        guard (pinned || !panels.isEmpty) && allowed() else {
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

    private func check(debounce: Bool) {
        work?.cancel()
        state = .checking
        work = Task { @MainActor [weak self, wait] in
            if debounce { await wait(.milliseconds(750)) }
            while !Task.isCancelled, self?.allowed() == true {
                if self?.state != .checking { self?.state = .checking }
                let value = await self?.lookup()
                guard !Task.isCancelled, self?.allowed() == true else { return }
                self?.state = value.map(State.known) ?? .unavailable
                // Some VPNs change exit nodes without changing the local path.
                await wait(.seconds(300))
            }
        }
    }
}
