// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Claude Code session logs. A prompt opens a turn, a reply keeps it
/// going and records its usage, and an interruption, a local command's
/// output or a turn-ending tool result closes the turn again.
struct ClaudeReader: AgentHarnessReader {
    var provider: AgentProvider { .claude }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        if AgentLogParser.contains(line, #""type":"assistant""#) { return claudeAssistant(line, state: &state, now: now) }
        guard AgentLogParser.contains(line, #""type":"user""#) else { return [] }
        // A local command prints its output without asking the model anything.
        // An output that arrives while a turn is open closes it again. Only
        // the person's own text counts: a tool result can quote the same words.
        if AgentLogParser.contains(line, "[Request interrupted by user") || AgentLogParser.contains(line, "<local-command-std"),
           let json = AgentLogParser.object(line), json["type"] as? String == "user", endsTurn(json) {
            guard json["isSidechain"] as? Bool != true else { return [] }
            let open = state.turnOpen
            state.turnOpen = false
            state.runningCommands.removeAll()
            let hadAttention = !state.pendingAttention.isEmpty
            state.pendingAttention.removeAll()
            var entries: [AgentLogEntry] = hadAttention ? [.attentionResolved(id: "")] : []
            if open { entries.append(.turnEnded(nil, completed: false, duration: nil)) }
            return entries
        }
        // A tool that ends the turn, like the structured output a scripted
        // session returns, gets no reply after its result: the session is done.
        if AgentLogParser.contains(line, #""toolEndsTurn":true"#), let json = AgentLogParser.object(line), json["type"] as? String == "user",
           json["toolEndsTurn"] as? Bool == true, json["isSidechain"] as? Bool != true {
            let open = state.turnOpen
            state.turnOpen = false
            state.runningCommands.removeAll()
            let hadAttention = !state.pendingAttention.isEmpty
            state.pendingAttention.removeAll()
            var entries: [AgentLogEntry] = hadAttention ? [.attentionResolved(id: "")] : []
            if open { entries.append(.turnEnded(AgentLogParser.timestamp(json["timestamp"]) ?? now, completed: true, duration: nil)) }
            return entries
        }
        // /clear resets the context and may have no reply. A project command
        // uses the same tags and starts work as soon as the user invokes it.
        if AgentLogParser.contains(line, "<command-name>"), let json = AgentLogParser.object(line),
           json["type"] as? String == "user", json["isMeta"] as? Bool != true, json["isSidechain"] as? Bool != true,
           let command = messageTexts(json, singleBlock: true).compactMap(localCommand).first {
            adopt(json, into: &state)
            if command == .clear {
                // A resumed transcript can still have an unfinished tool call.
                // Resetting the context discards it without a completion notice.
                let wasOpen = state.turnOpen
                state.turnOpen = false
                state.runningCommands.removeAll()
                let hadAttention = !state.pendingAttention.isEmpty
                state.pendingAttention.removeAll()
                var entries: [AgentLogEntry] = hadAttention ? [.attentionResolved(id: "")] : []
                if wasOpen { entries.append(.turnEnded(nil, completed: false, duration: nil)) }
                return entries
            }
            return []
        }
        // Tool results arrive inside a turn and can be large; while a turn is
        // open, the line only has to say that work goes on.
        if state.turnOpen {
            var resolved: [AgentLogEntry] = []
            if (!state.runningCommands.isEmpty || !state.pendingAttention.isEmpty),
               let json = AgentLogParser.object(line), json["type"] as? String == "user",
               json["isMeta"] as? Bool != true, json["isSidechain"] as? Bool != true {
                let content = (json["message"] as? [String: Any])?["content"]
                let results = (content as? [[String: Any]] ?? []).filter { $0["type"] as? String == "tool_result" }
                if !results.isEmpty {
                    // A result can quote other commands or contain a log.
                    // Only its own call identifier completes that command.
                    for result in results {
                        if let id = result["tool_use_id"] as? String {
                            state.runningCommands.remove(id)
                            if state.pendingAttention.removeValue(forKey: id) != nil {
                                resolved.append(.attentionResolved(id: id))
                            }
                        }
                    }
                } else {
                    // A prompt inside an open turn, as when a session killed
                    // in the middle of a command resumes, leaves it behind.
                    state.runningCommands = []
                    if !state.pendingAttention.isEmpty {
                        state.pendingAttention.removeAll()
                        resolved.append(.attentionResolved(id: ""))
                    }
                }
            }
            return resolved + [.turnActive(nil)]
        }
        // A subagent's prompts and tool output never open a turn, and its
        // tool output can be large: no need to decode it to know that.
        if AgentLogParser.contains(line, #""isSidechain":true"#) { return [] }
        guard let json = AgentLogParser.object(line), json["type"] as? String == "user",
              json["isMeta"] as? Bool != true, json["isSidechain"] as? Bool != true else { return [] }
        adopt(json, into: &state)
        state.turnOpen = true
        state.runningCommands = []
        let hadAttention = !state.pendingAttention.isEmpty
        state.pendingAttention.removeAll()
        var entries: [AgentLogEntry] = hadAttention ? [.attentionResolved(id: "")] : []
        entries.append(.turnBegan(AgentLogParser.timestamp(json["timestamp"]) ?? now))
        return entries
    }

    private func claudeAssistant(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let json = AgentLogParser.object(line), json["type"] as? String == "assistant",
              let message = json["message"] as? [String: Any] else { return [] }
        adopt(json, into: &state)
        let date = AgentLogParser.timestamp(json["timestamp"]) ?? now
        var entries: [AgentLogEntry] = []
        let model = AgentLogParser.native(message["model"] as? String ?? "")
        let id = message["id"] as? String ?? ""
        let request = json["requestId"] as? String ?? ""
        if let usage = message["usage"] as? [String: Any], !model.isEmpty, !model.hasPrefix("<") {
            state.model = model
            var billable = AgentBillable()
            billable.tokens = AgentTokens(
                input: AgentLogParser.int(usage["input_tokens"]),
                cacheWrite: AgentLogParser.int(usage["cache_creation_input_tokens"]),
                cacheRead: AgentLogParser.int(usage["cache_read_input_tokens"]),
                output: AgentLogParser.int(usage["output_tokens"]),
                reasoning: AgentLogParser.int((usage["output_tokens_details"] as? [String: Any])?["thinking_tokens"]))
            billable.longCacheWrite = AgentLogParser.int((usage["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"])
            billable.serviceTier = usage["speed"] as? String == "fast" ? .fast : .standard
            billable.domestic = usage["inference_geo"] as? String == "us"
            billable.webSearches = AgentLogParser.int((usage["server_tool_use"] as? [String: Any])?["web_search_requests"])
            let key = id.isEmpty && request.isEmpty
                ? "claude:\(state.session):\(date.timeIntervalSince1970)" : "claude:\(id):\(request)"
            let priced = AgentPricing.cost(billable, model: model)
            entries.append(.usage(key: key, record: AgentUsageRecord(
                provider: .claude, date: date, model: model, project: state.project, session: state.session,
                tokens: billable.tokens, cost: priced.cost, savings: priced.savings), billable: billable))
        }
        // A subagent's own ending is not the end of the turn it serves.
        guard json["isSidechain"] as? Bool != true else { return entries }
        // A client can write bare local output with the assistant role. A
        // model reply can quote the same output and still start or end work.
        let stop = message["stop_reason"] as? String
        if stop == nil, request.isEmpty, model == "<synthetic>" || (model.isEmpty && id.isEmpty),
           messageTexts(json, singleBlock: true).contains(where: isLocalOutput) { return entries }
        switch stop {
        case "end_turn", "stop_sequence", "max_tokens", "refusal":
            // An error written in place of a reply, like a spent limit, stops
            // the turn without finishing it.
            let failed = json["isApiErrorMessage"] as? Bool == true || model.hasPrefix("<")
            if !state.pendingAttention.isEmpty {
                state.pendingAttention.removeAll()
                entries.append(.attentionResolved(id: ""))
            }
            if state.turnOpen { entries.append(.turnEnded(date, completed: !failed, duration: nil)) }
            state.turnOpen = false
        default:
            for block in message["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "tool_use" {
                let name = block["name"] as? String ?? ""
                guard let id = block["id"] as? String, !id.isEmpty else { continue }
                if name == "Bash" {
                    state.runningCommands.insert(id)
                } else if name == "AskUserQuestion" {
                    state.pendingAttention[id] = .question
                    entries.append(.attentionNeeded(id: id, kind: .question, date: date))
                } else if name == "ExitPlanMode" {
                    state.pendingAttention[id] = .approval
                    entries.append(.attentionNeeded(id: id, kind: .approval, date: date))
                }
            }
            // Ahead of the usage, so a reply that opens the turn again, as
            // after an offline end, counts toward it.
            entries.insert(state.turnOpen ? .turnActive(date) : .turnBegan(date), at: 0)
            state.turnOpen = true
        }
        return entries
    }

    /// The interruption or local command output the person's message holds,
    /// never text inside a tool result.
    private func endsTurn(_ json: [String: Any]) -> Bool {
        messageTexts(json).contains { $0.hasPrefix("[Request interrupted by user") }
            || messageTexts(json, singleBlock: true).contains(where: isLocalOutput)
    }

    private enum LocalCommand { case clear, model }

    private func localCommand(_ text: String) -> LocalCommand? {
        guard text.hasPrefix("<command-") else { return nil }
        // Arguments can contain other command names, including on a new line.
        var header = text[...]
        if let args = text.range(of: "<command-args>") {
            guard text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("</command-args>") else { return nil }
            header = text[..<args.lowerBound]
        }
        let fields = header.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let names = fields.filter { !$0.isEmpty && !($0.hasPrefix("<command-message>") && $0.hasSuffix("</command-message>")) }
        guard names.count == 1, let name = names.first else { return nil }
        switch name {
        case "<command-name>/clear</command-name>", "<command-name>/reset</command-name>",
             "<command-name>/new</command-name>": return .clear
        case "<command-name>/model</command-name>": return .model
        default: return nil
        }
    }

    private func isLocalOutput(_ text: String) -> Bool {
        let output = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (output.hasPrefix("<local-command-stdout>") && output.hasSuffix("</local-command-stdout>"))
            || (output.hasPrefix("<local-command-stderr>") && output.hasSuffix("</local-command-stderr>"))
    }

    /// Direct text only. A command occupies the whole message, while an
    /// interruption may be one of several blocks.
    private func messageTexts(_ json: [String: Any], singleBlock: Bool = false) -> [String] {
        let content = (json["message"] as? [String: Any])?["content"]
        if let text = content as? String { return [text] }
        guard let blocks = content as? [[String: Any]], !singleBlock || blocks.count == 1 else { return [] }
        return blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
    }

    private func adopt(_ json: [String: Any], into state: inout AgentLogState) {
        if let session = json["sessionId"] as? String, !session.isEmpty { state.session = AgentLogParser.native(session) }
        if let cwd = json["cwd"] as? String, !cwd.isEmpty { state.project = AgentLogParser.projectName(cwd) }
    }
}
