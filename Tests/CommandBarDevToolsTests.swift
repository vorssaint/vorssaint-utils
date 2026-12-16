// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum CommandBarDevToolsTests {
    /// Deterministic bytes for generated UUIDs.
    private struct FixedGenerator: RandomNumberGenerator {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// The instant RFC 9562's test vectors use: 2022-02-22 19:22:22 UTC.
    private static let rfcInstant = Date(timeIntervalSince1970: 1_645_557_742)

    private static func evaluate(_ input: String, now: Date = rfcInstant) -> CommandBarDevTools.Result? {
        var generator = FixedGenerator()
        return CommandBarDevTools.evaluate(input, now: now, using: &generator)
    }

    static func run(_ suite: TestSuite) {
        // MARK: UUID

        // RFC 9562 appendix A vectors for the name-based versions.
        suite.expect(evaluate("uuid v3 dns www.example.com")?.value == "5df41881-3aed-3515-88a7-2f4a814cf09e",
                     "v3 matches RFC 9562 A.2, got \(String(describing: evaluate("uuid v3 dns www.example.com")?.value))")
        suite.expect(evaluate("uuid v5 dns www.example.com")?.value == "2ed6657d-e927-568b-95e1-2665a8aea6a2",
                     "v5 matches RFC 9562 A.4, got \(String(describing: evaluate("uuid v5 dns www.example.com")?.value))")
        suite.expect(evaluate("UUID 5 6ba7b810-9dad-11d1-80b4-00c04fd430c8 www.example.com")?.value
                        == "2ed6657d-e927-568b-95e1-2665a8aea6a2",
                     "a namespace can be written as a UUID, and the version without its v")
        suite.expect(evaluate("uuid v5 dns www.example.com")?.isGenerated == false
                        && evaluate("uuid v4")?.isGenerated == true,
                     "name-based UUIDs are derived, the others generated")

        // The time-based versions carry the RFC's timestamp in their fields.
        let v1 = evaluate("uuid v1")?.value ?? ""
        suite.expect(v1.hasPrefix("c232ab00-9414-11ec-"), "v1 lays out the time as RFC 9562 A.1, got \(v1)")
        let v6 = evaluate("uuid v6")?.value ?? ""
        suite.expect(v6.hasPrefix("1ec9414c-232a-6b00-"), "v6 lays out the time as RFC 9562 A.5, got \(v6)")
        let v7 = evaluate("uuid v7")?.value ?? ""
        suite.expect(v7.hasPrefix("017f22e2-79b0-7"), "v7 starts with the Unix milliseconds as RFC 9562 A.6, got \(v7)")

        let shape = try! NSRegularExpression(
            pattern: "^[0-9a-f]{8}-[0-9a-f]{4}-([0-9a-f])[0-9a-f]{3}-([89ab])[0-9a-f]{3}-[0-9a-f]{12}$")
        for (input, version) in [("uuid", "4"), ("guid", "4"), ("uuid v1", "1"), ("uuid v3 url https://x.org", "3"),
                                 ("uuid v4", "4"), ("uuid v5 oid 1.3.6.1", "5"), ("uuid v6", "6"), ("uuid v7", "7")] {
            let value = evaluate(input)?.value ?? ""
            let match = shape.firstMatch(in: value, range: NSRange(value.startIndex..., in: value))
            let nibble = match.flatMap { Range($0.range(at: 1), in: value) }.map { String(value[$0]) }
            suite.expect(nibble == version,
                         "\(input) gives a lowercase RFC 9562 version \(version) UUID with its variant bits, got \(value)")
        }
        let v1Node = evaluate("uuid v1")?.value.split(separator: "-").last.map(String.init) ?? ""
        suite.expect(UInt8(v1Node.prefix(2), radix: 16).map { $0 & 1 == 1 } == true,
                     "a random v1 node sets the multicast bit")

        var system = SystemRandomNumberGenerator()
        let first = CommandBarDevTools.evaluate("uuid", now: Date(), using: &system)?.value
        let second = CommandBarDevTools.evaluate("uuid", now: Date(), using: &system)?.value
        suite.expect(first != nil && first != second, "each random UUID is new")

        // The bar rebuilds its list for the same query; the UUID shown must not
        // change under the person until it is copied or the query changes.
        CommandBarDevTools.forgetGenerated()
        let shown = CommandBarDevTools.answer(for: "uuid v7")?.value
        suite.expect(shown != nil && CommandBarDevTools.answer(for: "uuid v7")?.value == shown,
                     "a generated answer stays put while its query does")
        CommandBarDevTools.forgetGenerated()
        suite.expect(CommandBarDevTools.answer(for: "uuid v7")?.value != shown,
                     "after a copy the same query generates a new UUID")
        let kept = CommandBarDevTools.answer(for: "uuid")?.value
        _ = CommandBarDevTools.answer(for: "uuid v4")
        suite.expect(CommandBarDevTools.answer(for: "uuid")?.value != kept,
                     "a changed query lets the next answer be generated afresh")
        CommandBarDevTools.forgetGenerated()

        for input in ["uuid v2", "uuid v9", "uuid vx", "uuid v4 extra", "uuid v5", "uuid v5 dns",
                      "uuid v5 nowhere example.com", "uuidgen", "my uuid"] {
            suite.expect(evaluate(input) == nil, "\(input.debugDescription) is left to the search")
        }

        // MARK: Base64

        for (input, expected) in [
            ("base64 hello world", "aGVsbG8gd29ybGQ="),
            ("b64 encode héllo", "aMOpbGxv"),
            ("base64 decode aGVsbG8gd29ybGQ=", "hello world"),
            ("base64 decode aGVsbG8gd29ybGQ", "hello world"),
            ("b64 -d aMOpbGxv", "héllo"),
            ("base64 decode PDw_Pz4-", "<<??>>"),
        ] {
            suite.expect(evaluate(input)?.value == expected,
                         "\(input) gives \(expected), got \(String(describing: evaluate(input)?.value))")
        }
        for input in ["base64", "base64 decode", "base64 decode !!!", "base64 decode abcde", "base64 decode /w=="] {
            suite.expect(evaluate(input) == nil, "\(input.debugDescription) has no Base64 answer")
        }

        // MARK: URL

        for (input, expected) in [
            ("url encode a b&c=d/é", "a%20b%26c%3Dd%2F%C3%A9"),
            ("urlencode x~y_z.-", "x~y_z.-"),
            ("url decode a%20b%26c%3Dd%2F%C3%A9", "a b&c=d/é"),
            ("urldecode q%3D1", "q=1"),
        ] {
            suite.expect(evaluate(input)?.value == expected,
                         "\(input) gives \(expected), got \(String(describing: evaluate(input)?.value))")
        }
        for input in ["url", "url encode", "url github.com", "url decode %E0%A4%A"] {
            suite.expect(evaluate(input) == nil, "\(input.debugDescription) has no URL answer")
        }

        // MARK: JSON

        let pretty = evaluate(#"json {"b":1,"a":[1, 2.50,{}],"s":"x, {y}: \"z\"","e":[]}"#)
        suite.expect(pretty?.value == """
            {
              "b": 1,
              "a": [
                1,
                2.50,
                {}
              ],
              "s": "x, {y}: \\"z\\"",
              "e": []
            }
            """, "formatting keeps key order, number spelling and string contents: \(pretty?.value ?? "nil")")
        suite.expect(pretty?.display == #"{"b":1,"a":[1,2.50,{}],"s":"x, {y}: \"z\"","e":[]}"#,
                     "the row shows the JSON on one line")
        let minified = evaluate("json min {\n  \"a\" : [ 1 , true , null ]\n}")
        suite.expect(minified?.value == #"{"a":[1,true,null]}"# && minified?.label == "json min",
                     "json min drops the spacing, got \(minified?.value ?? "nil")")
        suite.expect(evaluate("json format [ ]")?.value == "[]", "an empty array stays on one line")
        for input in ["json", "json {", #"json {"a":}"#, "json 42", #"json "text""#, "json hello"] {
            suite.expect(evaluate(input) == nil, "\(input.debugDescription) is not JSON to format")
        }
        let huge = "json [" + String(repeating: "1,", count: CommandBarDevTools.maximumInputBytes) + "1]"
        suite.expect(evaluate(huge) == nil, "oversized input is left alone")

        // MARK: Unix time

        suite.expect(evaluate("unix")?.value == "1645557742" && evaluate("unix")?.isGenerated == true,
                     "unix alone is the current time in seconds")
        for (input, expected) in [
            ("unix 1645557742", "2022-02-22T19:22:22Z"),
            ("epoch 1645557742000", "2022-02-22T19:22:22Z"),
            ("timestamp 1645557742123", "2022-02-22T19:22:22.123Z"),
            ("unix 0", "1970-01-01T00:00:00Z"),
            ("unix 2022-02-22T19:22:22Z", "1645557742"),
            ("unix 2022-02-22T22:22:22+03:00", "1645557742"),
        ] {
            suite.expect(evaluate(input)?.value == expected,
                         "\(input) gives \(expected), got \(String(describing: evaluate(input)?.value))")
        }
        for input in ["unix time", "unix 99999999999999999", "unix -9223372036854775808", "unix 2022-02-22"] {
            suite.expect(evaluate(input) == nil, "\(input.debugDescription) has no Unix time answer")
        }

        // Everything else stays with the rest of the bar.
        for input in ["", "safari", "5 km to mi", "#fff to rgb", "in 3 weeks"] {
            suite.expect(evaluate(input) == nil, "\(input.debugDescription) is not a developer tool")
        }
    }
}
