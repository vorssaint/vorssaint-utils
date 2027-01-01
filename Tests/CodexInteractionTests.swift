// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum CodexInteractionTests {
    static func run(_ suite: TestSuite) {
        let thread = "0192AABB-CCDD-7EFA-9B23-4CAF56259172"
        suite.expect(CodexInteractionProtocol.desktopURL(threadID: thread)?.absoluteString == "codex://threads/" + thread.lowercased(),
            "a local Codex thread opens the canonical conversation URL")
        suite.expect([thread + ":agent:" + thread, thread + "?view=review", thread + "/wake", "new", " " + thread]
            .allSatisfy { CodexInteractionProtocol.desktopURL(threadID: $0) == nil },
            "an alias, query, path or arbitrary route cannot become a Codex conversation jump")
        existingDaemonTransport(suite)
    }

    private static func existingDaemonTransport(_ suite: TestSuite) {
        // Darwin's sockaddr_un path is short; the per-user temporary directory
        // plus a UUID can exceed it before a filename is appended.
        let directory = URL(fileURLWithPath: "/tmp").appendingPathComponent("vorssaint-codex-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let socketURL = directory.appendingPathComponent("app-server-control.sock")
        let log = directory.appendingPathComponent("requests")
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/CodexInteractionWebSocket.py")
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = [fixture.path, directory.path]
        var updates: [AgentSessionUpdate] = []
        let client = CodexInteractionClient(socketURL: socketURL) { updates.append($0) }
        client.start()
        spin(until: { !updates.isEmpty }, timeout: 0.15)
        suite.expect(updates.isEmpty && !FileManager.default.fileExists(atPath: socketURL.path),
            "an absent daemon is never started by the monitor")
        client.stop()
        spin(until: { false }, timeout: 0.03)
        do {
            try FileManager.default.createSymbolicLink(atPath: socketURL.path, withDestinationPath: "daemon.sock")
            try server.run()
        } catch {
            suite.expect(false, "local WebSocket fixture could not start: \(error)")
            return
        }
        defer { if server.isRunning { server.terminate(); server.waitUntilExit() } }
        spin(until: { FileManager.default.fileExists(atPath: directory.appendingPathComponent("listening").path) || !server.isRunning }, timeout: 3)
        suite.expect(CodexInteractionClient.isOwnedSocket(socketURL), "the local control symlink resolves to the owned Unix socket")
        suite.expect(!CodexInteractionClient.isOwnedSocket(directory.appendingPathComponent("listening")),
            "an owned regular file cannot stand in for a local control socket")
        client.start()
        spin(until: { updates.contains { $0.sessionID == "thread-2" } }, timeout: 4)
        suite.expect(updates.contains { $0.sessionID == "thread-1" && $0.state == .idle && $0.aliases == ["runtime-session"] }
                     && updates.contains { $0.sessionID == "thread-2" && $0.state == .waiting },
                     "metadata reads distinguish an idle chat and a child waiting for native input")
        suite.expect(Set(updates.map(\.sessionID)) == ["thread-1", "thread-2"],
                     "Guardian reviews produce no card or alert from either native source marker")
        var monitor = AgentSessionMonitor()
        var attention = NotchSessionAttention()
        for update in updates { monitor.apply(update) }
        suite.expect(attention.update(monitor.sessions).sound == .inputRequired,
                     "a shared Codex child can still request input")
        monitor.apply(.init(provider: .codex, sessionID: "thread-2", state: .idle))
        let finished = attention.update(monitor.sessions)
        suite.expect(finished.sound == nil && finished.completed == nil && !attention.hasPendingSessions
                     && monitor.session(provider: .codex, sessionID: "runtime-session:agent:thread-2")?.status == .completed,
                     "an idle child clears its input alert without announcing a finished conversation")
        let messages = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap {
            (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any]
        }
        suite.expect(messages.compactMap { $0["method"] as? String } ==
            ["initialize", "initialized", "thread/loaded/list"] + Array(repeating: "thread/read", count: 4),
            "the monitor only reads loaded thread metadata without subscribing or claiming requests")
        func check(_ thread: String, _ expected: CodexTerminalEndpoint) {
            var replies: [CodexTerminalEndpoint] = []
            client.terminalEndpoint(for: thread) { result in
                suite.expect(Thread.isMainThread, "terminal lookup completes on the main queue")
                replies.append(result)
            }
            spin(until: { !replies.isEmpty }, timeout: 3)
            suite.expect(replies == [expected], "terminal lookup for \(thread) completes with \(expected)")
        }
        check("thread-1", .port(54444)) // Same tab as its child agents.
        check("thread-1", .port(54444)) // Another TUI on another port.
        check("thread-1", .unavailable) // Two user chats still registered with the same TUI.
        check("thread-1", .unavailable) // Malformed HTTP origin.
        check("thread-1", .unavailable) // An IPv6 listener can share the IPv4 port number.
        check("another-chat", .absent)
        check("gone", .absent)
        check("slow", .unavailable)
        var disconnected: [CodexTerminalEndpoint] = []
        client.terminalEndpoint(for: "disconnect") { disconnected.append($0) }
        spin(until: { FileManager.default.fileExists(atPath: directory.appendingPathComponent("disconnect-pending").path) },
             timeout: 1)
        client.stop()
        spin(until: { !disconnected.isEmpty && updates.contains { $0.state == .unverified } }, timeout: 2)
        suite.expect(disconnected == [.unavailable], "an in-flight lookup completes on disconnect")
        check("thread-1", .absent)
    }

    private static func spin(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    }

}
