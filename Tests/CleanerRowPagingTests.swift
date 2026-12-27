// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// The production result rows and selection bindings over thousands of
/// sample finds, inside the panel's kind of scroll host. Developer rows
/// come from the eligibility tests' temporary home.
enum CleanerRowPagingTests {
    typealias Item = CleanerEligibilityTests.Item

    struct Strings {
        let cleanerLeftoversNote = "Found by analysis and left unchecked."
        let cleanerLoginItemsNote = "Startup items of apps that are gone."
        let cleanerRevealInFinder = "Reveal in Finder"
        let uninstallerFailedMoreFormat = "and %d more"
    }
    struct Localization { let s = Strings() }

    final class Cleaner: ObservableObject {
        @Published var items: [Item] = []
    }

    /// The view's expansion state, held where the test can read and set it.
    final class Model: ObservableObject {
        @Published var expanded: Set<Rows.DisplayGroup> = []
        @Published var pages: [Rows.DisplayGroup: Int] = [:]
        var drawn = Set<URL>()
    }

    struct Rows: View {
        enum JunkCleaner { typealias Item = CleanerEligibilityTests.Item }
        @ObservedObject var cleaner: Cleaner
        @ObservedObject var model: Model
        let l10n = Localization()

        var expandedGroups: Set<DisplayGroup> {
            get { model.expanded }
            nonmutating set { model.expanded = newValue }
        }
        var extraRowPages: [DisplayGroup: Int] {
            get { model.pages }
            nonmutating set { model.pages = newValue }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(DisplayGroup.allCases) { groupRow($0) }
            }
            .padding(12)
        }

