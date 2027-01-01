// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The calculator history is pure until it reaches disk, so the rules that
/// matter are pinned here: order, the cap, consecutive repeats, deletion and
/// the JSON round trip.
enum CommandBarCalculatorHistoryTests {
    private static let base = Date(timeIntervalSince1970: 1_700_000_000)

    private static func calculation(_ expression: String,
                                    result: String,
                                    minutes: Int) -> CommandBarCalculation {
        CommandBarCalculation(expression: expression,
                              result: result,
                              date: base.addingTimeInterval(TimeInterval(minutes * 60)))
    }

    static func run(_ suite: TestSuite) {
        // MARK: Adding

        let first = calculation("2+2", result: "4", minutes: 0)
        let second = calculation("10/4", result: "2.5", minutes: 1)
        var history = CommandBarCalculatorHistory.adding(first, to: [])
        history = CommandBarCalculatorHistory.adding(second, to: history)
        suite.expect(history.map(\.expression) == ["10/4", "2+2"],
                     "the newest calculation leads and the older one follows")

        // The same sum twice in a row updates the time instead of making a
        // second identical row; the expression itself is not matched when the
        // newest row is something else.
        let repeated = calculation("2+2", result: "4", minutes: 5)
        let deduped = CommandBarCalculatorHistory.adding(repeated, to: [first])
        suite.expect(deduped.count == 1
                && deduped[0].id == first.id
                && deduped[0].date == repeated.date,
                     "a consecutive repeat keeps one row and refreshes its date")
        let separated = CommandBarCalculatorHistory.adding(repeated, to: [second, first])
        suite.expect(separated.count == 3 && separated[0].id == repeated.id,
                     "the same sum after another one is a new, separate calculation")

        // MARK: The cap

        var capped: [CommandBarCalculation] = []
        for index in 0..<(CommandBarCalculatorHistory.limit + 10) {
            let item = calculation("\(index)+1", result: "\(index + 1)", minutes: index)
            capped = CommandBarCalculatorHistory.adding(item, to: capped)
        }
        suite.expect(capped.count == CommandBarCalculatorHistory.limit,
                     "the history never grows past its cap")
        suite.expect(capped.first?.expression == "\(CommandBarCalculatorHistory.limit + 9)+1"
                && capped.last?.expression == "10+1",
                     "the cap drops the oldest calculations, not the newest")

        // MARK: Deleting

        let removed = CommandBarCalculatorHistory.removing(id: second.id, from: [second, first])
        suite.expect(removed.map(\.id) == [first.id],
                     "deleting one calculation leaves the others in order")
        suite.expect(CommandBarCalculatorHistory.removing(id: UUID(), from: [second, first]).count == 2,
                     "deleting an id that is no longer there changes nothing")

        // MARK: What is worth remembering

        suite.expect(CommandBarCalculatorHistory.records(entryID: "math.result", enabled: true),
                     "the calculator's used answer is remembered while the history is on")
        suite.expect(!CommandBarCalculatorHistory.records(entryID: "math.result", enabled: false),
                     "switching the history off stops the answer row being remembered")
        for id in ["color.result", "color.preview", "date.result", "selection.copy",
                   "selection.search", "link.\(UUID().uuidString)", "calculation.clear",
                   CommandBarCalculatorHistory.rowID(for: second)] {
            suite.expect(!CommandBarCalculatorHistory.records(entryID: id, enabled: true),
                         "\(id) is used but is not a sum to remember")
        }

        // MARK: Sanitizing what an older build left behind

        let blanks = [
            calculation("   ", result: "4", minutes: 0),
            calculation("2+2", result: " ", minutes: 1),
            calculation("2+2", result: "4", minutes: 2),
            calculation("2+2", result: "4", minutes: 3),
        ]
        let sanitized = CommandBarCalculatorHistory.sanitized(blanks)
        suite.expect(sanitized.count == 1 && sanitized[0].date == blanks[2].date,
                     "blank rows and consecutive repeats are dropped on read")
        var oversized: [CommandBarCalculation] = []
        for index in 0..<(CommandBarCalculatorHistory.limit + 5) {
            oversized.append(calculation("\(index)+1", result: "\(index + 1)", minutes: index))
        }
        suite.expect(CommandBarCalculatorHistory.sanitized(oversized).count
                == CommandBarCalculatorHistory.limit,
                     "an oversized file is cut back to the current cap on read")

        // MARK: JSON round trip

        guard let data = CommandBarCalculatorHistory.encode(history) else {
            suite.expect(false, "the history encodes to JSON")
            return
        }
        suite.expect(CommandBarCalculatorHistory.decode(data) == history,
                     "the history survives a JSON round trip unchanged")
        let decoded = CommandBarCalculatorHistory.decode(data)
        suite.expect(decoded.first?.id == history.first?.id
                && decoded.first?.date == history.first?.date,
                     "ids and dates survive the round trip")
        suite.expect(CommandBarCalculatorHistory.decode(Data("not json".utf8)).isEmpty,
                     "a corrupt file reads as an empty history")
        let millis = CommandBarCalculation(expression: "1+1", result: "2",
                                           date: Date(timeIntervalSince1970: 1_700_000_000.123))
        if let millisData = CommandBarCalculatorHistory.encode([millis]),
           let millisDecoded = CommandBarCalculatorHistory.decode(millisData).first {
            suite.expect(abs(millisDecoded.date.timeIntervalSince(millis.date)) < 0.001,
                         "the stored moment keeps millisecond precision")
        } else {
            suite.expect(false, "a calculation with milliseconds round trips")
        }
        suite.expect(CommandBarCalculatorHistory.encode([]).flatMap {
            CommandBarCalculatorHistory.decode($0)
        }?.isEmpty == true,
                     "an empty history is valid JSON")

        // MARK: Disk

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("calculator-history-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(CommandBarCalculatorHistoryStore.fileName)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        suite.expect(CommandBarCalculatorHistoryStore.save(history, to: file)
                && CommandBarCalculatorHistoryStore.load(from: file) == history,
                     "the history written to disk reads back unchanged")
        try? Data("not json".utf8).write(to: file)
        suite.expect(CommandBarCalculatorHistoryStore.load(from: file).isEmpty,
                     "a corrupt file reads as an empty history")
        let corrupt = file.deletingPathExtension().appendingPathExtension("corrupt.json")
        suite.expect(FileManager.default.fileExists(atPath: corrupt.path)
                && !FileManager.default.fileExists(atPath: file.path),
                     "the unreadable file is set aside instead of being overwritten")
        suite.expect(CommandBarCalculatorHistoryStore.save([], to: file)
                && CommandBarCalculatorHistoryStore.load(from: file).isEmpty,
                     "clearing writes an empty list that survives a reload")

        // MARK: Row identity and date

        let rowID = CommandBarCalculatorHistory.rowID(for: first)
        suite.expect(rowID.hasPrefix("calculation.")
                && CommandBarCalculatorHistory.calculationID(fromRowID: rowID) == first.id,
                     "a row id carries its calculation back out")
        suite.expect(CommandBarCalculatorHistory.calculationID(fromRowID: "calculation.clear") == nil
                && CommandBarCalculatorHistory.calculationID(fromRowID: "app.finder") == nil,
                     "ids that are not a stored calculation answer with nothing")
        suite.expect(CommandBarPreferences.source(ofRowID: rowID) == .calculatorHistory
                && !CommandBarPreferences.acceptsPin(rowID: rowID)
                && !CommandBarPreferences.acceptsAlias(rowID: rowID),
                     "a history row belongs to its own category, not the flat pool's pins and names")

        let zone = TimeZone(identifier: "UTC")!
        let locale = Locale(identifier: "en_US")
        let day = CommandBarCalculatorHistory.dateText(for: base, locale: locale, timeZone: zone)
        let later = CommandBarCalculatorHistory.dateText(
            for: base.addingTimeInterval(86_400), locale: locale, timeZone: zone)
        suite.expect(!day.isEmpty && day.contains("2023") && day != later,
                     "the date under an expression is written out and follows the day")
    }
}
