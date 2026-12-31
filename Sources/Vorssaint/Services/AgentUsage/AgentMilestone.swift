// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A step of the work worth a moment in the island: a commit, a push, or a
/// pull request opened or merged. Held in memory only, and never with the
/// command, the message or the branch it came from.
struct AgentMilestone: Equatable {
    /// In rising order of interest: a command that does several of them, as
    /// one that commits, pushes and opens a pull request, tells of the last.
    enum Kind: Int, CaseIterable {
        case commit, push, pullRequestOpened, pullRequestMerged
    }

    let kind: Kind
    let date: Date
    /// The pull request's number and page, when Claude Code recorded them.
    var number: Int? = nil
    var url: URL? = nil

    var symbol: String {
        switch kind {
        case .commit: return "smallcircle.filled.circle"
        case .push: return "arrow.up.circle"
        case .pullRequestOpened: return "arrow.triangle.pull"
        case .pullRequestMerged: return "arrow.triangle.merge"
        }
    }

    /// What a finished shell command did, as Claude Code recognized it from
    /// the output and recorded beside the result. A quiet commit prints
    /// nothing to recognize, so the command that made it tells of it.
    static func completed(gitOperation: Any?, committed: Bool, date: Date) -> AgentMilestone? {
        let operation = gitOperation as? [String: Any]
        if let pull = operation?["pr"] as? [String: Any], let action = pull["action"] as? String,
           let kind: Kind = action == "merged" ? .pullRequestMerged : action == "created" ? .pullRequestOpened : nil {
            return AgentMilestone(kind: kind, date: date, number: (pull["number"] as? Int).flatMap { $0 > 0 ? $0 : nil },
                                  url: (pull["url"] as? String).flatMap(page))
        }
        if operation?["push"] is [String: Any] { return AgentMilestone(kind: .push, date: date) }
        return committed || operation?["commit"] is [String: Any] ? AgentMilestone(kind: .commit, date: date) : nil
    }

    /// Only a web page is ever opened from a log.
    private static func page(_ address: String) -> URL? {
        guard address.utf8.count <= 2048, let url = URL(string: address), url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        return url
    }
}

/// Whether a shell command that succeeded must have made a commit, for those
/// made quietly, which Claude Code does not recognize. Only the command's
/// shape is read, in one pass: quoted text, substitutions and here-documents,
/// where a message or a script can name the same words, count as one letter.
/// Anything this cannot follow proves nothing.
enum AgentShellCommit {
    /// Longer commands carry whole files and are not worth the search.
    private static let longest = 32_768

    static func isProven(bySuccessOf command: String) -> Bool {
        guard command.utf8.count <= longest, command.contains("commit"), command.contains("git") else { return false }
        var reader = AgentShellReader(Array(command.utf8))
        guard let (steps, joints) = reader.read(), let commit = steps.lastIndex(where: commits) else { return false }
        // After `||` it only ran if the step before it failed, and a step
        // that can end the script with success may have kept it from running.
        guard commit == 0 || joints[commit - 1] != "||", !steps[..<commit].contains(where: mayEnd) else { return false }
        // The shell reports its last step. A commit that failed stops an `&&`
        // chain, while a step after `;` or a pipe would hide the failure.
        let after = joints[commit...]
        return after.first.map { $0 == "&&" } ?? true && after.allSatisfy { $0 == "&&" || $0 == "|" }
    }

    private static func mayEnd(_ step: [String]) -> Bool {
        guard let end = step.firstIndex(where: { ["exit", "return", "exec"].contains($0) }) else { return false }
        return !(step[end] != "exec" && end + 1 < step.count && (Int(step[end + 1]) ?? 0) != 0)
    }

