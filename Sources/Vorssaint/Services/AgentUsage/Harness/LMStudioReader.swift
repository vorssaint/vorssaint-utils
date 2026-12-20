// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Reads LM Studio usage from two local sources:
/// 1. Append-only server logs (`~/.lmstudio/server-logs/YYYY-MM/YYYY-MM-DD.N.log`),
///    parsed incrementally line-by-line with zero retention of prompt or reply content.
/// 2. Desktop UI conversations (`~/.lmstudio/conversations/*.conversation.json`),
///    emitted as compact synthetic records when the file changes.
struct LMStudioReader: AgentHarnessReader {
    var provider: AgentProvider { .lmstudio }

    private static let dateFormatterLock = NSLock()
    private static let serverDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        // 1) Synthetic single-line JSON emitted by `readConversation`.
        if line.first == 0x7B, let obj = AgentLogObject(line), obj.string("type") == "lmstudio_chat" {
            return parseConversationEntry(obj, now: now)
        }

        // Fast path: skip large content/reasoning_content lines inside a prediction block
        // without allocating a UTF-8 String (top-level id/model/usage lines are always short).
        if state.lmStudioInPrediction, !state.lmStudioInUsage, line.count > 512, line.first != 0x5B, line.first != 0x7D {
            return []
        }

        // 2) Incremental line-by-line state machine for LM Studio server logs.
        guard let raw = String(data: line, encoding: .utf8) else { return [] }

        if state.lmStudioInPrediction {
            // A new timestamped log header means the previous prediction block was truncated;
            // reset parser state and process this line normally.
            if raw.hasPrefix("[") {
                state.lmStudioInPrediction = false
                state.lmStudioInUsage = false
                state.lmStudioInCompletionDetails = false
                state.lmStudioInPromptDetails = false
            } else {
                return parsePredictionLine(raw, state: &state, now: now)
            }
        }

        // Fast-path filter before parsing timestamps or substrings.
        if raw.contains("] Generated prediction: {") {
            state.lmStudioInPrediction = true
            state.lmStudioInUsage = false
            state.lmStudioInCompletionDetails = false
            state.lmStudioInPromptDetails = false
            state.lmStudioPredictionDate = parseLogDate(raw) ?? now
            state.lmStudioPredictionModel = extractHeaderModel(raw, before: "] Generated prediction: {")
            state.lmStudioPredictionID = ""
            state.lmStudioPromptTokens = 0
            state.lmStudioCompletionTokens = 0
            state.lmStudioReasoningTokens = 0
            return []
        }

        if raw.contains("Prompt cache restore:"), let cached = extractKeyValueInt(raw, key: "cached_tokens=") {
            state.lmStudioCachedTokens = cached
            return []
        }

        // Default INFO-level turn lifecycle (when DEBUG request logging is off).
        if raw.contains("] Running chat completion") || raw.contains("] Running completion") {
            let date = parseLogDate(raw) ?? now
            let marker = raw.contains("] Running chat completion") ? "] Running chat completion" : "] Running completion"
            let model = extractHeaderModel(raw, before: marker)
            let entry: AgentLogEntry = state.turnOpen ? .turnActive(date) : .turnBegan(date)
            state.turnOpen = true
            if !model.isEmpty {
                state.model = model
                return [entry, .turnContext(model: model, project: "LM Studio")]
            }
            return [entry]
        }

        if state.turnOpen, (raw.contains("] Prompt processing progress:") || raw.contains("] Done reasoning.")) {
            return [.turnActive(parseLogDate(raw) ?? now)]
        }

        if state.turnOpen, raw.contains("] Server stopped.") {
            state.turnOpen = false
            return [.turnEnded(parseLogDate(raw) ?? now, completed: false, duration: nil)]
        }

        if raw.contains("Received request: POST to "), isInferenceEndpoint(raw) {
            let date = parseLogDate(raw) ?? now
            let entry: AgentLogEntry = state.turnOpen ? .turnActive(date) : .turnBegan(date)
            state.turnOpen = true
            return [entry]
        }

