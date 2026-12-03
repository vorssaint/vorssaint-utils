// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// An app can be limited to the senders whose notifications reach the island,
/// such as a few chats of a messenger. Each listed app keeps its names as one
/// string with a name per line, the way the list is edited. A banner from a
/// listed app reaches the island only when its title or subtitle, where
/// messengers put the chat and the person, is one of those names. A listed app
/// with no names stays out of the island. Apps that are not listed, and banners
/// whose app cannot be told, are not affected.
enum NotchNotificationSenderFilter {
    /// Bounds what a backup or a long paste can keep in memory.
    static let maximumNames = 200
    static let maximumNameLength = 256
    static let maximumStoredLength = 20_000

    /// The names as the banner shows them, one per line. Blank lines and
    /// repeats are dropped; nothing else is rewritten.
    static func names(from stored: String) -> [String] {
        var result: [String] = []
        for line in stored.prefix(maximumStoredLength).split(whereSeparator: \.isNewline) {
            let name = normalized(String(line))
            guard !name.isEmpty, name.utf8.count <= maximumNameLength,
                  !result.contains(where: { same($0, name) }) else { continue }
            result.append(name)
            if result.count == maximumNames { break }
        }
        return result
    }

    /// Stored as [bundle identifier: names, one per line]. Anything else, as
    /// from a damaged backup, is ignored rather than treated as an empty list,
    /// which would keep that app out of the island.
    static func rules(storedValue: [String: Any]?) -> [String: [String]] {
        var rules: [String: [String]] = [:]
        for (identifier, value) in storedValue ?? [:] {
            guard !identifier.isEmpty, identifier.utf8.count <= 255,
                  identifier == identifier.trimmingCharacters(in: .whitespacesAndNewlines),
                  let text = value as? String else { continue }
            rules[identifier] = names(from: text)
        }
        return rules
    }

    static func rules(in defaults: UserDefaults = .standard) -> [String: [String]] {
        rules(storedValue: defaults.dictionary(forKey: DefaultsKey.notchNotificationSenders))
    }

    static func admits(_ content: NotchNotificationContent, from bundleIdentifier: String?,
                       rules: [String: [String]]) -> Bool {
        guard let bundleIdentifier, let names = rules[bundleIdentifier] else { return true }
        let senders = [content.title, content.subtitle].map(normalized).filter { !$0.isEmpty }
        return senders.contains { sender in names.contains { same($0, sender) } }
    }

    /// Banners the list keeps out of the island leave the screen too only on
    /// request, and only where the island already hides the ones it shows.
    static func hidesLeftOut(in defaults: UserDefaults = .standard) -> Bool {
        NotchNotificationSupport.dismissesNative(in: defaults)
            && defaults.bool(forKey: DefaultsKey.notchNotificationHideOtherSenders)
    }

    /// Bidirectional marks that some apps wrap around names are not part of
    /// the name someone types.
    private static func normalized(_ value: String) -> String {
        let scalars = value.unicodeScalars.filter {
            ![0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069].contains($0.value)
        }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Letter case and full-width forms differ between how a name is typed
    /// and how an app shows it. Accents do not: they tell names apart.
    private static func same(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
    }
}
