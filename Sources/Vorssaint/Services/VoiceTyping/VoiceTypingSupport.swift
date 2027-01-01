// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Detects a double tap of Command alone. A tap is a press and release with no
/// key and no other modifier in between, released within the interval.
struct CommandDoubleTapDetector {
    private let intervalNanoseconds: UInt64
    private var pressStart: UInt64?
    private var pressSpoiled = false
    private var lastTapRelease: UInt64?

    init(intervalMilliseconds: Double) {
        intervalNanoseconds = UInt64(min(max(intervalMilliseconds, 200), 800) * 1_000_000)
    }

    private func within(_ start: UInt64, _ end: UInt64) -> Bool {
        end >= start && end - start <= intervalNanoseconds
    }

    /// Feed every flagsChanged event. Returns true exactly when a double tap completes.
    mutating func flagsChanged(commandDown: Bool, otherModifiersDown: Bool, timestamp: UInt64) -> Bool {
        if otherModifiersDown {
            pressSpoiled = true
            lastTapRelease = nil
        }
        if commandDown {
            if pressStart == nil {
                pressStart = timestamp
                pressSpoiled = otherModifiersDown
            }
            return false
        }
        guard let start = pressStart else { return false }
        pressStart = nil
        guard !pressSpoiled, within(start, timestamp) else {
            lastTapRelease = nil
            return false
        }
        if let last = lastTapRelease, within(last, timestamp) {
            lastTapRelease = nil
            return true
        }
        lastTapRelease = timestamp
        return false
    }

    /// System shortcuts (⌘Tab, ⌘Space) never reach an app's key monitor, so the
    /// caller also asks the hardware key state whether a key went down mid-press.
    static func keyWentDownDuringPress(secondsSinceLastKeyDown: Double, secondsSincePress: Double) -> Bool {
        secondsSinceLastKeyDown < secondsSincePress
    }

    /// Feed every keyDown. Any key cancels a tap in progress.
    mutating func keyPressed() {
        pressSpoiled = true
        lastTapRelease = nil
    }
}

enum VoiceAction: Equatable {
    case type(String), pressReturn, newLine, openApp(String), stopListening, scratch
}

/// The last utterance Voice Typing typed, and the app it went into, so "scratch that" can delete it.
struct TypedUtterance: Equatable {
    let text: String
    let appPID: pid_t
}

/// What "scratch that" may delete. An utterance counts only once its insert has landed, and is
/// forgotten after a failed insert, a key or click of the person's own, or a command like "send it",
/// so a scratch never deletes text Voice Typing did not type.
struct ScratchMemory {
    private var last: TypedUtterance?
    private var inFlight: TypedUtterance?

    mutating func inserting(_ utterance: TypedUtterance) { inFlight = utterance; last = nil }
    mutating func landed() { last = inFlight; inFlight = nil }
    mutating func failed() { inFlight = nil }
    mutating func forget() { last = nil; inFlight = nil }
    /// A key press or click; Voice Typing's own keystrokes arrive while it is inserting.
    mutating func userInput(duringOurInsert: Bool) { if !duringOurInsert { forget() } }

    /// The Delete presses for a scratch, which uses the utterance up.
    mutating func takeDeleteCount(frontmostPID: pid_t?) -> Int? {
        guard let count = VoiceTypingSupport.scratchDeleteCount(last: last, frontmostPID: frontmostPID) else { return nil }
        last = nil
        return count
    }
}

enum VoiceTypingSupport {
    /// Longer utterances are pasted even in Typing mode: typing them key by key is visibly slow.
    static let pasteThreshold = 80

    static func pastes(_ text: String, pasteSetting: Bool) -> Bool {
        pasteSetting || text.count > pasteThreshold
    }

    /// How many times to press Delete for "scratch that": the last typed utterance and its trailing
    /// space, only while the app it went into is still in front. Nil when there is nothing safe to delete.
    static func scratchDeleteCount(last: TypedUtterance?, frontmostPID: pid_t?) -> Int? {
        guard let last, frontmostPID == last.appPID else { return nil }
        return last.text.count + 1
    }

