// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads Mistral Vibe's session totals from `~/.vibe/logs/session`.
///
/// Vibe 3 keeps each session in `unified/<id>/`. Its `CURRENT` names the
/// generation folder whose `projection-state.json` holds the session's
/// running token totals, and `meta.json` beside it the times and working
/// folder; Vibe replaces each file whole. Older sessions keep one `meta.json`
/// in a `session_*` folder, with the totals under `stats`. Only the session's
/// identifier, times, working folder, turn status, model and token totals are decoded; the
/// transcript, journal and chunks are never opened.
struct VibeReader: AgentHarnessReader {
    static let metadata = "meta.json"
    static let summary = "listing-summary.json"
    static let current = "CURRENT"

    var provider: AgentProvider { .vibe }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let meta = AgentLogParser.object(line),
              let session = meta["session_id"] as? String, !session.isEmpty,
              // A session with no readable time is skipped rather than
              // counted on the day it happens to be read.
              let date = Self.date(meta["end_time"]) ?? AgentLogParser.seconds(meta["updatedAt"])
                ?? Self.date(meta["start_time"]) else { return [] }
        // In both layouts Vibe's input count includes what came from the cache.
        let tokens: AgentTokens
        if let stats = meta["stats"] as? [String: Any] {
            tokens = AgentLogParser.codexTokens(["input_tokens": stats["session_prompt_tokens"] as Any,
                                                 "cached_input_tokens": stats["session_cached_tokens"] as Any,
                                                 "output_tokens": stats["session_completion_tokens"] as Any])
        } else if let usage = meta["tokenUsage"] as? [String: Any] {
            tokens = AgentLogParser.codexTokens(["input_tokens": usage["inputTokens"] as Any,
                                                 "cached_input_tokens": usage["cachedInputTokens"] as Any,
                                                 "output_tokens": usage["outputTokens"] as Any])
        } else {
            tokens = AgentTokens()
        }
        state.session = AgentLogParser.native(session)
        let environment = meta["environment"] as? [String: Any]
        if let folder = (environment?["working_directory"] ?? meta["cwd"] ?? meta["origin_directory"]) as? String,
           !folder.isEmpty {
            let name = AgentLogParser.projectName(folder)
            state.project = UUID(uuidString: name) == nil ? name : ""
        }
        let model = Self.model(meta)
        let activity = Self.activity(meta, project: state.project, model: model, now: now)
        guard tokens.total > 0 else { return activity }
        // The totals cover the whole session and grow with each save; one key
        // per session keeps the largest reading. The selected model labels the session,
        // not individual responses after a model switch.
        return activity + [.usage(key: "vibe:\(state.session)", record: AgentUsageRecord(
            provider: .vibe, date: date, model: model, project: state.project, session: state.session,
            requests: 0, tokens: tokens, cost: nil, savings: 0), billable: AgentBillable(tokens: tokens, isAggregate: true))]
    }

    private static func model(_ meta: [String: Any]) -> String {
        let config = meta["config"] as? [String: Any]
        for case let name as String in [meta["active_model"], config?["active_model"], config?["model_name"]] {
            let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty && value.count <= 128 { return AgentLogParser.native(value) }
        }
        return ""
    }

    // CURRENT is replaced atomically. Each snapshot must stand alone, even
    // before the first billable reply or after a missed intermediate save.
    private static func activity(_ meta: [String: Any], project: String, model: String, now: Date) -> [AgentLogEntry] {
        guard let status = meta["sessionStatus"] as? String,
              let updated = AgentLogParser.seconds(meta["updatedAt"]) else { return [] }
        let date = min(updated, now)
        switch status {
        case "running", "blocked":
            var entries: [AgentLogEntry] = []
            if let start = AgentLogParser.seconds(meta["turnStart"]), start <= date {
                entries.append(.turnBegan(start))
            }
            return entries + [.turnActive(date), .turnBlocked(status == "blocked"),
                              .turnContext(model: model, project: project)]
        case "idle", "failed", "archived":
            let completed = status == "idle" && meta["turnStatus"] as? String == "completed"
            return [.turnEnded(AgentLogParser.seconds(meta["turnEnd"]) ?? date, completed: completed, duration: nil)]
        default:
            return []
        }
    }

    // The desktop app publishes the listing before it checkpoints the turn.
    // Keep only the public status, model and timestamps, never the preview or reason.
    static func liveSummary(_ data: Data, files: CursorTranscriptAccess) -> Data? {
        guard let entry = AgentLogParser.object(data)?["entry"] as? [String: Any],
              let session = entry["session"] as? [String: Any],
              let id = session["id"] as? String, !id.isEmpty,
              session["parentSessionId"] as? String == nil,
              let status = session["status"] as? [String: Any],
              let type = status["type"] as? String,
              let updated = session["updatedAt"] as? NSNumber else { return nil }
        var result: [String: Any] = ["session_id": id, "sessionStatus": type, "updatedAt": updated]
        result["active_model"] = (entry["metadata"] as? [String: Any])?["active_model"]
        if let meta = files.contents(of: metadata, limit: AgentLogReader.maximumLine).flatMap(AgentLogParser.object) {
            if result["active_model"] == nil { result["active_model"] = model(meta) }
            result["origin_directory"] = meta["origin_directory"]
        }
        return try? JSONSerialization.data(withJSONObject: result)
    }

    /// One object for `parse` from a unified session's `CURRENT`: the
    /// session's identifier, times and folder from its `meta.json`, which a
    /// new session may not have written yet, with `tokenUsage` and
    /// `updatedAt` from the generation `CURRENT` names. Nil while that
    /// generation cannot be read, as when a newer one has just replaced it.
    static func unifiedSession(current: Data, folder: URL) -> Data? {
        // Both files are bounded regular files reached without following a
        // link, so neither can lead out of the session folder.
        let files = CursorTranscriptAccess(root: folder)
        guard let pointer = AgentLogParser.object(current),
              let generation = pointer["generation"] as? String,
              // Vibe names generations with sixteen digits; anything else
              // could lead out of the session folder.
              generation.count == 16, generation.allSatisfy({ $0.isASCII && $0.isNumber }),
              let projection = files.contents(of: "generations/\(generation)/projection-state.json",
                                              limit: AgentLogReader.maximumLine),
              let snapshot = AgentLogParser.object(projection)?["snapshot"] as? [String: Any],
              let session = snapshot["session"] as? [String: Any] else { return nil }
        let meta = files.contents(of: metadata, limit: AgentLogReader.maximumLine).flatMap(AgentLogParser.object) ?? [:]
        var object: [String: Any] = ["session_id": meta["session_id"] ?? pointer["session_id"] ?? ""]
        for key in ["start_time", "end_time", "origin_directory"] { object[key] = meta[key] }
        if let folder = (meta["environment"] as? [String: Any])?["working_directory"] {
            object["environment"] = ["working_directory": folder]
        }
        object["active_model"] = model(meta)
        object["tokenUsage"] = session["tokenUsage"]
        object["updatedAt"] = session["updatedAt"]
        // Do not surface subagents as separate tasks or copy callback details.
        if session["parentSessionId"] as? String == nil,
           let status = session["status"] as? [String: Any],
           let turn = snapshot["latestTurn"] as? [String: Any],
           let id = turn["id"] as? String, !id.isEmpty,
           (status["activeTurnId"] as? String ?? id) == id {
            object["sessionStatus"] = status["type"]
            object["turnStatus"] = turn["status"]
            object["turnStart"] = turn["startedAt"]
            object["turnEnd"] = turn["completedAt"]
        }
        // While a newer turn is running the last checkpoint can still be idle.
        if let data = files.contents(of: summary, limit: AgentLogReader.maximumLine),
           let live = liveSummary(data, files: files).flatMap(AgentLogParser.object),
           let latest = AgentLogParser.seconds(live["updatedAt"]),
           latest >= (AgentLogParser.seconds(session["updatedAt"]) ?? .distantPast),
           let type = live["sessionStatus"] as? String,
           type == "running" || type == "blocked" {
            object["sessionStatus"] = nil
        }
        return try? JSONSerialization.data(withJSONObject: object)
    }

    /// ISO 8601 times; one written without a zone is local time.
    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        if let date = AgentLogParser.timestamp(text) { return date }
        guard let utc = AgentLogParser.timestamp(text + "Z") else { return nil }
        return utc.addingTimeInterval(-TimeInterval(TimeZone.current.secondsFromGMT(for: utc)))
    }
}
