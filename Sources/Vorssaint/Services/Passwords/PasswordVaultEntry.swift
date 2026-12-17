// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One saved login. Only the password is a secret; the rest is what the list
/// and the bar show, kept beside it in the same Keychain item so nothing
/// about the logins ever lands in preferences or a settings backup.
struct PasswordVaultEntry: Codable, Equatable, Identifiable {
    var id: UUID
    var title: String
    var username: String
    var website: String
    var notes: String
    var modified: Date
    /// Set when the login also has an authenticator key in the Keychain.
    /// Optional, so logins saved before the field still read.
    var hasCode: Bool?

    init(id: UUID = UUID(), title: String, username: String = "", website: String = "",
         notes: String = "", modified: Date = Date()) {
        self.id = id
        self.title = title
        self.username = username
        self.website = website
        self.notes = notes
        self.modified = modified
    }

    static let maximumFieldLength = 2_048
    static let maximumNotesLength = 10_000
    static let maximumPasswordLength = 1_024

    /// Trimmed and bounded, so a paste or an imported item cannot grow the
    /// Keychain item without limit. A title falls back to the website or the
    /// user name, so every row has something to be found by.
    var normalized: PasswordVaultEntry {
        func field(_ value: String, _ limit: Int = Self.maximumFieldLength) -> String {
            String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
        }
        var entry = self
        entry.username = field(username)
        entry.website = field(website)
        entry.notes = String(notes.prefix(Self.maximumNotesLength))
        let title = field(title)
        entry.title = title.isEmpty ? (entry.website.isEmpty ? entry.username : Self.host(of: entry.website)) : title
        return entry
    }

    /// What a website field names, without scheme, "www." or path, for the
    /// title and for matching what was typed in the bar.
    static func host(of website: String) -> String {
        var value = website.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = value.range(of: "://") { value = String(value[range.upperBound...]) }
        if value.hasPrefix("www.") { value.removeFirst(4) }
        return String(value.prefix { $0 != "/" && $0 != "?" && $0 != "#" && $0 != ":" })
    }

    /// Every word typed has to appear in the title, user name or website.
    func matches(_ query: String) -> Bool {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let haystack = [title, username, Self.host(of: website)].joined(separator: " ").lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }
}

/// The list as people read it: by title, then by user name.
enum PasswordVaultOrdering {
    static func sorted(_ entries: [PasswordVaultEntry]) -> [PasswordVaultEntry] {
        entries.sorted {
            let byTitle = $0.title.localizedCaseInsensitiveCompare($1.title)
            if byTitle != .orderedSame { return byTitle == .orderedAscending }
            let byUser = $0.username.localizedCaseInsensitiveCompare($1.username)
            return byUser == .orderedSame ? $0.id.uuidString < $1.id.uuidString : byUser == .orderedAscending
        }
    }
}
