// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One harness's log line parser, chosen by `AgentProvider.reader`. What it
/// carries from line to line lives in the shared `AgentLogState`.
protocol AgentHarnessReader {
    /// The provider this reader parses for.
    var provider: AgentProvider { get }
    /// What one log line says, reduced to the facts the island keeps.
    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry]
    /// True when a log's first reading goes through `readCopilotHistory`,
    /// which passes on only Copilot's event lines; only Copilot sets it.
    var readsFullHistoryFirst: Bool { get }
}

extension AgentHarnessReader {
    var readsFullHistoryFirst: Bool { false }
}

extension AgentProvider {
    /// The reader that parses this provider's logs.
    var reader: any AgentHarnessReader {
        switch self {
        case .claude: ClaudeReader()
        case .codex: CodexReader()
        case .opencode: OpenCodeReader()
        case .copilot: CopilotReader()
        case .cursor: CursorReader()
        case .workbuddy: WorkBuddyReader()
        }
    }
}

struct WorkBuddyReader: AgentHarnessReader {
    var provider: AgentProvider { .workbuddy }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let row = AgentLogObject(line), let type = row.string("type", maxBytes: 32),
              let timestamp = row.unsignedInteger("timestamp"), timestamp >= 100_000_000_000 else { return [] }
        let date = Date(timeIntervalSince1970: Double(timestamp) / 1000)
        if type == "acp-terminal-state" {
            guard let request = state.workbuddyRequest,
                  request == (row.string("rootRequestId", maxBytes: 256) ?? row.string("requestId", maxBytes: 256)),
                  let reason = row.string("stopReason", maxBytes: 64), !reason.isEmpty else { return [] }
            state.workbuddyRequest = nil
            state.turnOpen = false
            return [.turnEnded(date, completed: reason == "end_turn", duration: nil)]
        }
        guard ["message", "reasoning", "function_call", "function_call_result"].contains(type),
              let metadata = row.object("providerData"),
              let request = metadata.string("conversationRequestId", maxBytes: 256), !request.isEmpty else { return [] }
        let role = row.string("role", maxBytes: 32)
        if type == "message", role == "user" {
            guard metadata.value("startsNewUserRequest") as? Bool == true,
                  state.workbuddyRequest != request else { return [] }
            let supersedesRequest = state.workbuddyRequest != nil
            state.workbuddyRequest = request
            state.turnOpen = true
            state.model = ""
            state.project = row.string("cwd", maxBytes: 4096).map(AgentLogParser.projectName) ?? ""
            let entries: [AgentLogEntry] = [.turnBegan(date), .turnContext(model: "", project: state.project)]
            return supersedesRequest ? [.turnEnded(date, completed: false, duration: nil)] + entries : entries
        }
        guard type != "message" || role == "assistant" else { return [] }
        let model = AgentLogParser.native(metadata.string("requestModelId", maxBytes: 256)
            ?? metadata.string("model", maxBytes: 256) ?? "")
        let project = row.string("cwd", maxBytes: 4096).map(AgentLogParser.projectName) ?? ""
        var entries: [AgentLogEntry] = []
        let tracksTurn = state.workbuddyRequest == request
        if tracksTurn {
            if !model.isEmpty { state.model = model }
            if !project.isEmpty { state.project = project }
            entries += [.turnActive(date), .turnContext(model: state.model, project: state.project)]
        }
        guard type == "function_call" || type == "message",
              let session = row.string("sessionId", maxBytes: 256), !session.isEmpty,
              let step = metadata.unsignedInteger("stepSeq"),
              let usage = row.object("message")?.object("usage"),
              let input = usage.unsignedInteger("input_tokens"), input <= 1_000_000_000_000,
              let output = usage.unsignedInteger("output_tokens"), output <= 1_000_000_000_000,
              input + output > 0 else { return entries }
        let cache = usage.unsignedInteger("cache_read_input_tokens") ?? 0
        let total = usage.unsignedInteger("total_tokens")
        let tokens: AgentTokens
        if cache > 0, cache <= 1_000_000_000_000, total == input + output + cache {
            tokens = AgentTokens(input: input, cacheRead: cache, output: output)
        } else if total == input + output, cache <= input {
            tokens = AgentTokens(input: input - cache, cacheRead: cache, output: output)
        } else {
            tokens = AgentTokens(input: input, output: output)
        }
        let billable = AgentBillable(tokens: tokens)
        let price = AgentPricing.cost(billable, model: model)
        let key = "workbuddy:\(session):\(request):\(step)"
        let record = AgentUsageRecord(provider: .workbuddy, date: date, model: model, project: project, session: session,
                                      tokens: tokens, cost: price.cost, savings: price.savings)
        entries.append(tracksTurn ? .usage(key: key, record: record, billable: billable)
                                  : .historicalUsage(key: key, record: record, billable: billable))
        return entries
    }
}