        return []
    }

    private func parsePredictionLine(_ raw: String, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        // Top-level closing brace ends the prediction JSON block.
        if raw.hasPrefix("}") {
            state.lmStudioInPrediction = false
            state.lmStudioInUsage = false
            state.lmStudioInCompletionDetails = false
            state.lmStudioInPromptDetails = false
            return []
        }

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if state.lmStudioInUsage {
            if (trimmed.hasPrefix("\"completion_tokens_details\"") || trimmed.hasPrefix("\"output_tokens_details\"")) && trimmed.contains("{") {
                if trimmed.contains("}") {
                    if let value = extractInlineJSONInt(trimmed, key: "\"reasoning_tokens\"") {
                        state.lmStudioReasoningTokens = value
                    }
                } else {
                    state.lmStudioInCompletionDetails = true
                }
                return []
            }
            if (trimmed.hasPrefix("\"prompt_tokens_details\"") || trimmed.hasPrefix("\"input_tokens_details\"")) && trimmed.contains("{") {
                if trimmed.contains("}") {
                    if let value = extractInlineJSONInt(trimmed, key: "\"cached_tokens\"") {
                        state.lmStudioCachedTokens = max(state.lmStudioCachedTokens, value)
                    }
                } else {
                    state.lmStudioInPromptDetails = true
                }
                return []
            }
            if trimmed == "}" || trimmed == "}," {
                if state.lmStudioInCompletionDetails {
                    state.lmStudioInCompletionDetails = false
                    return []
                }
                if state.lmStudioInPromptDetails {
                    state.lmStudioInPromptDetails = false
                    return []
                }
                state.lmStudioInUsage = false
                return finishUsage(state: &state, now: now)
            }
            if let value = extractJSONInt(trimmed, key: "\"prompt_tokens\"") ?? extractJSONInt(trimmed, key: "\"input_tokens\"") {
                state.lmStudioPromptTokens = value
            } else if let value = extractJSONInt(trimmed, key: "\"completion_tokens\"") ?? extractJSONInt(trimmed, key: "\"output_tokens\"") {
                state.lmStudioCompletionTokens = value
            } else if let value = extractJSONInt(trimmed, key: "\"reasoning_tokens\"") {
                state.lmStudioReasoningTokens = value
            } else if let value = extractJSONInt(trimmed, key: "\"cached_tokens\"") {
                state.lmStudioCachedTokens = max(state.lmStudioCachedTokens, value)
            }
            return []
        }

        // Outside `usage`: only read top-level `"id"`, `"model"`, and the opening of `"usage"`.
        // Requiring 2-space indent (and first `"id"`) prevents nested `tool_calls[].id` from
        // clobbering the prediction's top-level identifier. `"content"` and `"reasoning_content"`
        // are intentionally ignored.
        if raw.hasPrefix("  \"usage\"") && trimmed.contains("{") {
            state.lmStudioInUsage = true
        } else if state.lmStudioPredictionID.isEmpty, raw.hasPrefix("  \"id\""), let id = extractJSONString(trimmed) {
            state.lmStudioPredictionID = AgentLogParser.native(id)
        } else if raw.hasPrefix("  \"model\""), let model = extractJSONString(trimmed), !model.isEmpty {
            state.lmStudioPredictionModel = AgentLogParser.native(model)
        }
        return []
    }

    private func finishUsage(state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        let prompt = max(0, state.lmStudioPromptTokens)
        let completion = max(0, state.lmStudioCompletionTokens)
        let cached = min(prompt, max(0, state.lmStudioCachedTokens))
        let reasoning = min(completion, max(0, state.lmStudioReasoningTokens))
        state.lmStudioCachedTokens = 0

        let date = state.lmStudioPredictionDate ?? now
        let model = AgentLogParser.native(state.lmStudioPredictionModel)
        let id = state.lmStudioPredictionID

        var entries: [AgentLogEntry] = []
        let tokens = AgentTokens(input: max(0, prompt - cached), cacheWrite: 0, cacheRead: cached,
                                 output: completion, reasoning: reasoning)
        if tokens.total > 0 {
            let rawSec = date.timeIntervalSince1970
            let epoch = rawSec.isFinite ? Int64(min(max(rawSec, -9e15), 9e15)) : 0
            let key = id.isEmpty
                ? "lmstudio:\(epoch):\(model):\(tokens.total)"
                : "lmstudio:\(id)"
            let record = AgentUsageRecord(provider: .lmstudio, date: date, model: model, project: "LM Studio",
                                          session: state.session, requests: 1, tokens: tokens,
                                          cost: 0.0, savings: 0.0, reportedCost: true)
            entries.append(.usage(key: key, record: record, billable: AgentBillable(tokens: tokens)))
        }
        if state.turnOpen {
            state.turnOpen = false
            entries.append(.turnEnded(date, completed: true, duration: nil))
        }
        return entries
    }

    private func parseConversationEntry(_ obj: AgentLogObject, now: Date) -> [AgentLogEntry] {
        let prompt = AgentLogParser.int(obj.value("prompt_tokens"))
        let completion = AgentLogParser.int(obj.value("completion_tokens"))
        let reasoning = min(completion, AgentLogParser.int(obj.value("reasoning_tokens")))
        let tokens = AgentTokens(input: prompt, cacheWrite: 0, cacheRead: 0, output: completion, reasoning: reasoning)
        guard tokens.total > 0 else { return [] }
        let date = AgentLogParser.timestamp(obj.value("date")) ?? now
        let model = AgentLogParser.native(obj.string("model") ?? "")
        let rawSec = date.timeIntervalSince1970
        let epoch = rawSec.isFinite ? Int64(min(max(rawSec, -9e15), 9e15)) : 0
        let id = obj.string("id") ?? "\(epoch):\(model):\(tokens.total)"
        let record = AgentUsageRecord(provider: .lmstudio, date: date, model: model, project: "LM Studio",
                                      session: "", requests: 1, tokens: tokens,
                                      cost: 0.0, savings: 0.0, reportedCost: true)
        return [.usage(key: "lmstudio-chat:\(id)", record: record, billable: AgentBillable(tokens: tokens))]
    }

    // MARK: Desktop Conversations

    /// Reads an LM Studio `.conversation.json` file when its size, inode or mtime changes,
    /// emitting one compact JSON line per assistant generation step that carries token stats.
    static func readConversation(_ cursor: AgentLogCursor, since horizon: Date = .distantPast,
                                 shouldContinue: () -> Bool = { true }, line: (Data) -> Void) {
        guard shouldContinue() else { return }
        var info = stat()
        guard stat(cursor.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return }
        let size = UInt64(max(0, info.st_size))
        let identity = UInt64(info.st_ino)
        let modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                            + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)

        if identity == cursor.identity && size == cursor.offset && modified <= cursor.modified {
            return
        }
        guard size > 0, size <= UInt64(AgentLogReader.maximumLine), modified >= horizon,
              let data = try? Data(contentsOf: URL(fileURLWithPath: cursor.path)),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let messages = root["messages"] as? [[String: Any]] else { return }

        // Advance cursor only after the file has been read and parsed cleanly so a
        // mid-write partial file is retried on the next poll instead of skipped.
        cursor.identity = identity
        cursor.offset = size
        cursor.modified = modified
        defer { cursor.fingerprintRead() }

        let fileName = (cursor.path as NSString).lastPathComponent
        let fallbackModel = ((root["lastUsedModel"] as? [String: Any])?["indexedModelIdentifier"] as? String) ?? ""
        let conversationDate = AgentLogParser.seconds(root["assistantLastMessagedAt"])
            ?? AgentLogParser.seconds(root["createdAt"])
            ?? modified
        guard conversationDate >= horizon else { return }

        for (msgIndex, message) in messages.enumerated() {
            guard shouldContinue() else { return }
            guard let versions = message["versions"] as? [[String: Any]] else { continue }
            for (verIndex, version) in versions.enumerated() {
                guard (version["role"] as? String) == "assistant",
                      let steps = version["steps"] as? [[String: Any]] else { continue }
                for (stepIndex, step) in steps.enumerated() {
                    guard let genInfo = step["genInfo"] as? [String: Any],
                          let stats = genInfo["stats"] as? [String: Any] else { continue }
                    let prompt = AgentLogParser.int(stats["promptTokensCount"])
                    let predicted = AgentLogParser.int(stats["predictedTokensCount"])
                    let reasoning = AgentLogParser.int(stats["reasoningTokensCount"])
                    guard prompt > 0 || predicted > 0 else { continue }
                    let model = (genInfo["indexedModelIdentifier"] as? String)
                        ?? (genInfo["identifier"] as? String)
                        ?? fallbackModel
                    let stepID = (step["stepIdentifier"] as? String) ?? "\(stepIndex)"
                    let payload: [String: Any] = [
                        "type": "lmstudio_chat",
                        "id": "\(fileName)#\(msgIndex)#\(verIndex)#\(stepID)",
                        "date": conversationDate.timeIntervalSince1970,
                        "model": model,
                        "prompt_tokens": prompt,
                        "completion_tokens": predicted,
                        "reasoning_tokens": reasoning,
                    ]
                    if let encoded = try? JSONSerialization.data(withJSONObject: payload) {
                        line(encoded)
                    }
                }
            }
        }
    }

    // MARK: Helpers

    private func isInferenceEndpoint(_ line: String) -> Bool {
        line.contains("/v1/chat/completions") || line.contains("/v1/completions")
            || line.contains("/api/v0/chat/completions") || line.contains("/api/v1/chat")
            || line.contains("/v1/responses")
    }

    private func parseLogDate(_ line: String) -> Date? {
        guard line.hasPrefix("["), line.count >= 21 else { return nil }
        let start = line.index(after: line.startIndex)
        guard let end = line.index(start, offsetBy: 19, limitedBy: line.endIndex),
              end < line.endIndex, line[end] == "]" else { return nil }
        let text = String(line[start..<end])
        return Self.dateFormatterLock.withLock { Self.serverDateFormatter.date(from: text) }
    }

    private func extractHeaderModel(_ line: String, before marker: String) -> String {
        guard let range = line.range(of: marker) else { return "" }
        let prefix = line[..<range.lowerBound]
        guard let open = prefix.lastIndex(of: "[") else { return "" }
        return AgentLogParser.native(String(prefix[prefix.index(after: open)...]))
    }

    private static let maxTokenCount = 1_000_000_000_000

    private func extractKeyValueInt(_ line: String, key: String) -> Int? {
        guard let range = line.range(of: key) else { return nil }
        var index = range.upperBound
        var value = 0
        var digits = 0
        while index < line.endIndex, let ascii = line[index].asciiValue, (0x30...0x39).contains(ascii) {
            let digit = Int(ascii - 0x30)
            if value <= (Self.maxTokenCount - digit) / 10 {
                value = value * 10 + digit
            } else {
                value = Self.maxTokenCount
            }
            digits += 1
            index = line.index(after: index)
        }
        return digits > 0 ? value : nil
    }

    private func extractJSONInt(_ trimmed: String, key: String) -> Int? {
        guard trimmed.hasPrefix(key), let colon = trimmed.firstIndex(of: ":") else { return nil }
        var rest = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        if rest.hasSuffix(",") { rest.removeLast() }
        guard let value = Int(rest), value >= 0 else { return nil }
        return min(value, Self.maxTokenCount)
    }

    private func extractInlineJSONInt(_ line: String, key: String) -> Int? {
        guard let range = line.range(of: key),
              let colon = line[range.upperBound...].firstIndex(of: ":") else { return nil }
        var index = line.index(after: colon)
        while index < line.endIndex, line[index] == " " || line[index] == "\t" {
            index = line.index(after: index)
        }
        var value = 0
        var digits = 0
        while index < line.endIndex, let ascii = line[index].asciiValue, (0x30...0x39).contains(ascii) {
            let digit = Int(ascii - 0x30)
            value = value <= (Self.maxTokenCount - digit) / 10 ? value * 10 + digit : Self.maxTokenCount
            digits += 1
            index = line.index(after: index)
        }
        return digits > 0 ? value : nil
    }

    private func extractJSONString(_ trimmed: String) -> String? {
        guard let colon = trimmed.firstIndex(of: ":") else { return nil }
        var rest = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        if rest.hasSuffix(",") { rest.removeLast() }
        guard rest.count >= 2, rest.hasPrefix("\""), rest.hasSuffix("\"") else { return nil }
        return String(rest.dropFirst().dropLast())
    }
}
