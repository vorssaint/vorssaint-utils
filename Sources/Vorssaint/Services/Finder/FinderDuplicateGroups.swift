// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A Finder scripting record can represent a tab. A match is evidence of
/// repeated folder targets, never permission to close the containing window.
struct FinderFolderRecord: Equatable {
    let id: Int
    let folder: URL?

    static func location(url: String?, name: String?) -> URL? {
        if let url, let file = URL(string: url), file.isFileURL, (file.host ?? "").isEmpty {
            return file
        }
        // Recents has no target URL. Only recognize Finder's own canned
        // searches by their full resource path, never a generic window title.
        let root = "/System/Library/CoreServices/Finder.app/Contents/Resources/MyLibraries/"
        guard let name, name.hasPrefix(root), name.hasSuffix(".cannedSearch"),
              !name.dropFirst(root.count).contains("/") else { return nil }
        return URL(fileURLWithPath: name, isDirectory: true)
    }

    static func matches(in records: [Self], existing: Set<Int>? = nil) -> [[Int]] {
        var groups: [Data: [Int]] = [:]
        var seen = Set<Int>()
        for record in records {
            guard seen.insert(record.id).inserted,
                  let folder = record.folder, folder.isFileURL,
                  (folder.host ?? "").isEmpty,
                  folder.path.hasPrefix("/") else { continue }
            // Preserve case and Unicode bytes. Don't resolve links or touch network disks.
            groups[Data(folder.path.utf8), default: []].append(record.id)
        }
        return groups.values.compactMap { ids -> [Int]? in
            guard ids.count > 1 else { return nil }
            guard let existing else { return ids }
            // Automatic mode protects every pre-existing window. When several
            // arrive together, keep the first one in Finder order.
            let keeper = ids.first(where: existing.contains) ?? ids[0]
            let extras = ids.filter { $0 != keeper && !existing.contains($0) }
            return extras.isEmpty ? nil : [keeper] + extras
        }.sorted { $0[0] < $1[0] }
    }
}
