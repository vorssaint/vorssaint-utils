// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Currency conversion for the command bar.
///
/// A rate changes every day, so it is data and not a unit: `CommandBarUnitCatalog`
/// stays a fixed table of constant scales, and this lives beside it in the same
/// pure shape. `parse` reads only what was typed, `convert` does the arithmetic
/// against a table someone else fetched, and neither touches the network or the
/// disk, so the rules are pinned by tests and the bar only has to supply a table.
///
/// The vocabulary is ISO 4217 as Foundation knows it, which keeps crypto and
/// metals out by construction, plus the symbols people actually type: $, £, €,
/// ¥, ₹ and zł, with the dollar variants spelled out where they differ.
enum CommandBarCurrency {
    /// A fetched rate table: how many of each `quote` one `base` buys, and the
    /// provider's own day for those numbers. Reference rates are daily, so the
    /// date is part of the answer and not decoration.
    struct Rates: Equatable {
        let base: String
        let date: String
        let quotes: [String: Double]
    }

    /// What the field asked for, already understood: an amount, two different
    /// currencies, and the phrase Tab puts back.
    struct Request: Equatable {
        let amount: Double
        let base: String
        let quote: String
        let reusableExpression: String
    }

    /// An answered conversion. `rate` is how many `quote` one `base` buys, and
    /// the date is the provider's, shown so a stale table cannot pass for today.
    struct Conversion: Equatable {
        let amount: Double
        let base: String
        let quote: String
        let rate: Double
        let converted: Double
        let date: String
    }

    /// One row of a provider's reply, before it is filtered into a table. The
    /// provider dates each asset on its own schedule, so a row's date is not
    /// necessarily the table's day.
    struct Quote: Decodable, Equatable {
        let date: String
        let base: String
        let quote: String
        let rate: Double
    }

    /// The table a provider's reply carries: only the base asked about, only
    /// ISO codes, only rates that can divide. The day kept is a fiat row's day;
    /// taking the reply's first row would have shown yesterday's crypto day
    /// beside today's euro.
    static func table(named base: String, from rows: [Quote]) -> Rates? {
        let wanted = base.uppercased()
        let fiat = rows.filter {
            $0.base == wanted && isKnown($0.quote) && $0.rate.isFinite && $0.rate > 0
        }
        guard let dated = fiat.first else { return nil }
        var quotes: [String: Double] = [:]
        for row in fiat { quotes[row.quote] = row.rate }
        return Rates(base: wanted, date: dated.date, quotes: quotes)
    }

    /// The calculator refuses longer input, and so does this.
    static let maximumQueryLength = 120
    /// A conversion beyond this is a typo, not an amount anyone spends.
    static let maximumAmount = 1e15

    /// The currency vocabulary: every ISO 4217 code Foundation carries, which
    /// is fiat only. No shipped table and no crypto.
    private static let codes: Set<String> = Set(Locale.commonISOCurrencyCodes)

    /// Whether a code is one this feature answers in. The app's vocabulary is
    /// ISO 4217 only, which is why a provider that also quotes crypto or metals
    /// still yields fiat rates.
    static func isKnown(_ code: String) -> Bool {
        codes.contains(code.uppercased())
    }

    /// Symbols people type instead of a code, longest first so "US$" is not
    /// read as "$" and "CA$" is not read as "A$". Lowercase because matching
    /// folds case: a code carries no meaning in its capitalisation the way MW
    /// and mW do. A bare "$" is the US dollar; the other dollars are only ever
    /// the ones that say so.
    private static let symbols: [(symbol: String, code: String)] = [
        ("us$", "USD"), ("ca$", "CAD"), ("a$", "AUD"), ("c$", "CAD"),
        ("hk$", "HKD"), ("nz$", "NZD"), ("s$", "SGD"),
        ("￥", "JPY"), ("₹", "INR"), ("zł", "PLN"),
        ("£", "GBP"), ("€", "EUR"), ("¥", "JPY"), ("$", "USD"),
    ]

