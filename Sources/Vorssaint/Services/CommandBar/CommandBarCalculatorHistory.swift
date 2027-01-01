// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One sum the person actually used: the expression as it was typed, the
/// answer as the bar wrote it, and when it was used. Saved only when a row is
/// run, never while the field is being typed.
struct CommandBarCalculation: Codable, Equatable, Identifiable {
    let id: UUID
    let expression: String
    let result: String
    let date: Date

    init(id: UUID = UUID(), expression: String, result: String, date: Date) {
        self.id = id
        self.expression = expression
        self.result = result
        self.date = date
    }

    private enum CodingKeys: String, CodingKey {
        case id, expression, result, date
    }

    /// Missing keys read as blanks and are dropped by `sanitized`; an added
    /// key in a later build must not make every existing row unreadable.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        expression = try container.decodeIfPresent(String.self, forKey: .expression) ?? ""
        result = try container.decodeIfPresent(String.self, forKey: .result) ?? ""
        date = try container.decodeIfPresent(Date.self, forKey: .date) ?? Date()
    }
}

/// The rules of the calculator history, kept away from the panel: newest
/// first, a hard cap, and no repeat of the same sum in a row. Pure, so the
/// behaviour is pinned by tests instead of being re-derived by the bar.
enum CommandBarCalculatorHistory {
    static let limit = 50

    /// The id every history row carries. Stored rows are rebuilt from disk on
    /// every opening, so their UUIDs are the only stable identity they have.
    static func rowID(for calculation: CommandBarCalculation) -> String {
        "calculation." + calculation.id.uuidString
    }

    static func calculationID(fromRowID id: String) -> UUID? {
        let prefix = "calculation."
        guard id.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(id.dropFirst(prefix.count)))
    }

    /// Newest on top. Reusing the newest sum refreshes its date instead of
    /// adding a second identical line; the cap drops the oldest entries.
    static func adding(_ calculation: CommandBarCalculation,
                       to calculations: [CommandBarCalculation]) -> [CommandBarCalculation] {
        var next = calculations
        if let newest = next.first,
           newest.expression == calculation.expression,
           newest.result == calculation.result {
            next[0] = CommandBarCalculation(id: newest.id,
                                            expression: newest.expression,
                                            result: newest.result,
                                            date: calculation.date)
            return next
        }
        next.insert(calculation, at: 0)
        if next.count > limit { next.removeLast(next.count - limit) }
        return next
    }

    static func removing(id: UUID,
                         from calculations: [CommandBarCalculation]) -> [CommandBarCalculation] {
        calculations.filter { $0.id != id }
    }

    /// What a finished row is worth remembering. Only the calculator's own
    /// answer row is: a color, a date, a script answer, a selection row or a
    /// history row's own copy are used, but none of them is a sum to keep.
    /// Typing, Tab and reusing an expression never reach this at all.
    static func records(entryID: String, enabled: Bool) -> Bool {
        enabled && entryID == "math.result"
    }

    /// A stored file is not trusted: blank rows and repeats are dropped, and
    /// a file an older build left oversized is cut back to the current cap.
    static func sanitized(_ calculations: [CommandBarCalculation]) -> [CommandBarCalculation] {
        var next: [CommandBarCalculation] = []
        for calculation in calculations {
            let expression = calculation.expression.trimmingCharacters(in: .whitespacesAndNewlines)
            let result = calculation.result.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !expression.isEmpty, !result.isEmpty else { continue }
            if let newest = next.first,
               newest.expression == expression,
               newest.result == result {
                continue
            }
            next.append(CommandBarCalculation(id: calculation.id,
                                              expression: expression,
                                              result: result,
                                              date: calculation.date))
            if next.count == limit { break }
        }
        return next
    }

    // MARK: - Disk

    static func encode(_ calculations: [CommandBarCalculation]) -> Data? {
        let encoder = JSONEncoder()
        // Milliseconds are enough for a history row and do not pretend to a
        // precision the display never shows.
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try? encoder.encode(Array(calculations.prefix(limit)))
    }

    static func decode(_ data: Data) -> [CommandBarCalculation] {
        (try? decodeStrict(data)).map(sanitized) ?? []
    }

    static func decodeStrict(_ data: Data) throws -> [CommandBarCalculation] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return sanitized(try decoder.decode([CommandBarCalculation].self, from: data))
    }

    // MARK: - Presentation

    /// One formatter, rebuilt only when the locale or the time zone changes;
    /// the list asks for the same date text on every keystroke.
    private static var cachedFormatter: (key: String, formatter: DateFormatter)?

    /// The date in the words this Mac uses, under the expression. Not sorted
    /// by it: the list is already newest first.
    static func dateText(for date: Date,
                         locale: Locale = .current,
                         timeZone: TimeZone = .current) -> String {
        let key = locale.identifier + "\u{0}" + timeZone.identifier
        if let cached = cachedFormatter, cached.key == key {
            return cached.formatter.string(from: date)
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        cachedFormatter = (key, formatter)
        return formatter.string(from: date)
    }
}

