// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation

enum CommandBarExtras {
    /// What the Mac itself can be told to do. Everything below sleep asks
    /// first, in the bar, because losing unsaved work to a search field would
    /// be unforgivable.
    enum PowerAction: String, CaseIterable {
        case sleep, restart, shutDown, logOut

        var symbolName: String {
            switch self {
            case .sleep: return "moon.zzz"
            case .restart: return "arrow.clockwise.circle"
            case .shutDown: return "power"
            case .logOut: return "rectangle.portrait.and.arrow.right"
            }
        }

        /// Sleep is instant and harmless; the rest close everything, so they
        /// are confirmed on the row before anything happens.
        var needsConfirmation: Bool { self != .sleep }

        /// Without "with state saving preference", System Events always saves
        /// state, so windows reopen after login even when the person turned
        /// "Reopen windows when logging back in" off (see SystemEvents.sdef).
        /// "log out" takes no such parameter.
        var appleScript: String? {
            switch self {
            case .sleep: return nil
            case .restart: return "tell application \"System Events\" to restart with state saving preference"
            case .shutDown: return "tell application \"System Events\" to shut down with state saving preference"
            case .logOut: return "tell application \"System Events\" to log out"
            }
        }
    }
}

enum CommandBarClipboardAccess {
    static func canUseHistory(captureEnabled: Bool, hasSavedItems: Bool) -> Bool {
        captureEnabled || hasSavedItems
    }
}

enum CommandBarMenuPath {
    /// The trail to a menu command, from the app name down. Every Mac app
    /// carries a menu named after itself, which made those rows read
    /// "Notes \u{203A} Notes", so a name is never repeated right after itself.
    static func crumb(appName: String, path: [String]) -> String {
        ([appName] + path).reduce(into: [String]()) { trail, name in
            guard !name.isEmpty, trail.last != name else { return }
            trail.append(name)
        }.joined(separator: " \u{203A} ")
    }
}

/// What an empty field shows. Pure, because the ranking, the panel and the
/// tests all need the same answer.
enum CommandBarHome {
    /// Whether an empty field still draws the browse list and its chips. A
    /// category is an explicit drill-in and always shows its rows; a peek is
    /// the person asking for the list anyway.
    static func showsBrowseList(compact: Bool, hasCategory: Bool, isPeeking: Bool) -> Bool {
        hasCategory || isPeeking || !compact
    }

