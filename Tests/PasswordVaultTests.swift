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

        // RFC 6238, appendix B.
        let seed = "12345678901234567890"
        let sha1 = OneTimeCode(secret: Data(seed.utf8), digits: 8)
        let sha256 = OneTimeCode(secret: Data("12345678901234567890123456789012".utf8), digits: 8, algorithm: .sha256)
        let sha512 = OneTimeCode(secret: Data((seed + seed + seed + "1234").utf8), digits: 8, algorithm: .sha512)
        func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }
        suite.expect(sha1.code(at: at(59)) == "94287082" && sha1.code(at: at(1_111_111_109)) == "07081804"
                && sha256.code(at: at(59)) == "46119246" && sha512.code(at: at(59)) == "90693936"
                && sha1.code(at: at(20_000_000_000)) == "65353130",
               "codes match the RFC 6238 reference values")
        suite.expect(sha1.secondsLeft(at: at(0)) == 30 && sha1.secondsLeft(at: at(29)) == 1
                && sha1.secondsLeft(at: at(30)) == 30,
               "a code counts down its period and starts over")
        let key = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        suite.expect(OneTimeCode.parse("gezd gnbv-gy3t qojq gezd gnbv gy3t qojq") == OneTimeCode(secret: Data(seed.utf8))
                && OneTimeCode.parse(key + "====") == OneTimeCode(secret: Data(seed.utf8)),
               "a setup key reads in any case, grouped or padded")
        suite.expect(OneTimeCode.parse("otpauth://totp/Acme:me?secret=\(key)&digits=8&period=60&algorithm=sha256")
                == OneTimeCode(secret: Data(seed.utf8), digits: 8, period: 60, algorithm: .sha256),
               "an otpauth link carries its digits, period and algorithm")
        suite.expect(["", "GEZDGNBV", "not a key!", key + "1", "otpauth://hotp/a?secret=\(key)&counter=1",
                      "otpauth://totp/a", "otpauth://totp/a?secret=\(key)&digits=12",
                      "otpauth://totp/a?secret=\(key)&period=0", "otpauth://totp/a?secret=\(key)&algorithm=MD5"]
                .allSatisfy { OneTimeCode.parse($0) == nil },
               "short, mistyped, counter-based and unsupported keys are refused")
        var older = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(entry))) as? [String: Any] ?? [:]
        older["hasCode"] = nil
        let decoded = (try? JSONSerialization.data(withJSONObject: older))
            .flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
        suite.expect(decoded == entry && PasswordVault.codeService != PasswordVault.service,
               "a login saved before authenticator keys still reads, and keys sit apart from passwords")

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.passwordVault(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == 32
                    && values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\u{2014}") }
                    && strings.copyPassword != strings.copyUsername && strings.reveal != strings.hide,
                   "the password manager speaks \(language.rawValue)")
        }
    }
}
