// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LocalTaskStoreTests {
    static func run(_ suite: TestSuite) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 10, minute: 0))!
        func parsed(_ line: String) -> ParsedTaskLine {
            TaskLineParser.parse(line, now: now, calendar: calendar)
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("com.vorssaint.tests.tasks-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("tasks.json")

        let store = LocalTaskStore(fileURL: file)
        suite.expect(store.tasks.isEmpty, "a missing file starts with no tasks")
        let item = store.add(parsed("Call Dana fri #house !"))
        suite.expect(store.tasks.count == 1 && item.title == "Call Dana"
                     && item.due == calendar.date(from: DateComponents(year: 2026, month: 12, day: 4))
                     && item.project == "house" && item.priority == 1,
                     "adding keeps the parsed title, date, project and priority")
        suite.expect(!item.id.isEmpty && item.createdAt >= now,
                     "an added task carries an id and a creation date")

        store.complete(id: item.id)
        suite.expect(store.tasks.first?.completedAt != nil,
                     "completing stamps the task instead of removing it")
        store.reopen(id: item.id)
        suite.expect(store.tasks.first?.completedAt == nil,
                     "reopening clears the stamp")
        store.complete(id: "missing")
        store.reopen(id: "missing")
        store.delete(id: "missing")
        suite.expect(store.tasks.count == 1,
                     "unknown ids change nothing")

        store.complete(id: item.id)
        let reloaded = LocalTaskStore(fileURL: file)
        suite.expect(reloaded.tasks == store.tasks,
                     "a reopened store reads back the saved tasks, stamps included")
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        suite.expect((attributes?[.posixPermissions] as? NSNumber)?.intValue == 0o600,
                     "the task file is readable only by its owner")
        reloaded.delete(id: item.id)
        let empty = LocalTaskStore(fileURL: file)
        suite.expect(empty.tasks.isEmpty, "deleting removes the task and saves the empty list")

        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? "not json".write(to: file, atomically: true, encoding: .utf8)
        let corrupt = LocalTaskStore(fileURL: file)
        suite.expect(corrupt.tasks.isEmpty, "a corrupt file reads as no tasks rather than a crash")

        let memory = LocalTaskStore(fileURL: nil)
        memory.add(parsed("Buy milk"))
        suite.expect(memory.tasks.count == 1,
                     "without a file the store still works in memory")

        let dated = [
            TaskItem(title: "late", due: calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))),
            TaskItem(title: "now", due: calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 15))),
            TaskItem(title: "soon", due: calendar.date(from: DateComponents(year: 2026, month: 12, day: 9))),
            TaskItem(title: "someday"),
            TaskItem(title: "done", due: calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)),
                     completedAt: now),
        ]
        suite.expect(NotchTaskSupport.dueCount(tasks: dated, now: now, calendar: calendar) == 2,
                     "the closed island counts overdue and today's open tasks, not later, dateless or done ones")
        let groups = NotchTaskSupport.grouped(tasks: dated, now: now, calendar: calendar)
        suite.expect(groups.map(\.0) == [.overdue, .today, .later, .noDate]
                     && groups.map({ $0.1.map(\.title) }) == [["late"], ["now"], ["soon"], ["someday"]],
                     "the page groups overdue, today, later and dateless tasks in that order")
    }
}
