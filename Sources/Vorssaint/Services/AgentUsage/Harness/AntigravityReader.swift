// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Google Antigravity session transcripts (`transcript.jsonl`) from the
/// Desktop, IDE and CLI brain folders. Only step types, statuses, timestamps,
/// model names, token counters and workspace folder names are retained;
/// prompts, replies, thinking and tool output are never kept.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    private static let terminalFailureStatuses: Set<String> = [
        "ERROR", "CANCELED", "CANCELLED", "ABORTED", "INVALID",
    ]

    /// Derives the conversation identifier from a validated transcript path:
    /// `<brain>/<conversation-id>/.system_generated/logs/transcript.jsonl`.
    static func adopt(path: String, into state: inout AgentLogState) {
        let session = sessionID(from: path)
        if !session.isEmpty { state.session = session }
    }

    static func sessionID(from path: String) -> String {
        let file = URL(fileURLWithPath: path, isDirectory: false)
        guard file.lastPathComponent == "transcript.jsonl" else { return "" }
        let logs = file.deletingLastPathComponent()
        guard logs.lastPathComponent == "logs" else { return "" }
        let generated = logs.deletingLastPathComponent()
        guard generated.lastPathComponent == ".system_generated" else { return "" }
        let conversation = generated.deletingLastPathComponent().lastPathComponent
        guard !conversation.isEmpty, !conversation.hasPrefix(".") else { return "" }
        return AgentLogParser.native(conversation)
    }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let object = AgentLogObject(line),
              let type = object.string("type", maxBytes: 64) else { return [] }
        switch type {
        case "USER_INPUT":
            return parseUserInput(object, state: &state, now: now)
        case "PLANNER_RESPONSE":
            return parsePlannerResponse(object, state: &state, now: now)
        case "CHECKPOINT":
            return parseCheckpoint(object, state: &state, now: now)
        case "ERROR_MESSAGE":
            guard state.turnOpen else { return [] }
            state.turnOpen = false
            let date = AgentLogParser.timestamp(object.value("created_at")) ?? now
            return [.turnEnded(date, completed: false, duration: nil)]
        case "GENERIC", "SYSTEM_MESSAGE":
            // Tool output and system notices can be huge; never decode their
            // content into state or search them for model names.
            return state.turnOpen ? [.turnActive(nil)] : []
        default:
            return []
        }
    }

    private func parseUserInput(_ object: AgentLogObject, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        if let workspace = object.string("workspace", maxBytes: 4096), !workspace.isEmpty {
            state.project = AgentLogParser.projectName(workspace)
        } else if let content = object.string("content", maxBytes: 64 * 1024),
                  let workspace = workspacePath(in: content) {
            state.project = AgentLogParser.projectName(workspace)
        }
        let date = AgentLogParser.timestamp(object.value("created_at")) ?? now
        var entries: [AgentLogEntry] = []
        // A new message while the previous turn is still open means that turn
        // never wrote a final response; close it without a completion notice.
        if state.turnOpen {
            entries.append(.turnEnded(date, completed: false, duration: nil))
        }
        state.turnOpen = true
        entries.append(.turnBegan(date))
        if !state.model.isEmpty || !state.project.isEmpty {
            entries.append(.turnContext(model: state.model, project: state.project))
        }
        return entries
    }

    private func parsePlannerResponse(_ object: AgentLogObject, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        let date = AgentLogParser.timestamp(object.value("created_at")) ?? now
        let status = object.string("status", maxBytes: 32)?.uppercased()
        let model = object.string("model", maxBytes: 128) ?? ""
        if !model.isEmpty { state.model = AgentLogParser.native(model) }
        let hasToolCalls = object.hasItems("tool_calls")
        // Keep the workspace named in the user message; fall back to a command's
        // working directory only while no workspace is known, never a file path.
        // Inspect tool call arguments in place without deserializing large payloads.
        if hasToolCalls, state.project.isEmpty, let cwd = commandWorkingDirectory(in: object) {
            state.project = AgentLogParser.projectName(cwd)
        }

        var entries: [AgentLogEntry] = []
        let tokens = measuredTokens(in: object)
        let usageEntry = makeUsage(tokens: tokens, requests: 1, stepIndex: object.value("step_index"),
                                   date: date, state: state, inheritedModel: model.isEmpty)

        if let status, Self.terminalFailureStatuses.contains(status) {
            if let usageEntry { entries.append(usageEntry) }
            if state.turnOpen {
                entries.append(.turnEnded(date, completed: false, duration: nil))
            }
            state.turnOpen = false
            return entries
        }

        if status == "RUNNING" || hasToolCalls {
            let wasOpen = state.turnOpen
            state.turnOpen = true
            entries.append(wasOpen ? .turnActive(date) : .turnBegan(date))
            if !wasOpen, !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            if let usageEntry { entries.append(usageEntry) }
            return entries
        }

        if status == nil || status == "DONE" {
            if let usageEntry { entries.append(usageEntry) }
            if state.turnOpen {
                entries.append(.turnEnded(date, completed: true, duration: nil))
            }
            state.turnOpen = false
            return entries
        }

        // Any other intermediate status keeps the turn alive.
        if !state.turnOpen {
            state.turnOpen = true
            entries.append(.turnBegan(date))
            if !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
        } else {
            entries.append(.turnActive(date))
        }
        if let usageEntry { entries.append(usageEntry) }
        return entries
    }

    private func parseCheckpoint(_ object: AgentLogObject, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        let tokens = measuredTokens(in: object)
        guard tokens.total > 0 else { return [] }
        let model = object.string("model", maxBytes: 128) ?? ""
        if !model.isEmpty { state.model = AgentLogParser.native(model) }
        let date = AgentLogParser.timestamp(object.value("created_at")) ?? now
        // Checkpoints carry token counts without adding another planner reply.
        guard let entry = makeUsage(tokens: tokens, requests: 0, stepIndex: object.value("step_index"),
                                    date: date, state: state, inheritedModel: model.isEmpty, prefix: "checkpoint") else { return [] }
        return [entry]
    }

    private func makeUsage(tokens: AgentTokens, requests: Int, stepIndex: Any?, date: Date,
                           state: AgentLogState, inheritedModel: Bool, prefix: String = "step") -> AgentLogEntry? {
        guard requests > 0 || tokens.total > 0 else { return nil }
        let step = (stepIndex as? NSNumber).map { String($0.intValue) }
        let key = step.map { "antigravity:\(state.session):\(prefix):\($0)" }
            ?? "antigravity:\(state.session):\(prefix):\(date.timeIntervalSince1970)"
        let billable = AgentBillable(tokens: tokens, inheritedModel: inheritedModel)
        let priced = tokens.total > 0 ? AgentPricing.cost(billable, model: state.model, at: date) : (cost: nil, savings: 0)
        return .usage(key: key, record: AgentUsageRecord(
            provider: .antigravity, date: date, model: state.model, project: state.project,
            session: state.session, requests: requests, tokens: tokens,
            cost: priced.cost, savings: priced.savings), billable: billable)
    }

    /// Antigravity logs uncached input, cache reads, cache writes and output
    /// as separate counters; `input_tokens` excludes `cache_read_tokens`.
    private func measuredTokens(in object: AgentLogObject) -> AgentTokens {
        let topInput = AgentLogParser.int(object.value("input_tokens"))
        let topCacheWrite = AgentLogParser.int(object.value("cache_write_tokens"))
        let topCacheRead = AgentLogParser.int(object.value("cache_read_tokens"))
        let topOutput = AgentLogParser.int(object.value("output_tokens"))
        let topReasoning = AgentLogParser.int(object.value("thinking_tokens"))
        let top = AgentTokens(input: topInput, cacheWrite: topCacheWrite, cacheRead: topCacheRead,
                              output: topOutput, reasoning: topReasoning)
        if top.total > 0 { return top }
        guard let usage = object.object("usage") else { return AgentTokens() }
        return AgentTokens(
            input: AgentLogParser.int(usage.value("input_tokens")),
            cacheWrite: AgentLogParser.int(usage.value("cache_write_tokens")),
            cacheRead: AgentLogParser.int(usage.value("cache_read_tokens")),
            output: AgentLogParser.int(usage.value("output_tokens")),
            reasoning: AgentLogParser.int(usage.value("thinking_tokens") ?? usage.value("reasoning_tokens")))
    }

    /// Reads the workspace path from standard Antigravity user-context headers.
    private func workspacePath(in content: String) -> String? {
        for marker in ["Command Working Directory:", "Active Workspaces:"] {
            guard let range = content.range(of: marker) else { continue }
            let tail = content[range.upperBound...]
            for rawLine in tail.split(whereSeparator: \.isNewline).prefix(3) {
                var line = rawLine.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("- ") { line = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
                if line.hasPrefix("/") { return line }
            }
        }
        return nil
    }

    /// Only explicit command working directories count as fallback projects;
    /// file-path tool arguments are ignored so nested subfolders do not split a repo.
    private func commandWorkingDirectory(in object: AgentLogObject) -> String? {
        let keys = ["Cwd", "cwd", "WorkingDirectory", "working_directory", "workingDirectory"]
        var found: String?
        object.forEachObject(inArray: "tool_calls") { call in
            guard let args = call.object("args") else { return true }
            for key in keys {
                if let path = args.string(key, maxBytes: 4096), path.hasPrefix("/") {
                    found = path
                    return false
                }
            }
            return true
        }
        return found
    }
}
