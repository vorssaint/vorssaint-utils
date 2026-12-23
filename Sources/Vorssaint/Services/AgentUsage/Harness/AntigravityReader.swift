// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads the append-only transcripts Antigravity, Antigravity IDE and
/// Antigravity CLI keep under `<brain>/<conversation>/.system_generated/logs/transcript.jsonl`.
/// Only step kinds, statuses, timestamps, model names, token counts and
/// workspace folder names leave a line; prompts, replies, thinking traces and
/// tool output are never decoded into stored values.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    func initialState(forLog path: String) -> AgentLogState {
        var state = AgentLogState()
        Self.adopt(path: path, into: &state)
        return state
    }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let first = line.first(where: { ![9, 10, 13, 32].contains($0) }), first == 0x7B,
              let object = AgentLogObject(line),
              let type = object.string("type", maxBytes: 64) else { return [] }
        let firstLine = !state.codexHeaderRead
        // Antigravity can emit a notice before the first message.
        if type != "EPHEMERAL_MESSAGE" { state.codexHeaderRead = true }
        let hasTimestamp = object.string("created_at", maxBytes: 64) != nil
        let date = object.string("created_at", maxBytes: 64).flatMap(AgentTimestamp.parse)
            ?? AgentLogParser.timestamp(object.value("created_at")) ?? now
        let status = object.string("status", maxBytes: 32)?.uppercased() ?? "DONE"

        switch type {
        case "USER_INPUT":
            let source = object.string("source", maxBytes: 64)
            guard source == "USER_EXPLICIT" || source == nil else { return [] }
            if let project = Self.structuredWorkspace(from: object) {
                state.antigravityNamedWorkspace = project
                state.project = project
            }
            if let content = object.string("content") {
                Self.adoptWorkspace(from: content, into: &state)
                if let selected = Self.extractModelSelection(from: content) {
                    state.adoptAntigravityModel(AgentLogParser.native(selected), at: date)
                }
            }
            guard !state.antigravitySubagent else { return [] }
            var entries: [AgentLogEntry] = []
            if state.turnOpen {
                let final = state.antigravityFinalDate
                entries.append(.turnEnded(final ?? date, completed: final != nil, duration: nil))
            }
            state.antigravityFinalDate = nil
            state.turnOpen = true
            entries.append(.turnBegan(date))
            if !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            return entries

        case "PLANNER_RESPONSE":
            if let explicit = (object.string("model", maxBytes: 128) ?? object.string("modelName", maxBytes: 128))?
                .trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
                state.adoptAntigravityModel(AgentLogParser.native(explicit), at: date)
            }
            let hasToolCalls = object.hasItems("tool_calls")
            if state.antigravityNamedWorkspace.isEmpty, state.project.isEmpty, hasToolCalls,
               let toolCalls = object.value("tool_calls") as? [[String: Any]],
               let cwd = Self.extractCommandDirectory(from: toolCalls) {
                let name = AgentLogParser.projectName(cwd)
                if !name.isEmpty { state.project = name }
            }

            let read = Self.usage(object, date: date, hasTimestamp: hasTimestamp, state: state,
                                  requests: 1, keyPrefix: nil, named: true)
            state.antigravityFinalDate = nil
            guard !state.antigravitySubagent else {
                return read.map { [$0] } ?? []
            }

            let rawError = object.value("error")
            let hasError = ["ERROR", "CANCELED", "CANCELLED", "INVALID"].contains(status)
                || (rawError != nil && !(rawError is NSNull))
            if hasError {
                // An errored or canceled planner step often retries at once in
                // the same prompt. Keep tokens already reported and wait out a
                // quiet window without announcing completion.
                var entries: [AgentLogEntry] = []
                if let read { entries.append(read) }
                if state.turnOpen { entries.append(.turnSettled(date, finishes: false)) }
                return entries
            }

            if hasToolCalls || status == "RUNNING" {
                var entries: [AgentLogEntry] = []
                if state.turnOpen {
                    entries.append(.turnActive(date))
                } else {
                    state.turnOpen = true
                    entries.append(.turnBegan(date))
                }
                if !state.model.isEmpty || !state.project.isEmpty {
                    entries.append(.turnContext(model: state.model, project: state.project))
                }
                if let read { entries.append(read) }
                return entries
            }

            // A reply without tool calls may be the turn's answer, but the
            // transcript can still add a system message and another planner
            // step in the same prompt. Settle first, then finish with one
            // completion notice once quiet.
            var entries: [AgentLogEntry] = []
            if !state.turnOpen {
                state.turnOpen = true
                entries.append(.turnBegan(date))
            }
            if !state.model.isEmpty || !state.project.isEmpty {
                entries.append(.turnContext(model: state.model, project: state.project))
            }
            if let read { entries.append(read) }
            state.antigravityFinalDate = date
            entries.append(.turnSettled(date, finishes: true))
            return entries

        case "CHECKPOINT":
            // Compaction is its own model call; keep its tokens and cost
            // without adding a planner reply to the response count.
            state.antigravityFinalDate = nil
            let explicitModel = (object.string("model", maxBytes: 128) ?? object.string("modelName", maxBytes: 128))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var checkpointState = state
            if let explicitModel, !explicitModel.isEmpty {
                checkpointState.model = AgentLogParser.native(explicitModel)
            }
            let read = Self.usage(object, date: date, hasTimestamp: hasTimestamp, state: checkpointState,
                                  requests: 0, keyPrefix: "checkpoint:",
                                  named: explicitModel.map { !$0.isEmpty } ?? false)
            var entries: [AgentLogEntry] = (!state.antigravitySubagent && state.turnOpen) ? [.turnActive(date)] : []
            if let read { entries.append(read) }
            return entries

        case "GENERIC", "TOOL_RESULT", "MEMORY_OPERATION":
            // Tool output is never decoded; it only keeps an open turn alive.
            state.antigravityFinalDate = nil
            return (!state.antigravitySubagent && state.turnOpen) ? [.turnActive(date)] : []

        case "SYSTEM_MESSAGE":
            let step = Self.int(object, "step_index")
            if firstLine || step == 0, object.string("source", maxBytes: 64) == "SYSTEM",
               let content = object.string("content") {
                if let sender = Self.extractSubagentSender(from: content) {
                    state.antigravitySubagent = true
                    state.antigravityRoot = AgentLogParser.native(sender)
                }
                Self.adoptWorkspace(from: content, into: &state)
            }
            // A notice after a final-looking reply can resume the same prompt.
            guard !state.antigravitySubagent, state.antigravityFinalDate != nil else { return [] }
            state.antigravityFinalDate = nil
            return state.turnOpen ? [.turnActive(date)] : []

        case "ERROR_MESSAGE":
            guard !state.antigravitySubagent, state.antigravityFinalDate != nil else { return [] }
            state.antigravityFinalDate = nil
            return state.turnOpen ? [.turnActive(date)] : []

        default:
            return []
        }
    }

    // MARK: Usage and metadata helpers

    /// One response's token counts, keyed by its step so a resumed read merges
    /// rather than repeats. Antigravity reports uncached input and cache reads
    /// separately.
    private static func usage(_ object: AgentLogObject, date: Date, hasTimestamp: Bool, state: AgentLogState,
                              requests: Int, keyPrefix: String?, named: Bool) -> AgentLogEntry? {
        let input = max(0, int(object, "input_tokens") ?? 0)
        let cacheWrite = max(0, int(object, "cache_write_tokens") ?? int(object, "cache_creation_input_tokens") ?? 0)
        let cacheRead = max(0, int(object, "cache_read_tokens") ?? 0)
        let output = max(0, int(object, "output_tokens") ?? 0)
        let reasoning = max(0, int(object, "thinking_tokens") ?? 0)
        let tokens = AgentTokens(input: input, cacheWrite: cacheWrite, cacheRead: cacheRead,
                                 output: output, reasoning: reasoning)
        guard tokens.total > 0 else { return nil }
        let step: String
        if let number = int(object, "step_index") { step = String(number) }
        else if let text = object.string("step_index", maxBytes: 64), !text.isEmpty { step = text }
        else { step = object.string("created_at", maxBytes: 64) ?? String(date.timeIntervalSince1970) }
        let model = named ? state.model : ""
        let billable = AgentBillable(tokens: tokens, isAggregate: requests == 0, hasEventTimestamp: hasTimestamp)
        let priced = model.isEmpty ? (cost: nil as Double?, savings: 0.0) : AgentPricing.cost(billable, model: model)
        let session = state.session.isEmpty ? "unknown" : state.session
        let prefix = keyPrefix ?? ""
        let record = AgentUsageRecord(provider: .antigravity, date: date, model: model, project: state.project,
                                      session: state.session, requests: requests, tokens: tokens,
                                      cost: priced.cost, savings: priced.savings)
        return .usage(key: "antigravity:\(session):\(prefix)\(step)", record: record, billable: billable)
    }

    private static func int(_ object: AgentLogObject, _ key: String) -> Int? {
        if let unsigned = object.unsignedInteger(key) { return unsigned }
        guard let number = object.value(key) as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.isFinite, double.rounded(.towardZero) == double,
              double >= Double(Int.min), double <= 1e12 else { return nil }
        return Int(double)
    }

    /// The conversation a transcript belongs to, named by its folder:
    /// `<brain>/<conversation>/.system_generated/logs/transcript.jsonl`.
    static func conversation(in path: String) -> String {
        var url = URL(fileURLWithPath: path)
        guard url.lastPathComponent == "transcript.jsonl",
              url.deletingLastPathComponent().lastPathComponent == "logs",
              url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == ".system_generated"
        else { return "" }
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let id = url.lastPathComponent
        return id.isEmpty || id.hasPrefix(".") ? "" : AgentLogParser.native(id)
    }

    /// Adopts the conversation ID from the path and the workspace folder name
    /// from Antigravity's conversation index before any line is read.
    static func adopt(path: String, into state: inout AgentLogState) {
        if state.session.isEmpty {
            let id = conversation(in: path)
            if !id.isEmpty { state.session = id }
        }
        if state.project.isEmpty, let indexed = AgentAntigravityIndex.project(forTranscript: path) {
            state.antigravityNamedWorkspace = indexed
            state.project = indexed
        }
    }

    private static func structuredWorkspace(from object: AgentLogObject) -> String? {
        for key in ["cwd", "workspace_path", "workspace_uri"] {
            guard let raw = object.string(key, maxBytes: 512), !raw.isEmpty else { continue }
            let path = raw.hasPrefix("file://") ? (URL(string: raw)?.path ?? raw) : raw
            let name = AgentLogParser.projectName(path)
            if !name.isEmpty { return name }
        }
        return nil
    }

    private static func extractSubagentSender(from content: String) -> String? {
        guard content.contains("[Message]"), let range = content.range(of: "sender=") else { return nil }
        let suffix = content[range.upperBound...]
        let token = suffix.prefix { char in
            ("a"..."z").contains(char) || ("A"..."Z").contains(char) || ("0"..."9").contains(char) || char == "-"
        }
        return token.isEmpty ? nil : String(token)
    }

    private static func adoptWorkspace(from content: String, into state: inout AgentLogState) {
        let metadata = withoutUserRequest(content)
        if let range = metadata.range(of: "Active Workspaces:\n- ") {
            let line = lineValue(after: range.upperBound, in: metadata)
            if !line.isEmpty {
                let project = AgentLogParser.projectName(line)
                if !project.isEmpty {
                    state.antigravityNamedWorkspace = project
                    state.project = project
                    return
                }
            }
        }
        guard state.antigravityNamedWorkspace.isEmpty,
              let range = metadata.range(of: "Command Working Directory: ") else { return }
        let line = lineValue(after: range.upperBound, in: metadata)
        guard !line.isEmpty else { return }
        let project = AgentLogParser.projectName(line)
        if !project.isEmpty { state.project = project }
    }

    /// Removes the `<USER_REQUEST>...</USER_REQUEST>` body so pasted user text
    /// can never supply a workspace path or model selection.
    private static func withoutUserRequest(_ message: String) -> String {
        guard let open = message.range(of: "<USER_REQUEST>") else { return message }
        let close = message.range(of: "</USER_REQUEST>", options: .backwards,
                                  range: open.upperBound..<message.endIndex)
        return String(message[..<open.lowerBound]) + "\n" + message[(close?.upperBound ?? message.endIndex)...]
    }

    private static func lineValue(after start: String.Index, in text: String) -> String {
        let rest = text[start...]
        let end = rest.firstIndex(where: { $0 == "\n" || $0 == "\r" || $0 == "<" }) ?? rest.endIndex
        return rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractModelSelection(from message: String) -> String? {
        let marker = "changed setting `Model Selection` from "
        guard message.contains(marker) else { return nil }
        let content = withoutUserRequest(message)
        let systemTags = ["ADDITIONAL_METADATA", "USER_SETTINGS_CHANGE"]
        var slices: [Substring] = []
        for tag in systemTags {
            var cursor = content.startIndex
            while let open = content.range(of: "<\(tag)>", range: cursor..<content.endIndex) {
                let end = content.range(of: "</\(tag)>", range: open.upperBound..<content.endIndex)
                slices.append(content[open.upperBound..<(end?.lowerBound ?? content.endIndex)])
                cursor = end?.upperBound ?? content.endIndex
            }
        }
        if slices.isEmpty, !message.contains("<USER_REQUEST>") {
            slices.append(content[...])
        }
        var selected: String?
        for slice in slices {
            var search = slice.startIndex
            while let found = slice.range(of: marker, range: search..<slice.endIndex) {
                let afterFrom = slice[found.upperBound...]
                let lineEnd = afterFrom.firstIndex(where: { $0 == "\n" || $0 == "\r" || $0 == "<" }) ?? afterFrom.endIndex
                let line = afterFrom[..<lineEnd]
                let toStart: Substring.Index?
                if line.first == "`",
                   let closingTick = line.dropFirst().firstIndex(of: "`") {
                    let afterTick = line.index(after: closingTick)
                    toStart = line[afterTick...].range(of: " to ")?.upperBound
                } else {
                    toStart = line.range(of: " to ")?.upperBound
                }
                if let toStart {
                    var candidate = line[toStart...]
                    if let cut = candidate.range(of: ". ") {
                        candidate = candidate[..<cut.lowerBound]
                    }
                    var cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                    if cleaned.hasSuffix(".") { cleaned.removeLast() }
                    cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "` \t"))
                    if !cleaned.isEmpty { selected = cleaned }
                }
                search = lineEnd
            }
        }
        return selected
    }

    private static func toolName(_ call: [String: Any]) -> String? {
        if let name = call["name"] as? String { return name }
        return (call["function"] as? [String: Any])?["name"] as? String
    }

    private static func extractCommandDirectory(from toolCalls: [[String: Any]]) -> String? {
        for call in toolCalls where toolName(call) == "run_command" {
            let args: [String: Any]?
            if let dict = call["args"] as? [String: Any] {
                args = dict
            } else if let dict = call["arguments"] as? [String: Any] {
                args = dict
            } else if let raw = call["arguments"] as? String,
                      let data = raw.data(using: .utf8),
                      let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                args = dict
            } else {
                args = nil
            }
            if let cwd = (args?["Cwd"] as? String ?? args?["cwd"] as? String).map(unquoted), !cwd.isEmpty {
                return cwd
            }
        }
        return nil
    }

    /// Antigravity writes each argument as JSON text, so a path can arrive inside quotes.
    private static func unquoted(_ value: String) -> String {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("\""), let data = text.data(using: .utf8),
              let decoded = (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) as? String
        else { return text }
        return decoded.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
