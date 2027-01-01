// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import Network

enum CodexTerminalEndpoint: Equatable {
    case absent, unavailable, port(UInt16)
}

/// Opt-in companion to an already running Codex daemon. It connects directly to the
/// local WebSocket to poll the runtime status of loaded threads. Reading thread
/// metadata does not subscribe this client to server requests or load history.
final class CodexInteractionClient {
    private enum Pending {
        case initialize, list(Int), read(String)
        case endpoint(EndpointLookup, EndpointStep)
    }

    private enum EndpointStep { case target, loaded, peer }

    private final class EndpointLookup {
        let thread: String
        let completion: (CodexTerminalEndpoint) -> Void
        var port: UInt16?
        var peersRemaining = 0

        init(_ thread: String, _ completion: @escaping (CodexTerminalEndpoint) -> Void) {
            self.thread = thread
            self.completion = completion
        }
    }
    private struct Context: Equatable {
        let session: String
        let project: String
        var title: String?
        let aliases: [String]
        var state: AgentSessionActivity
        var detail = ""
        let startedAt: Date?
    }

    private let queue = DispatchQueue(label: "app.vorssaint.codex-interactions")
    private let socketURL: URL
    private let onUpdate: (AgentSessionUpdate) -> Void
    private var connection: NWConnection?
    private var timer: DispatchSourceTimer?
    private var enabled = false
    private var initialized = false
    private var generation = UUID()
    private var startedAt = Date.distantPast
    private var lastPoll = Date.distantPast
    private var nextID = 0
    private var pending: [String: Pending] = [:]
    private var contexts: [String: Context] = [:]
    private var requestedThreads = Set<String>()
    private var loadedThreads = Set<String>()
    private var childThreads = Set<String>()
    private static let maximumEventBytes = 1024 * 1024
    private static let maximumThreads = 128

