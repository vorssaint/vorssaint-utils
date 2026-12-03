// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation

/// Small developer tools answered in the command bar: "uuid v7",
/// "base64 decode aGVsbG8=", "url encode a b&c", "json {"a":1}",
/// "unix 1700000000" (issue #4194).
///
/// Strict like the calculator: each answer starts with its command word, and
/// anything short of a complete command is left to the search. Everything is
/// computed locally and nothing touches the network.
enum CommandBarDevTools {
    struct Result: Equatable {
        /// What Return copies.
        let value: String
        /// The same value on one line, for the row title.
        let display: String
        /// The command that produced it, written the way it is typed.
        let label: String
        let symbol: String
        /// A generated value (a random UUID, the current time) differs on every
        /// evaluation; derived ones always give the same answer.
        let isGenerated: Bool
    }

    /// JSON pasted into the bar can be long. Larger input is left alone
    /// rather than parsed on the main thread at every keystroke.
    static let maximumInputBytes = 262_144

    /// The list is rebuilt while the query stays the same (a file search
    /// landing, for one), so a generated value is kept for its query until it
    /// is copied or the query changes; otherwise the UUID would change under
    /// the person's eyes. Main thread only, like the rest of the bar.
    private static var lastGenerated: (query: String, result: Result)?

    /// The answer the bar shows for `query`, stable across rebuilds of the list.
    static func answer(for query: String, now: Date = Date()) -> Result? {
        if let kept = lastGenerated, kept.query == query { return kept.result }
        let result = evaluate(query, now: now)
        lastGenerated = result.flatMap { $0.isGenerated ? (query, $0) : nil }
        return result
    }

    /// Called once a generated value is copied, so the next one is fresh.
    static func forgetGenerated() { lastGenerated = nil }

    static func evaluate(_ input: String, now: Date = Date()) -> Result? {
        var generator = SystemRandomNumberGenerator()
        return evaluate(input, now: now, using: &generator)
    }

    static func evaluate<R: RandomNumberGenerator>(_ input: String, now: Date,
                                                   using generator: inout R) -> Result? {
        guard input.utf8.count <= maximumInputBytes else { return nil }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let (command, rest) = splitFirstWord(trimmed)
        switch command.lowercased() {
        case "uuid", "guid":
            return uuid(rest, now: now, using: &generator)
        case "base64", "b64":
            return base64(rest)
        case "url":
            return url(rest)
        case "urlencode":
            return url("encode " + rest)
        case "urldecode":
            return url("decode " + rest)
        case "json":
            return json(rest)
        case "unix", "epoch", "timestamp":
            return unix(rest, now: now)
        default:
            return nil
        }
    }

    // MARK: - UUID

    static let namespaces: [String: String] = [
        "dns": "6ba7b810-9dad-11d1-80b4-00c04fd430c8",
        "url": "6ba7b811-9dad-11d1-80b4-00c04fd430c8",
        "oid": "6ba7b812-9dad-11d1-80b4-00c04fd430c8",
        "x500": "6ba7b814-9dad-11d1-80b4-00c04fd430c8",
    ]

    /// 100 ns intervals between the Gregorian epoch (1582-10-15), which
    /// versions 1 and 6 count from, and the Unix epoch.
    private static let gregorianOffset: UInt64 = 0x01B2_1DD2_1381_4000

    /// "uuid" alone is a random version 4. Versions 3 and 5 need a namespace
    /// (dns, url, oid, x500 or a UUID) and a name: "uuid v5 dns example.com".
    private static func uuid<R: RandomNumberGenerator>(_ rest: String, now: Date,
                                                       using generator: inout R) -> Result? {
        let (versionWord, nameAndSpace) = splitFirstWord(rest)
        var versionText = versionWord.lowercased()
        if versionText.hasPrefix("v") { versionText.removeFirst() }
        guard let version = versionWord.isEmpty ? 4 : Int(versionText) else { return nil }
        var bytes: [UInt8]
        switch version {
        case 1, 6:
            guard nameAndSpace.isEmpty else { return nil }
            bytes = timeBasedUUID(version: version, now: now, using: &generator)
        case 4:
            guard nameAndSpace.isEmpty else { return nil }
            bytes = (0..<16).map { _ in generator.next() }
        case 7:
            guard nameAndSpace.isEmpty else { return nil }
            let milliseconds = UInt64(max(0, (now.timeIntervalSince1970 * 1000).rounded(.down)))
            bytes = (0..<6).map { UInt8(truncatingIfNeeded: milliseconds >> (40 - 8 * UInt64($0))) }
                + (0..<10).map { _ in generator.next() }
        case 3, 5:
            let (spaceWord, name) = splitFirstWord(nameAndSpace)
            guard !name.isEmpty,
                  let namespace = UUID(uuidString: namespaces[spaceWord.lowercased()] ?? spaceWord)
            else { return nil }
            let input = Data(withUnsafeBytes(of: namespace.uuid) { Array($0) } + Array(name.utf8))
            bytes = version == 3 ? Array(Insecure.MD5.hash(data: input)) : Array(Insecure.SHA1.hash(data: input))
            bytes = Array(bytes.prefix(16))
        default:
            return nil
        }
        bytes[6] = (bytes[6] & 0x0F) | UInt8(version << 4)
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let text = formatUUID(bytes)
        let generated = version != 3 && version != 5
        return Result(value: text, display: text, label: "uuid v\(version)",
                      symbol: "number.square", isGenerated: generated)
    }