    // MARK: - Reading the field

    /// "100 usd to eur", "$100 in pln", "100 zł to €": an amount and one
    /// currency on the left of "to"/"in", one currency on the right. Anything
    /// else is a search, never a guess: a launcher that invents a currency for
    /// "5 in to cm" turns a distance into money.
    static func parse(_ query: String, locale: Locale = .current) -> Request? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumQueryLength else { return nil }
        let tokens = spaced(trimmed).split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard tokens.count >= 3,
              let separator = tokens.firstIndex(where: {
                  let word = $0.lowercased()
                  return word == "to" || word == "in"
              }),
              separator >= 1, tokens.count == separator + 2
        else { return nil }

        let left = tokens[..<separator]
        let right = tokens[(separator + 1)...]
        guard right.count == 1, let quote = code(for: right[right.startIndex]) else { return nil }

        var amount: Double?
        var base: String?
        for token in left {
            if let tokenCode = code(for: token) {
                // Two currencies on one side is not a conversion of anything.
                guard base == nil else { return nil }
                base = tokenCode
            } else if let value = number(token, decimal: decimalSeparator(locale)) {
                guard amount == nil else { return nil }
                amount = value
            } else if let glued = gluedAmountAndCode(token, locale: locale) {
                // "100usd" is one token but two things.
                guard amount == nil, base == nil else { return nil }
                amount = glued.amount
                base = glued.code
            } else {
                return nil
            }
        }
        guard let amount, let base, base != quote,
              amount.isFinite, amount >= 0, amount <= maximumAmount
        else { return nil }
        return Request(amount: amount, base: base, quote: quote,
                       reusableExpression: "\(plain(amount)) \(base) to \(quote)")
    }

    /// The ISO code a token names, or nil when it names nothing here. Symbols
    /// are matched before codes because none of them is three letters.
    static func code(for token: String) -> String? {
        let folded = token.lowercased()
        if let symbol = symbols.first(where: { $0.symbol == folded }) { return symbol.code }
        guard token.count == 3, token.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        let upper = token.uppercased()
        return codes.contains(upper) ? upper : nil
    }

    /// Puts spaces around a symbol that was typed against the number, so
    /// "$100", "100zł" and "US$ 50" all read as two tokens.
    private static func spaced(_ text: String) -> String {
        var out = String()
        var index = text.startIndex
        while index < text.endIndex {
            let rest = text[index...]
            if let match = symbols.first(where: {
                rest.range(of: $0.symbol, options: [.caseInsensitive, .anchored]) != nil
            }) {
                out.append(" ")
                out.append(match.symbol)
                out.append(" ")
                index = text.index(index, offsetBy: match.symbol.count)
                continue
            }
            out.append(text[index])
            index = text.index(after: index)
        }
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func decimalSeparator(_ locale: Locale) -> Character {
        locale.decimalSeparator?.first ?? "."
    }

    /// An amount typed straight against its code, as in "100usd".
    private static func gluedAmountAndCode(_ token: String,
                                           locale: Locale) -> (amount: Double, code: String)? {
        guard token.count > 3 else { return nil }
        guard let code = code(for: String(token.suffix(3))) else { return nil }
        let head = String(token.dropLast(3))
        guard let amount = number(head, decimal: decimalSeparator(locale)) else { return nil }
        return (amount, code)
    }

    /// A typed amount. The Mac's own decimal separator is believed first; a
    /// single foreign mark is decimal unless it groups three digits, so "1.000"
    /// on a comma locale stays a thousand while "1000.50" is a thousand and a
    /// half.
    static func number(_ token: String, decimal: Character) -> Double? {
        let body = String(token.filter { !$0.isWhitespace && $0 != "\u{00A0}" && $0 != "\u{202F}" })
        guard !body.isEmpty,
              body.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," })
        else { return nil }

        let dots = body.filter { $0 == "." }.count
        let commas = body.filter { $0 == "," }.count
        var index: String.Index?
        if dots > 0 && commas > 0 {
            let lastDot = body.lastIndex(of: ".")!
            let lastComma = body.lastIndex(of: ",")!
            index = lastDot > lastComma ? lastDot : lastComma
        } else if dots + commas > 0 {
            let mark: Character = dots > 0 ? "." : ","
            let occurrences = max(dots, commas)
            if mark == decimal, occurrences == 1 {
                index = body.firstIndex(of: mark)
            } else if mark != decimal, occurrences == 1,
                      let only = body.firstIndex(of: mark) {
                // A lone foreign mark groups thousands, or divides decimals.
                let after = body[body.index(after: only)...]
                if after.count != 3 { index = only }
            }
        }

        let whole: Substring
        let fraction: Substring
        if let index {
            whole = body[..<index]
            fraction = body[body.index(after: index)...]
        } else {
            whole = body[...]
            fraction = ""
        }
        guard fraction.allSatisfy(\.isNumber) else { return nil }
        let wholeDigits = whole.filter { $0 != "." && $0 != "," }
        guard wholeDigits.allSatisfy(\.isNumber), !wholeDigits.isEmpty || !fraction.isEmpty else { return nil }
        let combined = wholeDigits + (fraction.isEmpty ? "" : "." + fraction)
        guard let value = Double(combined), value.isFinite else { return nil }
        return value
    }

    // MARK: - Answering

    /// The arithmetic against one table. A table fetched for one base answers
    /// its own quotes directly and the opposite direction by inversion; a pair
    /// the table does not carry is left unanswered rather than chained through
    /// a third currency.
    static func convert(_ request: Request, rates: Rates) -> Conversion? {
        let rate: Double
        if request.base == rates.base {
            guard let quote = rates.quotes[request.quote], quote > 0 else { return nil }
            rate = quote
        } else if request.quote == rates.base, let base = rates.quotes[request.base], base > 0 {
            rate = 1 / base
        } else {
            return nil
        }
        guard rate.isFinite else { return nil }
        let converted = request.amount * rate
        guard converted.isFinite else { return nil }
        return Conversion(amount: request.amount, base: request.base, quote: request.quote,
                          rate: rate, converted: converted, date: rates.date)
    }

    /// The answer the way this Mac writes money: its own currency symbol,
    /// its own decimal rules and its own minor units, so yen lose their
    /// decimals without anyone deciding that here.
    static func formatted(_ conversion: Conversion, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = conversion.quote
        return formatter.string(from: NSNumber(value: conversion.converted))
            ?? "\(plain(conversion.converted)) \(conversion.quote)"
    }

    /// "1 USD = 0.9247 EUR · 13 Dec 2026" through the localized format, which
    /// carries the words; the numbers and codes are the same in every language.
    static func rateText(_ conversion: Conversion, format: String,
                         locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.usesSignificantDigits = true
        formatter.maximumSignificantDigits = 6
        let rate = formatter.string(from: NSNumber(value: conversion.rate)) ?? plain(conversion.rate)
        return String(format: format, conversion.base, rate, conversion.quote,
                      dateText(conversion.date, locale: locale))
    }

    /// The provider's day, written in the reader's language. The date is a
    /// calendar day with no time, so it is read and written in UTC; letting the
    /// Mac's zone shift it would show yesterday's rate as today's.
    static func dateText(_ iso: String, locale: Locale = .current) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: iso) else { return iso }
        let writer = DateFormatter()
        writer.locale = locale
        writer.timeZone = TimeZone(identifier: "UTC")
        writer.dateStyle = .medium
        writer.timeStyle = .none
        return writer.string(from: date)
    }

    /// A plain, locale-independent number: what Tab puts back in the field, so
    /// the phrase it builds parses again to the same amount.
    private static func plain(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 8
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
