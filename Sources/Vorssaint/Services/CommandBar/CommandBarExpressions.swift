// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The command bar calculator engine: tokenizes and evaluates arithmetic that
/// mixes numbers and units. A value is a quantity in SI base units plus the
/// dimensions it carries and the unit it displays in, so `5m + 4m` is `9 m`,
/// `5m * 4m` is `20 m²` and `100km / 2h` is `50 km/h` without a separate
/// conversion path.
///
/// Everything that is not a plain number or a unit is refused, because a
/// launcher that guesses at meaning turns sentences into wrong answers.
enum CommandBarExpressions {
    // MARK: - Values

    /// An evaluated quantity. `si` is the SI base value (Kelvin for the
    /// temperature scales); `unit` is the unit the answer shows in and is nil
    /// for a plain number.
    struct Value {
        var si: Double
        var dims: CommandBarUnitCatalog.Dimensions
        var unit: CommandBarUnitCatalog.Unit?
        /// Retained so `+` and `-` read a percentage relative to the left
        /// operand: 10kg + 20% is 12 kg, while `*` and `/` treat it as a plain
        /// fraction.
        var percentRaw: Double?
        /// Whether the value came from an explicit number rather than a bare
        /// unit. Decides the direction of "in": "cm in 5 inches" converts the
        /// numbered side, "5 inches in cm" converts the bare one.
        var hasNumber: Bool
    }

    /// A duration split into a whole larger unit and a remainder: "5 ft 3 in",
    /// "2 hr 25 min", "14 wk 2 d".
    struct Split {
        let larger: (value: Double, unit: CommandBarUnitCatalog.Unit)
        let smaller: (value: Double, unit: CommandBarUnitCatalog.Unit)
        /// The dimensions of the amount, for the answer's numeric value.
        let dims: CommandBarUnitCatalog.Dimensions
    }

    /// What a parse produced: a single value or a split amount.
    enum Outcome {
        case value(Value)
        case split(Split)
    }

    struct Parsed {
        let outcome: Outcome
        let closingBrackets: String
        /// True when the input carried mathematical intent: an operator, a
        /// function, a fraction, a conversion or a unit pair. A lone "5" or
        /// "5 kg" is a search, not an answer.
        let isCalculation: Bool
    }

    /// Words that mean "convert into", across the languages the app speaks.
    /// Shared with the color converter. "in" is on the list and is also the
    /// inch symbol; the calculator's tokenizer resolves that collision by
    /// reading "in" as inches only right after a number.
    static let conversionWords: Set<String> = [
        "to", "in", "into", "as", "em", "para", "pra", "en", "a", "nach", "zu",
        "à", "su", "ke", "->", ">", "→",
    ]

    // MARK: - Entry point

    static func parse(_ input: String,
                      decimalSeparator: String,
                      groupingSeparator: String) -> Parsed? {
        // Preserve valid cubic-foot expressions. Try explicit inch marks before
        // assuming an omitted mark or reading a division as fractional inches.
        for reading in CompactFeetReading.allCases {
            var hasAlternative = false
            var fractions: [MeasuredFraction] = []
            if let tokens = tokenize(input, decimalSeparator: decimalSeparator,
                                     groupingSeparator: groupingSeparator, fractions: &fractions,
                                     compactFeet: reading, hasAlternative: &hasAlternative),
               let parsed = parse(tokens, fractions: fractions) { return parsed }
            if !hasAlternative { break }
        }
        return nil
    }

    private static func parse(_ tokens: [Token], fractions: [MeasuredFraction]) -> Parsed? {
        guard let closings = virtualClosings(for: tokens) else { return nil }
        func evaluate(_ tokens: [Token]) -> Parsed? {
            var parser = Parser(tokens: tokens + closings.map(Token.right))
            guard let parsed = parser.parseWhole() else { return nil }
            return Parsed(outcome: parsed.outcome, closingBrackets: closings,
                          isCalculation: parsed.isCalculation)
        }

        // Both "2/20 ms to s" and "2/20 ms to Hz" are meaningful. For a
        // frequency target let the ordinary division parser try 2 / (20 ms).
        if !fractions.isEmpty, let connector = tokens.firstIndex(where: { $0 == .to || $0 == .inKeyword }),
           case .unit(let target)? = tokens.dropFirst(connector + 1).first,
           target.dimensions == CommandBarUnitCatalog.Dimensions(time: -1),
           connector + 2 == tokens.count || [.to, .inKeyword].contains(tokens[connector + 2]) {
            var division = tokens
            for fraction in fractions.reversed() where fraction.index < connector {
                guard case .unit(let unit) = tokens[fraction.index + 1],
                      unit.dimensions.negated() == target.dimensions else { continue }
                division.replaceSubrange(fraction.index...fraction.index, with: [
                    .number(fraction.numerator, interesting: false), .divide,
                    .number(fraction.denominator, interesting: false),
                ])
            }
            if division.count != tokens.count, let answer = evaluate(division) { return answer }
        }
        return evaluate(tokens)
    }

    // MARK: - Tokens

    private struct MeasuredFraction {
        let index: Int
        let numerator: Double
        let denominator: Double
    }

    private enum Token: Equatable {
        case number(Double, interesting: Bool)
        case unit(CommandBarUnitCatalog.Unit)
        case plus, minus, times, divide, power, percent, mod
        case left(Character)      // the closer this bracket needs
        case right(Character)
        case function(Function)
        case constant(Double)
        case to                      // to/into/as/->/→ conversion keyword
        case inKeyword               // "in" as a conversion word
        case ofWord, offWord, andWord, comma, baseWord, rootWord
        case squared, cubed, powerWord
        case scaleWord(Double)       // thousand/million/billion/trillion
        case timespan                // "timespan"/"duration" split target

        var startsImplicitProduct: Bool {
            switch self {
            case .constant, .function, .left: return true
            default: return false
            }
        }
    }

    /// Named functions the engine knows. Trig functions use radians; `log` is
    /// base 10 unless a second argument names the base.
    private enum Function: String {
        case sqrt, cbrt, abs, round, floor, ceil, min, max, log
        case sin, cos, tan, asin, acos, atan, ln, exp, log10
    }

    // MARK: - Folding and unit symbols

    private static func fold(_ word: String) -> String {
        CommandBarSearch.normalized(word)
    }

    private static func isUnitSymbol(_ c: Character) -> Bool {
        ["\"", "″", "”", "'", "′", "’", "°"].contains(c)
    }

    // MARK: - Tokenizer

    private enum CompactFeetReading: Int, CaseIterable {
        case cubicFeet, markedInches, impliedInches, fractionalInches
    }