/// The history on disk, beside the rest of the app's own material. Nothing
/// here is a preference: a backup never carries it, and it is meant to be
/// short-lived.
enum CommandBarCalculatorHistoryStore {
    static let fileName = "CommandBarCalculatorHistory.json"

    /// The history as the bar knows it, read once and kept in step with every
    /// write below.
    private(set) static var entries: [CommandBarCalculation] = load()

    static var fileURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent(fileName, isDirectory: false)
    }

    static func load(from url: URL? = fileURL) -> [CommandBarCalculation] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        do {
            return try CommandBarCalculatorHistory.decodeStrict(data)
        } catch {
            // Keep the unreadable file instead of letting the next record
            // overwrite what may still be the person's only copy.
            let corrupt = url.deletingPathExtension()
                .appendingPathExtension("corrupt.json")
            try? FileManager.default.removeItem(at: corrupt)
            try? FileManager.default.moveItem(at: url, to: corrupt)
            return []
        }
    }

    @discardableResult
    static func save(_ calculations: [CommandBarCalculation], to url: URL? = fileURL) -> Bool {
        guard let url, let data = CommandBarCalculatorHistory.encode(calculations) else { return false }
        return PrivateFileStore.createDirectory(at: url.deletingLastPathComponent())
            && PrivateFileStore.write(data, to: url)
    }

    /// Called when an answer row is actually used: Return, ⌘Return, a click or
    /// the row's copy action. The expression is normalized here, so a trailing
    /// "=" never reaches the history as part of the sum. Memory moves only
    /// after the write lands, so a failed save cannot leave the list showing
    /// a sum the next launch will not have.
    @discardableResult
    static func record(expression rawExpression: String,
                       result rawResult: String,
                       at date: Date = Date()) -> Bool {
        var expression = rawExpression.trimmingCharacters(in: .whitespacesAndNewlines)
        if expression.hasSuffix("=") {
            expression.removeLast()
            expression = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let result = rawResult.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expression.isEmpty, !result.isEmpty else { return false }
        let next = CommandBarCalculatorHistory.adding(
            CommandBarCalculation(expression: expression, result: result, date: date),
            to: entries)
        guard save(next) else { return false }
        entries = next
        return true
    }

    @discardableResult
    static func remove(id: UUID) -> Bool {
        let next = CommandBarCalculatorHistory.removing(id: id, from: entries)
        guard next.count != entries.count else { return true }
        guard save(next) else { return false }
        entries = next
        return true
    }

    /// Writes an empty list first. Deleting the file alone could fail silently
    /// and bring every row back on the next launch.
    @discardableResult
    static func clearAll() -> Bool {
        guard save([]) else { return false }
        entries = []
        return true
    }
}
