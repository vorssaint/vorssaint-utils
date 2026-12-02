// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LocalizationTests {
    static let languages: [(AppLanguage, Strings)] = [
        (.enUS, .enUS), (.ptBR, .ptBR), (.tr, .tr), (.ru, .ru), (.es, .es),
        (.sk, .sk), (.de, .de), (.fr, .fr), (.it, .it), (.ja, .ja), (.ko, .ko), (.uk, .uk),
        (.zhHans, .zhHans), (.zhTW, .zhTW), (.zhHK, .zhHK), (.ar, .ar), (.fa, .fa),
    ]

    static func fields(_ value: Any) -> [String: String] {
        Dictionary(uniqueKeysWithValues: Mirror(reflecting: value).children.compactMap {
            guard let name = $0.label, let text = $0.value as? String else { return nil }
            return (name, text)
        })
    }

    static func check(_ value: Any, against english: Any, name: String, suite: TestSuite) {
        let values = fields(value)
        let base = fields(english)
        suite.expect(!values.isEmpty && Set(values.keys) == Set(base.keys),
                     "\(name): translated fields match the English schema")
        let empty = values.filter { $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.keys.sorted()
        suite.expect(empty.isEmpty, "\(name): missing text in \(empty.joined(separator: ", "))")
        let dashes = values.filter { $0.value.contains("\u{2014}") }.keys.sorted()
        suite.expect(dashes.isEmpty, "\(name): em-dash in \(dashes.joined(separator: ", "))")
        for (field, original) in base {
            let expected = TestFormat.parse(original)
            guard field.lowercased().contains("format") || expected?.arguments.isEmpty == false else { continue }
            let actual = values[field].flatMap(TestFormat.parse)
            suite.expect(expected != nil && actual?.arguments == expected?.arguments,
                         "\(name).\(field): format arguments retain their positions and types")
        }
    }

    static func formattingChecks(_ suite: TestSuite) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let late = utc.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 23, minute: 5))!
        func clock(_ language: AppLanguage, _ system: String) -> String {
            var style = Date.FormatStyle.dateTime.hour().minute().locale(language.formattingLocale(system: Locale(identifier: system)))
            style.timeZone = utc.timeZone
            return late.formatted(style)
        }
        suite.expect(clock(.enUS, "en_BR") == "23:05" && clock(.enUS, "en_US@hours=h23") == "23:05",
                     "English follows a 24-hour region or clock setting instead of its own 12-hour default")
        suite.expect(clock(.ptBR, "en_US").hasPrefix("11:05"), "a 12-hour system clock is kept in any app language")
        let month = late.formatted(Date.FormatStyle.dateTime.month(.wide)
            .locale(AppLanguage.ptBR.formattingLocale(system: Locale(identifier: "en_US"))))
        suite.expect(month == "setembro", "month and weekday names stay in the app's language")
        suite.expect(AppLanguage.enUS.formattingLocale(system: Locale(identifier: "de_DE")).firstDayOfWeek == .monday,
                     "the first day of the week follows the region")
        suite.expect(clock(.ar, "en_US").contains("11:05") && clock(.ar, "ar_SA@numbers=latn").contains("11:05"),
                     "Arabic keeps the Western digits the system uses, like the counts beside them")
        suite.expect(clock(.ar, "ar_SA").contains("١١:٠٥"), "Arabic-Indic digits chosen for the Mac are kept")
        suite.expect(clock(.fa, "en_US").contains("11:05") && clock(.fa, "fa_IR@numbers=latn").contains("23:05"),
                     "Persian keeps the Western digits the system uses, like the counts beside them")
        suite.expect(clock(.fa, "fa_IR").contains("۲۳:۰۵"), "Persian digits chosen for the Mac are kept")
    }

    static func run(_ suite: TestSuite) {
        formattingChecks(suite)
        suite.expect(Set(languages.map { $0.0 }) == Set(AppLanguage.allCases)
                     && languages.count == AppLanguage.allCases.count,
                     "the base strings cover each app language exactly once")
        suite.expect(!factories.isEmpty, "feature localization factories were discovered")
        func diskPickerText(_ strings: Strings) -> [String] {
            [strings.diskMenuBarStyleLabel, strings.diskMenuBarUsedPercentage,
             strings.diskMenuBarAvailableSpace, strings.diskMenuBarUsedSpace]
        }
        let diskEnglish = diskPickerText(.enUS)
        suite.expect(diskEnglish == ["Disk display", "Used percentage", "Available space", "Used space"],
                     "disk picker uses a dedicated label and complete option names")
        suite.expect(AppLanguage.allCases.filter(\.isRightToLeft) == [.ar, .fa],
                     "Arabic and Persian are the right-to-left interface languages")
        let additional: [(String, (AppLanguage) -> Any)] = [
            ("imageConverter", { MediaImageConverterStrings.localized($0) }),
            ("directionalLayout", { WindowDirectionalStrings.localized($0) }),
            ("stageManager", { WindowStageManagerStrings.localized($0) }),
            ("edgeSnapRestore", { WindowEdgeSnapRestoreStrings.localized($0) }),
            ("pointerDisplay", { PointerDisplayStrings.localized($0) }),
            ("graphScale", { GraphScaleStrings.localized($0) }),
            ("notchLowBattery", { NotchLowBatteryStrings.localized($0) }),
            ("downloadOrganizer", { WhatsAppOrganizerStrings.localized($0) }),
            ("shelfDelivery", { ShelfPromiseDeliveryStrings.localized($0) }),
        ]
        // Arabic makes a noun agree with the number in front of it in forms no
        // single string can hold, so a count goes behind a label instead. What
        // may still follow a bare number is a preposition or a unit
        // abbreviation, which do not inflect. The shelf tooltip picks its own
        // form through the count rule and is left out. Every Arabic catalog is
        // read, nested ones too, since a feature catalog holds counts as well.
        func texts(_ value: Any, path: String) -> [(String, String)] {
            Mirror(reflecting: value).children.flatMap { child -> [(String, String)] in
                let name = path + "." + (child.label ?? "")
                if let text = child.value as? String { return [(name, text)] }
                return texts(child.value, path: name)
            }
        }
        let agreeing = try! NSRegularExpression(pattern: "%(\\d+\\$)?l{0,2}d ([\\x{0600}-\\x{06FF}/]+)")
        let invariant: Set<String> = ["من", "إلى", "د", "ث", "ي", "دورة/د", "إطار/ث"]
        let arabic = [("strings", Strings.ar as Any)] + (factories + additional).map { ($0.0, $0.1(.ar)) }
        for (catalog, value) in arabic {
            for (name, text) in texts(value, path: catalog) where !name.contains(".shelfTooltip") {
                let range = NSRange(text.startIndex..., in: text)
                for match in agreeing.matches(in: text, range: range) {
                    let word = Range(match.range(at: 2), in: text).map { String(text[$0]) } ?? ""
                    suite.expect(invariant.contains(word),
                                 "Arabic \(name) puts a bare number in front of “\(word)”")
                }
            }
        }
        // Persian shares a script with Arabic but not its letters: Persian writes
        // ی and ک where Arabic has ي and ك, and has no ة or ى. One of them in a
        // Persian string is Arabic text that slipped in, and it reads as a typo
        // to a Persian reader. Each catalog is read, nested ones too.
        let persian = [("strings", Strings.fa as Any)] + (factories + additional).map { ($0.0, $0.1(.fa)) }
        let arabicLetters = Set("\u{064A}\u{0643}\u{0629}\u{0649}")
        for (catalog, value) in persian {
            for (name, text) in texts(value, path: catalog) {
                suite.expect(!text.contains { arabicLetters.contains($0) },
                             "Persian \(name) uses an Arabic-only letter")
                suite.expect(!text.contains("  ") && !text.hasPrefix("\u{200C}") && !text.hasSuffix("\u{200C}"),
                             "Persian \(name) has stray spacing")
            }
        }
        // A value put into a right-to-left sentence is often a Latin name or a
        // path. Each one is isolated, so it cannot reorder the words around it,
        // and a sentence that opens with a Latin word carries a right-to-left
        // mark, so its paragraph still reads from the right.
        let specifier = try! NSRegularExpression(pattern: "(?<!%)%(\\d+\\$)?@(%%)?")
        func opensLatin(_ text: String) -> Bool {
            var depth = 0
            // A number specifier's letter is not part of the sentence.
            let words = text.replacingOccurrences(of: "%(\\d+\\$)?[-+ #0]*\\d*(\\.\\d+)?l{0,2}[diufs]",
                                                  with: "", options: .regularExpression)
            for scalar in words.unicodeScalars {
                if scalar == "\u{200F}" { return false }
                if scalar == "\u{2068}" { depth += 1; continue }
                if scalar == "\u{2069}" { depth -= 1; continue }
                guard depth == 0, scalar.properties.isAlphabetic else { continue }
                return scalar.isASCII
            }
            return false
        }
        for (catalog, value) in arabic + persian {
            for (name, text) in texts(value, path: catalog)
            where !name.lowercased().contains("keyword") && text.range(of: "\\p{Arabic}", options: .regularExpression) != nil {
                let whole = text as NSString
                for match in specifier.matches(in: text, range: NSRange(location: 0, length: whole.length)) {
                    let before = match.range.location > 0 ? whole.character(at: match.range.location - 1) : 0
                    let end = match.range.location + match.range.length
                    let after = end < whole.length ? whole.character(at: end) : 0
                    suite.expect(before == 0x2068 && after == 0x2069, "\(name): an inserted value is not isolated")
                }
                suite.expect(!opensLatin(text), "\(name): opens with a Latin word and reads left to right")
            }
        }
        for (language, strings) in languages {
            suite.expect(!strings.zoomControlNote.isEmpty,
                         "Pinch Zoom explains screen-zoom overlap in \(language.rawValue)")
            if language != .enUS {
                suite.expect(strings.zoomControlNote != Strings.enUS.zoomControlNote,
                             "the Zoom warning is translated in \(language.rawValue)")
            }
            suite.expect(strings.diskMenuBarStyleLabel != FeatureStrings.menuBarAppearance(language).label,
                         "disk picker label is distinct from usage display in \(language.rawValue)")
            suite.expect(Set(diskPickerText(strings).dropFirst()).count == 3,
                         "disk picker options are distinct in \(language.rawValue)")
            if language != .enUS {
                suite.expect(zip(diskPickerText(strings), diskEnglish).allSatisfy { $0 != $1 },
                             "disk picker translates every field in \(language.rawValue)")
            }
            check(strings, against: Strings.enUS, name: "strings/\(language.rawValue)", suite: suite)
            for (name, factory) in factories + additional {
                check(factory(language), against: factory(.enUS),
                      name: "\(name)/\(language.rawValue)", suite: suite)
            }
        }
    }
}

