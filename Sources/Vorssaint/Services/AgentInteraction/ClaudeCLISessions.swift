// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

struct ClaudeCLISession {
    let id: String
    let process: AgentSessionProcessIdentity
    let origin: AgentPromptOrigin
    let title: String?
    let project: String?
    let started: Date
    let updated: Date
    let statusDate: Date
    let state: AgentSessionActivity
}

/// Claude Code publishes one small registration per process. Read only direct,
/// current-user PID files in the selected profile, never a project or transcript.
enum ClaudeCLISessions {
    private struct Registration: Decodable {
        let pid: Int32
        let pidDomain: String?
        let sessionId: UUID
        let cwd: String?
        let startedAt: Double
        let procStart: String
        let version: String?
        let kind: String
        let entrypoint: String
        let name: String?
        let status: String?
        let updatedAt: Double?
        let statusUpdatedAt: Double?
    }

    static func scan(profile: ClaudeAccountProfile) -> [ClaudeCLISession] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard profile.isAvailable(home: home) else { return [] }
        return read(directory: profile.configurationURL(home: home).appendingPathComponent("sessions"))
    }

    static func read(directory: URL, now: Date = Date(),
                     verify: (Int32, String?) -> (AgentSessionProcessIdentity, AgentPromptOrigin)? = AgentSessionProcess.claudeTerminal)
        -> [ClaudeCLISession] {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return [] }
        guard let iterator = fdopendir(fd) else { close(fd); return [] }
        defer { closedir(iterator) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0 else { return [] }
        var records: [ClaudeCLISession] = []
        for _ in 0..<(AgentSessionMonitor.maximumSessions + 3) {
            guard let entry = readdir(iterator) else {
                return Dictionary(grouping: records, by: \.id).values.compactMap { $0.count == 1 ? $0[0] : nil }
            }
            let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            guard name.hasSuffix(".json"), let pid = Int32(name.dropLast(5)), pid > 1, name == "\(pid).json",
                  let data = registration(directory: fd, name: name),
                  let record = try? JSONDecoder().decode(Registration.self, from: data),
                  record.kind == "interactive", record.entrypoint == "cli", record.pid == pid,
                  record.pidDomain == nil || record.pidDomain == "darwin",
                  let (identity, origin) = verify(pid, record.version),
                  identity.pid == pid, identity.isValid, procStart(identity.startedAt) == record.procStart else { continue }
            let start = Date(timeIntervalSince1970: record.startedAt / 1000)
            let updated = Date(timeIntervalSince1970: (record.updatedAt ?? record.startedAt) / 1000)
            let statusDate = Date(timeIntervalSince1970: (record.statusUpdatedAt ?? record.startedAt) / 1000)
            guard start.timeIntervalSince1970 >= floor(identity.startedAt), start <= statusDate,
                  statusDate <= updated, updated <= now else { continue }
            let state: AgentSessionActivity
            switch record.status {
            case "busy": state = .working
            case "waiting": state = .waiting
            case "idle": state = .idle
            default: state = .unverified
            }
            records.append(ClaudeCLISession(id: record.sessionId.uuidString.lowercased(), process: identity, origin: origin,
                title: record.name, project: record.cwd.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0).lastPathComponent : nil },
                started: start, updated: updated, statusDate: statusDate, state: state))
        }
        // A truncated directory cannot establish a unique live process per UUID.
        return []
    }

    private static func registration(directory: Int32, name: String) -> Data? {
        let fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        let limit = 16 * 1024
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_nlink == 1, info.st_mode & 0o022 == 0, info.st_size > 0, info.st_size <= limit,
              let data = try? file.read(upToCount: limit + 1), data.count <= limit else { return nil }
        return data
    }

    /// The registry uses the C locale's asctime format in UTC, to whole seconds.
    private static func procStart(_ seconds: TimeInterval) -> String {
        var time = time_t(seconds), components = tm(), bytes = [CChar](repeating: 0, count: 32)
        guard gmtime_r(&time, &components) != nil, asctime_r(&components, &bytes) != nil else { return "" }
        return String(cString: bytes).trimmingCharacters(in: .newlines)
    }
}
