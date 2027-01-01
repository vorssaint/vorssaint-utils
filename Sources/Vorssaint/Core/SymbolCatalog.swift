// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Every SF Symbol this version of macOS has, with the words Apple files them
/// under, read from the system's own list so it never offers an icon the Mac
/// cannot draw. Without that list the given suggestions are the catalog.
struct SymbolCatalog {
    struct Entry: Equatable {
        let name: String
        /// Lowercased words of the name, then Apple's keywords.
        let nameWords: [String]
        let keywords: [String]
    }

    let entries: [Entry]

    private static let resources = URL(fileURLWithPath:
        "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources", isDirectory: true)

    /// Reads two property lists, so callers load it once and off the main thread.
    static func system(suggested: [String]) -> SymbolCatalog {
        func list<T: Decodable>(_ name: String, as type: T.Type) -> T? {
            guard let data = try? Data(contentsOf: resources.appendingPathComponent(name)) else { return nil }
            return try? PropertyListDecoder().decode(type, from: data)
        }
        return SymbolCatalog(suggested: suggested,
                             names: list("symbol_order.plist", as: [String].self) ?? [],
                             keywords: list("symbol_search.plist", as: [String: [String]].self) ?? [:])
    }

    /// Suggestions lead, in their order; the rest follow in Apple's, but for
    /// the hundreds of numbered ones it starts with, which close the list.
    init(suggested: [String], names: [String], keywords: [String: [String]]) {
        let known = Set(names)
        var seen = Set<String>()
        let own = names.filter { !Self.isScriptVariant($0, of: known) }
        func numbered(_ name: String) -> Bool { name.first?.isNumber == true }
        entries = (suggested + own.filter { !numbered($0) } + own.filter(numbered)).compactMap { name in
            guard seen.insert(name).inserted else { return nil }
            return Entry(name: name, nameWords: name.lowercased().split(separator: ".").map(String.init),
                         keywords: (keywords[name] ?? []).map { $0.lowercased() })
        }
    }

    private static let scripts: Set<String> = [
        "ar", "bn", "el", "gu", "he", "hi", "ja", "km", "kn", "ko", "ml", "mni", "mr", "my",
        "or", "pa", "rtl", "ru", "sat", "si", "ta", "te", "th", "zh"
    ]

    /// `character.book.closed.ar` is `character.book.closed` drawn for another
    /// script, which macOS picks by itself.
    static func isScriptVariant(_ name: String, of known: Set<String>) -> Bool {
        let parts = name.split(separator: ".").map(String.init)
        return parts.indices.dropFirst().contains { index in
            guard scripts.contains(parts[index]) else { return false }
            var base = parts
            base.remove(at: index)
            return known.contains(base.joined(separator: "."))
        }
    }

    /// Every typed word must begin a word of the name or a keyword. Matches by
    /// name come first, since that is what the icon shows.
    func matches(_ query: String) -> [String] {
        let words = query.lowercased().split { $0.isWhitespace || $0 == "." }.map(String.init)
        guard !words.isEmpty else { return entries.map(\.name) }
        var byName: [String] = [], byKeyword: [String] = []
        for entry in entries {
            if words.allSatisfy({ word in entry.nameWords.contains { $0.hasPrefix(word) } }) {
                byName.append(entry.name)
            } else if words.allSatisfy({ word in
                entry.nameWords.contains { $0.hasPrefix(word) }
                    || entry.keywords.contains { $0.split(separator: " ").contains { $0.hasPrefix(word) } }
            }) {
                byKeyword.append(entry.name)
            }
        }
        return byName + byKeyword
    }
}