    /// Whether the panel is the field alone, with no divider, list or footer.
    static func isCollapsed(compact: Bool,
                            query: String,
                            hasCategory: Bool,
                            isPeeking: Bool) -> Bool {
        guard compact, !hasCategory, !isPeeking else { return false }
        return query.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// The emoji grid key's state across the syncs that keep it in line with the
/// person's choices. A sync that finds a combination macOS answers without the
/// take-over it needs puts the key down and writes the toggle off; the reason
/// outlives the sync that the toggle's own change causes, so Settings can still
/// say why. Arming the key again, or the person changing or acknowledging the
/// setting, is what retires it.
struct CommandBarEmojiShortcutState: Equatable {
    enum Resolution: Equatable {
        /// The key claims its combination.
        case armed
        /// Nothing is asking for the key: the feature, the emoji source or the
        /// person's toggle is off.
        case off
        /// macOS answers the combination and its take-over was never agreed:
        /// the key stays down and the toggle is written off.
        case switchedOffForTakeOver
    }

    /// True while Settings has a reason to show. Sticky across a sync that
    /// only observes the toggle already off.
    private(set) var switchedOff = false

    mutating func resolve(wanted: Bool, sourceEnabled: Bool, available: Bool,
                          mayArm: Bool) -> Resolution {
        guard available, sourceEnabled, wanted else { return .off }
        guard mayArm else {
            switchedOff = true
            return .switchedOffForTakeOver
        }
        switchedOff = false
        return .armed
    }

    /// The person changed the key or acknowledged the reason: retire it. A sync
    /// that finds the key still unable to arm states it again.
    mutating func acknowledge() {
        switchedOff = false
    }
}

/// Whether a key that opens the bar or its grid is already registered, so the
/// panel has to exist before the first press: a press that arrives first must
/// find a field, not build one while its own keys go to the app in front. App
/// shortcuts launch without the panel and are not part of this.
enum CommandBarPanelPreparation {
    static func needsPanel(fieldKeyIsLive: Bool, gridKeyIsLive: Bool,
                           promptRowKeyIsLive: Bool) -> Bool {
        fieldKeyIsLive || gridKeyIsLive || promptRowKeyIsLive
    }
}

/// The bar can be visible before home has finished preparing, but only the
/// presentation that asked for that work may receive it.
struct CommandBarPresentationLifecycle {
    enum Surface: Equatable {
        case hidden
        case loadingHome(UUID)
        case home(UUID)
    }

    private(set) var surface: Surface = .hidden

    var isLoadingHome: Bool { surface.isLoadingHome }

    mutating func beginHome(_ id: UUID) {
        surface = .loadingHome(id)
    }

    mutating func hide() {
        surface = .hidden
    }

    func acceptsHomeHydration(_ id: UUID, isVisible: Bool) -> Bool {
        isVisible && surface == .loadingHome(id)
    }

    func acceptsHomeUpdates(_ id: UUID, isVisible: Bool) -> Bool {
        isVisible && surface == .home(id)
    }

    /// A shared cache is useful to whichever Home is current when its work
    /// finishes, even when another presentation started that work. A hidden
    /// panel still rejects the accompanying UI refresh.
    func acceptsSharedCacheCompletion(startedBy _: UUID,
                                      currentID: UUID,
                                      isVisible: Bool) -> Bool {
        acceptsHomeUpdates(currentID, isVisible: isVisible)
    }

    @discardableResult
    mutating func completeHomeHydration(_ id: UUID, isVisible: Bool) -> Bool {
        guard acceptsHomeHydration(id, isVisible: isVisible) else { return false }
        surface = .home(id)
        return true
    }

}

/// A shortcut that needs the panel waits for Home's deferred hydration before
/// it enters confirmation, argument or setup mode. Its presentation id keeps
/// a close or newer opening from running yesterday's request.
struct CommandBarDeferredRowShortcut {
    private var pending: (presentationID: UUID, stableKey: String)?

    mutating func schedule(_ stableKey: String, for presentationID: UUID) {
        pending = (presentationID, stableKey)
    }

    mutating func cancel() {
        pending = nil
    }

    func key(for presentationID: UUID) -> String? {
        pending?.presentationID == presentationID ? pending?.stableKey : nil
    }

    mutating func take(for presentationID: UUID) -> String? {
        guard pending?.presentationID == presentationID else { return nil }
        defer { pending = nil }
        return pending?.stableKey
    }
}

private extension CommandBarPresentationLifecycle.Surface {
    var isLoadingHome: Bool {
        if case .loadingHome = self { return true }
        return false
    }
}

/// One searchable row offered to the command bar's ranking pass. `boost`
/// carries whatever the caller wants to privilege (usage, pinning) so the
/// ranking itself stays a pure function of text.
struct CommandBarCandidate {
    let index: Int
    /// Already folded, so a long list is not re-folded on every keystroke.
    let normalizedTitle: String
    let normalizedKeywords: String
    /// A deliberate preference, such as an alias or learned query choice,
    /// leads ordinary textual matches.
    let priority: Int
    let boost: Int

    init(index: Int,
         title: String,
         keywords: String = "",
         priority: Int = 0,
         boost: Int = 0) {
        self.init(index: index,
                  normalizedTitle: CommandBarSearch.normalized(title),
                  normalizedKeywords: CommandBarSearch.normalized(keywords),
                  priority: priority,
                  boost: boost)
    }

    init(index: Int,
         normalizedTitle: String,
         normalizedKeywords: String,
         priority: Int = 0,
         boost: Int = 0) {
        self.index = index
        self.normalizedTitle = normalizedTitle
        self.normalizedKeywords = normalizedKeywords
        self.priority = priority
        self.boost = boost
    }
}

/// Pure text matching and ranking for the command bar. The shape follows the
/// clipboard search (fold, tokenize, score, stable ties) so both searches feel
/// like the same app, but typing mistakes must not break this one: a token
/// also matches as an in-order subsequence of a word ("brlho" finds "brilho")
/// and, as a last resort, within one edit of a word ("birlho" too).
enum CommandBarSearch {
    /// A leading colon scopes the global search to emoji. The marker is not
    /// part of the text being matched, so `:fire` finds the same emoji as
    /// `fire` inside the Emoji category.
    static func emojiQuery(from query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(":") else { return nil }
        return String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    /// Case, accent and width differences never matter. Folded without a
    /// locale on purpose: Turkish lowercases a capital I to a dotless one, so
    /// a locale-aware fold would stop "insta" from finding a title that begins
    /// with that letter on a Mac set to Turkish.
    static func normalized(_ value: String) -> String {
        let folded = strippingInvisibles(value)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: nil)
            .lowercased()
        // Splitting on any whitespace — not just the ASCII space — treats the
        // full-width space (U+3000) that some input methods produce the same
        // as the half-width one, so "bd　123" folds like "bd 123".
        return folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Drops the characters that take up no space and that nobody can type:
    /// direction marks, zero-width joiners, soft hyphens. At least one widely
    /// installed app carries a left-to-right mark in front of its name, and a
    /// single invisible character was enough to stop the app from being an
    /// exact match for its own name and sink it below everything else.
    static func strippingInvisibles(_ value: String) -> String {
        guard value.unicodeScalars.contains(where: isInvisible) else { return value }
        return String(String.UnicodeScalarView(value.unicodeScalars.filter { !isInvisible($0) }))
    }

    /// Every format character sits above this point, so plain text never pays
    /// for the lookup.
    private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0x00AD && scalar.properties.generalCategory == .format
    }

    /// The Latin spellings an ideographic title also answers to. The pinyin
    /// comes back run together, the way it is typed, plus its initials. A
    /// title without a Han character gets nothing because romanizing it would
    /// only repeat the title.
    static func pinyinKeywords(_ title: String) -> String {
        let romanized = NSMutableString(string: title)
        guard CFStringTransform(romanized, nil, kCFStringTransformMandarinLatin, false),
              romanized as String != title else { return "" }
        CFStringTransform(romanized, nil, kCFStringTransformStripDiacritics, false)
        let syllables = (romanized as String)
            .split { !$0.isLetter && !$0.isNumber }
            .map { $0.lowercased() }
        guard !syllables.isEmpty else { return "" }
        let joined = syllables.joined()
        let initials = String(syllables.compactMap(\.first))
        return joined == initials ? joined : joined + " " + initials
    }

    static func applicationKeywords(title: String,
                                    diskName: String,
                                    alternateNames: [String]) -> String {
        var names = alternateNames
        if !diskName.isEmpty, normalized(diskName) != normalized(title) {
            names.append(diskName)
        }
        let pinyin = pinyinKeywords(title)
        if !pinyin.isEmpty { names.append(pinyin) }
        return names.joined(separator: " ")
    }

    /// Whether the query names the verb of a format like "Quit %@". Used to
    /// keep a heavy, rare command out of the list until it is asked for, in
    /// every language: the verb is whatever the format says around the name,
    /// and languages written without spaces match by containment.
    static func matchesVerb(_ query: String, in formats: [String]) -> Bool {
        formats.contains { format in
            if matchesVerb(query, in: format) { return true }
            // Japanese can place the verb directly after the app name. Match
            // the format's fixed ends too, without admitting a name alone.
            let pieces = format.components(separatedBy: "%@")
            guard pieces.count == 2 else { return false }
            let prefix = normalized(pieces[0]), suffix = normalized(pieces[1])
            guard !prefix.isEmpty || !suffix.isEmpty else { return false }
            let text = normalized(query)
            return text.hasPrefix(prefix) && text.hasSuffix(suffix)
        }
    }

    static func matchesVerb(_ query: String, in format: String) -> Bool {
        let verb = normalized(format.replacingOccurrences(of: "%@", with: " "))
            .trimmingCharacters(in: .whitespaces)
        guard !verb.isEmpty else { return false }
        let normalizedQuery = normalized(query)
        guard !normalizedQuery.isEmpty else { return false }
        for token in normalizedQuery.split(separator: " ").map(String.init) where token.count >= 2 {
            for word in verb.split(separator: " ").map(String.init) {
                if word.hasPrefix(token) || token.hasPrefix(word) { return true }
            }
            // Japanese, Chinese and Korean write the verb against the name
            // with no space to split on.
            if verb.contains(token) { return true }
        }
        return false
    }

    /// Where a color typed on its own goes in the list. It leads, unless a row
    /// already there spells what was typed: "#1234" is also an issue number
    /// and "#cafe" a channel someone copied, and Return must still reach
    /// those. The swatch then sits right under the first row.
    static func colorPreviewIndex(rowTitles: [String], query: String) -> Int {
        let typed = normalized(query)
        guard !typed.isEmpty else { return 0 }
        return rowTitles.contains { normalized($0).contains(typed) } ? 1 : 0
    }

    static func matches(title: String, keywords: String = "", query: String) -> Bool {
        score(title: title, keywords: keywords, query: query) != nil
    }

    /// Nil when the query does not match; otherwise a comparable score.
    /// Whole-query hits on the title dominate, then per-token quality
    /// (whole word > word prefix > substring > subsequence > one typo).
    static func score(title: String, keywords: String = "", query: String) -> Int? {
        score(normalizedTitle: normalized(title),
              normalizedKeywords: normalized(keywords),
              normalizedQuery: normalized(query))
    }

    /// The scoring itself, over text that is already folded. Everything the
    /// bar ranks per keystroke comes through here.
    static func score(normalizedTitle: String,
                      normalizedKeywords: String,
                      normalizedQuery: String) -> Int? {
        score(normalizedTitle: normalizedTitle,
              normalizedKeywords: normalizedKeywords,
              normalizedQuery: normalizedQuery,
              tokens: QueryToken.tokens(of: normalizedQuery),
              wordForms: false)?.score
    }

    /// A query token, measured once per keystroke rather than once per row:
    /// the ranking asks every row about the same few letters.
    private struct QueryToken {
        let text: String
        let count: Int
        let utf8: [UInt8]
        let isASCII: Bool
        /// Digit tokens are values, never typos.
        let isFuzzy: Bool
        /// What the token's other forms share, when it is an English word
        /// long enough to have any.
        let stem: [UInt8]?

        init(_ text: Substring) {
            self.text = String(text)
            count = text.count
            utf8 = Array(text.utf8)
            isASCII = utf8.allSatisfy { $0 < 0x80 }
            isFuzzy = !text.allSatisfy(\.isNumber)
            stem = count >= 3 ? CommandBarSearch.wordStem(utf8) : nil
        }

        static func tokens(of normalizedQuery: String) -> [QueryToken] {
            normalizedQuery.split(separator: " ").map(QueryToken.init)
        }
    }

    /// A token that found its own word.
    private static let exactWordScore = 140
    /// A token that found the same word in another form.
    private static let wholeWordScore = 120

    private static func score(normalizedTitle: String,
                              normalizedKeywords: String,
                              normalizedQuery: String,
                              tokens: [QueryToken],
                              wordForms: Bool) -> (score: Int, words: Int)? {
        guard !normalizedQuery.isEmpty else { return nil }
        let haystack = normalizedKeywords.isEmpty
            ? normalizedTitle
            : normalizedTitle + " " + normalizedKeywords
        let words = haystack.split(separator: " ")
        // In ASCII one byte is one character, so the token passes below can
        // compare bytes and skip grapheme breaking. Most rows are ASCII and
        // most of them match nothing, which is exactly the row that runs
        // every pass.
        let haystackIsASCII = haystack.utf8.allSatisfy { $0 < 0x80 }

        var score = 0
        var exactWords = true
        var wholeWords = true
        for token in tokens {
            guard let tokenScore = bestTokenScore(token, in: words, haystack: haystack,
                                                  ascii: haystackIsASCII && token.isASCII,
                                                  wordForms: wordForms) else {
                return nil
            }
            score += tokenScore
            exactWords = exactWords && tokenScore >= exactWordScore
            wholeWords = wholeWords && tokenScore >= wholeWordScore
        }

        if normalizedTitle == normalizedQuery {
            score += 1200
        } else if normalizedTitle.hasPrefix(normalizedQuery) {
            score += 900
        } else if normalizedTitle.contains(normalizedQuery) {
            score += 700
        } else if !normalizedKeywords.isEmpty, normalizedKeywords.contains(normalizedQuery) {
            score += 350
        }
        return (score, exactWords ? 2 : wholeWords ? 1 : 0)
    }

    /// Indexes of the matching candidates, best first. Deliberate preferences
    /// lead match quality; ties keep the caller's order so equally good rows
    /// stay where the catalog put them.
    ///
    /// `wordForms` ranks rows the way an emoji picker does. Their names are
    /// phrases and their keywords loose words, so people type a word, in any
    /// form: "pointer" finds the hand whose words are "point" and "pointing".
    /// A row that has every typed word whole leads one whose name only starts
    /// with the letters, so "lol" is the laughing face before the lollipop.
    /// The typed word itself leads another form of it, so "win" is the
    /// trophy before the wine that only shares its stem. Underscores are
    /// spaces, so the shortcode sweat_smile finds the words sweat and smile.
    static func rankedIndexes(candidates: [CommandBarCandidate], matching query: String,
                              wordForms: Bool = false) -> [Int] {
        let normalizedQuery = normalized(wordForms ? query.replacingOccurrences(of: "_", with: " ") : query)
        let tokens = QueryToken.tokens(of: normalizedQuery)
        let scored: [(index: Int, priority: Int, words: Int, tier: Int, score: Int, position: Int)]
            = candidates.enumerated().compactMap { position, candidate in
                guard let base = score(normalizedTitle: candidate.normalizedTitle,
                                       normalizedKeywords: candidate.normalizedKeywords,
                                       normalizedQuery: normalizedQuery,
                                       tokens: tokens,
                                       wordForms: wordForms) else { return nil }
                let tier = matchTier(title: candidate.normalizedTitle,
                                     keywords: candidate.normalizedKeywords,
                                     query: normalizedQuery)
                return (candidate.index, candidate.priority, wordForms ? base.words : 0, tier,
                        base.score + candidate.boost, position)
            }
        return scored
            .sorted {
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                if $0.words != $1.words { return $0.words > $1.words }
                if $0.tier != $1.tier { return $0.tier > $1.tier }
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.position < $1.position
            }
            .map(\.index)
    }

    /// A feature's own rows keep one order whatever their titles score: its
    /// main command, then its presets, then its Settings page. Ranked by title
    /// alone, the page named exactly like the feature led, the presets that
    /// start with its name came next, and the switch the person came for was
    /// last. The rows trade places among the slots they already hold, so
    /// nothing else moves, and a row chosen on purpose, by a name or a habit,
    /// keeps its place while the rest still keep their order around it.
    /// A feature's generated switch counts as its main command, and a page
    /// of its own, named as the feature is, as its Settings page.
    /// `id` and `priority` read a candidate by its index.
    static func featureOrdered(_ ranked: [Int], id: (Int) -> String, priority: (Int) -> Int) -> [Int] {
        // The feature a row belongs to, and its turn among that feature's rows.
        func role(_ id: String) -> (feature: Substring, turn: Int)? {
            if id.hasPrefix("settings.feature.") { return (id.dropFirst("settings.feature.".count), 2) }
            if id.hasPrefix("settings.") {
                let page = id.dropFirst("settings.".count)
                return page.contains(".") ? nil : (page, 2)
            }
            if id.hasPrefix("toggle.") {
                let name = id.dropFirst("toggle.".count)
                return (name.split(separator: ".", maxSplits: 1).first ?? name, 0)
            }
            guard id.hasPrefix("action.") else { return nil }
            let name = id.dropFirst("action.".count)
            guard let dot = name.firstIndex(of: ".") else { return (name, 0) }
            return (name[..<dot], 1)
        }
        var slots: [Substring: [Int]] = [:]
        for (position, index) in ranked.enumerated() where priority(index) == 0 {
            guard let role = role(id(index)) else { continue }
            slots[role.feature, default: []].append(position)
        }
        var result = ranked
        for positions in slots.values where positions.count > 1 {
            let members = positions.map { ranked[$0] }
            // Rows with the same turn keep the order they ranked in.
            let ordered = members.enumerated().sorted {
                let first = role(id($0.element))?.turn ?? 0, second = role(id($1.element))?.turn ?? 0
                return first != second ? first < second : $0.offset < $1.offset
            }.map(\.element)
            for (slot, index) in zip(positions, ordered) { result[slot] = index }
        }
        return result
    }

    /// Broad text quality is compared before passive signals such as usage and
    /// source preference. Explicit aliases and learned query choices arrive as
    /// priority instead, because they record what the person actually meant.
    private static func matchTier(title: String, keywords: String, query: String) -> Int {
        if title == query { return 5 }
        if title.hasPrefix(query) { return 4 }
        if title.contains(query) { return 3 }
        if !keywords.isEmpty, keywords.contains(query) { return 2 }
        return 1
    }

    private static func bestTokenScore(_ token: QueryToken, in words: [Substring],
                                       haystack: String, ascii: Bool, wordForms: Bool) -> Int? {
        var best: Int?
        for word in words {
            if ascii {
                if word.utf8.elementsEqual(token.utf8) { return exactWordScore }
                if word.utf8.starts(with: token.utf8) { best = max(best ?? 0, 80) }
            } else {
                if word == token.text { return exactWordScore }
                if word.hasPrefix(token.text) { best = max(best ?? 0, 80) }
            }
        }
        // Forms of one word keep their first two letters ("cries" and "cry"),
        // so only the few words that start with them are cut down to compare.
        if wordForms, let stem = token.stem, words.contains(where: {
            $0.utf8.starts(with: stem.prefix(2)) && wordStem(Array($0.utf8)) == stem
        }) {
            return wholeWordScore
        }
        if best == nil, ascii ? asciiContains(haystack, token.utf8) : haystack.contains(token.text) {
            best = 44
        }
        // Fuzzy passes only rescue typing mistakes, so they need some length
        // to bite on; two letters matching half the catalog helps no one.
        guard best == nil, token.isFuzzy, token.count >= 3 else { return best }
        // Each pass rules a word out by its length before reading it: in
        // ASCII the byte count is the character count, and it costs nothing.
        for word in words {
            let matched = ascii
                ? word.utf8.count >= token.count && asciiIsSubsequence(token.utf8, of: word.utf8)
                : isSubsequence(token.text, of: String(word))
            if matched { return 24 }
        }
        for word in words {
            let matched = ascii
                ? word.utf8.count == token.count && adjacentTransposition(token.utf8, Array(word.utf8))
                : isAdjacentTransposition(token.text, String(word))
            if matched { return 16 }
        }
        guard token.count >= 4 else { return nil }
        for word in words {
            let matched = ascii
                ? abs(word.utf8.count - token.count) <= 1 && oneEditApart(token.utf8, Array(word.utf8))
                : withinOneEdit(token.text, String(word))
            if matched { return 16 }
        }
        return nil
    }

    /// The part an English word shares with its other forms: "points",
    /// "pointing", "pointed" and "pointer" all come to "point", "cries" and
    /// "crying" to "cry", "smiles" and "smiling" to "smil". One ending comes
    /// off and a short word stays whole, so "cater" never turns into "cat".
    /// Nil for anything but lowercase ASCII letters, which has no English forms.
    private static func wordStem(_ word: [UInt8]) -> [UInt8]? {
        guard word.allSatisfy({ (0x61...0x7A).contains($0) }) else { return nil }
        guard word.count >= 4 else { return word }
        func ends(_ suffix: String, keeping length: Int) -> Bool {
            word.count - suffix.utf8.count >= length && word.suffix(suffix.utf8.count).elementsEqual(suffix.utf8)
        }
        let e = UInt8(ascii: "e"), y = UInt8(ascii: "y")
        var stem = word
        var verbEnding = false
        if ends("ies", keeping: 2) || ends("ied", keeping: 2) {
            stem = Array(word.dropLast(3)) + [y]
        } else if ends("ing", keeping: 3) {
            stem.removeLast(3)
            verbEnding = true
        } else if ends("ers", keeping: 4) {
            stem.removeLast(3)
        } else if ends("er", keeping: 4) {
            stem.removeLast(2)
        } else if ends("ed", keeping: 3), !ends("eed", keeping: 0) {
            stem.removeLast(2)
            verbEnding = true
        } else if ends("s", keeping: 3), !ends("ss", keeping: 0), !ends("us", keeping: 0),
                  !ends("is", keeping: 0) {
            stem.removeLast()
        }
        // "running" and "stopped" double the consonant the base word ends on.
        if verbEnding, let last = stem.last, stem.dropLast().last == last,
           !"aeiouylsz".utf8.contains(last) {
            stem.removeLast()
        }
        // "smile" loses the e that "smiling" dropped, and "kisses" the one
        // its plural added.
        if stem.count > 3, stem.last == e { stem.removeLast() }
        return stem
    }

    private static func asciiContains(_ haystack: String, _ needle: [UInt8]) -> Bool {
        haystack.utf8.withContiguousStorageIfAvailable { bytesContain($0, needle) }
            ?? bytesContain(Array(haystack.utf8), needle)
    }

    private static func bytesContain<Bytes: RandomAccessCollection>(_ bytes: Bytes, _ needle: [UInt8]) -> Bool
    where Bytes.Element == UInt8, Bytes.Index == Int {
        guard !needle.isEmpty else { return true }
        guard needle.count <= bytes.count else { return false }
        let first = needle[0]
        for start in 0...(bytes.count - needle.count) where bytes[start] == first {
            var offset = 1
            while offset < needle.count, bytes[start + offset] == needle[offset] { offset += 1 }
            if offset == needle.count { return true }
        }
        return false
    }

    private static func asciiIsSubsequence(_ needle: [UInt8], of word: Substring.UTF8View) -> Bool {
        var next = 0
        for byte in word where next < needle.count && byte == needle[next] { next += 1 }
        return next == needle.count
    }

    /// The positions to keep when ids repeat: the first of each, in order.
    /// Two rows with one id is undefined behaviour in a SwiftUI list, and the
    /// list is stitched together from six providers plus whatever the person
    /// saved, so the last word on it belongs somewhere that tests can reach.
    static func firstOccurrences(of ids: [String]) -> [Int] {
        var seen = Set<String>()
        return ids.indices.filter { seen.insert(ids[$0]).inserted }
    }

    /// Character positions of the title the query literally matched, so the
    /// row can show WHY it is there. Only literal hits are marked: a fuzzy
    /// rescue has no honest range to point at, and highlighting a guess reads
    /// worse than highlighting nothing.
    static func highlightOffsets(title: String, query: String) -> Set<Int> {
        let folded = foldedCharacters(title)
        guard !folded.isEmpty else { return [] }
        var offsets = Set<Int>()
        for token in normalized(query).split(separator: " ").map(Array.init) where !token.isEmpty {
            guard let start = firstIndex(of: token, in: folded) else { continue }
            for position in start..<(start + token.count) { offsets.insert(position) }
        }
        return offsets
    }

    /// Folds each character on its own so the folded array stays aligned with
    /// the original, one position per character.
    private static func foldedCharacters(_ value: String) -> [Character] {
        value.map { character in
            let folded = String(character).folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: nil)
            return folded.first ?? character
        }
    }

    private static func firstIndex(of token: [Character], in haystack: [Character]) -> Int? {
        guard token.count <= haystack.count else { return nil }
        // Word starts first: highlighting "set" inside "Reset" when the title
        // also begins with "Settings" would point at the wrong place.
        for start in 0...(haystack.count - token.count) {
            let isWordStart = start == 0 || haystack[start - 1] == " "
            guard isWordStart else { continue }
            if Array(haystack[start..<(start + token.count)]) == token { return start }
        }
        for start in 0...(haystack.count - token.count)
        where Array(haystack[start..<(start + token.count)]) == token {
            return start
        }
        return nil
    }

    static func isSubsequence(_ needle: String, of word: String) -> Bool {
        guard needle.count <= word.count else { return false }
        var position = word.startIndex
        for character in needle {
            guard let found = word[position...].firstIndex(of: character) else { return false }
            position = word.index(after: found)
        }
        return true
    }

    /// True only when one neighboring pair was typed in reverse order.
    static func isAdjacentTransposition(_ first: String, _ second: String) -> Bool {
        adjacentTransposition(Array(first), Array(second))
    }

    private static func adjacentTransposition<T: Equatable>(_ a: [T], _ b: [T]) -> Bool {
        guard a.count == b.count else { return false }
        var firstMismatch: Int?
        var swapped = false
        for index in a.indices where a[index] != b[index] {
            guard !swapped else { return false }
            guard let previous = firstMismatch else {
                firstMismatch = index
                continue
            }
            guard index == previous + 1,
                  a[previous] == b[index], a[index] == b[previous] else { return false }
            swapped = true
        }
        return swapped
    }

    /// True when the strings are at most one substitution, insertion,
    /// deletion or adjacent swap apart.
    static func withinOneEdit(_ first: String, _ second: String) -> Bool {
        oneEditApart(Array(first), Array(second))
    }

    private static func oneEditApart<T: Equatable>(_ a: [T], _ b: [T]) -> Bool {
        if abs(a.count - b.count) > 1 { return false }
        if a == b { return true }
        var i = 0, j = 0
        var edited = false
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                i += 1
                j += 1
                continue
            }
            if edited { return false }
            edited = true
            if a.count == b.count {
                if i + 1 < a.count, j + 1 < b.count, a[i] == b[j + 1], a[i + 1] == b[j] {
                    i += 2
                    j += 2
                } else {
                    i += 1
                    j += 1
                }
            } else if a.count > b.count {
                i += 1
            } else {
                j += 1
            }
        }
        return true
    }
}