    private static func commits(_ step: [String]) -> Bool {
        var words = step.drop { $0.range(of: #"^\w+="#, options: .regularExpression) != nil }
        guard words.popFirst() == "git" else { return false }
        while let option = words.first, option.hasPrefix("-") {
            words = words.dropFirst(option == "-C" || option == "-c" ? 2 : 1)
        }
        // These only describe the commit they would make.
        return words.popFirst() == "commit" && !words.contains { word in
            ["-h", "--help", "--short", "--long", "--porcelain"].contains(word) || word.hasPrefix("--dry")
                || word.hasPrefix("--porcelain=")
        }
    }
}

/// Splits a shell command into its steps and what joins them.
private struct AgentShellReader {
    private let text: [UInt8]
    private var at = 0
    private var depth = 0
    private var documents: [(end: [UInt8], indented: Bool)] = []

    init(_ text: [UInt8]) { self.text = text }

    private func peek(_ offset: Int = 0) -> UInt8? { at + offset < text.count ? text[at + offset] : nil }
    private func sees(_ word: StaticString) -> Bool {
        word.withUTF8Buffer { word in at + word.count <= text.count && word.indices.allSatisfy { text[at + $0] == word[$0] } }
    }

    /// nil for a command with an unclosed quote, substitution or document.
    mutating func read() -> (steps: [[String]], joints: [String])? {
        var steps: [[String]] = [], joints: [String] = [], words: [String] = []
        var word: [UInt8] = []
        func isSpace(_ byte: UInt8) -> Bool { byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\r") }
        func endWord() {
            if !word.isEmpty { words.append(String(decoding: word, as: UTF8.self)); word = [] }
        }
        func join(_ joint: String) {
            endWord()
            // A line that ends on a joint continues on the next one.
            if !words.isEmpty { steps.append(words); joints.append(joint); words = [] }
        }
        while let byte = peek() {
            if isSpace(byte) { endWord(); at += 1; continue }
            if byte == UInt8(ascii: "#"), word.isEmpty {
                while let next = peek(), next != UInt8(ascii: "\n") { at += 1 }
                continue
            }
            if sees("\\\n") { at += 2; continue }
            if byte == UInt8(ascii: "\n") {
                join("\n")
                guard skipLineEnd() else { return nil }
                continue
            }
            if sees("&&") || sees("||") { join(byte == UInt8(ascii: "&") ? "&&" : "||"); at += 2; continue }
            if byte == UInt8(ascii: ";") { join(";"); at += 1; continue }
            if byte == UInt8(ascii: "|") { join("|"); at += sees("|&") ? 2 : 1; continue }
            if byte == UInt8(ascii: "&"), peek(1) != UInt8(ascii: ">"),
               at == 0 || (text[at - 1] != UInt8(ascii: ">") && text[at - 1] != UInt8(ascii: "<")) {
                join("&"); at += 1; continue
            }
            if byte == UInt8(ascii: ")") { return nil }
            guard let opaque = skipOpaque() else { return nil }
            if opaque { word.append(UInt8(ascii: "Q")) } else { word.append(byte); at += 1 }
        }
        endWord()
        guard documents.isEmpty else { return nil }
        if !words.isEmpty {
            steps.append(words)
        } else if let last = joints.last, last == ";" || last == "\n" {
            // Nothing runs after a closing newline or semicolon.
            joints.removeLast()
        }
        return (steps, joints)
    }

    /// Passes quoted text, a substitution, a subshell or the start of a
    /// here-document. False when there is none here, nil when it never ends.
    private mutating func skipOpaque() -> Bool? {
        guard let byte = peek() else { return false }
        switch byte {
        case UInt8(ascii: "\\"):
            at = min(text.count, at + 2)
            return true
        case UInt8(ascii: "'"):
            guard let end = text[(at + 1)...].firstIndex(of: byte) else { return nil }
            at = end + 1
            return true
        case UInt8(ascii: "\""), UInt8(ascii: "`"):
            at += 1
            while let next = peek(), next != byte {
                if next == UInt8(ascii: "\\") { at = min(text.count, at + 2) }
                else if sees("$(") { guard skipParentheses() else { return nil } }
                else { at += 1 }
            }
            guard peek() != nil else { return nil }
            at += 1
            return true
        case UInt8(ascii: "$") where peek(1) == UInt8(ascii: "("), UInt8(ascii: "("):
            return skipParentheses() ? true : nil
        case UInt8(ascii: "<") where sees("<<<"):
            at += 3
            return true
        case UInt8(ascii: "<") where sees("<<"):
            return openDocument() ? true : nil
        default:
            return false
        }
    }

    private mutating func skipParentheses() -> Bool {
        guard depth < 16 else { return false }
        depth += 1
        defer { depth -= 1 }
        at += peek() == UInt8(ascii: "$") ? 2 : 1
        while let byte = peek() {
            if byte == UInt8(ascii: ")") { at += 1; return true }
            if byte == UInt8(ascii: "\n") { guard skipLineEnd() else { return false }; continue }
            guard let opaque = skipOpaque() else { return false }
            if !opaque { at += 1 }
        }
        return false
    }

    private mutating func openDocument() -> Bool {
        at += 2
        let indented = peek() == UInt8(ascii: "-")
        if indented { at += 1 }
        while peek() == UInt8(ascii: " ") || peek() == UInt8(ascii: "\t") { at += 1 }
        let quote = peek().flatMap { $0 == UInt8(ascii: "'") || $0 == UInt8(ascii: "\"") ? $0 : nil }
        if quote != nil { at += 1 }
        let start = at
        while let byte = peek(), byte == UInt8(ascii: "_") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
            || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20) { at += 1 }
        let end = Array(text[start..<at])
        if let quote {
            guard peek() == quote else { return false }
            at += 1
        }
        guard !end.isEmpty else { return false }
        documents.append((end, indented))
        return true
    }

    /// Passes a newline and the here-documents that start after it.
    private mutating func skipLineEnd() -> Bool {
        at += 1
        for (index, document) in documents.enumerated() {
            var closed = false
            while !closed, at < text.count {
                let end = text[at...].firstIndex(of: UInt8(ascii: "\n")) ?? text.count
                let line = document.indented ? text[at..<end].drop { $0 == UInt8(ascii: "\t") } : text[at..<end]
                closed = line.elementsEqual(document.end)
                // The newline after the last one still ends the command's line.
                at = closed ? end : min(text.count, end + 1)
            }
            guard closed else { return false }
            if index + 1 < documents.count, at < text.count { at += 1 }
        }
        documents = []
        return true
    }
}
