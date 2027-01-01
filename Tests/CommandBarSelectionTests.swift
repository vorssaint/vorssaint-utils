// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Builds production selection rows and records their actions instead of
/// posting keys, reading accessibility or changing the clipboard.
enum CommandBarSelectionTests {
    struct CommandBarEntry {
        enum Icon { case symbol(String) }
        enum Trouble { case needsPermission }
        let id: String
        let title: String
        let subtitle: String
        var keywords = ""
        let icon: Icon
        var trouble: Trouble? = nil
        var answerValue: String? = nil
        var countsUsage = true
        var keepsBarOpen = false
        let run: (Int?) -> Void
    }
    enum AppFeature {
        case urlCleaner, shelf
        var isAvailable: Bool { false }
    }
    struct URLCleanerService {
        struct Cleaned { let url: String; let removed: [String] }
        static let shared = Self()
        func clean(_ text: String) -> Cleaned? { nil }
        func copy(_ text: String) {}
    }
    typealias Strings = L10n.Strings
    struct L10n {
        static let shared = Self()
        let s = Strings()
        struct Strings {
            static let enUS = Self()
            let urlCleanerName = "cleaner"
            let urlCleanerCleaned = "cleaned"
            let urlCleanerRemovedFormat = "%@"
            let shelfName = "shelf"
        }
    }
    struct Permissions {
        static let shared = Self()
        let accessibility = true
    }
    struct UserDefaults {
        static let standard = Self()
        func bool(forKey key: String) -> Bool { false }
    }
    enum DefaultsKey { static let shelfEnabled = "fixture" }
    enum QuickToolHUD { static func show(icon: String, message: String) {} }
    class Fixture {
        static var typed: [String] = []
        static var copied: [String] = []
        static func typeAtCursor(_ text: String) { typed.append(text) }
        static func copyAnswer(_ text: String) { copied.append(text) }
        static func keepOnShelf(_ text: String) {}
    }

    static func run(_ suite: TestSuite) {
        let strings = FeatureStrings.commandBar(.enUS)
        defer { Catalog.typed = []; Catalog.copied = [] }
        var searched: [String] = []
        let selected = " \tHello world\n"
        var lookedUp: [String] = []
        let rows = Catalog.selectionEntries("Hello world", exactly: selected, bar: strings,
                                             useInSearch: { searched.append($0) },
                                             lookUp: { lookedUp.append($0) })
        rows.first { $0.id == "selection.upper" }?.run(nil)
        suite.expect(Catalog.typed == [selected.localizedUppercase],
                     "case changes preserve surrounding spaces and the selected line break")
        rows.first { $0.id == "selection.copy" }?.run(nil)
        rows.first { $0.id == "selection.search" }?.run(nil)
        rows.first { $0.id == "selection.define" }?.run(nil)
        suite.expect(Catalog.copied == ["Hello world"] && searched == ["Hello world"],
                     "copy and search continue to use the trimmed selection")
        suite.expect(lookedUp == ["Hello world"],
                     "the dictionary row looks up the trimmed selection")

        let english = FeatureStrings.commandBar(.enUS)
        for language in [AppLanguage.zhHans, .ja, .ko] {
            let localized = FeatureStrings.commandBar(language)
            let rows = Catalog.selectionEntries("Hello wORLD", bar: localized, useInSearch: { _ in },
                                                 lookUp: { _ in })
            for (id, title, englishTitle) in [
                ("selection.copy", localized.selectionCopy, english.selectionCopy),
                ("selection.search", localized.selectionSearch, english.selectionSearch),
                ("selection.define", localized.selectionDictionary, english.selectionDictionary),
                ("selection.upper", localized.selectionUpper, english.selectionUpper),
                ("selection.lower", localized.selectionLower, english.selectionLower),
                ("selection.titleCase", localized.selectionTitleCase, english.selectionTitleCase),
                ("selection.count", localized.selectionCount, english.selectionCount),
            ] {
                let row = rows.first { $0.id == id }
                suite.expect(row?.title == title && row.map {
                    CommandBarSearch.matches(title: $0.title, keywords: $0.keywords, query: englishTitle)
                } == true, "selection action \(id) keeps its localized title and English search in \(language)")
            }
        }

        let caseIDs: Set<String> = ["selection.upper", "selection.lower", "selection.titleCase"]
        for count in [4_999, 5_000, 100_000] {
            let exact = String(repeating: " ", count: count) + "a"
            let bounded = Catalog.selectionEntries("a", exactly: exact, bar: strings,
                                                    useInSearch: { _ in }, lookUp: { _ in })
            suite.expect(bounded.contains { caseIDs.contains($0.id) } == (exact.count <= 5_000),
                         "the replacement limit includes all \(count) surrounding spaces")
            if exact.count <= 5_000 {
                bounded.first { $0.id == "selection.upper" }?.run(nil)
                suite.expect(Catalog.typed.last == exact.localizedUppercase,
                             "a selection at the insertion limit retains every character")
            }
            suite.expect(bounded.contains { $0.id == "selection.copy" }
                         && bounded.contains { $0.id == "selection.search" },
                         "long exact selections retain actions that do not type over them")
        }
        let markers = Catalog.selectionEntries("hello", exactly: "hello", typesOver: false,
                                                bar: strings, useInSearch: { _ in }, lookUp: { _ in })
        suite.expect(!markers.contains { caseIDs.contains($0.id) }
                     && markers.contains { $0.id == "selection.copy" },
                     "text marker selections offer read actions without unsafe case replacement")
        let fallback = Catalog.selectionEntries("hello", bar: strings,
                                                 useInSearch: { _ in }, lookUp: { _ in })
        fallback.first { $0.id == "selection.upper" }?.run(nil)
        suite.expect(Catalog.typed.last == "HELLO",
                     "callers without an exact selection keep the original case behavior")
        suite.expect(Catalog.selectionEntries("", bar: strings, useInSearch: { _ in },
                                                lookUp: { _ in }).isEmpty,
                     "empty selections do not produce rows")
        let passage = String(repeating: "word ", count: 10)
        let passageRows = Catalog.selectionEntries(passage, bar: strings,
                                                    useInSearch: { _ in }, lookUp: { _ in })
        suite.expect(!passageRows.contains { $0.id == "selection.define" },
                     "a selected passage offers no dictionary row it cannot answer")
    }
}
