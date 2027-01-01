// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A list the person made, saved as one JSON array. Decoding the array
/// outright lets a single entry this build cannot read (one a newer build
/// wrote, for example) turn the whole list into an empty one, which the next
/// save then writes over the original.
enum SavedList {
    private struct Entry<Item: Decodable>: Decodable {
        let value: Item?

        init(from decoder: Decoder) throws {
            value = try? Item(from: decoder)
        }
    }

    /// The entries this build can read, and whether that was all of them.
    /// Nil when the data is not a list at all.
    static func decode<Item: Decodable>(_ type: Item.Type,
                                        from data: Data) -> (items: [Item], isWhole: Bool)? {
        guard let entries = try? JSONDecoder().decode([Entry<Item>].self, from: data) else { return nil }
        let items = entries.compactMap(\.value)
        return (items, items.count == entries.count)
    }

    /// The raw JSON of the entries `decode` left out.
    static func unreadable<Item: Decodable>(_ type: Item.Type, in data: Data) -> [Any] {
        guard let entries = try? JSONDecoder().decode([Entry<Item>].self, from: data),
              entries.contains(where: { $0.value == nil }),
              let raw = (try? JSONSerialization.jsonObject(with: data)) as? [Any],
              raw.count == entries.count
        else { return [] }
        return zip(raw, entries).filter { $0.1.value == nil }.map(\.0)
    }

    /// Encodes `items` followed by the entries of `stored` this build cannot
    /// read, untouched, so they are still there for the build that can.
    static func encode<Item: Codable>(_ items: [Item], keepingUnreadableFrom stored: Data?) -> Data? {
        guard let encoded = try? JSONEncoder().encode(items) else { return nil }
        let kept = stored.map { unreadable(Item.self, in: $0) } ?? []
        guard !kept.isEmpty else { return encoded }
        guard let readable = (try? JSONSerialization.jsonObject(with: encoded)) as? [Any] else { return nil }
        return try? JSONSerialization.data(withJSONObject: readable + kept)
    }
}
