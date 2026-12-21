// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Security

enum PasswordVaultTests {
    static func run(_ suite: TestSuite) {
        typealias Entry = PasswordVaultEntry
        let messy = Entry(title: "  ", username: "  alex@example.com ", website: " https://www.Example.com/login?x=1 ",
                          notes: String(repeating: "n", count: Entry.maximumNotesLength + 10))
        let clean = messy.normalized
        suite.expect(clean.username == "alex@example.com" && clean.website == "https://www.Example.com/login?x=1"
                && clean.title == "example.com" && clean.notes.count == Entry.maximumNotesLength,
               "a login is trimmed, bounded, and named after its website when it has no title")
        suite.expect(Entry(title: "", username: "root").normalized.title == "root"
                && Entry(title: String(repeating: "t", count: 5_000)).normalized.title.count == Entry.maximumFieldLength,
               "a login without title or website takes the user name, and every field has a limit")
        suite.expect(Entry.host(of: "HTTPS://www.github.com:443/org?tab=1") == "github.com"
                && Entry.host(of: "mail.google.com/u/0") == "mail.google.com" && Entry.host(of: "") == "",
               "a website reads as its host, without scheme, www, port or path")
        let github = Entry(title: "GitHub", username: "batraktar", website: "https://github.com")
        suite.expect(github.matches("git") && github.matches("GITHUB batr") && github.matches("github.com")
                && github.matches("") && !github.matches("gitlab") && !github.matches("git lab"),
               "every typed word has to appear in the title, the user name or the website")
        let sorted = PasswordVaultOrdering.sorted([Entry(title: "zoom"), Entry(title: "Apple", username: "b"),
                                                   Entry(title: "apple", username: "a")])
        suite.expect(sorted.map(\.title) == ["apple", "Apple", "zoom"] && sorted.first?.username == "a",
               "the list reads by title, then by user name, ignoring letter case")

        let service = "com.vorssaint.tests.vault"
        let entry = Entry(title: "Bank", username: "me", website: "bank.example", notes: "card 2")
        let attributes = try? PasswordVault.attributes(for: entry)
        var stored = attributes ?? [:]
        stored[kSecAttrAccount as String] = entry.id.uuidString
        suite.expect(PasswordVault.entry(fromAttributes: stored) == entry
                && stored[kSecValueData as String] == nil
                && (stored[kSecAttrLabel as String] as? String) == "Bank",
               "a login's details travel in its Keychain item beside, never inside, the secret")
        stored[kSecAttrAccount as String] = UUID().uuidString
        suite.expect(PasswordVault.entry(fromAttributes: stored) == nil
                && PasswordVault.entry(fromAttributes: [kSecAttrGeneric as String: Data("{".utf8)]) == nil,
               "an item whose details name another login, or cannot be read, is left out")
        let query = PasswordVault.itemQuery(id: entry.id, service: service)
        suite.expect((query[kSecAttrService as String] as? String) == service
                && (query[kSecAttrAccount as String] as? String) == entry.id.uuidString
                && (query[kSecClass as String] as? String) == (kSecClassGenericPassword as String),
               "one generic password per login, under the app's own service")
        suite.expect(PasswordVault.service.hasSuffix(".passwords"),
               "each build keeps its logins under its own bundle identifier")

        typealias Lock = PasswordVaultLock
        suite.expect(!Lock.isOpen(unlockedAt: nil, now: 100)
                && Lock.isOpen(unlockedAt: 100, now: 100 + Lock.unlockWindow - 1)
                && !Lock.isOpen(unlockedAt: 100, now: 100 + Lock.unlockWindow)
                && !Lock.isOpen(unlockedAt: 100, now: 50),
               "one unlock lasts five minutes and a clock that went back locks again")
        let lock = Lock.shared
        lock.lock()
        var heard = 0
        let listener = NotificationCenter.default.addObserver(forName: Lock.didLock, object: lock, queue: nil) { _ in heard += 1 }
        let stale = lock.generation
        lock.lock()
        let staleOpened = lock.finish(attempt: stale, success: true)
        suite.expect(!staleOpened && !lock.isUnlocked && heard == 1,
               "a Touch ID answer that arrives after a lock opens nothing, and the lock is announced")
        let fresh = lock.generation
        let freshOpened = lock.finish(attempt: fresh, success: true)
        suite.expect(freshOpened && lock.isUnlocked && !lock.finish(attempt: fresh, success: false),
               "an answer with no lock in between opens the vault")
        lock.lock()
        NotificationCenter.default.removeObserver(listener)
        suite.expect(!lock.isUnlocked && heard == 2, "locking closes the vault again")

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.passwordVault(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == 27
                    && values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\u{2014}") }
                    && strings.copyPassword != strings.copyUsername && strings.reveal != strings.hide,
                   "the password manager speaks \(language.rawValue)")
        }
    }
}
