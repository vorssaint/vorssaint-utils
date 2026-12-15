// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Indexes just one JSON object's fields. Strings and nested payloads are
/// skipped in place; only explicitly requested small fields are decoded.
/// A nested tool result can never supply an envelope's type or agentId.
struct AgentLogObject {
    private let data: Data
    private let fields: [String: Range<Int>]

    init?(_ data: Data, range: Range<Int>? = nil, firstArrayElement: Bool = false) {
        let range = range ?? 0..<data.count
        guard range.lowerBound >= 0, range.upperBound <= data.count else { return nil }
        let fields: [String: Range<Int>]? = data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            var position = range.lowerBound
            func space() {
                while position < range.upperBound, [9, 10, 13, 32].contains(bytes[position]) { position += 1 }
            }
            func quoted() -> Range<Int>? {
                let start = position
                guard position < range.upperBound, bytes[position] == 0x22 else { return nil }
                position += 1
                while position < range.upperBound {
                    guard let base = bytes.baseAddress,
                          let found = memchr(base + position, 0x22, range.upperBound - position) else { return nil }
                    let quote = base.distance(to: found.assumingMemoryBound(to: UInt8.self))
                    var back = quote
                    while back > start, bytes[back - 1] == 0x5C { back -= 1 }
                    position = quote + 1
                    if (quote - back).isMultiple(of: 2) { return start..<position }
                }
                return nil
            }
            func value() -> Range<Int>? {
                let start = position
                guard position < range.upperBound else { return nil }
                if bytes[position] == 0x22 { return quoted() }
                if bytes[position] == 0x7B || bytes[position] == 0x5B {
                    var closing: [UInt8] = []
                    repeat {
                        guard position < range.upperBound else { return nil }
                        switch bytes[position] {
                        case 0x22:
                            guard quoted() != nil else { return nil }
                            continue
                        case 0x7B: closing.append(0x7D)
                        case 0x5B: closing.append(0x5D)
                        case 0x7D, 0x5D:
                            guard closing.popLast() == bytes[position] else { return nil }
                        default: break
                        }
                        guard closing.count <= 128 else { return nil }
                        position += 1
                    } while !closing.isEmpty
                } else {
                    while position < range.upperBound, ![9, 10, 13, 32, 0x2C, 0x7D].contains(bytes[position]) {
                        position += 1
                    }
                }
                return position > start ? start..<position : nil
            }
            space()
            if firstArrayElement {
                guard position < range.upperBound, bytes[position] == 0x5B else { return nil }
                position += 1
                space()
            }
            guard position < range.upperBound, bytes[position] == 0x7B else { return nil }
            position += 1
            space()
            var fields: [String: Range<Int>] = [:]
            if position < range.upperBound, bytes[position] != 0x7D {
                while true {
                    guard let keyRange = quoted(), keyRange.count <= 256,
                          let key = Self.string(data, range: keyRange),
                          fields[key] == nil else { return nil }
                    space()
                    guard position < range.upperBound, bytes[position] == 0x3A else { return nil }
                    position += 1
                    space()
                    guard let field = value() else { return nil }
                    fields[key] = field
                    space()
                    guard position < range.upperBound else { return nil }
                    if bytes[position] != 0x2C { break }
                    position += 1
                    space()
                }
            }
            guard position < range.upperBound, bytes[position] == 0x7D else { return nil }
            position += 1
            space()
            if firstArrayElement {
                guard position < range.upperBound, [0x2C, 0x5D].contains(bytes[position]) else { return nil }
                return fields
            }
            return position == range.upperBound ? fields : nil
        }
        guard let fields else { return nil }
        self.data = data
        self.fields = fields
    }

    func value(_ key: String) -> Any? {
        guard let range = fields[key] else { return nil }
        if data[range.lowerBound] == 0x22 { return Self.string(data, range: range) }
        return try? JSONSerialization.jsonObject(with: data.subdata(in: range), options: .fragmentsAllowed)
    }

    func string(_ key: String) -> String? {
        fields[key].flatMap { Self.string(data, range: $0) }
    }

    /// Do not decode an oversized or nested value as response metadata.
    func string(_ key: String, maxBytes: Int) -> String? {
        guard let range = fields[key], range.count <= maxBytes + 2 else { return nil }
        return Self.string(data, range: range)
    }

    func unsignedInteger(_ key: String) -> Int? {
        guard let range = fields[key], (1...15).contains(range.count),
              data[range].allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(String(decoding: data[range], as: UTF8.self))
    }

    private static func string(_ data: Data, range: Range<Int>) -> String? {
        guard range.count >= 2, data[range.lowerBound] == 0x22, data[range.upperBound - 1] == 0x22 else { return nil }
        let contents = (range.lowerBound + 1)..<(range.upperBound - 1)
        if !data[contents].contains(0x5C) { return String(decoding: data[contents], as: UTF8.self) }
        return (try? JSONSerialization.jsonObject(with: data.subdata(in: range), options: .fragmentsAllowed)) as? String
    }

    func object(_ key: String) -> AgentLogObject? {
        fields[key].flatMap { AgentLogObject(data, range: $0) }
    }

    func firstObject(inArray key: String) -> AgentLogObject? {
        fields[key].flatMap { AgentLogObject(data, range: $0, firstArrayElement: true) }
    }

    /// The first bytes of a string in its on-disk JSON encoding. This lets a
    /// reader inspect a short metadata tag without decoding the message body.
    func stringPrefix(_ key: String, maxBytes: Int) -> Data? {
        guard let range = fields[key], range.count >= 2, data[range.lowerBound] == 0x22, maxBytes >= 0 else { return nil }
        let start = range.lowerBound + 1
        return data[start..<(start + min(maxBytes, range.count - 2))]
    }

    func hasItems(_ key: String) -> Bool {
        guard let range = fields[key], data[range.lowerBound] == 0x5B else { return false }
        return data[(range.lowerBound + 1)..<range.upperBound]
            .first(where: { ![9, 10, 13, 32].contains($0) }) != 0x5D
    }

    /// Visits each top-level JSON object inside an array field without
    /// deserializing the array or its sibling payloads. Return false from
    /// `body` to stop early.
    func forEachObject(inArray key: String, _ body: (AgentLogObject) -> Bool) {
        guard let range = fields[key], range.count >= 2,
              data[range.lowerBound] == 0x5B, data[range.upperBound - 1] == 0x5D else { return }
        var elementRanges: [Range<Int>] = []
        let valid: Bool = data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let end = range.upperBound - 1
            var position = range.lowerBound + 1
            func space() {
                while position < end, [9, 10, 13, 32].contains(bytes[position]) { position += 1 }
            }
            func quoted() -> Bool {
                let start = position
                guard position < end, bytes[position] == 0x22 else { return false }
                position += 1
                while position < end {
                    guard let base = bytes.baseAddress,
                          let found = memchr(base + position, 0x22, end - position) else { return false }
                    let quote = base.distance(to: found.assumingMemoryBound(to: UInt8.self))
                    var back = quote
                    while back > start, bytes[back - 1] == 0x5C { back -= 1 }
                    position = quote + 1
                    if (quote - back).isMultiple(of: 2) { return true }
                }
                return false
            }
            func skipValue() -> Range<Int>? {
                let start = position
                guard position < end else { return nil }
                if bytes[position] == 0x22 { return quoted() ? start..<position : nil }
                if bytes[position] == 0x7B || bytes[position] == 0x5B {
                    var closing: [UInt8] = []
                    repeat {
                        guard position < end else { return nil }
                        switch bytes[position] {
                        case 0x22:
                            guard quoted() else { return nil }
                            continue
                        case 0x7B: closing.append(0x7D)
                        case 0x5B: closing.append(0x5D)
                        case 0x7D, 0x5D:
                            guard closing.popLast() == bytes[position] else { return nil }
                        default: break
                        }
                        guard closing.count <= 128 else { return nil }
                        position += 1
                    } while !closing.isEmpty
                    return start..<position
                }
                while position < end, ![9, 10, 13, 32, 0x2C].contains(bytes[position]) { position += 1 }
                return position > start ? start..<position : nil
            }
            space()
            while position < end {
                guard let item = skipValue() else { return false }
                if bytes[item.lowerBound] == 0x7B { elementRanges.append(item) }
                space()
                if position < end {
                    guard bytes[position] == 0x2C else { return false }
                    position += 1
                    space()
                }
            }
            return true
        }
        guard valid else { return }
        for itemRange in elementRanges {
            guard let element = AgentLogObject(data, range: itemRange) else { continue }
            if !body(element) { break }
        }
    }
}
