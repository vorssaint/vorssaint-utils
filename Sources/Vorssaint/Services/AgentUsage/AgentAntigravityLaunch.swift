// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// How agy started a subagent or a swarm worker. Their transcripts have no
/// `Model Selection` line. agy keeps the tool call that started each one with
/// its first message, in the conversation's `messages` folder; only the
/// conversation that made the call, its time and the model it asked for are
/// read from it.
enum AgentAntigravityLaunch {
    enum Model: Equatable {
        /// The model the starting conversation ran on at that time.
        case inherited
        case named(String)
    }

    struct Launch: Equatable {
        let parent: String
        let date: Date
        /// Nil when the call asked for a tier ("flash", "pro") that names no model.
        let model: Model?
    }

    private struct FileStamp: Equatable {
        let inode: UInt64
        let size: Int64
        let mtimeSec: Int64
        let mtimeNsec: Int64
    }

    private enum FileOutcome: Equatable {
        case launch(Launch)
        case other
        case incomplete
    }

    private struct FolderState {
        let directoryStamp: FileStamp
        let files: [String: (stamp: FileStamp, outcome: FileOutcome)]
        let incomplete: [String: FileStamp]
        let unscannedRemaining: Bool
        let earliestLaunch: Launch?
    }

    /// Launch messages carry the initial prompt and tool arguments; skipping
    /// multi-megabyte tool-output messages bounds memory and scan time.
    static let maximumMessageBytes = 512 << 10
    /// Caps bytes read in a single scan pass; any remaining files continue on
    /// the next pass rather than being permanently skipped.
    static let maximumScanBytes = 8 << 20

    private static let lock = NSLock()
    private static var cache: [String: FolderState] = [:]
    private static let efforts: Set<String> = ["minimal", "low", "medium", "high", "xhigh", "max"]

