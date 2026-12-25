// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum FeatureCatalogLayout: String, CaseIterable, Identifiable {
    case cards
    case list

    var id: Self { self }
    var symbolName: String { self == .cards ? "square.grid.2x2" : "list.bullet" }
}

enum FeatureCatalogStatusFilter: String, CaseIterable, Identifiable {
    case all
    case installed
    case notInstalled
    case enabled

    var id: Self { self }
}

enum FeatureCatalogSortOrder: String, CaseIterable, Identifiable {
    case defaultOrder
    case name
    case installedFirst

    var id: Self { self }
}

enum FeatureCatalogQuery {
    static func filter(_ features: [AppFeature],
                       text query: String,
                       category: FeatureGroup?,
                       status: FeatureCatalogStatusFilter,
                       searchTerms: (AppFeature) -> String,
                       isInstalled: (AppFeature) -> Bool,
                       isEnabled: (AppFeature) -> Bool) -> [AppFeature] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return features.filter { feature in
            guard category == nil || feature.group == category else { return false }
            switch status {
            case .all: break
            case .installed where !isInstalled(feature): return false
            case .notInstalled where isInstalled(feature): return false
            case .enabled where !isEnabled(feature): return false
            default: break
            }
            guard !normalizedQuery.isEmpty else { return true }
            let terms = searchTerms(feature)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            return terms.localizedStandardContains(normalizedQuery)
        }
    }

    static func sort(_ features: [AppFeature],
                     by order: FeatureCatalogSortOrder,
                     isInstalled: (AppFeature) -> Bool,
                     title: (AppFeature) -> String) -> [AppFeature] {
        switch order {
        case .defaultOrder:
            return features
        case .name:
            return features.sorted {
                title($0).localizedStandardCompare(title($1)) == .orderedAscending
            }
        case .installedFirst:
            return features.sorted {
                if isInstalled($0) != isInstalled($1) { return isInstalled($0) }
                return title($0).localizedStandardCompare(title($1)) == .orderedAscending
            }
        }
    }
}