    private static func tokenize(_ input: String,
                                 decimalSeparator: String,
                                 groupingSeparator: String,
                                 fractions: inout [MeasuredFraction],
                                 compactFeet: CompactFeetReading,
                                 hasAlternative: inout Bool) -> [Token]? {
        var tokens: [Token] = []
        let characters = Array(input)
        var index = 0
        var argumentLists: [Function?] = []
        let separators = Separators(decimalSeparator: decimalSeparator,
                                    groupingSeparator: groupingSeparator)

        /// Reads one "word" of a unit: a run of letters, or a lone unit symbol
        /// such as the inch double-prime or the degree sign.
        func readUnitWord(at p: inout Int) -> (raw: String, folded: String)? {
            let start = p
            if p < characters.count, characters[p].isLetter {
                while p < characters.count, characters[p].isLetter { p += 1 }
                // "m2", "cm3" and "ft3" are the names of the squared and cubed
                // units; the digits are taken only when they complete a unit,
                // so "5m" stays meters and "25m2" is an area.
                var withDigits = p
                while withDigits < characters.count, characters[withDigits].isNumber { withDigits += 1 }
                if withDigits > p,
                   CommandBarUnitCatalog.unit(named: fold(String(characters[start..<withDigits]))) != nil {
                    p = withDigits
                }
            } else if p < characters.count, isUnitSymbol(characters[p]) {
                p += 1
                if characters[start] == "°", p < characters.count,
                   ["c", "f"].contains(characters[p].lowercased()) { p += 1 }
            } else {
                return nil
            }
            let raw = String(characters[start..<p])
            return (raw, fold(raw))
        }

        /// Matches the longest unit name starting here, so "fl oz", "square
        /// feet" and "miles per hour" read as one unit and not as words.
        func readUnit(at start: Int) -> (unit: CommandBarUnitCatalog.Unit, end: Int, raw: String)? {
            var best: (unit: CommandBarUnitCatalog.Unit, end: Int, raw: String)?
            var p = start
            var words: [(raw: String, folded: String)] = []
            while let word = readUnitWord(at: &p) {
                words.append(word)
                let joined = words.map(\.folded).joined(separator: " ")
                let exact = words.count == 1 ? words[0].raw : nil
                if let unit = CommandBarUnitCatalog.unit(named: joined, exact: exact) {
                    best = (unit, p, words[0].raw)
                }
                // The scale in a catalog symbol such as L/100km is part of
                // the unit. Keep that identity when Tab puts the symbol back.
                if words.count == 1, p + 1 < characters.count, characters[p] == "/",
                   characters[p + 1].isNumber {
                    var end = p + 1
                    while end < characters.count, characters[end].isNumber || characters[end].isLetter { end += 1 }
                    let raw = String(characters[start..<end])
                    if let unit = CommandBarUnitCatalog.unit(named: fold(raw), exact: raw) {
                        return (unit, end, raw)
                    }
                }
                // Extend only across spaces into another word; "5 feet 3
                // inches" stops because 3 is a digit.
                var probe = p
                let beforeSpace = probe
                while probe < characters.count, characters[probe].isWhitespace { probe += 1 }
                guard probe > beforeSpace, probe < characters.count,
                      characters[probe].isLetter || isUnitSymbol(characters[probe]) else { break }
                p = probe
            }
            return best
        }

        /// The article "a"/"an" standing for one, read without consuming more
        /// than the article itself.
        func articleAhead() -> Double? {
            guard index < characters.count, characters[index].isLetter else { return nil }
            var p = index
            while p < characters.count, characters[p].isLetter { p += 1 }
            let raw = String(characters[index..<p])
            let word = fold(raw)
            guard word == "a" || word == "an" else { return nil }
            guard raw != "A", tokens.isEmpty || tokens.last == .inKeyword,
                  unitAhead(at: p) else { return nil }
            index = p
            return 1
        }

        func unitAhead(at start: Int, asConversionTarget: Bool = false) -> Bool {
            var p = start
            while p < characters.count, characters[p].isWhitespace { p += 1 }
            guard let next = readUnit(at: p) else { return false }
            // In "5 ft 11 in in cm" the second "in" introduces a target.
            // In "5 ft 11 in in" that same word is the target (inches).
            if asConversionTarget, conversionWords.contains(fold(next.raw)) {
                return !unitAhead(at: next.end, asConversionTarget: true)
            }
            return true
        }

        func couldStartInches(at digit: Int) -> Bool {
            var next = digit
            var consumedDivision = false
            guard readNumber(characters, &next, separators: separators,
                             unitAhead: { unitAhead(at: $0) }, argumentComma: commaSeparatesArguments,
                             measuredFraction: { _, _ in consumedDivision = true }) != nil else { return false }
            while next < characters.count, characters[next].isWhitespace { next += 1 }
            var required: CompactFeetReading
            if let inch = readUnit(at: next), inch.unit.id == "in",
               fold(inch.raw) != "in" || !unitAhead(at: inch.end, asConversionTarget: true) {
                required = .markedInches
            } else {
                let tail = characters[next...]
                let connector = tail.first?.isLetter == true
                    ? tail.prefix(while: \.isLetter) : tail.prefix { "->→".contains($0) }
                guard conversionWords.contains(fold(String(connector))) else { return false }
                required = .impliedInches
            }
            if consumedDivision { required = .fractionalInches }
            if compactFeet.rawValue >= required.rawValue { return true }
            hasAlternative = true
            return false
        }

        func followsUnitOrMixedRemainder(at start: Int) -> Bool {
            if case .unit? = tokens.last { return true }
            // "5 ft 11 A cm" omits inches. In "11A", the A belongs to the number.
            guard start > 0, characters[start - 1].isWhitespace,
                  case .number? = tokens.last, case .unit(let larger)? = tokens.dropLast().last
            else { return false }
            return CommandBarUnitCatalog.mixedPairs[larger.id] != nil
        }

        // A detached negative inch remainder is invalid (5ft -1in). A binary
        // minus with whitespace on both sides is ordinary subtraction.
        func isNegativeRemainder(at sign: Int) -> Bool {
            guard sign > 0, characters[sign - 1].isWhitespace,
                  case .unit(let larger)? = tokens.last,
                  let pair = CommandBarUnitCatalog.mixedPairs[larger.id] else { return false }
            var p = sign + 1
            guard p < characters.count, characters[p].isNumber else { return false }
            while p < characters.count,
                  characters[p].isNumber || characters[p] == separators.decimal || characters[p] == separators.alternate {
                p += 1
            }
            while p < characters.count, characters[p].isWhitespace { p += 1 }
            guard let word = readUnitWord(at: &p) else { return false }
            return CommandBarUnitCatalog.unit(named: word.folded, exact: word.raw)?.id == pair.remainder.id
        }

        func commaSeparatesArguments(at p: Int) -> Bool {
            guard characters[p] == ",", let function = argumentLists.last ?? nil,
                  function == .min || function == .max || function == .log else { return false }
            if p + 1 < characters.count, characters[p + 1].isWhitespace { return true }
            if p > 0, characters[p - 1].isWhitespace { return true }
            // Keep log(1,000) and localized decimal commas as one argument.
            return function != .log && separators.decimal != ","
        }

        /// A run of two or more signs glued to a number that carries a unit
        /// ("--1 m") is a malformed number, not arithmetic.
        func isMalformedSignedQuantity(at start: Int) -> Bool {
            var p = start
            var signs = 0
            while p < characters.count, characters[p] == "-" || characters[p] == "+" {
                signs += 1
                p += 1
            }
            guard signs >= 2 else { return false }
            let digits = p
            while p < characters.count, characters[p].isNumber { p += 1 }
            guard p > digits else { return false }
            while p < characters.count, characters[p].isWhitespace { p += 1 }
            guard let word = readUnitWord(at: &p) else { return false }
            return CommandBarUnitCatalog.unit(named: word.folded, exact: word.raw) != nil
        }

        /// The marks people put between a number and its unit: ' ′ ’ " ″ ”.
        func isMark(_ raw: String) -> Bool {
            raw == "'" || raw == "′" || raw == "’" || raw == "\"" || raw == "″" || raw == "”"
        }

        /// Reads a run of letters and returns the raw text.
        func readLetterRun() -> String {
            let start = index
            while index < characters.count, characters[index].isLetter { index += 1 }
            return String(characters[start..<index])
        }

        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace {
                index += 1
                continue
            }
            if commaSeparatesArguments(at: index) {
                tokens.append(.comma)
                index += 1
                continue
            }
            if separators.isPart(ofNumber: character), !isUnitSymbol(character) {
                guard let number = readNumber(characters, &index, separators: separators,
                                              unitAhead: { unitAhead(at: $0) }, argumentComma: commaSeparatesArguments,
                                              measuredFraction: { numerator, denominator in
                    fractions.append(MeasuredFraction(index: tokens.count, numerator: numerator,
                                                      denominator: denominator))
                })
                else { return nil }
                tokens.append(.number(number.value, interesting: number.interesting))
                // "1-5 m": a hyphen glued between digits and followed by a unit
                // is a malformed number or a date, never a subtraction.
                if index + 1 < characters.count, characters[index] == "-", characters[index + 1].isNumber {
                    var probe = index + 1
                    while probe < characters.count, characters[probe].isNumber { probe += 1 }
                    while probe < characters.count, characters[probe].isWhitespace { probe += 1 }
                    if let word = readUnitWord(at: &probe),
                       CommandBarUnitCatalog.unit(named: word.folded, exact: word.raw) != nil {
                        return nil
                    }
                }
                continue
            }
            // π is a symbol even when the next character is a letter (2πx2).
            if character == "π" {
                tokens.append(.constant(Double.pi))
                index += 1
                continue
            }
            // A letter or a unit symbol: a unit name, an operator word or a
            // filler word.
            if character.isLetter || isUnitSymbol(character) {
                // "a mile" is one mile, not the ampere the catalog knows: an
                // article right after "in" is a quantity.
                if let article = articleAhead() {
                    tokens.append(.number(article, interesting: false))
                    continue
                }
                let tokenStart = index
                if let matched = readUnit(at: index) {
                    index = matched.end
                    if case .number? = tokens.last, matched.unit.id == "ft3", matched.raw.last == "3",
                       couldStartInches(at: index - 1), let feet = CommandBarUnitCatalog.unit(byID: "ft") {
                        tokens.append(.unit(feet))
                        index -= 1
                        continue
                    }
                    if matched.unit.id == "min" {
                        var p = index
                        while p < characters.count, characters[p].isWhitespace { p += 1 }
                        if fold(matched.raw) == "min", p < characters.count,
                           characters[p] == "(" || characters[p] == "[" {
                            tokens.append(.function(.min))
                            continue
                        }
                    }
                    if matched.unit.id == "a", fold(matched.raw) == "a",
                       followsUnitOrMixedRemainder(at: tokenStart), unitAhead(at: index) {
                        tokens.append(.to)
                        continue
                    }
                    // The word "in" is inches right after a number or after a
                    // conversion word ("5 in to cm", "5.5ft to in"). Spaced,
                    // with a unit after it and a unit already given, it is the
                    // connector: "5ft 11 in cm".
                    var inchesHere: Bool
                    switch tokens.last {
                    case .some(.number(_, _)), .some(.to), .some(.inKeyword): inchesHere = true
                    default: inchesHere = false
                    }
                    if matched.unit.id == "in", fold(matched.raw) == "in", case .number? = tokens.last,
                       tokens.contains(where: { if case .unit = $0 { return true } else { return false } }),
                       tokenStart > 0, characters[tokenStart - 1].isWhitespace,
                       unitAhead(at: index, asConversionTarget: true) {
                        inchesHere = false
                    }
                    if matched.unit.id == "in", fold(matched.raw) == "in", !inchesHere {
                        tokens.append(.inKeyword)
                    } else {
                        // An apostrophe between digits with three digits after it
                        // is grouping, not a foot mark: "1'003" is a number.
                        if isMark(matched.raw), tokenStart > 0, characters[tokenStart - 1].isNumber {
                            var digits = index
                            while digits < characters.count, characters[digits].isNumber { digits += 1 }
                            if digits - index >= 3 { return nil }
                        }
                        tokens.append(.unit(matched.unit))
                    }
                    continue
                }
            }
            if character.isLetter {
                let raw = readLetterRun()
                let lower = fold(raw)
                // A lone x between numbers is the written multiplication sign.
                if raw.count == 1, lower == "x" {
                    tokens.append(.times)
                    continue
                }
                if let token = wordToken(for: lower, characters: characters, index: &index) {
                    if case .function = token, index < characters.count, characters[index].isNumber {
                        return nil
                    }
                    tokens.append(token)
                    continue
                }
                if wordIsFiller(lower) {
                    continue
                }
                return nil
            }
            index += 1
            switch character {
            case "+": tokens.append(.plus)
            case "-", "\u{2212}":
                if character == "-", index < characters.count, characters[index] == ">" {
                    index += 1
                    tokens.append(.to)
                    continue
                }
                if isMalformedSignedQuantity(at: index - 1) || isNegativeRemainder(at: index - 1) { return nil }
                tokens.append(.minus)
            case "*", "\u{00D7}", "x", "X", "\u{00B7}": tokens.append(.times)
            case "/", "\u{00F7}": tokens.append(.divide)
            case "^": tokens.append(.power)
            case "%": tokens.append(.percent)
            case "(", "[":
                if case .function(let function)? = tokens.last { argumentLists.append(function) }
                else { argumentLists.append(nil) }
                tokens.append(.left(character == "(" ? ")" : "]"))
            case ")", "]":
                _ = argumentLists.popLast()
                tokens.append(.right(character))
            case ",", ";": tokens.append(.comma)
            case ">": tokens.append(.to)
            case "\u{2192}": tokens.append(.to)   // →
            default: return nil
            }
        }
        return tokens.isEmpty ? nil : tokens
    }

    /// Words that carry no meaning for a calculation and are skipped, except
    /// "a"/"an" which stand for one of the unit that follows.
    private static func wordIsFiller(_ lower: String) -> Bool {
        ["what", "is", "are", "how", "many", "much", "the", "calculate", "compute", "convert"]
            .contains(lower)
    }

    /// Maps a single word or a short multi-word phrase to a token.
    private static func wordToken(for lower: String,
                                  characters: [Character],
                                  index: inout Int) -> Token? {
        /// True when the next `count` space-separated words match `words`.
        func matchAhead(_ words: [String]) -> Bool {
            var i = index
            for expected in words {
                while i < characters.count, characters[i].isWhitespace { i += 1 }
                let start = i
                while i < characters.count, characters[i].isLetter { i += 1 }
                guard fold(String(characters[start..<i])) == expected else { return false }
            }
            return true
        }
        func consume(_ count: Int) {
            for _ in 0..<count {
                while index < characters.count, characters[index].isWhitespace { index += 1 }
                while index < characters.count, characters[index].isLetter { index += 1 }
            }
        }
        switch lower {
        case "plus": return .plus
        case "minus": return .minus
        case "times": return .times
        case "mod": return .mod
        case "per": return .divide
        case "percent", "percentage": return .percent
        case "squared": return .squared
        case "cubed": return .cubed
        case "and": return .andWord
        case "of", "de", "da", "do", "von", "di", "del", "dal": return .ofWord
        case "off": return .offWord
        case "base": return .baseWord
        case "thousand": return .scaleWord(1e3)
        case "million": return .scaleWord(1e6)
        case "billion": return .scaleWord(1e9)
        case "trillion": return .scaleWord(1e12)
        case "quadrillion": return .scaleWord(1e15)
        case "timespan", "duration": return .timespan
        case "into", "as", "em", "para", "pra", "en", "a", "nach", "zu", "à", "su", "ke":
            return .to
        case "in": return .inKeyword
        case "log":
            // "log10(100)" is the base-ten logarithm; any other glued base
            // ("log100(2)") is a typo, not a calculation.
            var p = index
            while p < characters.count, characters[p].isNumber { p += 1 }
            guard p > index else { return .function(.log) }
            let digits = String(characters[index..<p])
            index = p
            return digits == "10" ? .function(.log10) : nil
        case "raised":
            if matchAhead(["to"]) { consume(1); return .powerWord }
            return nil
        case "divided":
            if matchAhead(["by"]) { consume(1); return .divide }
            return nil
        case "multiplied":
            if matchAhead(["by"]) { consume(1); return .times }
            return nil
        case "exponent":
            return .powerWord
        case "to":
            if matchAhead(["the"]) {
                consume(1)
                if matchAhead(["power"]) {
                    consume(1)
                    if matchAhead(["of"]) { consume(1) }
                }
                return .powerWord
            }
            return .to
        case "square":
            if matchAhead(["root"]) { consume(1); return .rootWord }
            return nil
        case "root":
            return .rootWord
        case "logarithm":
            return .function(.log)
        case "pi", "π": return .constant(Double.pi)
        case "e": return .constant(Foundation.exp(1))
        default:
            if let function = Function(rawValue: lower) { return .function(function) }
            return nil
        }
    }

    // MARK: - Number reading

    /// How this Mac writes numbers, plus the one other separator people type.
    private struct Separators {
        let decimal: Character
        let alternate: Character
        let groupingOnly: Character?

        init(decimalSeparator: String, groupingSeparator: String) {
            let decimal = Character(decimalSeparator.first.map(String.init) ?? ".")
            let grouping = Character(groupingSeparator.first.map(String.init) ?? ",")
            let groupingIsPunctuation = grouping == "." || grouping == ","
            self.decimal = decimal
            if groupingIsPunctuation, grouping != decimal {
                alternate = grouping
                groupingOnly = nil
            } else {
                alternate = decimal == "," ? "." : ","
                groupingOnly = grouping == decimal ? nil : grouping
            }
        }

        func isPart(ofNumber character: Character) -> Bool {
            character.isNumber || character == decimal || character == alternate
                || character == groupingOnly
        }
    }

    private static func readNumber(_ characters: [Character],
                                   _ index: inout Int,
                                   separators: Separators,
                                   unitAhead: (Int) -> Bool,
                                   argumentComma: (Int) -> Bool,
                                   measuredFraction: (Double, Double) -> Void) -> (value: Double, interesting: Bool)? {
        let start = index
        var written = ""
        var interesting = false
        while index < characters.count {
            let character = characters[index]
            if argumentComma(index) { break }
            var apostropheGroup = false
            if (character == "'" || (character == "’" && character == separators.groupingOnly)),
               index > start, characters[index - 1].isNumber {
                var groupEnd = index + 1
                while groupEnd < characters.count, characters[groupEnd].isNumber { groupEnd += 1 }
                apostropheGroup = groupEnd - index == 4
                // A one- or two-digit inch remainder is still a height on a
                // Mac whose thousands separator is also a foot mark.
                if character == separators.groupingOnly, !apostropheGroup { break }
            }
            guard separators.isPart(ofNumber: character) || apostropheGroup else { break }
            if character == separators.groupingOnly,
               !(index + 1 < characters.count && characters[index + 1].isNumber) { break }
            written.append(character)
            index += 1
        }
        guard !written.isEmpty else { return nil }

        var raw = written
        if let groupingOnly = separators.groupingOnly, written.contains(groupingOnly) {
            let integerPart = written.prefix { $0 != separators.decimal && $0 != separators.alternate }
            guard looksLikeGrouping(String(integerPart), separator: groupingOnly),
                  !written.dropFirst(integerPart.count).contains(groupingOnly) else { return nil }
            raw = written.filter { $0 != groupingOnly }
        }
        if separators.groupingOnly != "'", written.contains("'") {
            let integerPart = written.prefix { $0 != separators.decimal && $0 != separators.alternate }
            guard looksLikeGrouping(String(integerPart), separator: "'"),
                  !written.dropFirst(integerPart.count).contains("'") else { return nil }
            raw = raw.replacingOccurrences(of: "'", with: "")
        }

        var exponent = ""
        if index < characters.count, characters[index] == "e" || characters[index] == "E" {
            var exponentIndex = index + 1
            if exponentIndex < characters.count,
               characters[exponentIndex] == "+" || characters[exponentIndex] == "-" {
                exponentIndex += 1
            }
            let digitsStart = exponentIndex
            while exponentIndex < characters.count, characters[exponentIndex].isNumber {
                exponentIndex += 1
            }
            if exponentIndex > digitsStart {
                exponent = String(characters[index..<exponentIndex])
                index = exponentIndex
                interesting = true
            }
        }

        let decimalSeparator = separators.decimal
        let alternateSeparator = separators.alternate
        let hasDecimal = raw.contains(decimalSeparator)
        let hasAlternate = decimalSeparator != alternateSeparator && raw.contains(alternateSeparator)
        var normalized = raw
        if hasDecimal, hasAlternate {
            let lastDecimal = raw.lastIndex(of: decimalSeparator)
            let lastAlternate = raw.lastIndex(of: alternateSeparator)
            if let lastDecimal, let lastAlternate, lastAlternate > lastDecimal {
                normalized = raw.replacingOccurrences(of: String(decimalSeparator), with: "")
                    .replacingOccurrences(of: String(alternateSeparator), with: ".")
            } else {
                normalized = raw.replacingOccurrences(of: String(alternateSeparator), with: "")
                    .replacingOccurrences(of: String(decimalSeparator), with: ".")
            }
        } else if hasAlternate {
            normalized = looksLikeGrouping(raw, separator: alternateSeparator)
                ? raw.replacingOccurrences(of: String(alternateSeparator), with: "")
                : raw.replacingOccurrences(of: String(alternateSeparator), with: ".")
        } else if hasDecimal {
            normalized = raw.replacingOccurrences(of: String(decimalSeparator), with: ".")
        }
        guard normalized.filter({ $0 == "." }).count <= 1,
              let base = Double(normalized + exponent), base.isFinite else { return nil }

        var value = base
        var isWhole = !normalized.contains(".") && exponent.isEmpty

        // A fraction may qualify a measurement. Plain division stays an
        // operator so its denominator can contain a power or decimal.
        var slash = index
        while slash < characters.count, characters[slash].isWhitespace { slash += 1 }
        if isWhole, slash < characters.count, characters[slash] == "/" {
            var fractionIndex = slash + 1
            while fractionIndex < characters.count, characters[fractionIndex].isWhitespace { fractionIndex += 1 }
            let denominatorStart = fractionIndex
            while fractionIndex < characters.count, characters[fractionIndex].isNumber {
                fractionIndex += 1
            }
            // A separate unit or a foot/inch mark qualifies the fraction.
            // An attached word belongs to the divisor in both 1/20ms and 1 / 20ms.
            if fractionIndex > denominatorStart, fractionIndex < characters.count,
               (characters[fractionIndex].isWhitespace || isUnitSymbol(characters[fractionIndex])),
               unitAhead(fractionIndex),
               let denominator = Double(String(characters[denominatorStart..<fractionIndex])),
               denominator != 0 {
                measuredFraction(value, denominator)
                value = value / denominator
                index = fractionIndex
                interesting = true
                isWhole = false
            }
        }
        // A mixed number is a whole number followed by a fraction: "1 1/2".
        if isWhole, index < characters.count, characters[index].isWhitespace {
            var probe = index
            while probe < characters.count, characters[probe].isWhitespace { probe += 1 }
            let numeratorStart = probe
            while probe < characters.count, characters[probe].isNumber { probe += 1 }
            if probe > numeratorStart, probe < characters.count, characters[probe] == "/" {
                var denominatorIndex = probe + 1
                let denominatorStart = denominatorIndex
                while denominatorIndex < characters.count, characters[denominatorIndex].isNumber {
                    denominatorIndex += 1
                }
                if denominatorIndex > denominatorStart,
                   let numerator = Double(String(characters[numeratorStart..<probe])),
                   let denominator = Double(String(characters[probe + 1..<denominatorIndex])),
                   denominator != 0 {
                    value = value + numerator / denominator
                    index = denominatorIndex
                    interesting = true
                }
            }
        }
        // "10k" reads as ten thousand when the k is alone; kg, km and kB are
        // units the parser reads next.
        if index < characters.count, characters[index] == "k" {
            let after = index + 1
            var next = after
            while next < characters.count, characters[next].isWhitespace { next += 1 }
            let word = String(characters[next...].prefix(while: \.isLetter)).lowercased()
            let arrow = next < characters.count && ([">", "→"].contains(characters[next])
                || (characters[next] == "-" && next + 1 < characters.count && characters[next + 1] == ">"))
            if (after >= characters.count || !characters[after].isLetter),
               !conversionWords.contains(word), !arrow {
                value *= 1000
                index = after
                interesting = true
            }
        }
        return (value, interesting)
    }

    private static func looksLikeGrouping(_ raw: String, separator: Character) -> Bool {
        let parts = raw.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count >= 2, let first = parts.first, !first.isEmpty, first.count <= 3,
              first.first != "0" else { return false }
        return parts.dropFirst().allSatisfy { $0.count == 3 }
    }

    // MARK: - Bracket handling

    private static func virtualClosings(for tokens: [Token]) -> String? {
        var stack: [Character] = []
        for token in tokens {
            switch token {
            case .left(let closer): stack.append(closer)
            case .right(let kind):
                guard stack.popLast() == kind else { return nil }
            default: break
            }
        }
        return String(stack.reversed())
    }

    // MARK: - Parser

    private struct Parser {
        let tokens: [Token]
        var index = 0
        var depth = 0
        var isCalculation = false

        func peekIsRight() -> Bool {
            if case .some(.right) = peek() { return true }
            return false
        }

        func peekIsLeft() -> Bool {
            if case .some(.left) = peek() { return true }
            return false
        }

        func peek(_ offset: Int = 0) -> Token? {
            let i = index + offset
            return i < tokens.count ? tokens[i] : nil
        }

        mutating func advance() { index += 1 }

        mutating func parseWhole() -> (outcome: Outcome, isCalculation: Bool)? {
            guard let outcome = parseConversion() else { return nil }
            guard index >= tokens.count else { return nil }
            return (outcome, isCalculation)
        }

        // MARK: Conversion

        /// Parses an expression and any trailing conversion: "to cm", "in feet
        /// and inches", "to timespan", or a bare unit that sets the answer.
        mutating func parseConversion() -> Outcome? {
            guard var left = parseExpression() else { return nil }
            while let connector = peek(), connector == .to || connector == .inKeyword {
                advance()
                let outcome: Outcome?
                if left.hasNumber {
                    guard let target = parseConversionTarget() else { return nil }
                    outcome = convert(left, target: target)
                } else {
                    // In "feet in a mile" the bare unit on the left is the target.
                    guard connector == .inKeyword, let target = left.unit,
                          let source = parseExpression(), source.hasNumber else { return nil }
                    outcome = convert(source, target: .unit(target))
                }
                guard let outcome else { return nil }
                guard case .value(let converted) = outcome else { return outcome }
                left = converted
            }
            return .value(left)
        }

        /// A conversion target: a unit, a compound unit ("km/h"), a split pair
        /// ("feet and inches") or a timespan.
        private mutating func parseConversionTarget() -> Target? {
            if peek() == .timespan {
                advance()
                return .timespan
            }
            guard let first = parseUnitExpression() else { return nil }
            // A second unit (joined by "and" or just a space) splits the answer.
            let hasAnd = peek() == .andWord
            if hasAnd { advance() }
            if case .unit(let second)? = peek() {
                let key = "\(first.id)|\(second.id)"
                if CommandBarUnitCatalog.splitPairs.contains(key) {
                    advance()
                    return .split(larger: first, smaller: second)
                }
            }
            return hasAnd ? nil : .unit(first)
        }

        /// A unit, possibly a compound like "km/h", "kg/m3" or "l/100km".
        mutating func parseUnitExpression() -> CommandBarUnitCatalog.Unit? {
            guard case .unit(let first)? = peek() else { return nil }
            advance()
            guard peek() == .divide else { return first }
            guard first.dimensions.temperature == 0 else { return nil }
            advance()
            // "l/100km": a number follows the slash.
            if case .number(let scale, _)? = peek(), scale > 0 {
                advance()
                guard case .unit(let denom)? = peek(), denom.dimensions.temperature == 0 else { return nil }
                advance()
                var scaleText = String(scale)
                if scaleText.hasSuffix(".0") { scaleText.removeLast(2) }
                let combinedScale = first.scale / denom.scale / scale
                guard combinedScale.isFinite, combinedScale > 0 else { return nil }
                return CommandBarExpressions.resolve(dims: first.dimensions / denom.dimensions,
                    scale: combinedScale, symbol: "\(first.symbol)/(\(scaleText) \(denom.symbol))")
            }
            guard case .unit(let denom)? = peek(), denom.dimensions.temperature == 0 else { return nil }
            advance()
            return CommandBarExpressions.compound(numerator: first, denominator: denom)
        }

        private enum Target {
            case unit(CommandBarUnitCatalog.Unit)
            case split(larger: CommandBarUnitCatalog.Unit, smaller: CommandBarUnitCatalog.Unit)
            case timespan
        }

        // MARK: Expressions

        mutating func parseExpression() -> Value? {
            guard depth < 32, var left = parseTerm() else { return nil }
            while let token = peek(), token == .plus || token == .minus {
                advance()
                isCalculation = true
                guard let right = parseTerm() else { return nil }
                guard let combined = add(left, right, subtract: token == .minus)?.finiteValue else { return nil }
                left = combined
            }
            return left
        }

        mutating func parseTerm() -> Value? {
            guard var left = parseFactor() else { return nil }
            while let token = peek() {
                switch token {
                case .times, .divide, .mod:
                    advance()
                    isCalculation = true
                    guard let right = parseFactor() else { return nil }
                    let result: Value?
                    if token == .times { result = multiply(left, right) }
                    else if token == .divide { result = divide(left, right) }
                    else { result = modulo(left, right) }
                    guard let result = result?.finiteValue else { return nil }
                    left = result
                case .ofWord:
                    advance()
                    isCalculation = true
                    guard left.percentRaw != nil else { return nil }
                    guard let right = parseFactor() else { return nil }
                    guard let result = multiply(left, right)?.finiteValue else { return nil }
                    left = result
                case .offWord:
                    advance()
                    isCalculation = true
                    guard let right = parseFactor() else { return nil }
                    guard let result = off(left, of: right)?.finiteValue else { return nil }
                    left = result
                default:
                    // Implicit product: 2pi, 2(3+4), (2+3)(2+3).
                    guard token.startsImplicitProduct else { return left }
                    guard let right = parseFactor() else { return nil }
                    isCalculation = true
                    guard let result = multiply(left, right)?.finiteValue else { return nil }
                    left = result
                }
            }
            return left
        }

        mutating func parseFactor() -> Value? {
            if let token = peek(), token == .minus || token == .plus {
                advance()
                guard let operand = parseFactor() else { return nil }
                if operand.unit == nil { isCalculation = true }
                if token == .plus { return operand }
                return negate(operand)
            }
            return parsePower()
        }

        mutating func parsePower() -> Value? {
            guard let base = parsePrimary()?.finiteValue else { return nil }
            switch peek() {
            case .power:
                advance()
                isCalculation = true
                guard let exponent = parseFactor() else { return nil }
                return power(base, exponent)
            case .squared:
                advance()
                isCalculation = true
                return power(base, Value(si: 2, dims: .none, unit: nil, percentRaw: nil, hasNumber: true))
            case .cubed:
                advance()
                isCalculation = true
                return power(base, Value(si: 3, dims: .none, unit: nil, percentRaw: nil, hasNumber: true))
            case .powerWord:
                advance()
                isCalculation = true
                guard let exponent = parseFactor() else { return nil }
                return power(base, exponent)
            default:
                return base
            }
        }

        mutating func parsePrimary() -> Value? {
            guard let token = peek() else { return nil }
            var base: Value
            switch token {
            case .number(let value, let interesting):
                advance()
                if interesting { isCalculation = true }
                base = Value(si: value, dims: .none, unit: nil, percentRaw: nil, hasNumber: true)
            case .constant(let value):
                advance()
                base = Value(si: value, dims: .none, unit: nil, percentRaw: nil, hasNumber: true)
            case .left:
                guard let value = parseBracketed() else { return nil }
                base = value
            case .function(let function):
                advance()
                isCalculation = true
                if function == .log, !peekIsLeft() {
                    // "log 81 base 3": no parentheses, optional base.
                    guard let argument = parseFactor() else { return nil }
                    var arguments = [argument]
                    if peek() == .baseWord {
                        advance()
                        guard let base = parseFactor() else { return nil }
                        arguments.append(base)
                    }
                    guard let value = apply(.log, to: arguments) else { return nil }
                    base = value
                } else {
                    guard let value = parseFunction(function) else { return nil }
                    base = value
                }
            case .rootWord:
                advance()
                isCalculation = true
                guard let value = parseRoot() else { return nil }
                base = value
            case .unit(let unit):
                advance()
                base = Value(si: unit.scale + unit.offset, dims: unit.dimensions,
                             unit: unit, percentRaw: nil, hasNumber: false)
            default:
                return nil
            }

            // A number followed by "root of" is a root: "5 root of 32".
            if base.hasNumber, base.unit == nil, peek() == .rootWord {
                advance()
                guard peek() == .ofWord else { return nil }
                advance()
                guard let operand = parseFactor() else { return nil }
                guard let result = CommandBarExpressions.root(operand, degree: base.si) else { return nil }
                base = result
                isCalculation = true
            }

            // Attach a unit suffix to a number, constant or bracket.
            if base.unit == nil, let unit = peekUnit() {
                advance()
                let shownValue = base.si
                let si = unit.siValue(displayValue: shownValue)
                base = Value(si: si, dims: unit.dimensions, unit: unit,
                             percentRaw: nil, hasNumber: base.hasNumber)
                // Mixed pairs: "5 ft 3 in", "1 hr 30 min".
                if let pair = CommandBarUnitCatalog.mixedPairs[unit.id],
                   shownValue >= 0, shownValue == shownValue.rounded(.down) {
                    // "5ft 11in" and "1hr 30min", and the height shorthand that
                    // leaves the smaller unit out before a connector: "5ft 11 in cm".
                    if case .number(let remainder, _)? = peek(),
                       remainder >= 0, remainder < pair.ratio {
                        if case .unit(let next)? = peek(1), next.id == pair.remainder.id {
                            base.si += remainder * pair.remainder.scale
                            advance()
                            advance()
                        } else if peek(1) == .to || peek(1) == .inKeyword {
                            base.si += remainder * pair.remainder.scale
                            advance()
                        }
                    }
                }
            }

            if peek() == .percent {
                advance()
                guard base.unit == nil else { return nil }
                let raw = base.si
                return Value(si: raw / 100, dims: base.dims, unit: base.unit,
                             percentRaw: raw, hasNumber: base.hasNumber)
            }
            if case .scaleWord(let factor)? = peek() {
                advance()
                guard !base.isTemperature else { return nil }
                isCalculation = true
                return Value(si: base.si * factor, dims: base.dims, unit: base.unit,
                             percentRaw: base.percentRaw, hasNumber: base.hasNumber)
            }
            return base
        }

        private func peekUnit() -> CommandBarUnitCatalog.Unit? {
            if case .unit(let unit)? = peek() { return unit }
            return nil
        }

        mutating func parseBracketed() -> Value? {
            guard case .left(let closer)? = peek() else { return nil }
            advance()
            depth += 1
            defer { depth -= 1 }
            guard depth < 32, let inner = parseExpression(),
                  case .right(let kind)? = peek(), kind == closer
            else { return nil }
            advance()
            // A bracketed percentage is the evaluated fraction, as in 100 + (10%).
            var grouped = inner
            grouped.percentRaw = nil
            return grouped
        }

        /// "root N of X" and "square root of X".
        mutating func parseRoot() -> Value? {
            // "root 4 of 81".
            if case .number(let degree, _)? = peek() {
                advance()
                guard peek() == .ofWord else { return nil }
                advance()
                guard let operand = parseFactor() else { return nil }
                return CommandBarExpressions.root(operand, degree: degree)
            }
            // "root of 81" = square root.
            guard peek() == .ofWord else { return nil }
            advance()
            guard let operand = parseFactor() else { return nil }
            return CommandBarExpressions.root(operand, degree: 2)
        }

        mutating func parseFunction(_ function: Function) -> Value? {
            guard case .left(let closer)? = peek() else { return nil }
            advance()
            depth += 1
            defer { depth -= 1 }
            var arguments: [Value] = []
            while true {
                if peekIsRight() { break }
                guard let argument = parseExpression() else { return nil }
                arguments.append(argument)
                if peek() == .comma {
                    advance()
                    if peekIsRight() { return nil }
                    continue
                }
                break
            }
            guard case .right(let kind)? = peek(), kind == closer else { return nil }
            advance()
            isCalculation = true
            // "log 81 base 3" has no parentheses; the tokenizer hands the
            // argument list through the infix "base".
            return apply(function, to: arguments)
        }

        // MARK: Arithmetic

        private func add(_ left: Value, _ right: Value, subtract: Bool) -> Value? {
            guard !left.isTemperature && !right.isTemperature else { return nil }
            let si: Double
            if let percent = right.percentRaw {
                let delta = left.si * (percent / 100)
                si = subtract ? left.si - delta : left.si + delta
            } else {
                guard left.dims == right.dims else { return nil }
                si = subtract ? left.si - right.si : left.si + right.si
            }
            let unit = right.unit ?? left.unit
            let dims = unit?.dimensions ?? left.dims
            return Value(si: si, dims: dims, unit: unit, percentRaw: nil,
                         hasNumber: left.hasNumber || right.hasNumber)
        }

        private func multiply(_ left: Value, _ right: Value) -> Value? {
            guard !left.isTemperature && !right.isTemperature else { return nil }
            let dims = left.dims * right.dims
            let unit: CommandBarUnitCatalog.Unit?
            if dims.isNone { unit = nil }
            else if left.unit == nil { unit = right.unit }
            else if right.unit == nil { unit = left.unit }
            else { unit = CommandBarExpressions.productUnit(left.unit!, right.unit!) }
            return Value(si: left.si * right.si, dims: dims, unit: unit,
                         percentRaw: nil, hasNumber: left.hasNumber || right.hasNumber)
        }

        private func divide(_ left: Value, _ right: Value) -> Value? {
            guard !left.isTemperature && !right.isTemperature else { return nil }
            guard right.si != 0 else { return nil }
            let dims = left.dims / right.dims
            let unit: CommandBarUnitCatalog.Unit?
            if dims.isNone {
                unit = nil
            } else if right.unit == nil {
                unit = left.unit
            } else if left.unit == nil {
                unit = CommandBarExpressions.reciprocal(right.unit!)
            } else {
                unit = CommandBarExpressions.compound(numerator: left.unit!, denominator: right.unit!)
            }
            return Value(si: left.si / right.si, dims: dims, unit: unit,
                         percentRaw: nil, hasNumber: left.hasNumber || right.hasNumber)
        }

        private func modulo(_ left: Value, _ right: Value) -> Value? {
            guard !left.isTemperature && !right.isTemperature else { return nil }
            guard left.unit == nil, right.unit == nil, right.si != 0 else { return nil }
            let result = left.si.truncatingRemainder(dividingBy: right.si)
            return Value(si: result, dims: .none, unit: nil, percentRaw: nil, hasNumber: true)
        }

        private func off(_ percent: Value, of amount: Value) -> Value? {
            guard !amount.isTemperature, percent.unit == nil, let raw = percent.percentRaw else { return nil }
            let fraction = raw / 100
            return Value(si: amount.si * (1 - fraction), dims: amount.dims,
                         unit: amount.unit, percentRaw: nil, hasNumber: true)
        }

        private func power(_ base: Value, _ exponent: Value) -> Value? {
            guard !base.isTemperature, exponent.unit == nil, exponent.dims.isNone else { return nil }
            let value = pow(base.si, exponent.si)
            guard value.isFinite else { return nil }
            if base.unit == nil {
                return Value(si: value, dims: .none, unit: nil, percentRaw: nil, hasNumber: true)
            }
            if exponent.si == 2, let square = CommandBarUnitCatalog.squaredPartners[base.unit!.id] {
                return Value(si: value, dims: square.dimensions, unit: square,
                             percentRaw: nil, hasNumber: true)
            }
            if exponent.si == 3, let cube = CommandBarUnitCatalog.cubedPartners[base.unit!.id] {
                return Value(si: value, dims: cube.dimensions, unit: cube,
                             percentRaw: nil, hasNumber: true)
            }
            return nil
        }

        private func negate(_ value: Value) -> Value {
            // A temperature is a reading, not a scale: -459.67 °F is zero
            // kelvin, so the sign belongs to the number, not to its kelvin.
            let si = value.unit.map { $0.offset != 0 ? -value.si + 2 * $0.offset : -value.si }
                ?? -value.si
            return Value(si: si, dims: value.dims, unit: value.unit,
                         percentRaw: value.percentRaw.map { -$0 }, hasNumber: value.hasNumber)
        }

        private func displayValue(_ value: Value, in target: CommandBarUnitCatalog.Unit? = nil) -> Double {
            guard let unit = target ?? value.unit else { return value.si }
            let displayed = unit.displayValue(siValue: value.si)
            // An integral reading can gain a fractional bit on its return trip
            // from SI. Keep floor(29 cm) at 29 when that integer maps to the same SI value.
            let nearest = displayed.rounded()
            return unit.siValue(displayValue: nearest) == value.si ? nearest : displayed
        }

        // MARK: Conversion

        private mutating func convert(_ value: Value, target: Target) -> Outcome? {
            isCalculation = true
            switch target {
            case .unit(let unit):
                return convert(value, to: unit).map { .value($0) }
            case .split(let larger, let smaller):
                return split(value, larger: larger, smaller: smaller)
            case .timespan:
                return timespan(value)
            }
        }

        private func convert(_ value: Value, to target: CommandBarUnitCatalog.Unit) -> Value? {
            let si: Double
            if value.dims == target.dimensions {
                si = value.si
            } else {
                let speed = CommandBarUnitCatalog.Dimensions(length: 1, time: -1)
                let fuelEconomy = CommandBarUnitCatalog.Dimensions(length: -2)
                guard value.dims == target.dimensions.negated(), value.si != 0,
                      value.dims == speed || target.dimensions == speed
                      || value.dims == fuelEconomy || target.dimensions == fuelEconomy
                else { return nil }
                si = 1 / value.si
            }
            return Value(si: si, dims: target.dimensions, unit: target,
                         percentRaw: nil, hasNumber: value.hasNumber).finiteValue
        }

        private func split(_ value: Value,
                           larger: CommandBarUnitCatalog.Unit,
                           smaller: CommandBarUnitCatalog.Unit) -> Outcome? {
            guard value.dims == larger.dimensions, larger.dimensions == smaller.dimensions else { return nil }
            let largerTotal = displayValue(value, in: larger)
            let whole = largerTotal >= 0 ? largerTotal.rounded(.down) : largerTotal.rounded(.up)
            let remainderLarger = largerTotal - whole
            let smallerValue = remainderLarger * larger.scale / smaller.scale
            guard whole.isFinite, smallerValue.isFinite else { return nil }
            return .split(Split(larger: (whole, larger),
                                smaller: (smallerValue, smaller),
                                dims: value.dims))
        }

        private func timespan(_ value: Value) -> Outcome? {
            guard value.dims == CommandBarUnitCatalog.Dimensions(time: 1) else { return nil }
            let pairs: [(CommandBarUnitCatalog.Unit, CommandBarUnitCatalog.Unit)] = [
                (CommandBarUnitCatalog.unit(byID: "wk")!, CommandBarUnitCatalog.unit(byID: "d")!),
                (CommandBarUnitCatalog.unit(byID: "d")!, CommandBarUnitCatalog.unit(byID: "h")!),
                (CommandBarUnitCatalog.unit(byID: "h")!, CommandBarUnitCatalog.unit(byID: "min")!),
                (CommandBarUnitCatalog.unit(byID: "min")!, CommandBarUnitCatalog.unit(byID: "s")!),
            ]
            for (larger, smaller) in pairs {
                let total = (value.si - larger.offset) / larger.scale
                if abs(total) >= 1 {
                    return split(value, larger: larger, smaller: smaller)
                }
            }
            // Below a minute, seconds alone.
            return split(value, larger: CommandBarUnitCatalog.unit(byID: "min")!,
                         smaller: CommandBarUnitCatalog.unit(byID: "s")!)
        }

        // MARK: Functions

        private func apply(_ function: Function, to arguments: [Value]) -> Value? {
            switch function {
            case .sqrt, .cbrt:
                guard arguments.count == 1, let argument = arguments.first else { return nil }
                return CommandBarExpressions.root(argument, degree: function == .sqrt ? 2 : 3)
            case .abs, .round, .floor, .ceil:
                guard arguments.count == 1, let argument = arguments.first else { return nil }
                let displayed = displayValue(argument)
                let result: Double
                switch function {
                case .abs: result = Swift.abs(displayed)
                case .round: result = displayed.rounded()
                case .floor: result = Foundation.floor(displayed)
                default: result = Foundation.ceil(displayed)
                }
                let si = argument.unit?.siValue(displayValue: result) ?? result
                return Value(si: si, dims: argument.dims, unit: argument.unit,
                             percentRaw: nil, hasNumber: true)
            case .min, .max:
                guard let first = arguments.first, arguments.allSatisfy({ $0.dims == first.dims })
                else { return nil }
                let result = arguments.dropFirst().reduce(first.si) { current, value in
                    function == .min ? Swift.min(current, value.si) : Swift.max(current, value.si)
                }
                return Value(si: result, dims: first.dims, unit: first.unit, percentRaw: nil, hasNumber: true)
            case .log:
                guard arguments.count == 1 || arguments.count == 2 else { return nil }
                guard arguments.allSatisfy({ $0.unit == nil }) else { return nil }
                let value = arguments[0].si
                guard value > 0 else { return nil }
                let base = arguments.count == 2 ? arguments[1].si : 10
                guard base > 0, base != 1 else { return nil }
                let result = base == 10 ? Foundation.log10(value) : Foundation.log(value) / Foundation.log(base)
                return Value(si: result,
                             dims: .none, unit: nil, percentRaw: nil, hasNumber: true)
            case .log10:
                guard arguments.count == 1, let argument = arguments.first,
                      argument.unit == nil, argument.si > 0 else { return nil }
                return Value(si: Foundation.log10(argument.si), dims: .none,
                             unit: nil, percentRaw: nil, hasNumber: true)
            case .ln:
                guard arguments.count == 1, let argument = arguments.first,
                      argument.unit == nil, argument.si > 0 else { return nil }
                return Value(si: Foundation.log(argument.si), dims: .none,
                             unit: nil, percentRaw: nil, hasNumber: true)
            case .exp:
                guard arguments.count == 1, let argument = arguments.first,
                      argument.unit == nil else { return nil }
                return Value(si: Foundation.exp(argument.si), dims: .none,
                             unit: nil, percentRaw: nil, hasNumber: true)
            case .sin, .cos, .tan, .asin, .acos, .atan:
                guard arguments.count == 1, let argument = arguments.first else { return nil }
                let radians: Double
                if argument.unit == nil {
                    radians = argument.si
                } else if (function == .sin || function == .cos || function == .tan),
                          argument.dims == CommandBarUnitCatalog.Dimensions(angle: 1) {
                    radians = argument.si
                } else {
                    return nil
                }
                let result: Double?
                switch function {
                case .sin: result = Foundation.sin(radians)
                case .cos: result = Foundation.cos(radians)
                case .tan: result = Foundation.tan(radians)
                case .asin: result = (-1...1).contains(radians) ? Foundation.asin(radians) : nil
                case .acos: result = (-1...1).contains(radians) ? Foundation.acos(radians) : nil
                case .atan: result = Foundation.atan(radians)
                default: result = nil
                }
                guard let result, result.isFinite else { return nil }
                return Value(si: result, dims: .none, unit: nil, percentRaw: nil, hasNumber: true)
            }
        }
    }
}