    /// The call that started the conversation a `transcript.jsonl` belongs to,
    /// or nil for a conversation a person started. Files are checked in
    /// deterministic `(mtime, name)` order with bounded byte reads; incomplete
    /// files (such as in-place writes) are retried when their own stat changes
    /// even if the folder's modification time did not.
    static func launch(forTranscript path: String,
                       maximumScanBytes scanBudget: Int = maximumScanBytes) -> Launch? {
        // <session>/.system_generated/logs/transcript.jsonl
        let folder = URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "messages", directoryHint: .isDirectory)
        guard let directoryStamp = statStamp(of: folder.path, directory: true) else { return nil }
        let cached = lock.withLock { cache[folder.path] }
        if let cached, cached.directoryStamp == directoryStamp, !cached.unscannedRemaining {
            let allIncompleteUnchanged = cached.incomplete.allSatisfy { name, oldStamp in
                statStamp(of: folder.appending(path: name, directoryHint: .notDirectory).path, directory: false) == oldStamp
            }
            if allIncompleteUnchanged { return cached.earliestLaunch }
        }

        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".json") && $0 != "read.json" }
        var entries: [(name: String, stamp: FileStamp)] = []
        entries.reserveCapacity(names.count)
        for name in names {
            let filePath = folder.appending(path: name, directoryHint: .notDirectory).path
            guard let stamp = statStamp(of: filePath, directory: false) else { continue }
            entries.append((name, stamp))
        }
        // Deterministic order: earliest modified first, then filename.
        entries.sort { lhs, rhs in
            if lhs.stamp.mtimeSec != rhs.stamp.mtimeSec { return lhs.stamp.mtimeSec < rhs.stamp.mtimeSec }
            if lhs.stamp.mtimeNsec != rhs.stamp.mtimeNsec { return lhs.stamp.mtimeNsec < rhs.stamp.mtimeNsec }
            return lhs.name < rhs.name
        }

        let previousFiles = cached?.files ?? [:]
        var nextFiles: [String: (stamp: FileStamp, outcome: FileOutcome)] = [:]
        nextFiles.reserveCapacity(entries.count)
        var nextIncomplete: [String: FileStamp] = [:]
        var unscannedRemaining = false
        var bytesRead = 0
        var filesRead = 0

        for (name, stamp) in entries {
            if let previous = previousFiles[name], previous.stamp == stamp {
                nextFiles[name] = previous
                if previous.outcome == .incomplete { nextIncomplete[name] = stamp }
                continue
            }
            if stamp.size == 0 {
                nextFiles[name] = (stamp, .incomplete)
                nextIncomplete[name] = stamp
                continue
            }
            if stamp.size > Int64(maximumMessageBytes) {
                nextFiles[name] = (stamp, .other)
                continue
            }
            let expectedBytes = Int(stamp.size)
            if unscannedRemaining || (filesRead > 0 && bytesRead + expectedBytes > scanBudget) {
                unscannedRemaining = true
                continue
            }
            let filePath = folder.appending(path: name, directoryHint: .notDirectory).path
            let outcome: FileOutcome
            switch readBounded(filePath, limit: maximumMessageBytes) {
            case .data(let data, let actualStamp):
                bytesRead += data.count
                filesRead += 1
                outcome = classifyMessage(data)
                nextFiles[name] = (actualStamp, outcome)
                if outcome == .incomplete { nextIncomplete[name] = actualStamp }
            case .oversized(let actualStamp):
                nextFiles[name] = (actualStamp, .other)
            case .incomplete:
                nextFiles[name] = (stamp, .incomplete)
                nextIncomplete[name] = stamp
            }
        }

        var earliest: (name: String, launch: Launch)?
        for (name, record) in nextFiles {
            guard case .launch(let candidate) = record.outcome else { continue }
            if let current = earliest {
                if candidate.date < current.launch.date
                    || (candidate.date == current.launch.date && name < current.name) {
                    earliest = (name, candidate)
                }
            } else {
                earliest = (name, candidate)
            }
        }

        let state = FolderState(directoryStamp: directoryStamp, files: nextFiles, incomplete: nextIncomplete,
                                unscannedRemaining: unscannedRemaining, earliestLaunch: earliest?.launch)
        lock.withLock { cache[folder.path] = state }
        return state.earliestLaunch
    }

    /// The launch a message file records, or nil when the message came from
    /// anything but the call that starts a subagent or a swarm worker.
    static func launch(fromMessage data: Data) -> Launch? {
        guard case .launch(let launch) = classifyMessage(data) else { return nil }
        return launch
    }

    /// The model a swarm worker was pinned to. The swarm names a model by its
    /// family, version and effort ("opus-5.5-max"), or by the name the model
    /// picker shows; "auto" names none.
    static func model(named name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = name.lowercased()
        guard !name.isEmpty, lower != "auto" else { return nil }
        guard !name.contains(" ") else { return AgentLogParser.native(name) }
        let list = AgentPricing.list
        let exact = list.claude.contains { $0.id == lower }
            || list.codex.contains { $0.id == lower }
            || list.gemini.contains { $0.id == lower }
        if exact { return AgentLogParser.native(lower) }
        var parts = lower.split(separator: "-").map(String.init)
        if let last = parts.last, parts.count > 1, efforts.contains(last) { parts.removeLast() }
        // The swarm and agy 1.5.23+ slugs leave "claude" out of a Claude model's name;
        // the price list says which families are Claude's.
        let claudeFamilies = Set(list.claude.compactMap { entry -> Substring? in
            guard let family = entry.id.split(separator: "-").dropFirst().first,
                  family.first?.isLetter == true else { return nil }
            return family
        })
        if let family = parts.first, claudeFamilies.contains(Substring(family)) { parts.insert("claude", at: 0) }
        return AgentLogParser.native(parts.joined(separator: "-"))
    }

    // MARK: Bounded reading & classification

    private enum ReadResult {
        case data(Data, FileStamp)
        case oversized(FileStamp)
        case incomplete
    }

    private static func statStamp(of path: String, directory: Bool) -> FileStamp? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        let kind = info.st_mode & S_IFMT
        guard directory ? kind == S_IFDIR : kind == S_IFREG else { return nil }
        return FileStamp(inode: UInt64(info.st_ino), size: Int64(info.st_size),
                         mtimeSec: Int64(info.st_mtimespec.tv_sec), mtimeNsec: Int64(info.st_mtimespec.tv_nsec))
    }

    private static func readBounded(_ path: String, limit: Int) -> ReadResult {
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return .incomplete }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return .incomplete }
        let stamp = FileStamp(inode: UInt64(info.st_ino), size: Int64(info.st_size),
                              mtimeSec: Int64(info.st_mtimespec.tv_sec), mtimeNsec: Int64(info.st_mtimespec.tv_nsec))
        guard stamp.size > 0 else { return .incomplete }
        if stamp.size > Int64(limit) { return .oversized(stamp) }

        var data = Data()
        data.reserveCapacity(Int(stamp.size))
        var buffer = [UInt8](repeating: 0, count: min(32 << 10, limit + 1))
        while data.count <= limit {
            let maxRead = min(buffer.count, (limit + 1) - data.count)
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, maxRead) }
            if count < 0 {
                if errno == EINTR { continue }
                return .incomplete
            }
            if count == 0 { break }
            data.append(contentsOf: buffer[..<count])
        }
        if data.count > limit { return .oversized(stamp) }
        // Size changed while reading: treat as an active write and retry next pass.
        if Int64(data.count) != stamp.size { return .incomplete }
        return .data(data, stamp)
    }

    private static func classifyMessage(_ data: Data) -> FileOutcome {
        guard !data.isEmpty, isCompleteJSONObject(data) else { return .incomplete }
        guard AgentLogParser.contains(data, "invoke_subagent")
                || AgentLogParser.contains(data, "\"swarm\"") else { return .other }
        guard let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .incomplete
        }
        guard let tool = (message["sourceMetadata"] as? [String: Any])?["tool"] as? [String: Any],
              let parent = tool["conversationId"] as? String, !parent.isEmpty,
              let call = tool["toolCall"] as? [String: Any], let name = call["name"] as? String,
              let date = (message["timestamp"] as? String).flatMap(AgentTimestamp.parse),
              let text = call["argumentsJson"] as? String, let json = text.data(using: .utf8),
              let arguments = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return .other }
        let parentID = AgentLogParser.native(parent)
        switch name {
        case "invoke_subagent":
            let asked: String?
            if let batch = arguments["Subagents"] as? [[String: Any]] {
                // One call starts several; the one whose prompt this message carries is this conversation's.
                let models = Set(batch.map { $0["Model"] as? String ?? "inherit" })
                let content = message["content"] as? String
                asked = models.count == 1 ? models.first
                    : batch.first { $0["Prompt"] as? String == content }.map { $0["Model"] as? String ?? "inherit" }
            } else {
                asked = arguments["Model"] as? String ?? "inherit"
            }
            return .launch(Launch(parent: parentID, date: date, model: asked == "inherit" ? .inherited : nil))
        case "swarm":
            guard arguments["action"] as? String == "add" else { return .other }
            guard let asked = arguments["model"] as? String, !asked.isEmpty else {
                return .launch(Launch(parent: parentID, date: date, model: .inherited))
            }
            return .launch(Launch(parent: parentID, date: date, model: model(named: asked).map(Model.named)))
        default:
            return .other
        }
    }

    /// Lightweight balance check so truncated/in-progress JSON messages are
    /// flagged for retry without decoding every non-launch message into objects.
    private static func isCompleteJSONObject(_ data: Data) -> Bool {
        var depth = 0
        var started = false
        var inString = false
        var escaped = false
        for byte in data {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == 0x5C { // \
                    escaped = true
                } else if byte == 0x22 { // "
                    inString = false
                }
                continue
            }
            if !started {
                if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D { continue }
                guard byte == 0x7B else { return false } // {
                started = true
                depth = 1
                continue
            }
            if depth == 0 {
                if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D { continue }
                return false
            }
            switch byte {
            case 0x22: inString = true
            case 0x7B: depth += 1
            case 0x7D: depth -= 1
            default: break
            }
        }
        return started && !inString && depth == 0
    }
}