        func title(for group: DisplayGroup) -> String { "Group \(group.rawValue)" }
        func caption(for group: DisplayGroup) -> String { "Sample finds" }
        /// Every row drawn asks for its path once, so this is the row count.
        func prettyPath(_ url: URL) -> String {
            model.drawn.insert(url)
            return url.deletingLastPathComponent().path
        }
        static func byteString(_ bytes: Int64) -> String { "\(bytes) bytes" }
    }

    private static func finds(_ count: Int, in folder: String, category: CleanerSupport.Category,
                              recommended: Bool, root: URL) -> [Item] {
        (0..<count).map { index in
            Item(url: root.appendingPathComponent("Library/\(folder)/com.example.app\(index)"),
                 category: category, size: Int64(count - index), detail: "com.example.app\(index)",
                 recommended: recommended)
        }
    }

    private static func layOut(_ rows: Rows, in scroll: NSScrollView, host: NSHostingView<Rows>) {
        host.rootView = rows
        scroll.layoutSubtreeIfNeeded()
        _ = host.fittingSize
    }

    static func checkDeveloperSelection(_ suite: TestSuite, items: [Item], expected: Set<String>) {
        let cleaner = Cleaner()
        cleaner.items = items
        let model = Model()
        let rows = Rows(cleaner: cleaner, model: model)
        func selected() -> Set<String> { Set(cleaner.items.filter(\.include).map(\.name)) }
        let optional = Set(items.map(\.name)).subtracting(expected)
        rows.expansionBinding(.developer).wrappedValue = true
        rows.expansionBinding(.optionalDeveloper).wrappedValue = true
        let host = NSHostingView(rootView: rows)
        _ = host.fittingSize
        suite.expect(model.drawn == Set(items.map(\.url))
                     && Rows.DisplayGroup.developer.isSafe && !Rows.DisplayGroup.optionalDeveloper.isSafe
                     && Set(rows.items(for: .developer).map(\.name)) == expected
                     && Set(rows.items(for: .optionalDeveloper).map(\.name)) == optional
                     && selected() == expected,
                     "expanding the developer groups keeps the initial selection and separates optional folders")
        rows.groupBinding(.developer).wrappedValue = false
        rows.groupBinding(.developer).wrappedValue = true
        suite.expect(selected() == expected, "the safe group cannot select optional Xcode folders")
        for item in items where optional.contains(item.name) {
            rows.includeBinding(item).wrappedValue = true
            rows.expansionBinding(.optionalDeveloper).wrappedValue = false
            rows.expansionBinding(.optionalDeveloper).wrappedValue = true
            suite.expect(selected() == expected.union([item.name])
                         && rows.items(for: .optionalDeveloper).contains { $0.id == item.id && $0.include },
                         "manually selecting \(item.name) survives reopening the optional group")
            rows.includeBinding(item).wrappedValue = false
            suite.expect(selected() == expected, "unchecking \(item.name) restores the original selection")
        }
    }

    static func run(_ suite: TestSuite) {
        let page = CleanerPolicy.resultRowPage
        suite.expect(page > 0 && page <= 200
                     && CleanerPolicy.resultRowLimit(extraPages: 0) == page
                     && CleanerPolicy.resultRowLimit(extraPages: 2) == 3 * page
                     && CleanerPolicy.resultRowLimit(extraPages: -4) == page
                     && CleanerPolicy.resultRowLimit(extraPages: .max) >= page,
                     "an open group starts with one small page of rows and grows a page at a time")

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-rows-\(UUID().uuidString)", isDirectory: true)
        let leftovers = finds(5_000, in: "Preferences", category: .leftovers, recommended: false, root: root)
        let otherCaches = finds(40, in: "Caches/Other", category: .caches, recommended: false, root: root)
        let safeCaches = finds(3, in: "Caches/Safe", category: .caches, recommended: true, root: root)
        let logs = finds(2, in: "Logs", category: .logs, recommended: true, root: root)
        let cleaner = Cleaner()
        cleaner.items = leftovers + safeCaches + otherCaches + logs
        let model = Model()
        let rows = Rows(cleaner: cleaner, model: model)

        let width: CGFloat = 308
        let host = NSHostingView(rootView: rows)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: 600))
        host.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = host
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            host.topAnchor.constraint(equalTo: clip.topAnchor),
            host.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            host.widthAnchor.constraint(equalTo: clip.widthAnchor),
        ])

        layOut(rows, in: scroll, host: host)
        suite.expect(model.drawn.isEmpty, "folded groups draw no file rows")

        rows.expansionBinding(.leftovers).wrappedValue = true
        layOut(rows, in: scroll, host: host)
        suite.expect(model.drawn == Set(leftovers.prefix(page).map(\.url)),
                     "opening a group of 5,000 leftovers draws only its first page, largest first")

        rows.showMoreRows(in: .leftovers)
        layOut(rows, in: scroll, host: host)
        suite.expect(model.drawn == Set(leftovers.prefix(2 * page).map(\.url)),
                     "asking for more adds exactly one page of the same group")

        rows.expansionBinding(.otherCaches).wrappedValue = true
        layOut(rows, in: scroll, host: host)
        suite.expect(model.drawn == Set((leftovers.prefix(2 * page) + otherCaches).map(\.url)),
                     "a group that fits in one page draws all of its rows and nothing from other groups")

        rows.expansionBinding(.leftovers).wrappedValue = false
        suite.expect(model.expanded == [.otherCaches] && model.pages[.leftovers] == nil,
                     "folding a group forgets its extra pages")

        // Selection reaches every find of a group, drawn or not, and nothing else.
        func included(_ items: [Item]) -> Set<UUID> {
            let ids = Set(items.map(\.id))
            return Set(cleaner.items.filter { $0.include && ids.contains($0.id) }.map(\.id))
        }
        let untouched = Set((safeCaches + logs).map(\.id))
        suite.expect(Set(cleaner.items.filter(\.include).map(\.id)) == untouched
                     && !rows.groupBinding(.leftovers).wrappedValue,
                     "only the recommended finds start selected")

        var changes = 0
        let observer = cleaner.objectWillChange.sink { changes += 1 }
        rows.groupBinding(.leftovers).wrappedValue = true
        suite.expect(changes == 1, "a group's checkbox publishes its 5,000 finds as one change")
        suite.expect(included(leftovers).count == leftovers.count
                     && included(otherCaches).isEmpty
                     && included(safeCaches + logs) == untouched
                     && rows.groupBinding(.leftovers).wrappedValue
                     && cleaner.items.map(\.id) == (leftovers + safeCaches + otherCaches + logs).map(\.id),
                     "a group's checkbox selects all of its finds, including the ones not drawn, in place")

        let hidden = leftovers[4_321]
        rows.includeBinding(hidden).wrappedValue = false
        suite.expect(included(leftovers) == Set(leftovers.map(\.id)).subtracting([hidden.id])
                     && !rows.includeBinding(hidden).wrappedValue
                     && !rows.groupBinding(.leftovers).wrappedValue,
                     "one row's checkbox changes that find alone")

        rows.groupBinding(.otherCaches).wrappedValue = true
        suite.expect(included(otherCaches).count == otherCaches.count
                     && included(safeCaches + logs) == untouched
                     && included(leftovers).count == leftovers.count - 1,
                     "the optional caches group never reaches the recommended caches")

        rows.groupBinding(.leftovers).wrappedValue = false
        rows.groupBinding(.otherCaches).wrappedValue = false
        suite.expect(Set(cleaner.items.filter(\.include).map(\.id)) == untouched,
                     "clearing the groups returns to the recommended selection")

        // The group's checkbox has three states. The system toggle draws sources
        // that disagree as mixed, and a click sets all of them to one value.
        func marks(_ group: Rows.DisplayGroup) -> [Bool] { rows.groupMarks(group).map(\.wrappedValue) }
        func click(_ group: Rows.DisplayGroup, sending value: Bool) {
            for mark in rows.groupMarks(group) { mark.wrappedValue = value }
        }
        suite.expect(marks(.leftovers) == [false, false] && marks(.otherCaches) == [false, false]
                     && marks(.safeCaches) == [true, true] && marks(.logs) == [true, true],
                     "a group's checkbox is empty with nothing selected and checked with everything selected")

        changes = 0
        click(.leftovers, sending: true)
        suite.expect(changes == 1 && marks(.leftovers) == [true, true]
                     && included(leftovers).count == leftovers.count,
                     "a click on an empty group's checkbox selects the whole group as one change")

        // Selecting the group and clearing three rows on screen leaves thousands
        // of selected finds past the rows drawn: the checkbox must not read empty.
        for index in [2, 5, 9] { rows.includeBinding(leftovers[index]).wrappedValue = false }
        let pastFirstPage = Set(leftovers.dropFirst(page).map(\.id))
        suite.expect(marks(.leftovers) == [false, true]
                     && included(leftovers).count == leftovers.count - 3
                     && included(leftovers).intersection(pastFirstPage).count == leftovers.count - page
                     && marks(.otherCaches) == [false, false] && marks(.safeCaches) == [true, true],
                     "a partly selected group shows the mixed mark, with thousands selected past its first page")

        for value in [true, false] {
            rows.includeBinding(leftovers[2]).wrappedValue = false
            changes = 0
            click(.leftovers, sending: value)
            suite.expect(changes == 1 && marks(.leftovers) == [true, true]
                         && included(leftovers).count == leftovers.count
                         && included(otherCaches).isEmpty && included(safeCaches + logs) == untouched,
                         "a click on the mixed mark selects the whole group, whichever value the toggle sends")
        }

        click(.leftovers, sending: false)
        suite.expect(marks(.leftovers) == [false, false]
                     && Set(cleaner.items.filter(\.include).map(\.id)) == untouched,
                     "a click on a checked group's checkbox clears the whole group")

        rows.includeBinding(safeCaches[0]).wrappedValue = false
        suite.expect(marks(.safeCaches) == [false, true] && marks(.otherCaches) == [false, false],
                     "a partly selected caches group is mixed and leaves the other caches group empty")
        changes = 0
        rows.groupMarks(.safeCaches)[1].wrappedValue = false
        rows.groupMarks(.otherCaches)[1].wrappedValue = true
        suite.expect(changes == 0 && included(safeCaches).count == safeCaches.count - 1
                     && included(otherCaches).isEmpty,
                     "the source that tells part from none never changes the selection")
        click(.safeCaches, sending: true)
        suite.expect(Set(cleaner.items.filter(\.include).map(\.id)) == untouched,
                     "selecting the mixed caches group returns to the recommended selection")

        // The batch change is the per-item change repeated, nothing more.
        changes = 0
        let picked = Set(stride(from: 0, to: leftovers.count, by: 7).map { leftovers[$0].id })
        cleaner.setInclude(true, forItems: picked)
        let batch = cleaner.items
        cleaner.setInclude(false, forItems: picked)
        cleaner.setInclude(false, forItems: [])
        suite.expect(changes == 2, "each group change is published once, and an empty one not at all")
        for id in picked { cleaner.setInclude(true, for: id) }
        suite.expect(cleaner.items.map(\.include) == batch.map(\.include)
                     && cleaner.items.map(\.id) == batch.map(\.id),
                     "selecting a group at once matches selecting each of its finds")
        observer.cancel()
    }
}
