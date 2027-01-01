// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

enum DarkModeKeyMapping {
    typealias Entry = [String: UInt64]

    static let property = "UserKeyMapping"
    private static let sourceKey = "HIDKeyboardModifierMappingSrc"
    private static let destinationKey = "HIDKeyboardModifierMappingDst"

    // Generic Desktop System Do Not Disturb to Keyboard F20.
    static let source: UInt64 = 0x10000009B
    static let destination: UInt64 = 0x70000006F
    static let entry = [sourceKey: source, destinationKey: destination]

    static func enabling(in mappings: [Entry], ownsMapping: Bool) -> [Entry]? {
        let preserved = ownsMapping ? removingOwnedEntry(from: mappings) : mappings
        guard !preserved.contains(where: {
            $0[sourceKey] == source || $0[sourceKey] == destination || $0[destinationKey] == destination
        }) else { return nil }
        return preserved + [entry]
    }

    static func matches(_ lhs: [Entry], _ rhs: [Entry]) -> Bool {
        lhs.count == rhs.count && lhs.allSatisfy(rhs.contains) && rhs.allSatisfy(lhs.contains)
    }

    static func removingOwnedEntry(from mappings: [Entry]) -> [Entry] {
        mappings.filter { $0 != entry }
    }
}