/// Compare argument identities, not sorted conversion letters: swapping %1$d
/// and %2$@ is unsafe even though the old sorted list looked unchanged.
struct TestFormat {
    let arguments: [Int: String]
    let conversions: [String]
    private static let token = try! NSRegularExpression(
        pattern: #"%(?:([1-9][0-9]*)\$)?[-+ #0']*[0-9]*(?:\.[0-9]+)?(hh|ll|[hljztLq])?([@diuoxXfFeEgGaAcCsSp])"#)

    static func parse(_ text: String) -> TestFormat? {
        let string = text as NSString
        var cursor = 0
        var nextArgument = 1
        var arguments: [Int: String] = [:]
        var conversions: [String] = []
        var usesPositions: Bool?
        while cursor < string.length {
            guard string.character(at: cursor) == 37 else { cursor += 1; continue }
            if cursor + 1 < string.length, string.character(at: cursor + 1) == 37 {
                cursor += 2
                continue
            }
            guard let match = token.firstMatch(in: text, options: .anchored,
                range: NSRange(location: cursor, length: string.length - cursor)) else { return nil }
            func capture(_ index: Int) -> String {
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : string.substring(with: range)
            }
            let position = Int(capture(1))
            if !capture(1).isEmpty && position == nil { return nil }
            if let usesPositions, usesPositions != (position != nil) { return nil }
            usesPositions = position != nil
            let index = position ?? nextArgument
            let conversion = capture(2) + capture(3)
            if let previous = arguments[index], previous != conversion { return nil }
            arguments[index] = conversion
            conversions.append(conversion)
            nextArgument += 1
            cursor = NSMaxRange(match.range)
        }
        return TestFormat(arguments: arguments, conversions: conversions)
    }
}