// MARK: - Value helpers

extension CommandBarExpressions.Value {
    var isTemperature: Bool { dims.temperature != 0 }

    /// Refuse overflow at the step that produced it, before a later operation
    /// could turn it into a plausible answer (for example, zero divided by infinity).
    var finiteValue: Self? {
        guard si.isFinite else { return nil }
        if let unit, !unit.scale.isFinite || unit.scale <= 0 { return nil }
        return self
    }
}

// MARK: - Unit composition

extension CommandBarExpressions {
    static func root(_ operand: Value, degree: Double) -> Value? {
        guard !operand.isTemperature, degree.isFinite, degree != 0 else { return nil }
        let wholeDegree = Int(exactly: degree)
        let value: Double
        if operand.si < 0 {
            guard let n = wholeDegree, !n.isMultiple(of: 2) else { return nil }
            value = -pow(-operand.si, 1 / degree)
        } else {
            value = pow(operand.si, 1 / degree)
        }
        guard value.isFinite else { return nil }
        guard let unit = operand.unit else {
            return Value(si: value, dims: .none, unit: nil, percentRaw: nil, hasNumber: true)
        }
        guard let n = wholeDegree, n >= 2, operand.dims.allDivisible(by: n) else { return nil }
        let resultUnit = rootUnit(unit, degree: n)
        return Value(si: value, dims: resultUnit.dimensions, unit: resultUnit, percentRaw: nil, hasNumber: true)
    }

