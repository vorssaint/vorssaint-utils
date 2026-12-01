// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum WallpaperFolderRole: CaseIterable, Hashable {
    case gallery
    case light
    case dark

    init(_ appearance: WallpaperAppearance) {
        self = appearance == .light ? .light : .dark
    }

    var appearance: WallpaperAppearance? {
        switch self {
        case .gallery: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct WallpaperFolderAssignment: Equatable, Identifiable {
    enum ID: Hashable {
        case path(String)
        case unresolved(Data)
    }

    struct Source {
        let bookmark: Data
        let url: URL?
        let isReachable: Bool
    }

    let id: ID
    let url: URL?
    private(set) var isReachable: Bool
    private var bookmarks: [WallpaperFolderRole: [Data]]

    func includes(_ role: WallpaperFolderRole) -> Bool {
        bookmarks[role]?.isEmpty == false
    }

    func updating(_ current: [Data], for role: WallpaperFolderRole, included: Bool) -> [Data] {
        guard includes(role) != included else { return current }
        if included {
            // Reuse the original grant when the folder is assigned elsewhere.
            guard let bookmark = WallpaperFolderRole.allCases.lazy.compactMap({ bookmarks[$0]?.first }).first,
                  !current.contains(bookmark)
            else { return current }
            return current + [bookmark]
        }
        let removed = Set(bookmarks[role] ?? [])
        return current.filter { !removed.contains($0) }
    }

    static func grouped(_ sources: [WallpaperFolderRole: [Source]]) -> [Self] {
        var rows: [Self] = []
        var indexes: [ID: Int] = [:]
        for role in WallpaperFolderRole.allCases {
            for source in sources[role] ?? [] {
                let id = source.url.map { ID.path($0.standardizedFileURL.path) } ?? .unresolved(source.bookmark)
                if let index = indexes[id] {
                    rows[index].bookmarks[role, default: []].append(source.bookmark)
                    rows[index].isReachable = rows[index].isReachable || source.isReachable
                } else {
                    indexes[id] = rows.count
                    rows.append(Self(id: id, url: source.url, isReachable: source.isReachable,
                                     bookmarks: [role: [source.bookmark]]))
                }
            }
        }
        // Keep a folder in the same position while its assignments change.
        return rows.sorted { first, second in
            guard let firstURL = first.url else { return false }
            guard let secondURL = second.url else { return true }
            let order = firstURL.lastPathComponent.localizedStandardCompare(secondURL.lastPathComponent)
            if order == .orderedSame { return firstURL.path < secondURL.path }
            return order == .orderedAscending
        }
    }
}
