// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The currency rules on their own: what a typed phrase means, what it does
/// not, and how an answer is written. No network and no clock, so a fixed
/// table pins the behaviour.
enum CommandBarCurrencyTests {
    private static let english = Locale(identifier: "en_US")
    private static let polish = Locale(identifier: "pl_PL")
    private static let table = CommandBarCurrency.Rates(
        base: "USD",
        date: "2026-12-13",
        quotes: ["EUR": 0.92473, "PLN": 4.1298, "GBP": 0.77122])

    static func run(_ suite: TestSuite) {
        parsing(suite)
        rejections(suite)
        arithmetic(suite)
        writing(suite)
    }

    private static func parsing(_ suite: TestSuite) {
        suite.run("currency: typed forms") {
            let code = CommandBarCurrency.parse("100 usd to eur", locale: english)
            suite.expect(code?.amount == 100 && code?.base == "USD" && code?.quote == "EUR",
                         "two codes after an amount, got \(String(describing: code))")

            let upper = CommandBarCurrency.parse("100 USD to EUR", locale: english)
            suite.expect(upper == code, "case folds: a code carries no meaning in its capitals")

            let prefix = CommandBarCurrency.parse("$100 to eur", locale: english)
            suite.expect(prefix?.base == "USD" && prefix?.amount == 100,
                         "a dollar sign before the number, got \(String(describing: prefix))")

            let suffix = CommandBarCurrency.parse("100 zł in €", locale: polish)
            suite.expect(suffix?.base == "PLN" && suffix?.quote == "EUR",
                         "symbols after the number and on the right, got \(String(describing: suffix))")

            let pounds = CommandBarCurrency.parse("£50 to $", locale: english)
            suite.expect(pounds?.base == "GBP" && pounds?.quote == "USD",
                         "two symbols alone name two currencies, got \(String(describing: pounds))")

            let variant = CommandBarCurrency.parse("50 C$ to USD", locale: english)
            suite.expect(variant?.base == "CAD", "C$ is the Canadian dollar, got \(String(describing: variant))")

            let spaced = CommandBarCurrency.parse("US$ 50 to eur", locale: english)
            suite.expect(spaced?.base == "USD" && spaced?.amount == 50,
                         "a symbol with a space still reads, got \(String(describing: spaced))")

            let glued = CommandBarCurrency.parse("100usd to eur", locale: english)
            suite.expect(glued?.base == "USD" && glued?.amount == 100,
                         "an amount typed against its code still reads, got \(String(describing: glued))")

            let yuan = CommandBarCurrency.parse("100 ¥ to eur", locale: english)
            suite.expect(yuan?.base == "JPY", "the yen sign is the yen")
        }

        suite.run("currency: amounts") {
            let decimal = CommandBarCurrency.parse("1000.50 USD to EUR", locale: english)
            suite.expect(decimal?.amount == 1000.5, "a decimal point reads as one")

            let grouping = CommandBarCurrency.parse("1,000 USD to EUR", locale: english)
            suite.expect(grouping?.amount == 1000, "a grouped thousand is a thousand")

            let polishGrouping = CommandBarCurrency.parse("1.000 usd to eur", locale: polish)
            suite.expect(polishGrouping?.amount == 1000,
                         "a foreign dot grouping three digits stays grouping")

            let polishDecimal = CommandBarCurrency.parse("1000,50 USD to EUR", locale: polish)
            suite.expect(polishDecimal?.amount == 1000.5, "the Mac's own comma is the decimal mark")

            let foreignDecimal = CommandBarCurrency.parse("1000.50 USD to EUR", locale: polish)
            suite.expect(foreignDecimal?.amount == 1000.5,
                         "a dot that divides two digits is a decimal mark even on a comma locale")

            let roundTrip = CommandBarCurrency.parse("1234.56 USD to EUR", locale: english)
            guard let roundTrip else {
                suite.expect(false, "the phrase parses before it round-trips")
                return
            }
            suite.expect(CommandBarCurrency.parse(roundTrip.reusableExpression, locale: english) == roundTrip,
                         "the phrase Tab puts back parses to the same request")
        }
    }

    private static func rejections(_ suite: TestSuite) {
        suite.run("currency: what it refuses") {
            let queries = [
                "usd to eur",           // no amount
                "usd",                  // a bare code is a search
                "100 usd",              // no target
                "100 usd to usd",       // the same currency
                "5 in to cm",           // inches are a unit, not a currency
                "5 ft in cm",
                "100 usd to xau",       // gold is not ISO 4217
                "100 btc to usd",       // crypto is not ISO 4217
                "100 kr to eur",        // an ambiguous word, not a code
                "100 usd eur to pln",   // two currencies on one side
                "100 200 usd to eur",   // two amounts
                "100 usd in",           // nothing on the right
                "in 100 usd",           // the separator with no right side
            ]
            for query in queries {
                suite.expect(CommandBarCurrency.parse(query, locale: english) == nil,
                             "\(query) is not a conversion")
            }
        }

        suite.run("currency: vocabulary") {
            suite.expect(CommandBarCurrency.isKnown("EUR") && CommandBarCurrency.isKnown("PLN"),
                         "ISO codes are known")
            suite.expect(!CommandBarCurrency.isKnown("BTC") && !CommandBarCurrency.isKnown("XAU"),
                         "crypto and metals are not part of the vocabulary")
            suite.expect(CommandBarCurrency.code(for: "zł") == "PLN"
                         && CommandBarCurrency.code(for: "€") == "EUR"
                         && CommandBarCurrency.code(for: "£") == "GBP",
                         "the symbols people type are read")
            suite.expect(CommandBarCurrency.code(for: "€€") == nil,
                         "a symbol twice names nothing")
        }
    }

