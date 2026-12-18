// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A random password from the bar (issue #2407). Typing "password", or the
/// word in the bar's language, with an optional length gives one row whose
/// Return copies it. Everything stays on this Mac: the characters come from
/// the system's cryptographically secure generator, and the copy carries the
/// mark that keeps it out of every clipboard history, this app's included.
enum CommandBarPasswords {
    struct Options: Equatable {
        var length = CommandBarPasswords.defaultLength
        var uppercase = true
        var digits = true
        var symbols = true
    }

    static let lengthRange = 8...128
    static let defaultLength = 20
    /// The words that ask for a password whatever the bar's language is.
    static let englishKeywords = ["password", "pwd"]

    static let lowercase = Array("abcdefghijklmnopqrstuvwxyz")
    static let uppercaseLetters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    static let digitCharacters = Array("0123456789")
    /// Symbols most sign-up forms accept; quotes, backslash and spaces are
    /// left out because they break pasting into shells and config files.
    static let symbolCharacters = Array("!@#$%^&*()-_=+[]{}:;,.?/~")

    /// The length asked for, nil when the query is not a request for a
    /// password. A typed keyword may be cut short ("pass") once it has four
    /// letters, so the row appears before the word is finished; zero means
    /// no length was typed.
    static func requestedLength(in query: String, keywords: [String]) -> Int? {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first, words.count <= 2 else { return nil }
        let typed = first.count >= 4 || keywords.contains(first)
        guard typed, keywords.contains(where: { $0.lowercased().hasPrefix(first) }) else { return nil }
        guard words.count == 2 else { return 0 }
        guard let number = Int(words[1]), number > 0 else { return nil }
        return number
    }

    static func clampedLength(_ length: Int) -> Int {
        min(max(length, lengthRange.lowerBound), lengthRange.upperBound)
    }

    /// One character from every class that is on, the rest from all of them,
    /// shuffled, so a form that asks for "a digit and a symbol" accepts it.
    static func generate<Generator: RandomNumberGenerator>(_ options: Options,
                                                           using generator: inout Generator) -> String {
        var classes = [lowercase]
        if options.uppercase { classes.append(uppercaseLetters) }
        if options.digits { classes.append(digitCharacters) }
        if options.symbols { classes.append(symbolCharacters) }
        let pool = classes.flatMap { $0 }
        let length = clampedLength(options.length)
        var characters = classes.map { $0.randomElement(using: &generator)! }
        while characters.count < length { characters.append(pool.randomElement(using: &generator)!) }
        characters.shuffle(using: &generator)
        return String(characters)
    }

    static func generate(_ options: Options) -> String {
        var generator = SystemRandomNumberGenerator()
        return generate(options, using: &generator)
    }

    static func options(in defaults: UserDefaults = .standard) -> Options {
        let stored = defaults.integer(forKey: DefaultsKey.commandBarPasswordLength)
        return Options(length: stored > 0 ? clampedLength(stored) : defaultLength,
                       uppercase: defaults.bool(forKey: DefaultsKey.commandBarPasswordUppercase),
                       digits: defaults.bool(forKey: DefaultsKey.commandBarPasswordDigits),
                       symbols: defaults.bool(forKey: DefaultsKey.commandBarPasswordSymbols))
    }

    /// The same query keeps the same password while the list redraws, so the
    /// row never changes under the pointer. A new query, a query that is not
    /// a password request, a copy, or closing the bar makes the next one fresh.
    private static var shown: (query: String, options: Options, password: String)?

    static func password(for query: String, options: Options) -> String {
        if let shown, shown.query == query, shown.options == options { return shown.password }
        let password = generate(options)
        shown = (query, options, password)
        return password
    }

    static func forgetShown() { shown = nil }
}
