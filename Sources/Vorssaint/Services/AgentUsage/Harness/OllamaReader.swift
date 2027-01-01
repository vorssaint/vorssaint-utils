// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Ollama token usage from `~/.ollama/usage.jsonl`.
/// Supports both native Ollama response fields (`prompt_eval_count`,
/// `prompt_eval_cached_count`, `eval_count`) and OpenAI-compatible `usage` objects.
struct OllamaReader: AgentHarnessReader {
    var provider: AgentProvider { .ollama }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let obj = AgentLogParser.object(line) else { return [] }
        // Ignore intermediate streaming chunks if raw Ollama stream lines are logged.
        if let done = obj["done"] as? Bool, !done { return [] }

        var promptTokens = AgentLogParser.int(obj["prompt_eval_count"])
        if promptTokens == 0 { promptTokens = AgentLogParser.int(obj["prompt_tokens"]) }
        if promptTokens == 0 { promptTokens = AgentLogParser.int(obj["input_tokens"]) }

        var cachedTokens = AgentLogParser.int(obj["prompt_eval_cached_count"])
        if cachedTokens == 0 { cachedTokens = AgentLogParser.int(obj["cached_tokens"]) }

        var completionTokens = AgentLogParser.int(obj["eval_count"])
        if completionTokens == 0 { completionTokens = AgentLogParser.int(obj["completion_tokens"]) }
        if completionTokens == 0 { completionTokens = AgentLogParser.int(obj["output_tokens"]) }

        var reasoningTokens = AgentLogParser.int(obj["reasoning_tokens"])

        if let usage = obj["usage"] as? [String: Any] {
            if promptTokens == 0 {
                promptTokens = AgentLogParser.int(usage["prompt_tokens"])
                if promptTokens == 0 { promptTokens = AgentLogParser.int(usage["input_tokens"]) }
            }
            if completionTokens == 0 {
                completionTokens = AgentLogParser.int(usage["completion_tokens"])
                if completionTokens == 0 { completionTokens = AgentLogParser.int(usage["output_tokens"]) }
            }
            if let promptDetails = (usage["prompt_tokens_details"] ?? usage["input_tokens_details"]) as? [String: Any] {
                cachedTokens = max(cachedTokens, AgentLogParser.int(promptDetails["cached_tokens"]))
            }
            if let completionDetails = (usage["completion_tokens_details"] ?? usage["output_tokens_details"]) as? [String: Any] {
                reasoningTokens = max(reasoningTokens, AgentLogParser.int(completionDetails["reasoning_tokens"]))
            }
        }

        let cached = min(promptTokens, cachedTokens)
        let tokens = AgentTokens(input: max(0, promptTokens - cached), cacheWrite: 0, cacheRead: cached,
                                 output: completionTokens, reasoning: min(completionTokens, reasoningTokens))
        guard tokens.total > 0 else { return [] }

        let date = AgentLogParser.timestamp(obj["created_at"])
            ?? AgentLogParser.timestamp(obj["timestamp"])
            ?? AgentLogParser.seconds(obj["created"])
            ?? now
        let model = AgentLogParser.native(obj["model"] as? String ?? "")
        let rawProject = obj["project"] as? String ?? ""
        let project = rawProject.isEmpty ? "Ollama" : AgentLogParser.native(rawProject)
        let session = AgentLogParser.native(obj["session"] as? String ?? "")
        let id = obj["id"] as? String ?? ""
        let rawMs = date.timeIntervalSince1970 * 1000
        let epochMs = rawMs.isFinite ? Int64(min(max(rawMs, -9e15), 9e15)) : 0
        let key = id.isEmpty
            ? "ollama:\(epochMs):\(model):\(tokens.total)"
            : "ollama:\(id)"

        let record = AgentUsageRecord(provider: .ollama, date: date, model: model, project: project,
                                      session: session, requests: 1, tokens: tokens,
                                      cost: 0.0, savings: 0.0, reportedCost: true)
        var entries: [AgentLogEntry] = [.usage(key: key, record: record, billable: AgentBillable(tokens: tokens))]
        // Native Ollama responses report `eval_duration` in nanoseconds.
        if completionTokens > 0, let durationNs = (obj["eval_duration"] as? NSNumber)?.doubleValue,
           durationNs.isFinite, durationNs >= 500_000_000 {
            let tps = Double(completionTokens) / (durationNs / 1_000_000_000)
            if tps.isFinite, tps > 0, tps < 100_000 {
                entries.append(.throughput(provider: .ollama, tokensPerSecond: tps))
            }
        }
        return entries
    }
}
