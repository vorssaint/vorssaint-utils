// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Claude Desktop stores the link between a displayed local Code document and
/// its native hook session in a small JSON file. Only probe that exact filename.
struct ClaudeDesktopCodeMetadata {
    private struct Identifiers: Decodable {
        let sessionId: String
        let cliSessionId: UUID
    }

    private struct Entry {
        let session: UUID?
        let expires: TimeInterval
    }

    private let root: URL
    private var entries: [UUID: Entry] = [:]
    init(root: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")) {
        self.root = root
    }

    mutating func session(for local: UUID, refresh: Bool = false) -> UUID? {
        let now = ProcessInfo.processInfo.systemUptime
        if !refresh, let entry = entries[local], now < entry.expires { return entry.session }
        let result = lookup(local)
        entries = entries.filter { now < $0.value.expires }
        if entries.count < AgentSessionMonitor.maximumSessions {
            entries[local] = Entry(session: result, expires: now + (result == nil ? 6 : 30))
        }
        return result
    }

    private func lookup(_ local: UUID) -> UUID? {
        let name = "local_" + local.uuidString.lowercased()
        var budget = 256
        var match: UUID?
        do {
            for account in try directories(root, budget: &budget) {
                for workspace in try directories(account, budget: &budget) {
                    let file = workspace.appendingPathComponent(name + ".json")
                    guard FileManager.default.fileExists(atPath: file.path) else { continue }
                    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                    let limit = 2 * 1024 * 1024
                    guard info.isRegularFile == true, info.isSymbolicLink == false,
                          let size = info.fileSize, size > 0, size <= limit else { return nil }
                    let handle = try FileHandle(forReadingFrom: file)
                    defer { try? handle.close() }
                    guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else { return nil }
                    let ids = try JSONDecoder().decode(Identifiers.self, from: data)
                    guard ids.sessionId == name, match == nil || match == ids.cliSessionId else { return nil }
                    match = ids.cliSessionId
                }
            }
        } catch { return nil }
        return match
    }

    private func directories(_ path: URL, budget: inout Int) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        var error: Error?
        guard let iterator = FileManager.default.enumerator(at: path, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants], errorHandler: { _, failure in
                error = failure
                return false
            }) else { throw CocoaError(.fileReadUnknown) }
        var result: [URL] = []
        for case let child as URL in iterator {
            guard budget > 0 else { throw CocoaError(.fileReadTooLarge) }
            budget -= 1
            let info = try child.resourceValues(forKeys: keys)
            if info.isDirectory == true, info.isSymbolicLink == false { result.append(child) }
        }
        if let error { throw error }
        return result
    }
}

/// Projects verified open windows onto the hook list. Discovery can publish an
/// open conversation before its first hook, without synthesizing activity events.
struct ClaudeDesktopCodeWindows {
    private struct Window: Equatable {
        let cliID: UUID
        let title: String
        let firstSeen: Date
    }

    private var windows: [String: Window] = [:]

    mutating func update(_ snapshots: [ClaudeDesktopSession], complete: Bool, now: Date = Date()) -> Bool {
        var next = complete ? [:] : windows
        for snapshot in snapshots where snapshot.codeLocalID != nil {
            guard let cliID = snapshot.codeSessionID else {
                next.removeValue(forKey: snapshot.id)
                continue
            }
            if !snapshot.controlsRead {
                next[snapshot.id] = windows[snapshot.id]
                continue
            }
            let old = windows[snapshot.id]
            let firstSeen = old.flatMap { $0.cliID == cliID ? $0.firstSeen : nil } ?? now
            next[snapshot.id] = Window(cliID: cliID, title: snapshot.title,
                firstSeen: firstSeen)
        }
        guard next != windows else { return false }
        windows = next
        return true
    }

    func applying(to sessions: [AgentSessionSnapshot]) -> [AgentSessionSnapshot] {
        guard !windows.isEmpty else { return sessions }
        let grouped = Dictionary(grouping: windows, by: { $0.value.cliID })
        var remaining = Set(grouped.keys)
        var rows = sessions.map { session in
            var row = session
            guard row.provider == .claude, let id = UUID(uuidString: row.sessionID) else { return row }
            remaining.remove(id)
            guard let matches = grouped[id], matches.count == 1, let window = matches.first else { return row }
            row.claudeCodeWindowID = window.key
            if !window.value.title.isEmpty { row.title = window.value.title }
            return row
        }
        for id in remaining.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let matches = grouped[id], matches.count == 1, let window = matches.first else { continue }
            let key = AgentSessionKey(provider: .claude, sessionID: id.uuidString.lowercased())
            rows.append(AgentSessionSnapshot(key: key, title: window.value.title, project: "Claude Code", detail: "",
                origin: AgentPromptOrigin(terminal: "", tty: "", terminalSession: ""), process: nil,
                startedAt: window.value.firstSeen, updatedAt: window.value.firstSeen, presence: .observed,
                phase: .unknown, claudeCodeWindowID: window.key))
        }
        return rows
    }
}
