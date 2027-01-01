// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation
import Network

/// Network.framework's automatic HTTP upgrade needs a URL endpoint. Codex uses
/// a Unix endpoint, so negotiate HTTP here and let the system frame all messages.
final class CodexWebSocketUpgrade: NWProtocolFramerImplementation {
    static let label = "Codex local WebSocket upgrade"
    static let definition = NWProtocolFramer.Definition(implementation: CodexWebSocketUpgrade.self)
    private let key = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }).base64EncodedString()
    private let limit = 8192
    private var header = Data()

    required init(framer: NWProtocolFramer.Instance) {}

    func start(framer: NWProtocolFramer.Instance) -> NWProtocolFramer.StartResult {
        let lines = [
            "GET /rpc HTTP/1.1", "Host: localhost", "Connection: Upgrade", "Upgrade: websocket",
            "Sec-WebSocket-Version: 13", "Sec-WebSocket-Key: \(key)", "", ""
        ]
        framer.writeOutput(data: Data(lines.joined(separator: "\r\n").utf8))
        return .willMarkReady
    }

    func handleInput(framer: NWProtocolFramer.Instance) -> Int {
        let delimiter = Data([13, 10, 13, 10])
        var accepted = false
        var rejected = false
        _ = framer.parseInput(minimumIncompleteLength: 1, maximumLength: limit - header.count) { buffer, complete in
            guard let buffer, !buffer.isEmpty else { rejected = complete; return 0 }
            let prior = header.count
            header.append(contentsOf: buffer)
            guard let end = header.range(of: delimiter) else {
                rejected = complete || header.count >= limit
                return buffer.count
            }
            let fields = String(decoding: header[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            accepted = validResponse(fields)
            rejected = !accepted
            return end.upperBound - prior
        }
        if rejected { framer.markFailed(error: .posix(.EPROTO)); return 0 }
        if accepted {
            framer.passThroughInput()
            framer.passThroughOutput()
            framer.markReady()
            return 0
        }
        return 1
    }

    private func validResponse(_ fields: [String]) -> Bool {
        guard let status = fields.first?.split(separator: " ").prefix(2),
              Array(status) == ["HTTP/1.1", "101"] else { return false }
        let expected = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
        var headers: [String: [String]] = [:]
        for field in fields.dropFirst() {
            guard let colon = field.firstIndex(of: ":") else { return false }
            headers[field[..<colon].lowercased(), default: []].append(
                field[field.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        return headers["sec-websocket-accept"] == [expected]
            && headers["upgrade"]?.map({ $0.lowercased() }) == ["websocket"]
            && headers["connection", default: []].flatMap { $0.lowercased().split(separator: ",") }
                .contains(where: { $0.trimmingCharacters(in: .whitespaces) == "upgrade" })
    }

    func handleOutput(framer: NWProtocolFramer.Instance, message: NWProtocolFramer.Message,
                      messageLength: Int, isComplete: Bool) {}
    func wakeup(framer: NWProtocolFramer.Instance) {}
    func stop(framer: NWProtocolFramer.Instance) -> Bool { true }
    func cleanup(framer: NWProtocolFramer.Instance) {}
}