    init(socketURL: URL? = nil,
         environment: [String: String] = ProcessInfo.processInfo.environment,
         onUpdate: @escaping (AgentSessionUpdate) -> Void) {
        self.onUpdate = onUpdate
        let home = environment["CODEX_HOME"].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        self.socketURL = socketURL ?? home.appendingPathComponent("app-server-control/app-server-control.sock")
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.enabled else { return }
            self.enabled = true
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: 5)
            timer.setEventHandler { [weak self] in self?.tick() }
            self.timer = timer
            timer.resume()
        }
    }

    func terminalEndpoint(for threadID: String, completion: @escaping (CodexTerminalEndpoint) -> Void) {
        queue.async {
            guard self.initialized, !threadID.isEmpty, threadID.utf8.count <= 256 else {
                DispatchQueue.main.async { completion(.absent) }
                return
            }
            let lookup = EndpointLookup(threadID, completion)
            self.requestEndpoint(threadID, lookup: lookup, step: .target)
            self.queue.asyncAfter(deadline: .now() + 2) {
                guard self.pending.values.contains(where: {
                    if case .endpoint(let item, _) = $0 { return item === lookup }
                    return false
                }) else { return }
                self.finish(lookup, .unavailable)
            }
        }
    }

    private func requestEndpoint(_ thread: String, lookup: EndpointLookup, step: EndpointStep) {
        sendRequest("mcpServerStatus/list", params: [
            "threadId": thread, "serverName": "codex_tui", "detail": "toolsAndAuthOnly", "limit": 1
        ], pending: .endpoint(lookup, step))
    }

    private func finish(_ lookup: EndpointLookup, _ result: CodexTerminalEndpoint) {
        pending = pending.filter {
            if case .endpoint(let item, _) = $0.value { return item !== lookup }
            return true
        }
        DispatchQueue.main.async { lookup.completion(result) }
    }

    private func handleEndpoint(_ packet: [String: Any], lookup: EndpointLookup, step: EndpointStep) {
        if case .loaded = step {
            guard let result = packet["result"] as? [String: Any],
                  let threads = result["data"] as? [String], threads.contains(lookup.thread),
                  result["nextCursor"] == nil || result["nextCursor"] is NSNull,
                  threads.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 256 }) else {
                finish(lookup, .unavailable)
                return
            }
            // /new can leave two user conversations attached to the same TUI.
            // Guardian and other child agents have no independent terminal tab.
            let peers = Set(threads).subtracting(childThreads).subtracting([lookup.thread])
            guard peers.count <= 16, let port = lookup.port else { finish(lookup, .unavailable); return }
            if peers.isEmpty { finish(lookup, .port(port)); return }
            lookup.peersRemaining = peers.count
            for thread in peers { requestEndpoint(thread, lookup: lookup, step: .peer) }
            return
        }

        let endpoint = Self.parseEndpoint(packet)
        switch step {
        case .target:
            guard case .port(let port) = endpoint else { finish(lookup, endpoint); return }
            lookup.port = port
            sendRequest("thread/loaded/list", params: ["limit": Self.maximumThreads], pending: .endpoint(lookup, .loaded))
        case .peer:
            guard let port = lookup.port, endpoint != .unavailable, endpoint != .port(port) else {
                finish(lookup, .unavailable)
                return
            }
            lookup.peersRemaining -= 1
            if lookup.peersRemaining == 0 { finish(lookup, .port(port)) }
        case .loaded: break
        }
    }

    private static func parseEndpoint(_ packet: [String: Any]) -> CodexTerminalEndpoint {
        if let error = packet["error"] as? [String: Any] {
            let code = error["code"] as? Int
            let message = (error["message"] as? String ?? "").lowercased()
            if code == -32601 || code == -32602 || message.hasPrefix("thread not found:")
                || message.contains("not loaded") { return .absent }
            return .unavailable
        }
        guard let result = packet["result"] as? [String: Any], let rows = result["data"] as? [[String: Any]],
              result["nextCursor"] == nil || result["nextCursor"] is NSNull else { return .unavailable }
        guard !rows.isEmpty else { return .absent }
        let prefix = "http://127.0.0.1:"
        guard rows.count == 1, let row = rows.first, row["name"] as? String == "codex_tui",
              row["runtimeStatus"] as? String == "connected", let origin = row["httpOrigin"] as? String,
              origin.hasPrefix(prefix),
              let port = UInt16(origin.dropFirst(prefix.count)), port > 0,
              origin == prefix + String(port) else { return .unavailable }
        return .port(port)
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.enabled = false
            self.timer?.cancel()
            self.timer = nil
            self.disconnect()
        }
    }

    deinit {
        timer?.cancel()
        connection?.cancel()
    }

    private func tick() {
        guard enabled else { return }
        if connection == nil { connect(); return }
        if !initialized {
            if Date().timeIntervalSince(startedAt) > 15 { disconnect() }
            return
        }
        guard Date().timeIntervalSince(lastPoll) >= 5,
              !pending.values.contains(where: { if case .list = $0 { return true }; return false }) else { return }
        lastPoll = Date()
        sendRequest("thread/loaded/list", params: ["limit": 100], pending: .list(0))
    }

    private func connect() {
        guard let socket = Self.ownedSocketURL(socketURL) else { return }
        let options = NWProtocolWebSocket.Options()
        options.skipHandshake = true // CodexWebSocketUpgrade negotiates over the Unix socket.
        options.autoReplyPing = true
        options.maximumMessageSize = 16 * 1024 * 1024 // Codex's maximum WebSocket message size.
        let parameters = NWParameters.tcp
        parameters.defaultProtocolStack.applicationProtocols = [
            options, NWProtocolFramer.Options(definition: CodexWebSocketUpgrade.definition)
        ]
        let socketConnection = NWConnection(to: .unix(path: socket.path), using: parameters)
        let token = UUID()
        generation = token
        connection = socketConnection
        startedAt = Date()
        socketConnection.stateUpdateHandler = { [weak self] state in
            guard let self, self.generation == token else { return }
            switch state {
            case .ready: self.initialize(token: token)
            case .waiting, .failed, .cancelled: self.disconnect()
            default: break
            }
        }
        socketConnection.start(queue: queue)
    }

    private func initialize(token: UUID) {
        receive(token: token)
        sendRequest("initialize", params: [
            "clientInfo": ["name": "vorssaint_interactions", "title": "Vorssaint", "version": "1"],
            "capabilities": ["experimentalApi": true, "requestAttestation": false]
        ], pending: .initialize)
    }

    private func disconnect() {
        for (thread, context) in contexts { publish(thread, context: context, state: .unverified) }
        generation = UUID()
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        initialized = false
        lastPoll = .distantPast
        while let lookup = pending.values.compactMap({ op -> EndpointLookup? in
            if case .endpoint(let lookup, _) = op { return lookup }
            return nil
        }).first { finish(lookup, .unavailable) }
        pending.removeAll()
        childThreads.removeAll()
        contexts.removeAll()
        requestedThreads.removeAll()
        loadedThreads.removeAll()
    }

    private func receive(token: UUID) {
        connection?.receiveMessage { [weak self] data, context, _, error in
            guard let self, self.generation == token else { return }
            let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if error != nil || metadata?.opcode == .close || (data == nil && metadata == nil) {
                self.disconnect()
                return
            }
            if metadata?.opcode == .text, let data, data.count <= Self.maximumEventBytes {
                self.receivePacket(data)
            }
            if self.generation == token { self.receive(token: token) }
        }
    }

    private func receivePacket(_ data: Data) {
        guard let packet = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        if packet["method"] == nil, let id = packet["id"] as? String, let operation = pending.removeValue(forKey: id) {
            if case .endpoint(let lookup, let step) = operation {
                handleEndpoint(packet, lookup: lookup, step: step)
                return
            }
            guard let result = packet["result"] as? [String: Any] else {
                if case .initialize = operation { disconnect() }
                if case .read(let thread) = operation { requestedThreads.remove(thread) }
                return
            }
            switch operation {
            case .endpoint: break
            case .initialize:
                initialized = true
                write(["method": "initialized"])
                tick()
            case .list(let page):
                guard let threads = result["data"] as? [String] else { return }
                if page == 0 { loadedThreads.removeAll() }
                for thread in threads where !thread.isEmpty && thread.utf8.count <= 256 {
                    guard loadedThreads.count < Self.maximumThreads else { break }
                    guard loadedThreads.insert(thread).inserted, requestedThreads.insert(thread).inserted else { continue }
                    sendRequest("thread/read", params: ["threadId": thread], pending: .read(thread))
                }
                if page < 3, let cursor = result["nextCursor"] as? String, !cursor.isEmpty,
                   cursor.utf8.count <= 4096, loadedThreads.count < Self.maximumThreads {
                    sendRequest("thread/loaded/list", params: ["limit": 100, "cursor": cursor], pending: .list(page + 1))
                } else if result["nextCursor"] == nil || result["nextCursor"] is NSNull {
                    childThreads.formIntersection(loadedThreads)
                    for thread in Array(contexts.keys) where !loadedThreads.contains(thread) { closeThread(thread) }
                }
            case .read(let threadID):
                requestedThreads.remove(threadID)
                guard loadedThreads.contains(threadID) else { return }
                guard let thread = result["thread"] as? [String: Any], thread["id"] as? String == threadID else { return }
                let subAgent = (thread["source"] as? [String: Any])?["subAgent"]
                // Guardian reviews appear in the loaded list alongside the conversation they check.
                if thread["threadSource"] as? String == "guardian_review"
                    || (subAgent as? [String: Any])?["other"] as? String == "guardian" {
                    childThreads.insert(threadID)
                    closeThread(threadID)
                    return
                }
                let session = (thread["sessionId"] as? String).flatMap { !$0.isEmpty && $0.utf8.count <= 256 ? $0 : nil } ?? threadID
                let cwd = (thread["cwd"] as? String) ?? (result["cwd"] as? String) ?? ""
                let isChild = thread["parentThreadId"] is String || subAgent != nil
                if isChild { childThreads.insert(threadID) } else { childThreads.remove(threadID) }
                let knownRoot = ["cli", "vscode", "exec", "appServer"].contains(thread["source"] as? String ?? "") && !isChild
                let aliases = isChild ? [session + ":agent:" + threadID] : (knownRoot ? [session] : [])
                let created = (thread["createdAt"] as? TimeInterval).flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
                let context = Context(session: session, project: cwd.isEmpty ? "Codex" : URL(fileURLWithPath: cwd).lastPathComponent,
                    title: Self.metadata(thread["name"], limit: 512), aliases: aliases,
                    state: Self.activity(thread["status"], sessionID: session) ?? .opened, startedAt: created)
                if context.state == .ended { closeThread(threadID); return }
                guard context != contexts[threadID] else { return }
                contexts[threadID] = context
                publish(threadID, context: context)
            }
        }
    }

    private func publish(_ thread: String, context: Context, state: AgentSessionActivity? = nil) {
        let update = AgentSessionUpdate(provider: .codex, sessionID: thread, state: state ?? context.state,
            title: context.title, project: context.project, detail: context.detail,
            aliases: context.aliases, startedAt: context.startedAt, isSubagent: childThreads.contains(thread))
        DispatchQueue.main.async { [onUpdate] in onUpdate(update) }
    }

    private func closeThread(_ thread: String) {
        if let context = contexts.removeValue(forKey: thread) {
            publish(thread, context: context, state: .ended)
        }
        requestedThreads.remove(thread)
    }

    static func activity(_ value: Any?, sessionID: String) -> AgentSessionActivity? {
        switch (value as? [String: Any])?["type"] as? String {
        case "active":
            let flags = (value as? [String: Any])?["activeFlags"] as? [String] ?? []
            if flags.contains("waitingOnUserInput") { return .waiting }
            return flags.contains("waitingOnApproval") ? .codexApproval(sessionID: sessionID) : .working
        case "idle", "systemError": return .idle
        case "notLoaded": return .ended
        default: return nil
        }
    }

    private static func metadata(_ value: Any?, limit: Int) -> String? {
        guard let value = value as? String, value.utf8.count <= limit, !value.contains("\0") else { return nil }
        return value
    }

    private func sendRequest(_ method: String, params: [String: Any], pending operation: Pending) {
        nextID += 1
        let id = "vorssaint-\(nextID)"
        pending[id] = operation
        write(["id": id, "method": method, "params": params])
    }

    private func write(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        writeData(data)
    }

    private func writeData(_ data: Data) {
        let token = generation
        let context = NWConnection.ContentContext(identifier: "codex-rpc", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection?.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { [weak self] error in
            guard error != nil, let self, self.generation == token else { return }
            self.disconnect()
        })
    }

    static func isOwnedSocket(_ url: URL) -> Bool { ownedSocketURL(url) != nil }

    private static func ownedSocketURL(_ url: URL) -> URL? {
        func privateParent(_ file: URL) -> Bool {
            var info = stat()
            return stat(file.deletingLastPathComponent().path, &info) == 0
                && info.st_mode & S_IFMT == S_IFDIR && info.st_uid == getuid() && info.st_mode & 0o022 == 0
        }
        var entry = stat()
        guard privateParent(url), lstat(url.path, &entry) == 0, entry.st_uid == getuid(),
              [S_IFSOCK, S_IFLNK].contains(entry.st_mode & S_IFMT) else { return nil }
        let resolved = url.resolvingSymlinksInPath()
        var target = stat()
        guard privateParent(resolved), lstat(resolved.path, &target) == 0, target.st_uid == getuid(),
              target.st_mode & S_IFMT == S_IFSOCK else { return nil }
        return resolved
    }
}
