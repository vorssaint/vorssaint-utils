// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A Cursor reply that stopped to ask something; the title is a short label when the tool gave one.
struct CursorQuestion: Equatable {
    let title: String?
}

/// Cursor transcripts always supply turn activity. Some replies also identify and date their token usage.
struct CursorReader: AgentHarnessReader {
    var provider: AgentProvider { .cursor }
    var replaying = false
    var coverageWindow: (from: Date, through: Date)?

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        guard let envelope = AgentLogObject(line) else { return [] }
        if let type = envelope.string("type") {
            guard type == "turn_ended", state.turnOpen else { return [] }
            // Cursor ends its turn while a question waits. The turn is not over
            // until someone answers, so it stays open and amber.
            if state.cursorWaiting { return [.turnActive(nil)] }
            state.turnOpen = false
            state.cursorLastActivity = now
            return [.turnEnded(now, completed: envelope.string("status") == "success", duration: nil)]
        }

        let context = AgentLogEntry.turnContext(model: state.model, project: state.project)
        let role = envelope.string("role")
        let asked = role == "assistant" ? Self.question(in: line) : nil
        switch role {
        case "user":
            if state.cursorWaiting, state.turnOpen {
                // The answer to a question carries the same turn on.
                state.cursorWaiting = false
                state.cursorWaitingReason = nil
                state.cursorPromptCount += 1
                state.cursorLastActivity = replaying ? min(Self.promptTimestamp(envelope)?.date ?? now, now) : now
                return [.turnActive(now)]
            }
            state.cursorPromptCount += 1
            let timestamp = Self.promptTimestamp(envelope)
            state.cursorPromptTimestamp = timestamp?.date
            // Cursor's prompt tag has minute precision. Measure a new turn
            // from observation so a short task cannot earn a long-task alert.
            // When attaching mid-turn, the latest possible start within that
            // minute gives a lower bound on the elapsed time.
            let date = replaying ? min(timestamp?.latest ?? now, now) : now
            var entries: [AgentLogEntry] = []
            if state.turnOpen { entries.append(.turnEnded(date, completed: false, duration: nil)) }
            state.turnOpen = true
            state.cursorLastActivity = replaying ? min(timestamp?.date ?? now, now) : now
            entries.append(.turnBegan(date))
            entries.append(context)
            return entries
        case "assistant":
            state.cursorWaiting = asked != nil
            state.cursorWaitingReason = asked?.title
            let event: AgentLogEntry = state.turnOpen ? .turnActive(now) : .turnBegan(now)
            state.turnOpen = true
            state.cursorLastActivity = now
            if let usage = response(envelope, state: &state, observedAt: now) { return [event, context, usage] }
            return [event, context]
        default:
            return []
        }
    }

    /// A reply whose only tool call is AskQuestion stops for an answer.
    /// The title is kept short; options and long prompts stay out.
    static func question(in line: Data) -> CursorQuestion? {
        guard line.range(of: Data("AskQuestion".utf8)) != nil,
              let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? [[String: Any]] else { return nil }
        let tools = content.filter { $0["type"] as? String == "tool_use" }
        guard !tools.isEmpty, tools.allSatisfy({ $0["name"] as? String == "AskQuestion" }) else { return nil }
        for part in tools {
            guard let input = part["input"] as? [String: Any] else { continue }
            if let title = trimmed(input["title"]) { return CursorQuestion(title: title) }
            for question in input["questions"] as? [[String: Any]] ?? [] {
                for key in ["prompt", "question", "text"] {
                    if let text = trimmed(question[key]) { return CursorQuestion(title: text) }
                }
            }
        }
        return CursorQuestion(title: nil)
    }

    private static func trimmed(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return String(text.prefix(80))
    }

    private func response(_ envelope: AgentLogObject, state: inout AgentLogState, observedAt now: Date) -> AgentLogEntry? {
        let message = envelope.object("message")
        let usage = message?.object("usage")
        let id = Self.responseID(message, usage: usage)
        let date = Self.responseDate(envelope)
        let model = message.flatMap(Self.model) ?? ""
        let window = coverageWindow ?? (from: now.addingTimeInterval(-AgentUsageSnapshot.historyDuration), through: now)
        if let id, let date, date < window.from, let previous = state.cursorUnmeteredResponses[id], previous.minute == nil {
            state.setUnmeteredResponse(nil, id: id)
        }
        if let date, let id, let usage {
            let knownModel = model.isEmpty ? state.cursorUnmeteredResponses[id]?.model ?? "" : model
            if let entry = Self.responseUsage(usage, state: state, date: date, id: id, model: knownModel) { return entry }
        }

        let minute: Int?
        if let date {
            guard date >= window.from, date <= window.through,
                  let index = Int(exactly: (date.timeIntervalSince1970 / 60).rounded(.down)), index >= 0, index < Int.max else { return nil }
            minute = index
        } else {
            guard now >= window.from else { return nil }
            minute = nil
        }
        if let id {
            var gap = state.cursorUnmeteredResponses[id] ?? CursorUnmeteredResponse()
            gap.minute = gap.minute ?? minute
            if gap.model.isEmpty { gap.model = model }
            // The first observation already bounds this particular reply. A dated update replaces that bound.
            gap.undatedThrough = gap.minute == nil ? min(gap.undatedThrough ?? now, now) : nil
            state.setUnmeteredResponse(gap, id: id)
            if !model.isEmpty { return .usageModel(key: Self.usageKey(session: state.session, id: id), model: model) }
        } else if let minute {
            state.cursorUnmeteredMinutes.insert(minute)
            if !model.isEmpty {
                state.cursorUnmeteredModelMinutes[model] = max(state.cursorUnmeteredModelMinutes[model] ?? minute, minute)
            }
        } else {
            state.cursorUndatedResponseThrough = max(state.cursorUndatedResponseThrough ?? .distantPast, now)
        }
        return nil
    }

    static func responseID(_ message: AgentLogObject?, usage: AgentLogObject?) -> String? {
        let ids = [usage?.string("message_id", maxBytes: 256), message?.string("id", maxBytes: 256)]
        return ids.compactMap { $0 }.first { !$0.isEmpty }
    }

    static func usageKey(session: String, id: String) -> String {
        "cursor-transcript:\(session.utf8.count):\(session):\(id)"
    }

    /// The file's last write cannot date older replies.
    private static func responseDate(_ envelope: AgentLogObject) -> Date? {
        if let timestamp = envelope.string("timestamp", maxBytes: 64) { return AgentTimestamp.parseCursor(timestamp) }
        return envelope.unsignedInteger("timestamp").flatMap { AgentLogParser.seconds($0) }
    }

    private static func model(_ message: AgentLogObject) -> String? {
        let candidates = [message.string("model", maxBytes: 256),
                          message.object("modelInfo")?.string("modelId", maxBytes: 256)]
        return candidates.compactMap { $0 }.first { !$0.isEmpty && !$0.hasPrefix("<") }
    }

    /// Replays, streamed updates and multiple replies in the same second need an explicit message ID.
    private static func responseUsage(_ usage: AgentLogObject, state: AgentLogState, date: Date, id: String, model: String) -> AgentLogEntry? {
        guard !state.session.isEmpty else { return nil }
        func count(_ field: String, in object: AgentLogObject) -> Int {
            min(object.unsignedInteger(field) ?? 0, 1_000_000_000_000)
        }
        let output = count("output_tokens", in: usage)
        let reasoning = usage.object("output_tokens_details").map { count("thinking_tokens", in: $0) } ?? 0
        let tokens = AgentTokens(input: count("input_tokens", in: usage),
                                 cacheWrite: count("cache_creation_input_tokens", in: usage),
                                 cacheRead: count("cache_read_input_tokens", in: usage),
                                 output: output, reasoning: min(reasoning, output))
        guard tokens.total > 0 else { return nil }
        let billable = AgentBillable(tokens: tokens)
        let priced = AgentPricing.cost(billable, model: model)
        let record = AgentUsageRecord(provider: .cursor, date: date, model: model, project: state.project,
                                      session: state.session, tokens: tokens, cost: priced.cost, savings: priced.savings)
        return .usage(key: usageKey(session: state.session, id: id), record: record, billable: billable)
    }

    /// Session id and project folder taken from the transcript path, so the
    /// live strip has a name before any line is decoded.
    static func adopt(path: String, into state: inout AgentLogState) {
        if state.session.isEmpty {
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            if !name.isEmpty { state.session = AgentLogParser.native(name) }
        }
        if state.project.isEmpty {
            let project = AgentLogParser.cursorProject(from: path)
            if !project.isEmpty { state.project = project }
        }
    }

    /// Compared only within this process when a transcript is rewritten.
    static func promptFingerprint(_ line: Data) -> UInt64 {
        var hasher = Hasher()
        line.withUnsafeBytes { hasher.combine(bytes: $0) }
        return UInt64(bitPattern: Int64(hasher.finalize()))
    }

    private static let tag = Data("<timestamp>".utf8)
    private static let endTag = Data("</timestamp>".utf8)
    private static let escapedEndTag = Data(#"<\/timestamp>"#.utf8)

    /// Cursor prefixes the first user text block with metadata. Tags quoted
    /// in the query, replies and tool inputs do not describe the turn.
    private static func promptTimestamp(_ envelope: AgentLogObject) -> (date: Date, latest: Date)? {
        guard let first = envelope.object("message")?.firstObject(inArray: "content"),
              first.string("type") == "text", let prefix = first.stringPrefix("text", maxBytes: 160),
              prefix.starts(with: tag) else { return nil }
        let body = prefix.dropFirst(tag.count)
        guard let close = body.firstIndex(of: 0x3C),
              body[close...].starts(with: endTag) || body[close...].starts(with: escapedEndTag) else { return nil }
        let text = String(decoding: body[..<close], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let date = AgentTimestamp.parseCursor(text) else { return nil }
        return (date, text.first?.isNumber == true ? date : date.addingTimeInterval(60))
    }
}

extension AgentTimestamp {
    private static let cursorWallClock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEEE, MMM d, yyyy, h:mm a"
        return formatter
    }()

    /// Cursor writes local time like `Wednesday, Nov 18, 2026, 6:09 PM (UTC+8)`.
    static func parseCursor(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.first?.isNumber == true {
            guard validCursorISODay(trimmed),
                  trimmed.hasSuffix("Z") || (trimmed.count >= 6 && cursorOffset(trimmed.suffix(6)) != nil)
            else { return nil }
            return parse(trimmed)
        }
        guard trimmed.hasSuffix(")"), let open = trimmed.range(of: " (UTC", options: .backwards),
              let date = cursorWallClock.date(from: String(trimmed[..<open.lowerBound])) else { return nil }
        let zone = trimmed[open.upperBound...].dropLast()
        guard let offset = cursorOffset(zone) else { return nil }
        return date.addingTimeInterval(-TimeInterval(offset))
    }

    /// The shared ISO reader converts days arithmetically, so an impossible
    /// day would otherwise roll into the following month.
    private static func validCursorISODay(_ text: String) -> Bool {
        let fields = text.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        guard fields.count == 3, fields[0].utf8.count == 4, fields[1].utf8.count == 2, fields[2].utf8.count == 2,
              fields.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(fields[0]), let month = Int(fields[1]), let day = Int(fields[2]),
              (1...12).contains(month) else { return false }
        let lastDay: Int
        switch month {
        case 2:
            let leap = year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
            lastDay = leap ? 29 : 28
        case 4, 6, 9, 11: lastDay = 30
        default: lastDay = 31
        }
        return (1...lastDay).contains(day)
    }

    private static func cursorOffset(_ zone: Substring) -> Int? {
        if zone.isEmpty { return 0 }
        guard zone.first == "+" || zone.first == "-" else { return nil }
        let parts = zone.dropFirst().split(separator: ":", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), (1...2).contains(parts[0].utf8.count),
              parts[0].utf8.allSatisfy({ (48...57).contains($0) }),
              let hours = Int(parts[0]), hours <= 23 else { return nil }
        var minutes = 0
        if parts.count == 2 {
            guard parts[1].utf8.count == 2, parts[1].utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(parts[1]), value < 60 else { return nil }
            minutes = value
        }
        return (hours * 3600 + minutes * 60) * (zone.first == "-" ? -1 : 1)
    }
}
