// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreServices
import Foundation

/// Looking a word up in the dictionaries the Mac already ships.
///
/// Everything here is local: Dictionary Services reads the installed
/// dictionaries on disk, and Dictionary.app is asked to open the same word by
/// the address it advertises. Nothing is sent anywhere, so the bar gains a
/// dictionary without gaining a network request or a permission.
///
/// The pieces that do not need a dictionary — which word was typed, what an
/// answer looks like once it arrives, where Dictionary.app is pointed — are
/// pure and pinned by tests. The one call that reads the dictionaries runs on
/// its own queue: the first one loads them, and the bar must not wait for that.
enum CommandBarDefinition {
    /// One word and what the dictionaries said about it.
    struct Lookup: Equatable {
        let word: String
        /// The definition as shown, or nil when no dictionary knew the word.
        let text: String?
    }

    /// What the definition card is showing right now: still asking, or the
    /// answer the dictionaries gave.
    struct State: Equatable {
        let word: String
        var text: String?
        var isLoading: Bool
    }

    /// A word a dictionary can reasonably be asked about: one line, six
    /// words, sixty-four characters. Longer text is a passage, not a word.
    static let maximumWordLength = 64
    static let maximumWordCount = 6
    /// What the card shows and Return copies, kept to what a person can read
    /// and a pasteboard can carry without turning a definition into a file.
    static let maximumDefinitionLength = 20_000

    /// The names a row answers to for an argument: the whole row title and its
    /// first word, so "Define Word" accepts both "define word serenity" and
    /// "define serenity". One helper for the catalog and its tests alike.
    static func acceptedNames(for title: String) -> [String] {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var names = [trimmed]
        if let first = trimmed.split(whereSeparator: \.isWhitespace).first.map(String.init),
           first != trimmed {
            names.append(first)
        }
        return names
    }

    /// The same names for a row that also answers to another language's title,
    /// without asking the same name twice: the helper the catalog builds and
    /// the tests feed to `word(fromQuery:names:)`.
    static func argumentNames(for titles: [String]) -> [String] {
        var seen = Set<String>()
        return titles.flatMap { acceptedNames(for: $0) }.filter { seen.insert($0).inserted }
    }

    /// The word typed after one of `names`, or nil when there is nothing to
    /// look up.
    ///
    /// The longest name wins, keeping a word that begins like a command out of
    /// the argument. A query that is exactly a name has no argument at all: a
    /// bare "define word" asks for a word instead of looking up "word".
    static func word(fromQuery query: String, names: [String]) -> String? {
        let candidates = names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let foldedQuery = CommandBarSearch.normalized(query)
        guard !candidates.contains(where: { CommandBarSearch.normalized($0) == foldedQuery })
        else { return nil }
        for name in candidates.sorted(by: {
            $0.split(whereSeparator: \.isWhitespace).count
                > $1.split(whereSeparator: \.isWhitespace).count
        }) {
            guard let argument = CommandBarLinks.trailingArgument(query: query, name: name)
            else { continue }
            return normalizedWord(argument)
        }
        return nil
    }

    /// Whether something was typed after one of `names`, even if that
    /// something is not a word a dictionary should be asked about. Lets the
    /// row tell "no argument yet", where it offers the field, from "an
    /// argument it refused", where replacing what was typed would lose it.
    static func hasArgument(query: String, names: [String]) -> Bool {
        let candidates = names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let foldedQuery = CommandBarSearch.normalized(query)
        guard !candidates.contains(where: { CommandBarSearch.normalized($0) == foldedQuery })
        else { return false }
        return candidates.contains { CommandBarLinks.trailingArgument(query: query, name: $0) != nil }
    }

    /// The word as Dictionary Services and Dictionary.app both take it: no
    /// wrapping or doubled spaces. Its case is kept for the card and for
    /// Dictionary.app, where "US" and "Polish" are not the same as "us" and
    /// "polish"; only matching a command's name ignores case.
    static func normalizedWord(_ raw: String) -> String? {
        let collapsed = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty,
              collapsed.count <= maximumWordLength,
              collapsed.split(whereSeparator: \.isWhitespace).count <= maximumWordCount
        else { return nil }
        return collapsed
    }

    /// A look-up ready to show, or nil for an empty or oversized word. The
    /// provider is a parameter so tests never ask the machine's dictionaries.
    static func lookup(_ raw: String,
                       using provider: (String) -> String? = definition(for:)) -> Lookup? {
        guard let word = normalizedWord(raw) else { return nil }
        return Lookup(word: word, text: cleanedDefinition(provider(word)))
    }

    /// What Dictionary Services answers, trimmed but otherwise untouched: the
    /// entries are multi-line and every line has to survive for the text to
    /// stay readable. Nil when the dictionaries know nothing, never an empty
    /// string.
    static func cleanedDefinition(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count > maximumDefinitionLength else { return trimmed }
        let end = trimmed.index(trimmed.startIndex, offsetBy: maximumDefinitionLength)
        return String(trimmed[..<end]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// The definition the Mac's own dictionaries give this word. Entirely
    /// local; no network and no permission.
    static func definition(for word: String) -> String? {
        let range = CFRange(location: 0, length: word.utf16.count)
        guard let answer = DCSCopyTextDefinition(nil, word as CFString, range) else { return nil }
        return cleanedDefinition(answer.takeRetainedValue() as String)
    }

    /// The same look-up, asked on a background queue, because the first call
    /// loads the dictionaries and would freeze the bar on Return. The answer
    /// comes back on the main queue.
    static func lookup(_ raw: String, then completion: @escaping (Lookup?) -> Void) {
        guard let word = normalizedWord(raw) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        lookupQueue.async {
            let result = lookup(word)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static let lookupQueue = DispatchQueue(label: "Vorssaint.DictionaryLookup",
                                                   qos: .userInitiated)

    /// The address Dictionary.app advertises for a word. The scheme escapes
    /// everything that is not unreserved, the way the saved links do, so a
    /// multi-word term stays one address instead of turning into nil.
    static func dictionaryURL(for word: String) -> URL? {
        guard let word = normalizedWord(word) else { return nil }
        return URL(string: "dict://" + CommandBarLinks.escaped(word))
    }
}
