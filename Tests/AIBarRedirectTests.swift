// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Network

/// The real client against real local servers: one answers with a redirect to
/// a second, and the second must never be reached.
enum AIBarRedirectTests {
    private final class Server {
        let listener: NWListener
        private let lock = NSLock()
        private var requests: [String] = []

        init(respond: @escaping (String) -> String) throws {
            listener = try NWListener(using: .tcp, on: .any)
            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: .global())
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                    let request = String(decoding: data ?? Data(), as: UTF8.self)
                    self?.lock.lock(); self?.requests.append(request); self?.lock.unlock()
                    connection.send(content: respond(request).data(using: .utf8),
                                    completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }

        /// Starts listening and returns the port the system picked.
        func start() -> UInt16? {
            let ready = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
            listener.start(queue: .global())
            guard ready.wait(timeout: .now() + 5) == .success else { return nil }
            return listener.port?.rawValue
        }

        var received: [String] { lock.lock(); defer { lock.unlock() }; return requests }
        func stop() { listener.cancel() }
    }

    private static func reply(_ status: String, headers: String = "", body: String = "") -> String {
        "HTTP/1.1 \(status)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\(headers)\r\n\(body)"
    }

    private static func run<T>(_ work: @escaping () async throws -> T) -> Result<T, Error> {
        let done = DispatchSemaphore(value: 0)
        var outcome: Result<T, Error> = .failure(AIBarClient.Failure.malformed)
        Task {
            do { outcome = .success(try await work()) } catch { outcome = .failure(error) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 20)
        return outcome
    }

    static func run(_ suite: TestSuite) {
        let json = #"{"choices":[{"message":{"content":"LEAKED"}}],"data":[{"id":"m"}]}"#
        guard let target = try? Server(respond: { _ in reply("200 OK", headers: "Content-Type: application/json\r\n", body: json) }),
              let targetPort = target.start() else {
            suite.expect(false, "the redirect target server could not start")
            return
        }
        defer { target.stop() }
        let destination = "http://127.0.0.1:\(targetPort)/v1/chat/completions"
        guard let redirector = try? Server(respond: { _ in reply("307 Temporary Redirect", headers: "Location: \(destination)\r\n") }),
              let redirectorPort = redirector.start() else {
            suite.expect(false, "the redirecting server could not start")
            return
        }
        defer { redirector.stop() }
        let endpoint = "http://127.0.0.1:\(redirectorPort)/v1"

        let completion = run { try await AIBarClient.complete(endpoint: endpoint, model: "m", key: "SECRET", system: "s", user: "u") }
        if case .failure(let error) = completion, case AIBarClient.Failure.redirected(307, let shown?)? = error as? AIBarClient.Failure {
            suite.expect(shown == destination, "a refused redirect reports where the server pointed")
        } else {
            suite.expect(false, "a redirect during a request is refused, got \(completion)")
        }

        let listing = run { try await AIBarClient.listModels(endpoint: endpoint, key: "SECRET") }
        if case .failure(let error) = listing, case AIBarClient.Failure.redirected(307, _)? = error as? AIBarClient.Failure {
            suite.expect(true, "a redirect while listing models is refused")
        } else {
            suite.expect(false, "a redirect while listing models is refused, got \(listing)")
        }

        suite.expect(target.received.isEmpty, "the redirect target never receives a request")
        suite.expect(redirector.received.count == 2, "the configured server is asked exactly once per call")
    }
}
