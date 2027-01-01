// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum FinderDedupeTests {
    static func run(_ suite: TestSuite) {
        typealias Record = FinderFolderRecord
        func row(_ id: Int, _ path: String) -> Record {
            Record(id: id, folder: URL(fileURLWithPath: path, isDirectory: true))
        }
        let rows = [row(8, "/a/Downloads"), row(2, "/a/Downloads"), row(3, "/a/Downloads")]
        suite.expect(Record.matches(in: rows) == [[8, 2, 3]], "manual cleanup keeps Finder order")
        suite.expect(Record.matches(in: rows, existing: [2, 3]) == [[2, 8]],
                     "automatic cleanup protects both older copies")
        suite.expect(Record.matches(in: rows, existing: [2, 3, 8]).isEmpty,
                     "automatic cleanup never removes a pre-existing duplicate")
        suite.expect(Record.matches(in: rows, existing: []) == [[8, 2, 3]],
                     "simultaneous arrivals retain one copy")
        let distinct = [rows[0], rows[0], row(4, "/b/Downloads"), row(5, "/a/downloads"),
                        Record(id: 6, folder: nil), Record(id: 7, folder: nil)]
        suite.expect(Record.matches(in: distinct).isEmpty, "same names, repeated IDs and missing targets are not duplicates")
        let recents = "/System/Library/CoreServices/Finder.app/Contents/Resources/MyLibraries/myDocuments.cannedSearch"
        let views = [Record(id: 1, folder: Record.location(url: nil, name: recents)),
                     Record(id: 2, folder: Record.location(url: "", name: recents))]
        suite.expect(Record.matches(in: views) == [[1, 2]], "Finder's Recents resource identifies duplicate views")
        suite.expect(Record.location(url: nil, name: "Recents") == nil &&
                     Record.location(url: nil, name: "/tmp/myDocuments.cannedSearch") == nil,
                     "ordinary titles cannot impersonate Recents")
        var reads = 0
        let delayed = try? FinderDuplicateEngine.verify(groups: [[1, 2, 3]]) {
            reads += 1
            return reads == 1 ? [1, 2] : [1]
        }
        suite.expect(delayed == 2 && reads == 2, "recheck a stale Finder reply without resending close")
        let timeout = NSError(domain: NSOSStatusErrorDomain, code: -1712)
        let late = try? FinderDuplicateEngine.verify(groups: [[1, 2]], closeError: timeout) { [1] }
        suite.expect(late == 1, "confirmed closure takes priority over a timeout")
        let partial = try? FinderDuplicateEngine.verify(groups: [[1, 2, 3]]) { [1, 2] }
        suite.expect(partial == 1, "only verified closures count")
        let missing = try? FinderDuplicateEngine.verify(groups: [[1, 2]]) { [] }
        suite.expect(missing == nil, "missing keeper cannot be reported as success")
        for language in AppLanguage.allCases {
            let text = FeatureStrings.finderDedupe(language)
            suite.expect(!text.automatic.isEmpty && text.closed.contains("%d"), "localized Finder controls and count")
        }
    }
}