    private static let fillers: Set<String> = ["um", "uh", "er", "ah", "hmm"]

    private static func bare(_ word: Substring) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }

    /// Drops filler words, folds newlines into spaces and capitalises the first letter.
    static func clean(_ transcript: String) -> String {
        let words = transcript.split(whereSeparator: \.isWhitespace).filter { !fillers.contains(bare($0)) }
        let text = words.joined(separator: " ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Whitespace, newlines included, collapsed to single spaces; nothing else changed.
    static func exact(_ transcript: String) -> String {
        transcript.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// One utterance (speech between two pauses) becomes the actions to run. Text is typed
    /// exactly as recognized; commands match only as the whole utterance (fillers and punctuation
    /// ignored), and open/switch to only as its first words.
    static func actions(for utterance: String, commands: Bool = true) -> [VoiceAction] {
        let text = clean(utterance)
        let typed = exact(utterance)
        guard commands else { return typed.isEmpty ? [] : [.type(typed)] }
        let words = text.split(separator: " ")
        let spoken = words.map(bare).filter { !$0.isEmpty }
        switch spoken.joined(separator: " ") {
        case "": return typed.isEmpty ? [] : [.type(typed)]
        case "send it": return [.pressReturn]
        case "new line": return [.newLine]
        case "stop listening": return [.stopListening]
        case "scratch that": return [.scratch]
        default: break
        }
        let prefix = spoken.first == "open" ? 1 : spoken.starts(with: ["switch", "to"]) ? 2 : 0
        // An app name is short ("Google Chrome"); a longer sentence starting with "open" is dictation.
        if prefix > 0, words.count > prefix, words.count - prefix <= 3 {
            let name = words.dropFirst(prefix).joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
            if !name.isEmpty { return [.openApp(name)] }
        }
        return [.type(typed)]
    }
}

struct InstalledApp: Equatable {
    let name: String
    let url: URL
    let lastUsed: Date?
}

enum AppNameMatcher {
    private static func words(_ s: String) -> [String] {
        s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { $0 != "app" && $0 != "browser" }
    }

    /// True when every spoken word matches, in order, an app word by prefix
    /// ("chrome" → "Google Chrome") or a run of app words by initials ("vs" → "Visual Studio").
    private static func inOrder(_ spoken: [String], _ app: [String]) -> Bool {
        var j = 0
        outer: for word in spoken {
            while j < app.count {
                if app[j] == word || (word.count >= 3 && app[j].hasPrefix(word)) { j += 1; continue outer }
                let end = j + word.count
                if word.count >= 2, end <= app.count, String(app[j..<end].compactMap(\.first)) == word {
                    j = end; continue outer
                }
                j += 1
            }
            return false
        }
        return true
    }

    private static func score(_ spoken: [String], _ app: [String]) -> Double {
        guard !spoken.isEmpty, !app.isEmpty else { return 0 }
        // In-order matches always beat overlap; fewer extra app words is closer.
        if inOrder(spoken, app) { return 1 + Double(spoken.count) / Double(app.count + spoken.count) }
        let a = Set(spoken), b = Set(app)
        return Double(a.intersection(b).count) / Double(a.union(b).count)
    }

    static func bestMatch(for spoken: String, in apps: [InstalledApp]) -> InstalledApp? {
        let said = words(spoken)
        var best: (app: InstalledApp, score: Double)?
        for app in apps {
            let s = score(said, words(app.name))
            guard s >= 0.5 else { continue }
            if let b = best, s < b.score || (s == b.score && (app.lastUsed ?? .distantPast) <= (b.app.lastUsed ?? .distantPast)) {
                continue
            }
            best = (app, s)
        }
        return best?.app
    }
}






/// One personal fix from the dictionary: when the recognizer types `heard`, type `type` instead
/// ("cure index" → "Kubernetes").
struct VoiceReplacement: Codable, Equatable, Identifiable {
    var id = UUID()
    var heard: String
    var type: String

    /// The stored form of the list (JSON in the defaults).
    static func encode(_ list: [VoiceReplacement]) -> String {
        (try? JSONEncoder().encode(list)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// A missing or damaged stored value reads as an empty list.
    static func decode(_ raw: String?) -> [VoiceReplacement] {
        guard let data = raw?.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([VoiceReplacement].self, from: data)) ?? []
    }
}

extension VoiceTypingSupport {
    /// Applies the personal dictionary: whole words or phrases only, ignoring capital letters.
    static func applying(_ fixes: [VoiceReplacement], to text: String) -> String {
        var result = text
        for fix in fixes {
            let heard = fix.heard.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !heard.isEmpty,
                  let pattern = try? NSRegularExpression(
                      pattern: "\\b" + NSRegularExpression.escapedPattern(for: heard) + "\\b",
                      options: .caseInsensitive) else { continue }
            result = pattern.stringByReplacingMatches(
                in: result, range: NSRange(result.startIndex..., in: result),
                withTemplate: NSRegularExpression.escapedTemplate(for: fix.type))
        }
        return result
    }
}

/// Recent transcripts, newest first, so a message can be copied or pasted again.
struct VoiceHistory: Codable, Equatable {
    struct Entry: Codable, Equatable, Identifiable {
        var id = UUID()
        let text: String
        let date: Date
    }

    private(set) var entries: [Entry] = []

    init() {}

    /// A missing or damaged file reads as an empty history.
    init(stored: Data) {
        self = (try? JSONDecoder().decode(VoiceHistory.self, from: stored)) ?? VoiceHistory()
    }

    func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }

    mutating func add(_ text: String, at date: Date, limit: Int) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        entries.insert(Entry(text: trimmed, date: date), at: 0)
        if entries.count > limit { entries.removeLast(entries.count - limit) }
    }

    mutating func removeAll() { entries = [] }
}

/// The modifier double-tapped to start and stop hands-free listening.
enum VoiceToggleKey: String, CaseIterable {
    case command, option, control, off

    static func stored(_ raw: String?) -> VoiceToggleKey { raw.flatMap(VoiceToggleKey.init(rawValue:)) ?? .command }

    private var flag: NSEvent.ModifierFlags? {
        switch self {
        case .command: return .command
        case .option: return .option
        case .control: return .control
        case .off: return nil
        }
    }

    /// Whether this key is down, and whether any other modifier is (which makes it a shortcut, not a tap).
    func split(_ flags: NSEvent.ModifierFlags) -> (down: Bool, others: Bool) {
        let all: NSEvent.ModifierFlags = [.command, .option, .control, .shift, .function]
        guard let flag else { return (false, !flags.intersection(all).isEmpty) }
        return (flags.contains(flag), !flags.intersection(all.subtracting(flag)).isEmpty)
    }
}

/// The key held down to talk (push-to-talk). Right-hand modifiers only, so the
/// left-hand ones keep their normal job in shortcuts.
enum VoiceHoldKey: String, CaseIterable {
    case off, fn, rightOption, rightCommand, rightControl

    static func stored(_ raw: String?) -> VoiceHoldKey { raw.flatMap(VoiceHoldKey.init(rawValue:)) ?? .off }

    /// `rawFlags` is the event's full modifier word, which carries the left/right device bits.
    func isDown(rawFlags: UInt) -> Bool {
        switch self {
        case .off: return false
        case .fn: return rawFlags & NSEvent.ModifierFlags.function.rawValue != 0
        case .rightOption: return rawFlags & 0x40 != 0      // NX_DEVICERALTKEYMASK
        case .rightCommand: return rawFlags & 0x10 != 0     // NX_DEVICERCMDKEYMASK
        case .rightControl: return rawFlags & 0x2000 != 0   // NX_DEVICERCTLKEYMASK
        }
    }
}
