// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The production load, save and clear run against a history file in a
/// temporary folder. Preferences and the image store are doubles.
enum ClipboardUnreadableHistoryTests {
    class Fixture {
        final class Preferences {
            static let standard = Preferences()
            var retentionDays = 0
            func integer(forKey key: String) -> Int { retentionDays }
            func data(forKey key: String) -> Data? { nil }
            func object(forKey key: String) -> Any? { nil }
            func set(_ value: Any?, forKey key: String) {}
            func removeObject(forKey key: String) {}
        }
        typealias UserDefaults = Preferences
        enum ClipboardImageStore {
            static var kept: Set<String>?
            static func cleanup(keeping names: Set<String>, filePaths: Set<String>) { kept = names }
        }
        static var storeURL: URL?
        static let persistQueue = DispatchQueue(label: "clipboard-unreadable-tests")
        var entries: [ClipboardHistoryEntry] = []
        var unreadableEntries: [ClipboardUnreadableEntry] = []
        var migrateLegacyBlob = false
        var persistScheduled = false
        var persistenceGeneration = 0
        func normalizeEntryOrder() {}
        func trimToLimit() {}
        func pruneQuickBatchSelection() {}
    }

    static func run(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-clipboard-\(UUID().uuidString)", isDirectory: true)
        let store = folder.appendingPathComponent("ClipboardHistory.json")
        let aside = folder.appendingPathComponent("ClipboardHistory.unreadable.json")
        defer {
            try? FileManager.default.removeItem(at: folder)
            Service.storeURL = nil
            Fixture.Preferences.standard.retentionDays = 0
        }
        Service.storeURL = store
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        func launch() -> Service {
            Fixture.ClipboardImageStore.kept = nil
            let service = Service()
            service.load()
            return service
        }
        /// Waits for the write and for the sweep it queues on the main thread.
        func settle(_ service: Service) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            Service.persistQueue.sync {}
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        func stored() -> String { (try? String(contentsOf: store, encoding: .utf8)) ?? "" }
        func write(futureAge days: Double) {
            let copiedAt = Date().timeIntervalSinceReferenceDate - days * 86_400
            let json = #"[{"text":"kept","kind":"text"},"#
                + #"{"text":"","kind":"future","imageFile":"future.png","copiedAt":\#(copiedAt)}]"#
            try? Data(json.utf8).write(to: store)
        }

        write(futureAge: 3)
        var service = launch()
        suite.expect(service.entries.map(\.text) == ["kept"],
                     "an unreadable clipboard entry leaves the readable ones in place")
        suite.expect(Fixture.ClipboardImageStore.kept == ["future.png"],
                     "the launch sweep spares an unreadable entry's image")
        service.entries.append(ClipboardHistoryEntry(text: "new"))
        service.save()
        settle(service)
        suite.expect(stored().contains("future.png") && stored().contains("new")
                     && Fixture.ClipboardImageStore.kept == ["future.png"],
                     "the next copy saves without losing the unreadable entry or its image")
        suite.expect(!FileManager.default.fileExists(atPath: aside.path),
                     "a list with one unreadable entry is not set aside")

        service = launch()
        service.clearRecent(service.recentSnapshot)
        settle(service)
        suite.expect(stored() == "[]" && Fixture.ClipboardImageStore.kept == [],
                     "clearing the history removes unreadable entries and releases their images")

        try? Data(#"[{"text":"","kind":"future","imageFile":"pin.png","pinnedAt":1,"copiedAt":1}]"#.utf8).write(to: store)
        service = launch()
        service.clearRecent([:])
        settle(service)
        suite.expect(stored().contains("pin.png") && Fixture.ClipboardImageStore.kept == ["pin.png"],
                     "clearing unpinned entries keeps a pinned one this build cannot read")

        Fixture.Preferences.standard.retentionDays = 1
        write(futureAge: 3)
        suite.expect(launch().unreadableEntries.isEmpty,
                     "an unreadable entry past the retention window is dropped")
        write(futureAge: 0)
        suite.expect(launch().unreadableEntries.count == 1,
                     "an unreadable entry inside the retention window is kept")
        Fixture.Preferences.standard.retentionDays = 0

        let damaged = Data(#"[{"text":"cut of"#.utf8)
        try? damaged.write(to: store)
        service = launch()
        service.entries.append(ClipboardHistoryEntry(text: "after"))
        service.save()
        settle(service)
        suite.expect((try? Data(contentsOf: aside)) == damaged && stored().contains("after"),
                     "a damaged history file is set aside, not overwritten by the next copy")
        suite.expect(Fixture.ClipboardImageStore.kept == nil,
                     "no image is swept while a damaged history waits")
        service.clearRecent(service.recentSnapshot)
        settle(service)
        suite.expect(!FileManager.default.fileExists(atPath: aside.path)
                     && Fixture.ClipboardImageStore.kept == [],
                     "clearing the history removes the damaged file and resumes the sweep")

        try? damaged.write(to: aside)
        try? FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-31 * 86_400)], ofItemAtPath: aside.path)
        _ = launch()
        suite.expect(!FileManager.default.fileExists(atPath: aside.path),
                     "a damaged history does not wait forever")

        try? FileManager.default.removeItem(at: store)
        suite.expect(launch().entries.isEmpty && !FileManager.default.fileExists(atPath: aside.path),
                     "a first launch sets nothing aside")
    }
}

private extension ClipboardUnreadableHistoryTests.Service {
    var recentSnapshot: [UUID: Date] {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.copiedAt) })
    }
}
