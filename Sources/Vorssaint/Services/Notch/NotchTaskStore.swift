// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// One task: what to do, an optional due date with whether a time was
/// given, an optional `#project`, and a priority where 1 is most urgent.
/// Labels ride along for a later Todoist-backed store; the local store
/// leaves them alone.
struct TaskItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var due: Date?
    var dueHasTime: Bool
    var project: String?
    var priority: Int
    var labels: [String]
    var completedAt: Date?
    var createdAt: Date

    var isCompleted: Bool { completedAt != nil }

    init(id: String = UUID().uuidString, title: String, due: Date? = nil,
         dueHasTime: Bool = false, project: String? = nil, priority: Int = 4,
         labels: [String] = [], completedAt: Date? = nil, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.due = due
        self.dueHasTime = dueHasTime
        self.project = project
        self.priority = priority
        self.labels = labels
        self.completedAt = completedAt
        self.createdAt = createdAt
    }
}

/// What a task backend does. The protocol stays UI-agnostic on purpose so a
/// Todoist-backed store can plug in later without touching the island.
protocol TaskStore: AnyObject, ObservableObject {
    var tasks: [TaskItem] { get }
    func add(_ parsed: ParsedTaskLine) -> TaskItem
    func complete(id: String)
    func reopen(id: String)
    func delete(id: String)
}

/// The tasks on this Mac, as JSON in the app's Application Support
/// container, written owner-only like the other private material. A nil file
/// keeps everything in memory, which is also how it behaves outside a real
/// bundle; a corrupt file reads as no tasks rather than a crash.
final class LocalTaskStore: TaskStore {
    static let shared = LocalTaskStore()

    @Published private(set) var tasks: [TaskItem] = []

    private let fileURL: URL?
    private let lock = NSLock()

    /// The shared store reads the app's container. Tests pass their own
    /// directory instead; an explicit nil keeps everything in memory.
    init() {
        self.fileURL = Self.defaultFileURL
        load()
    }

    init(fileURL: URL?) {
        self.fileURL = fileURL
        load()
    }

    static var defaultFileURL: URL? {
        guard let container = PrivateFileStore.containerURL else { return nil }
        return container.appendingPathComponent("NotchTasks/tasks.json", isDirectory: false)
    }

    @discardableResult
    func add(_ parsed: ParsedTaskLine) -> TaskItem {
        let item = TaskItem(title: parsed.title, due: parsed.due, dueHasTime: parsed.dueHasTime,
                            project: parsed.project, priority: parsed.priority)
        lock.lock()
        tasks.append(item)
        saveLocked()
        lock.unlock()
        return item
    }

    func complete(id: String) {
        mutate(id: id) { $0.completedAt = Date() }
    }

    func reopen(id: String) {
        mutate(id: id) { $0.completedAt = nil }
    }

    func delete(id: String) {
        lock.lock()
        tasks.removeAll { $0.id == id }
        saveLocked()
        lock.unlock()
    }

    private func mutate(id: String, _ change: (inout TaskItem) -> Void) {
        lock.lock()
        if let index = tasks.firstIndex(where: { $0.id == id }) {
            change(&tasks[index])
            saveLocked()
        }
        lock.unlock()
    }

    private func load() {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([TaskItem].self, from: data)
        else {
            tasks = []
            return
        }
        tasks = decoded
    }

    private func saveLocked() {
        guard let fileURL else { return }
        PrivateFileStore.createDirectory(at: fileURL.deletingLastPathComponent())
        guard let data = try? JSONEncoder().encode(tasks) else { return }
        PrivateFileStore.write(data, to: fileURL)
    }
}

/// The island's read of the tasks: whether the section is on, how many need
/// the closed island's dot, and the groups the page shows. Pure over the
/// tasks given, so tests pin the rules without touching disk.
enum NotchTaskSupport {
    enum Group: String, CaseIterable {
        case overdue, today, later, noDate
    }

    /// The closed island's dot counts what is overdue or due today.
    static func dueCount(tasks: [TaskItem], now: Date, calendar: Calendar) -> Int {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start)
        return tasks.filter { task in
            guard !task.isCompleted, let due = task.due else { return false }
            if due < start { return true }
            if let end { return due >= start && due < end }
            return due >= start
        }.count
    }

    /// Open tasks grouped for the page: overdue first, then today, later,
    /// and what has no date. Each group runs earliest due first.
    static func grouped(tasks: [TaskItem], now: Date,
                        calendar: Calendar) -> [(Group, [TaskItem])] {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start)
        var overdue: [TaskItem] = []
        var today: [TaskItem] = []
        var later: [TaskItem] = []
        var noDate: [TaskItem] = []
        for task in tasks where !task.isCompleted {
            guard let due = task.due else {
                noDate.append(task)
                continue
            }
            if due < start { overdue.append(task) }
            else if let end, due < end { today.append(task) }
            else { later.append(task) }
        }
        func ordered(_ items: [TaskItem]) -> [TaskItem] {
            items.sorted {
                if $0.due != $1.due { return ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
                if $0.priority != $1.priority { return $0.priority < $1.priority }
                return $0.createdAt < $1.createdAt
            }
        }
        return [(.overdue, ordered(overdue)), (.today, ordered(today)),
                (.later, ordered(later)), (.noDate, noDate)].filter { !$0.1.isEmpty }
    }

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.isEnabled(in: defaults) && AppFeature.notchTasks.isAvailable(in: defaults)
            && defaults.bool(forKey: DefaultsKey.notchTasksEnabled)
            && NotchSupport.modules(in: defaults).contains(.tasks)
    }
}