    /// Builds a compound unit from a numerator and denominator, preferring an
    /// existing catalog unit whose dimensions and scale match.
    static func compound(numerator: CommandBarUnitCatalog.Unit,
                         denominator: CommandBarUnitCatalog.Unit) -> CommandBarUnitCatalog.Unit {
        let dims = numerator.dimensions / denominator.dimensions
        let scale = numerator.scale / denominator.scale
        return resolve(dims: dims, scale: scale, symbol: "\(numerator.symbol)/\(denominatorSymbol(denominator))")
    }

    static func reciprocal(_ unit: CommandBarUnitCatalog.Unit) -> CommandBarUnitCatalog.Unit {
        resolve(dims: unit.dimensions.negated(), scale: 1 / unit.scale,
                symbol: "1/\(denominatorSymbol(unit))")
    }

    private static func denominatorSymbol(_ unit: CommandBarUnitCatalog.Unit) -> String {
        let symbol = unit.symbol
        return symbol.contains("/") || symbol.contains("·") ? "(\(symbol))" : symbol
    }

    static func productUnit(_ left: CommandBarUnitCatalog.Unit,
                            _ right: CommandBarUnitCatalog.Unit) -> CommandBarUnitCatalog.Unit {
        if left.id == right.id, let square = CommandBarUnitCatalog.squaredPartners[left.id] {
            return square
        }
        let dims = left.dimensions * right.dimensions
        let scale = left.scale * right.scale
        return resolve(dims: dims, scale: scale, symbol: "\(left.symbol)·\(right.symbol)")
    }