    /// Versions 1 and 6 carry the time in 100 ns steps since 1582; the clock
    /// sequence and node are random, with the multicast bit set on the node
    /// as RFC 9562 asks when it is not a real MAC address.
    private static func timeBasedUUID<R: RandomNumberGenerator>(version: Int, now: Date,
                                                                using generator: inout R) -> [UInt8] {
        let seconds = max(0, now.timeIntervalSince1970)
        let whole = UInt64(seconds.rounded(.down))
        let fraction = UInt64(((seconds - Double(whole)) * 10_000_000).rounded(.down))
        let timestamp = (whole * 10_000_000 + fraction + gregorianOffset) & 0x0FFF_FFFF_FFFF_FFFF
        let fields: [(UInt64, Int)]
        if version == 1 {
            // time_low, time_mid, time_high (the version nibble goes on top).
            fields = [(timestamp & 0xFFFF_FFFF, 4), ((timestamp >> 32) & 0xFFFF, 2), (timestamp >> 48, 2)]
        } else {
            // The same clock, most significant bits first so the text sorts by time.
            fields = [(timestamp >> 28, 4), ((timestamp >> 12) & 0xFFFF, 2), (timestamp & 0x0FFF, 2)]
        }
        var bytes: [UInt8] = []
        for (value, width) in fields {
            for index in (0..<width).reversed() {
                bytes.append(UInt8(truncatingIfNeeded: value >> (8 * UInt64(index))))
            }
        }
        bytes += (0..<8).map { _ in generator.next() }
        bytes[10] |= 0x01
        return bytes
    }

    private static func formatUUID(_ bytes: [UInt8]) -> String {
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let cuts = [8, 12, 16, 20]
        var text = ""
        for (index, character) in hex.enumerated() {
            if cuts.contains(index) { text.append("-") }
            text.append(character)
        }
        return text
    }

    // MARK: - Base64

    /// "base64 text" and "base64 encode text" encode; "base64 decode …"
    /// decodes standard or URL-safe Base64, with or without padding, as long
    /// as the result is text.
    private static func base64(_ rest: String) -> Result? {
        let (mode, payload) = direction(rest)
        guard !payload.isEmpty else { return nil }
        if mode == .decode {
            var cleaned = payload.filter { !$0.isWhitespace }
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            guard cleaned.count % 4 != 1 else { return nil }
            cleaned += String(repeating: "=", count: (4 - cleaned.count % 4) % 4)
            guard let data = Data(base64Encoded: cleaned),
                  let text = String(data: data, encoding: .utf8), !text.isEmpty
            else { return nil }
            return derived(text, label: "base64 decode", symbol: "lock.open")
        }
        return derived(Data(payload.utf8).base64EncodedString(), label: "base64 encode", symbol: "lock")
    }

    // MARK: - URL

    /// RFC 3986 unreserved characters; everything else is percent-encoded.
    /// Spelled out because `CharacterSet.alphanumerics` includes non-ASCII letters.
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// "url encode …" or "url decode …". The direction is required here: a
    /// bare "url something" is far more likely a search.
    private static func url(_ rest: String) -> Result? {
        let (word, payload) = splitFirstWord(rest)
        guard !payload.isEmpty else { return nil }
        switch word.lowercased() {
        case "encode":
            guard let encoded = payload.addingPercentEncoding(withAllowedCharacters: unreserved)
            else { return nil }
            return derived(encoded, label: "url encode", symbol: "link")
        case "decode":
            guard let decoded = payload.removingPercentEncoding else { return nil }
            return derived(decoded, label: "url decode", symbol: "link")
        default:
            return nil
        }
    }

    // MARK: - JSON