/// The small text jobs the bar offers for whatever is selected. Pure, so what
/// a word is and where a preview cuts are pinned by tests instead of being
/// decided again in each caller.
enum CommandBarText {
    /// Words the way a person counts them: runs of anything that is not a
    /// space. Scripts written without spaces (Chinese, Japanese) have no word
    /// gaps to count, so there the character count is the honest answer.
    static func wordCount(_ text: String) -> Int {
        let words = text.split(whereSeparator: \.isWhitespace).count
        return words
    }

    static func characterCount(_ text: String) -> Int {
        text.count
    }

    /// A one-line stand-in for the selection, for the heading that says what
    /// the bar is about to act on. Newlines become spaces so a paragraph does
    /// not take the heading apart.
    static func preview(_ text: String, limit: Int = 44) -> String {
        let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard flat.count > limit else { return flat }
        return String(flat.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Whether changing the case of this text would change anything at all.
    /// A row that visibly does nothing is worse than no row.
    static func changesCase(_ text: String, to transform: (String) -> String) -> Bool {
        transform(text) != text
    }
}

/// The split of "brilho 40" into the verb and its value. Only a trailing bare
/// number counts, and only after some text: a number alone is a search, not a
/// command.
struct CommandBarNumberSplit: Equatable {
    let text: String
    let number: Int?
}

extension CommandBarSearch {
    static func splitTrailingNumber(_ query: String) -> CommandBarNumberSplit {
        let tokens = query.split(separator: " ").map(String.init)
        guard tokens.count >= 2, let last = tokens.last else {
            return CommandBarNumberSplit(text: query.trimmingCharacters(in: .whitespaces), number: nil)
        }
        var digits = last
        if digits.hasSuffix("%") { digits = String(digits.dropLast()) }
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let value = Int(digits) else {
            return CommandBarNumberSplit(text: query.trimmingCharacters(in: .whitespaces), number: nil)
        }
        return CommandBarNumberSplit(text: tokens.dropLast().joined(separator: " "), number: value)
    }

    /// The value typed while the bar asks for a number in place. Accepts an
    /// optional %, rejects everything else, clamps into the command's range.
    static func argumentValue(_ text: String, in range: ClosedRange<Int>) -> Int? {
        var digits = text.trimmingCharacters(in: .whitespaces)
        if digits.hasSuffix("%") { digits = String(digits.dropLast()) }
        guard !digits.isEmpty, digits.count <= 4, digits.allSatisfy(\.isNumber),
              let value = Int(digits) else { return nil }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// How often and how recently one command ran. Query habits reuse it behind
/// keyed digests; the typed query itself is never written anywhere.
struct CommandBarUse: Codable, Equatable {
    var count: Int
    var lastUsed: Double
}

/// Usage bookkeeping behind "the order privileges what the person uses most".
enum CommandBarUsage {
    static let storedIDLimit = 200

    static func decode(_ raw: String?) -> [String: CommandBarUse] {
        guard let raw, let data = raw.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: CommandBarUse].self, from: data)
        else { return [:] }
        return map
    }

    static func encode(_ usage: [String: CommandBarUse]) -> String? {
        guard let data = try? JSONEncoder().encode(usage) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The map after one more run of `id`. Oldest ids fall off past the cap so
    /// the store never grows with the years.
    static func recording(_ usage: [String: CommandBarUse], id: String, now: Double) -> [String: CommandBarUse] {
        var next = usage
        var use = next[id] ?? CommandBarUse(count: 0, lastUsed: now)
        use.count = min(use.count + 1, 999)
        use.lastUsed = now
        next[id] = use
        if next.count > storedIDLimit {
            let surplus = next.sorted { $0.value.lastUsed < $1.value.lastUsed }
                .prefix(next.count - storedIDLimit)
            for entry in surplus { next.removeValue(forKey: entry.key) }
        }
        return next
    }

    /// The ranking boost habit earns. Capped well below a literal text hit so
    /// what the person actually typed always beats what they usually run.
    static func boost(for use: CommandBarUse?, now: Double) -> Int {
        guard let use, use.count > 0 else { return 0 }
        let age = max(0, now - use.lastUsed)
        let weight: Int
        switch age {
        case ..<(2 * 3600): weight = 12
        case ..<(48 * 3600): weight = 8
        case ..<(14 * 86400): weight = 5
        default: weight = 2
        }
        return min(use.count, 40) * weight
    }

    /// What an empty bar offers: the most used commands first, then a few
    /// curated ones worth discovering, never more than `limit`.
    static func suggestionIDs(usage: [String: CommandBarUse],
                              available: [String],
                              curated: [String],
                              limit: Int) -> [String] {
        let availableSet = Set(available)
        var picked: [String] = []
        let used = usage
            .filter { availableSet.contains($0.key) && $0.value.count > 0 }
            .sorted {
                $0.value.count != $1.value.count
                    ? $0.value.count > $1.value.count
                    : $0.value.lastUsed > $1.value.lastUsed
            }
            .map(\.key)
        picked.append(contentsOf: used.prefix(limit))
        for id in curated where picked.count < limit {
            if availableSet.contains(id), !picked.contains(id) {
                picked.append(id)
            }
        }
        return picked
    }

    /// Empty category browsers keep their useful catalog order until the
    /// person chooses something. Used rows then lead by frequency and recency,
    /// while unseen rows retain their original relative order.
    static func categoryIDs(usage: [String: CommandBarUse],
                            available: [String]) -> [String] {
        available.enumerated().sorted { left, right in
            let leftUse = usage[left.element].flatMap { $0.count > 0 ? $0 : nil }
            let rightUse = usage[right.element].flatMap { $0.count > 0 ? $0 : nil }
            switch (leftUse, rightUse) {
            case let (leftUse?, rightUse?):
                if leftUse.count != rightUse.count { return leftUse.count > rightUse.count }
                if leftUse.lastUsed != rightUse.lastUsed {
                    return leftUse.lastUsed > rightUse.lastUsed
                }
                return left.offset < right.offset
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return left.offset < right.offset
            }
        }.map(\.element)
    }
}

/// Which result won after a typed query. Only bounded, keyed query digests and
/// row identities are saved locally; the typed query is never stored verbatim.
enum CommandBarQueryHabits {
    typealias Store = [String: [String: CommandBarUse]]

    struct PreparedQuery {
        fileprivate let keys: [(digest: String, specificity: Int)]
        var keyCount: Int { keys.count }
        var isEmpty: Bool { keys.isEmpty }
    }

    /// The active field's keyed prefixes. Typing one more character should
    /// hash that character's prefix, not every prefix the field already had.
    struct PreparationCache {
        fileprivate var normalizedQuery = ""
        fileprivate var key: Data?
        fileprivate var prepared = PreparedQuery(keys: [])

        mutating func reset() {
            normalizedQuery = ""
            key = nil
            prepared = PreparedQuery(keys: [])
        }
    }

    static let storedQueryLimit = 320
    private static let resultLimit = 4

    static func decode(_ raw: String?) -> Store {
        guard let raw, let data = raw.data(using: .utf8),
              let store = try? JSONDecoder().decode(Store.self, from: data)
        else { return [:] }
        return store
    }

    static func encode(_ store: Store) -> String? {
        guard let data = try? JSONEncoder().encode(store) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func recording(_ store: Store,
                          preparedQuery: PreparedQuery,
                          resultID: String,
                          now: Double) -> Store {
        var next = store
        for queryKey in preparedQuery.keys {
            var choices = next[queryKey.digest] ?? [:]
            var use = choices[resultID] ?? CommandBarUse(count: 0, lastUsed: now)
            use.count = min(use.count + 1, 999)
            use.lastUsed = now
            choices[resultID] = use
            if choices.count > resultLimit {
                for choice in choices.sorted(by: { $0.value.lastUsed < $1.value.lastUsed })
                    .prefix(choices.count - resultLimit) {
                    choices.removeValue(forKey: choice.key)
                }
            }
            next[queryKey.digest] = choices
        }
        if next.count > storedQueryLimit {
            let surplus = next.sorted { latestUse(in: $0.value) < latestUse(in: $1.value) }
                .prefix(next.count - storedQueryLimit)
            for entry in surplus { next.removeValue(forKey: entry.key) }
        }
        return next
    }

    static func boost(for resultID: String,
                      preparedQuery: PreparedQuery,
                      store: Store,
                      now: Double) -> Int {
        preparedQuery.keys.reduce(0) { best, queryKey in
            guard let use = store[queryKey.digest]?[resultID] else { return best }
            let learned = CommandBarUsage.boost(for: use, now: now) * 5
                + queryKey.specificity * 6
            return max(best, min(learned, 720))
        }
    }

    static func removing(resultID: String, from store: Store) -> Store {
        store.reduce(into: Store()) { result, entry in
            var choices = entry.value
            choices.removeValue(forKey: resultID)
            if !choices.isEmpty { result[entry.key] = choices }
        }
    }

    /// Injectable so storage and ranking stay deterministic in tests without
    /// touching the person's preferences.
    static func prepare(_ query: String, key: Data) -> PreparedQuery {
        var cache = PreparationCache()
        return prepare(query, key: key, cache: &cache)
    }

    /// Injectable digest work gives the tests a stable operation count instead
    /// of asking shared CI hardware to meet a wall-clock threshold.
    static func prepare(_ query: String,
                        key: Data?,
                        cache: inout PreparationCache,
                        digest: (String, Data) -> String = digest) -> PreparedQuery {
        let normalized = String(CommandBarSearch.normalized(query).prefix(24))
        guard let key, key.count == 32 else {
            cache.normalizedQuery = normalized
            cache.key = nil
            cache.prepared = PreparedQuery(keys: [])
            return cache.prepared
        }

        let characters = Array(normalized)
        guard cache.key == key else {
            cache.normalizedQuery = normalized
            cache.key = key
            cache.prepared = PreparedQuery(keys: preparedKeys(characters, key: key, digest: digest))
            return cache.prepared
        }
        if normalized == cache.normalizedQuery { return cache.prepared }

        let old = cache.normalizedQuery
        if normalized.hasPrefix(old) {
            var keys = cache.prepared.keys
            let firstNewLength = Array(old).count + 1
            if firstNewLength <= characters.count {
                for length in firstNewLength...characters.count {
                    let prefix = String(characters.prefix(length))
                    keys.append((digest(prefix, key), length))
                }
            }
            cache.prepared = PreparedQuery(keys: keys)
        } else if old.hasPrefix(normalized) {
            cache.prepared = PreparedQuery(
                keys: cache.prepared.keys.filter { $0.specificity <= characters.count })
        } else {
            cache.prepared = PreparedQuery(keys: preparedKeys(characters, key: key, digest: digest))
        }
        cache.normalizedQuery = normalized
        return cache.prepared
    }

    private static func preparedKeys(_ characters: [Character],
                                     key: Data,
                                     digest: (String, Data) -> String) -> [(String, Int)] {
        guard !characters.isEmpty else { return [] }
        return (1...characters.count).map { length in
            (digest(String(characters.prefix(length)), key), length)
        }
    }

    private static func digest(_ prefix: String, key: Data) -> String {
        HMAC<SHA256>.authenticationCode(
            for: Data(prefix.utf8), using: SymmetricKey(data: key))
            .prefix(12)
            .map { String(format: "%02x", $0) }.joined()
    }

    private static func latestUse(in choices: [String: CommandBarUse]) -> Double {
        choices.values.map(\.lastUsed).max() ?? 0
    }

}

/// Decoded query choices, kept in memory while ranking and saved on changes.
struct CommandBarQueryHabitStoreCache {
    private(set) var store: CommandBarQueryHabits.Store = [:]

    mutating func reload(_ raw: String?,
                         decode: (String?) -> CommandBarQueryHabits.Store =
                            CommandBarQueryHabits.decode) {
        store = decode(raw)
    }

    mutating func record(preparedQuery: CommandBarQueryHabits.PreparedQuery,
                         resultID: String,
                         now: Double) {
        store = CommandBarQueryHabits.recording(
            store, preparedQuery: preparedQuery, resultID: resultID, now: now)
    }

    mutating func remove(resultID: String) {
        store = CommandBarQueryHabits.removing(resultID: resultID, from: store)
    }

    mutating func forgetAll() {
        store = [:]
    }
}

enum CommandBarLearning {
    /// Keep one random key on this Mac so saved query digests mean the same
    /// thing after a relaunch. A missing or damaged key invalidates old digests.
    static func installationKey(in defaults: UserDefaults = .standard) -> Data {
        if let raw = defaults.string(forKey: DefaultsKey.commandBarQueryHabitKey),
           let key = Data(base64Encoded: raw), key.count == 32 {
            return key
        }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        defaults.removeObject(forKey: DefaultsKey.commandBarQueryHabits)
        defaults.set(key.base64EncodedString(), forKey: DefaultsKey.commandBarQueryHabitKey)
        return key
    }

    static func forgetAll(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: DefaultsKey.commandBarUsage)
        defaults.removeObject(forKey: DefaultsKey.commandBarQueryHabits)
    }
}

enum CommandBarCompletion {
    static func completedQuery(current: String, title: String, matchTitle: String?) -> String {
        CommandBarSearch.emojiQuery(from: current) != nil
            ? ":" + (matchTitle ?? title)
            : (matchTitle ?? title)
    }

    static func queryForLearning(current: String, beforeCompletion: String?) -> String {
        beforeCompletion ?? current
    }

    static func retainedOriginal(_ original: String?,
                                 completedValue: String?,
                                 afterChangingTo value: String) -> String? {
        value == completedValue ? original : nil
    }
}

enum CommandBarAppSort {
    enum Column { case name, alias, shortcut, pinned }

    static func sorted<Item>(_ items: [Item], by column: Column, ascending: Bool,
                             title: (Item) -> String, key: (Item) -> String,
                             aliases: [String: String], shortcuts: [String: GlobalShortcut],
                             pins: Set<String>) -> [Item] {
        func text(_ item: Item) -> String? {
            switch column {
            case .name: return title(item)
            case .alias: return aliases[key(item)].flatMap { $0.isEmpty ? nil : $0 }
            case .shortcut: return shortcuts[key(item)]?.displayString
            case .pinned: return nil
            }
        }
        func byTitle(_ lhs: Item, _ rhs: Item) -> Bool {
            title(lhs).localizedStandardCompare(title(rhs)) == .orderedAscending
        }
        return items.sorted { lhs, rhs in
            if column == .pinned {
                let left = pins.contains(key(lhs)), right = pins.contains(key(rhs))
                if left != right { return ascending ? left : right }
                return byTitle(lhs, rhs)
            }
            switch (text(lhs), text(rhs)) {
            case (nil, nil): return byTitle(lhs, rhs)
            case (nil, _): return false
            case (_, nil): return true
            case let (left?, right?):
                let order = left.localizedStandardCompare(right)
                if order == .orderedSame { return byTitle(lhs, rhs) }
                return ascending ? order == .orderedAscending : order == .orderedDescending
            }
        }
    }
}