    private static func arithmetic(_ suite: TestSuite) {
        suite.run("currency: conversion") {
            guard let request = CommandBarCurrency.parse("100 USD to EUR", locale: english),
                  let conversion = CommandBarCurrency.convert(request, rates: table)
            else {
                suite.expect(false, "100 USD to EUR converts against the table")
                return
            }
            suite.expectClose(conversion.rate, 0.92473, "the rate is the table's")
            suite.expectClose(conversion.converted, 92.473, "the amount follows the rate")
            suite.expect(conversion.date == "2026-12-13", "the provider's day travels with the answer")

            guard let pln = CommandBarCurrency.parse("100 USD to PLN", locale: english),
                  let converted = CommandBarCurrency.convert(pln, rates: table)
            else {
                suite.expect(false, "another quote from the same table converts")
                return
            }
            suite.expectClose(converted.converted, 412.98, "the same table answers a second pair")

            let missing = CommandBarCurrency.parse("100 USD to JPY", locale: english)
            suite.expect(missing.flatMap { CommandBarCurrency.convert($0, rates: table) } == nil,
                         "a pair the table does not carry is not invented")

            // A table indexed by the other side answers by inversion.
            let euroTable = CommandBarCurrency.Rates(base: "EUR", date: "2026-12-13",
                                                     quotes: ["USD": 1.0814])
            let back = CommandBarCurrency.parse("10 USD to EUR", locale: english)
            let inverted = back.flatMap { CommandBarCurrency.convert($0, rates: euroTable) }
            suite.expectClose(inverted?.rate ?? 0, 1 / 1.0814, "the opposite direction is inverted")
        }
    }

    private static func writing(_ suite: TestSuite) {
        suite.run("currency: provider reply") {
            // The live reply mixes assets and dates: crypto rows can be a day
            // older than the fiat rows, and an earlier version took the first
            // row's date and would have shown the wrong day beside the answer.
            let reply = [
                CommandBarCurrency.Quote(date: "2026-12-12", base: "USD", quote: "BTC", rate: 0.00001),
                CommandBarCurrency.Quote(date: "2026-12-13", base: "USD", quote: "EUR", rate: 0.92473),
                CommandBarCurrency.Quote(date: "2026-12-13", base: "USD", quote: "PLN", rate: 4.1298),
                CommandBarCurrency.Quote(date: "2026-12-13", base: "EUR", quote: "GBP", rate: 0.83),
                CommandBarCurrency.Quote(date: "2026-12-13", base: "USD", quote: "JPY", rate: -1),
            ]
            guard let built = CommandBarCurrency.table(named: "usd", from: reply) else {
                suite.expect(false, "a reply with fiat rows builds a table")
                return
            }
            suite.expect(built.base == "USD" && built.date == "2026-12-13",
                         "the table takes a fiat row's day, not the reply's first row")
            suite.expect(Set(built.quotes.keys) == ["EUR", "PLN"],
                         "crypto, another base and an impossible rate are left out, got \(built.quotes)")
            suite.expect(CommandBarCurrency.table(named: "USD", from: []) == nil,
                         "a reply with nothing usable is no table at all")
        }

        suite.run("currency: answers") {
            guard let request = CommandBarCurrency.parse("100 USD to EUR", locale: english),
                  let conversion = CommandBarCurrency.convert(request, rates: table)
            else {
                suite.expect(false, "the answer exists before it is written")
                return
            }
            suite.expect(CommandBarCurrency.formatted(conversion, locale: english) == "€92.47",
                         "a euro answer uses the euro sign and minor units")
            suite.expect(CommandBarCurrency.rateText(conversion, format: "1 %@ = %@ %@ · %@",
                                                     locale: english)
                         == "1 USD = 0.92473 EUR · Dec 13, 2026",
                         "the rate line names both codes and the provider's day")

            let yen = "2026-01-01"
            suite.expect(CommandBarCurrency.dateText(yen, locale: english) == "Jan 1, 2026",
                         "a calendar day is read and written in UTC, never shifted by the Mac's zone")

            // The yen carries no minor units in the Mac's own money formatter.
            let yenTable = CommandBarCurrency.Rates(base: "USD", date: "2026-12-13",
                                                    quotes: ["JPY": 161.35])
            let toYen = CommandBarCurrency.parse("10 USD to JPY", locale: english)
            let yenAnswer = toYen.flatMap { CommandBarCurrency.convert($0, rates: yenTable) }
            suite.expect(yenAnswer.map { CommandBarCurrency.formatted($0, locale: english) }
                         == "¥1,614",
                         "a currency without minor units loses its decimals on its own")
        }
    }
}