    /// "json {…}" formats with two-space indentation; "json min {…}" puts it
    /// on one line. Keys keep their order and numbers keep their spelling:
    /// the text is re-spaced, never decoded and written back.
    private static func json(_ rest: String) -> Result? {
        let (word, remainder) = splitFirstWord(rest)
        let minify: Bool
        let payload: String
        switch word.lowercased() {
        case "min", "minify", "compact": (minify, payload) = (true, remainder)
        case "format", "pretty": (minify, payload) = (false, remainder)
        default: (minify, payload) = (false, rest)
        }
        guard payload.first == "{" || payload.first == "[",
              (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) != nil
        else { return nil }
        let compact = respacedJSON(payload, pretty: false)
        let value = minify ? compact : respacedJSON(payload, pretty: true)
        return Result(value: value, display: displayLine(compact),
                      label: minify ? "json min" : "json", symbol: "curlybraces", isGenerated: false)
    }

    /// Re-spaces already validated JSON: whitespace outside strings is dropped
    /// and, when pretty, put back as line breaks and indentation.
    static func respacedJSON(_ text: String, pretty: Bool) -> String {
        let characters = Array(text)
        var output = ""
        var depth = 0
        var inString = false
        var escaped = false
        func newline() {
            output.append("\n")
            output.append(String(repeating: "  ", count: depth))
        }
        func nextSignificant(after index: Int) -> Character? {
            characters[(index + 1)...].first { !$0.isWhitespace }
        }
        for (index, character) in characters.enumerated() {
            if inString {
                output.append(character)
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { inString = false }
                continue
            }
            if character.isWhitespace { continue }
            switch character {
            case "\"":
                inString = true
                output.append(character)
            case "{", "[":
                output.append(character)
                let closing: Character = character == "{" ? "}" : "]"
                guard nextSignificant(after: index) != closing else { continue }
                depth += 1
                if pretty { newline() }
            case "}", "]":
                // An empty container closes right after it opened.
                if let last = output.last, last != "{" && last != "[" {
                    depth -= 1
                    if pretty { newline() }
                }
                output.append(character)
            case ",":
                output.append(character)
                if pretty { newline() }
            case ":":
                output.append(pretty ? ": " : ":")
            default:
                output.append(character)
            }
        }
        return output
    }

    // MARK: - Unix time

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let isoFractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// "unix" alone is the current time in seconds. A number becomes an
    /// ISO 8601 date in UTC (13 digits or more read as milliseconds), and an
    /// ISO 8601 date becomes seconds.
    private static func unix(_ rest: String, now: Date) -> Result? {
        if rest.isEmpty {
            let value = String(Int64(now.timeIntervalSince1970.rounded(.down)))
            return Result(value: value, display: value, label: "unix", symbol: "clock",
                          isGenerated: true)
        }
        if let number = Int64(rest) {
            // magnitude, not abs: abs(Int64.min) traps.
            let seconds = number.magnitude >= 100_000_000_000 ? Double(number) / 1000 : Double(number)
            // Beyond year 9999 the ISO form stops being one.
            guard abs(seconds) < 253_402_300_800 else { return nil }
            let date = Date(timeIntervalSince1970: seconds)
            let formatter = seconds.rounded(.down) == seconds ? isoFormatter : isoFractionalFormatter
            return derived(formatter.string(from: date), label: "unix", symbol: "clock")
        }
        guard let date = isoFormatter.date(from: rest) ?? isoFractionalFormatter.date(from: rest)
        else { return nil }
        return derived(String(Int64(date.timeIntervalSince1970.rounded(.down))), label: "unix", symbol: "clock")
    }

    // MARK: - Helpers

    private enum Direction { case encode, decode }

    private static func direction(_ rest: String) -> (Direction, String) {
        let (word, remainder) = splitFirstWord(rest)
        switch word.lowercased() {
        case "decode", "-d": return (.decode, remainder)
        case "encode", "-e": return (.encode, remainder)
        default: return (.encode, rest)
        }
    }

    private static func derived(_ value: String, label: String, symbol: String) -> Result {
        Result(value: value, display: displayLine(value), label: label, symbol: symbol, isGenerated: false)
    }

    /// The first word and everything after the whitespace that follows it,
    /// spacing inside the remainder untouched.
    private static func splitFirstWord(_ text: String) -> (String, String) {
        guard let space = text.firstIndex(where: \.isWhitespace) else { return (text, "") }
        let remainder = text[space...].drop(while: \.isWhitespace)
        return (String(text[..<space]), String(remainder))
    }

    private static func displayLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}