    static func rootUnit(_ unit: CommandBarUnitCatalog.Unit,
                         degree: Int) -> CommandBarUnitCatalog.Unit {
        let dims = unit.dimensions.dividedExponents(by: degree)
        if let rooted = CommandBarUnitCatalog.rootedPartners[unit.id], rooted.dimensions == dims {
            return rooted
        }
        // A hectare, for example, has no named square-root unit. Report the
        // resulting length in meters instead of labeling it as an area.
        if let base = CommandBarUnitCatalog.all.first(where: { $0.dimensions == dims && $0.scale == 1 && $0.offset == 0 }) {
            return base
        }
        let radical = degree == 2 ? "√" : degree == 3 ? "∛" : "root \(degree) of "
        return resolve(dims: dims, scale: pow(unit.scale, 1 / Double(degree)),
                       symbol: "\(radical)(\(unit.symbol))")
    }

    /// Finds a catalog unit matching the dimensions and scale, or synthesizes
    /// one carrying the composed symbol when no catalog unit fits.
    static func resolve(dims: CommandBarUnitCatalog.Dimensions,
                        scale: Double,
                        symbol: String) -> CommandBarUnitCatalog.Unit {
        for unit in CommandBarUnitCatalog.all
        where unit.offset == 0 && unit.dimensions == dims && scalesMatch(unit.scale, scale) {
            return unit
        }
        return CommandBarUnitCatalog.Unit("composite", dims, scale: scale,
                                          foundation: nil, symbol: symbol, names: [])
    }

    static func scalesMatch(_ a: Double, _ b: Double) -> Bool {
        guard a.isFinite, b.isFinite else { return false }
        if a == b { return true }
        let magnitude = max(abs(a), abs(b))
        return magnitude == 0 ? true : abs(a - b) <= magnitude * 1e-9
    }
}
