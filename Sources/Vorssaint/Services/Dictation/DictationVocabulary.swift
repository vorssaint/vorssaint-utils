// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The custom dictionary: the user's own words, names and jargon. The engines
/// get the terms as a recognition hint, the corrector gets them in its
/// instructions, and `apply` rewrites the final text so a known mishearing
/// always comes out spelled the user's way.
enum DictationVocabulary {
    static let maximumTextLength = 60
    /// Apple's contextual strings work best as a short list of phrases.
    static let maximumHintTerms = 100
    static let maximumInstructionCharacters = 1_200

    // MARK: Storage

    /// Single-line, trimmed and de-duplicated (case-insensitively); empty terms
    /// and variants, and variants equal to their own term, are dropped.
    static func cleaned(_ entries: [DictationVocabularyEntry]) -> [DictationVocabularyEntry] {
        var seenTerms = Set<String>()
        return entries.compactMap { entry in
            let term = singleLine(entry.term)
            guard !term.isEmpty, seenTerms.insert(term.lowercased()).inserted else { return nil }
            var seen: Set<String> = [term.lowercased()]
            let soundsLike = entry.soundsLike.map(singleLine).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            return DictationVocabularyEntry(term: term, soundsLike: soundsLike)
        }
    }

    static func decode(_ json: String?) -> [DictationVocabularyEntry] {
        guard let data = json?.data(using: .utf8),
              let entries = try? JSONDecoder().decode([DictationVocabularyEntry].self, from: data) else { return [] }
        return cleaned(entries)
    }

    static func encode(_ entries: [DictationVocabularyEntry]) -> String {
        (try? JSONEncoder().encode(cleaned(entries))).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    /// "vor saint, four saint" → ["vor saint", "four saint"].
    static func variants(from text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "，" || $0 == "、" || $0.isNewline })
            .map { singleLine(String($0)) }.filter { !$0.isEmpty }
    }

    static func variantsText(_ variants: [String]) -> String { variants.joined(separator: ", ") }

    // MARK: Engine and corrector hints

    static func hintTerms(_ entries: [DictationVocabularyEntry]) -> [String] {
        Array(cleaned(entries).map(\.term).prefix(maximumHintTerms))
    }

    /// Lines for the correction model's instructions; empty without terms.
    static func instructionLines(_ entries: [DictationVocabularyEntry]) -> [String] {
        var lines: [String] = [], used = 0
        for entry in cleaned(entries) {
            let line = entry.soundsLike.isEmpty ? "- \(entry.term)"
                : "- \(entry.term) (may be transcribed as: \(variantsText(entry.soundsLike)))"
            used += line.count + 1
            guard used <= maximumInstructionCharacters else { break }
            lines.append(line)
        }
        guard !lines.isEmpty else { return [] }
        return ["The speaker's own dictionary. When the speaker means one of these words, write it exactly as spelled here "
            + "and never change, translate or split it:"] + lines
    }

    // MARK: Post-processing

    /// Replaces each "sounds like" variant with its term and fixes the case of
    /// exact term matches. Case-insensitive, whole words only (letters next to
    /// a match stop it), longest phrases first, in a single pass so a
    /// replacement is never rewritten again. Deterministic and pure.
    static func apply(_ entries: [DictationVocabularyEntry], to text: String) -> String {
        let entries = cleaned(entries)
        guard !entries.isEmpty, !text.isEmpty else { return text }
        var seen = Set<String>(), rules: [(spoken: String, term: String)] = []
        // Terms first: a word that is a term stays that term even if another entry lists it as a variant.
        for (spoken, term) in entries.map({ ($0.term, $0.term) }) + entries.flatMap({ e in e.soundsLike.map { ($0, e.term) } })
        where seen.insert(spoken.lowercased()).inserted {
            rules.append((spoken, term))
        }
        rules.sort { $0.spoken.count > $1.spoken.count } // stable: equal lengths keep their order
        let pattern = rules.map { "(" + wholeWordPattern($0.spoken) + ")" }.joined(separator: "|")
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }

        let source = text as NSString
        var result = "", cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            guard let group = (1...rules.count).first(where: { match.range(at: $0).location != NSNotFound }) else { continue }
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            result += rules[group - 1].term
            cursor = NSMaxRange(match.range)
        }
        return result + source.substring(from: cursor)
    }

    private static func wholeWordPattern(_ phrase: String) -> String {
        let body = phrase.split(whereSeparator: \.isWhitespace)
            .map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+")
        // Scripts written without spaces (Chinese, Japanese, Thai) have no word edges to require.
        let edge: (Character?) -> Bool = { c in c.map { ($0.isLetter || $0.isNumber) && !$0.isUnspacedScript } ?? false }
        return (edge(phrase.first) ? "(?<![\\p{L}\\p{N}\\p{M}])" : "") + body + (edge(phrase.last) ? "(?![\\p{L}\\p{N}\\p{M}])" : "")
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
            .prefix(maximumTextLength).trimmingCharacters(in: .whitespaces)
    }
}
