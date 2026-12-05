// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum TaskLineParserTests {
    static func run(_ suite: TestSuite) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day,
                                               hour: hour, minute: minute))!
        }
        // Wednesday 2026-12-02, 10:00 UTC.
        let wednesday = date(2026, 12, 2, 10, 0)

        let call = TaskLineParser.parse("Call Dana fri #house !", now: wednesday, calendar: calendar)
        suite.expect(call.title == "Call Dana", "the title keeps only what no token claimed")
        suite.expect(call.due == date(2026, 12, 4) && !call.dueHasTime,
                     "fri from Wednesday is the coming Friday at midnight")
        suite.expect(call.project == "house" && call.priority == 1,
                     "the #word is the project and a lone ! is top priority")
        suite.expect(call.tokens.count == 3
                     && call.tokens.map(\.kind) == [.date, .project, .priority]
                     && call.tokens.map({ String("Call Dana fri #house !"[$0.range]) }) == ["fri", "#house", "!"],
                     "each token reports its range and kind for the chips")

        let evening = TaskLineParser.parse("tomorrow 3pm", now: wednesday, calendar: calendar)
        suite.expect(evening.due == date(2026, 12, 3, 15, 0) && evening.dueHasTime,
                     "a time after a date word lands on that day")
        suite.expect(evening.title.isEmpty, "a line of only tokens has no title left")

        let friday = TaskLineParser.parse("fri", now: date(2026, 12, 4, 10, 0), calendar: calendar)
        suite.expect(friday.due == date(2026, 12, 4),
                     "a weekday counts today, so fri on a Friday is today")
        let saturday = TaskLineParser.parse("fri", now: date(2026, 12, 5, 10, 0), calendar: calendar)
        suite.expect(saturday.due == date(2026, 12, 11),
                     "fri on a Saturday is the following Friday")

        let nextFromWed = TaskLineParser.parse("next friday", now: wednesday, calendar: calendar)
        suite.expect(nextFromWed.due == date(2026, 12, 11),
                     "next friday from Wednesday is the Friday of next week")
        let nextFromSun = TaskLineParser.parse("next friday", now: date(2026, 12, 6, 10, 0), calendar: calendar)
        suite.expect(nextFromSun.due == date(2026, 12, 11),
                     "next friday from Sunday is the same Friday: Sunday belongs to the week starting Monday 11-30")
        let nextWeek = TaskLineParser.parse("next week", now: wednesday, calendar: calendar)
        suite.expect(nextWeek.due == date(2026, 12, 7),
                     "next week is Monday of next week")

        let days = TaskLineParser.parse("in 3 days", now: wednesday, calendar: calendar)
        suite.expect(days.due == date(2026, 12, 5) && !days.dueHasTime,
                     "in N days counts whole days with no time")
        let weeks = TaskLineParser.parse("in 2 weeks", now: wednesday, calendar: calendar)
        suite.expect(weeks.due == date(2026, 12, 16), "in N weeks counts seven days each")

        let future = TaskLineParser.parse("3pm", now: wednesday, calendar: calendar)
        suite.expect(future.due == date(2026, 12, 2, 15, 0) && future.dueHasTime,
                     "a time alone today means today at that time")
        let past = TaskLineParser.parse("9am", now: wednesday, calendar: calendar)
        suite.expect(past.due == date(2026, 12, 3, 9, 0) && past.dueHasTime,
                     "a time already past means tomorrow at that time")
        let evening24 = TaskLineParser.parse("dentist 15:00", now: wednesday, calendar: calendar)
        suite.expect(evening24.due == date(2026, 12, 2, 15, 0) && evening24.title == "dentist",
                     "a 24-hour time needs no am or pm")
        let half = TaskLineParser.parse("standup 3:30pm", now: wednesday, calendar: calendar)
        suite.expect(half.due == date(2026, 12, 2, 15, 30) && half.title == "standup",
                     "half hours parse after a title word")

        let plain = TaskLineParser.parse("Buy milk", now: wednesday, calendar: calendar)
        suite.expect(plain.title == "Buy milk" && plain.due == nil && !plain.dueHasTime
                     && plain.project == nil && plain.priority == 4 && plain.tokens.isEmpty,
                     "a line without tokens is a plain task at default priority")

        let mid = TaskLineParser.parse("remind me tomorrow at 10am to call", now: wednesday, calendar: calendar)
        suite.expect(mid.due == date(2026, 12, 3, 10, 0) && mid.title == "remind me to call",
                     "tokens match mid-sentence and at folds into the time")
        let site = TaskLineParser.parse("check monday.com", now: wednesday, calendar: calendar)
        suite.expect(site.due == nil && site.title == "check monday.com",
                     "a weekday inside another word is not a date")
        let mail = TaskLineParser.parse("email Ana", now: wednesday, calendar: calendar)
        suite.expect(mail.due == nil && mail.title == "email Ana",
                     "ordinary words only resembling tokens stay in the title")

        let night = TaskLineParser.parse("movie tonight", now: wednesday, calendar: calendar)
        suite.expect(night.due == date(2026, 12, 2, 21, 0) && night.dueHasTime,
                     "tonight is today at 9pm")
        let short = TaskLineParser.parse("call tmr p2", now: wednesday, calendar: calendar)
        suite.expect(short.due == date(2026, 12, 3) && short.priority == 2 && short.title == "call",
                     "tmr is tomorrow and p2 is priority 2")
        let loud = TaskLineParser.parse("PAY RENT FRIDAY !3", now: wednesday, calendar: calendar)
        suite.expect(loud.due == date(2026, 12, 4) && loud.priority == 3 && loud.title == "PAY RENT",
                     "date words and priorities match case-insensitively")
        let twelve = TaskLineParser.parse("noon 12pm midnight 12am", now: wednesday, calendar: calendar)
        suite.expect(twelve.due == date(2026, 12, 3, 0, 0) && twelve.title == "noon midnight",
                     "12pm is midday and a later 12am rolls to the next midnight")
        let bogus = TaskLineParser.parse("meet at 25:00 13pm", now: wednesday, calendar: calendar)
        suite.expect(bogus.due == nil && bogus.title == "meet at 25:00 13pm",
                     "impossible times stay in the title")
        let spaced = TaskLineParser.parse("  tidy   desk   fri  ", now: wednesday, calendar: calendar)
        suite.expect(spaced.title == "tidy desk" && spaced.due == date(2026, 12, 4),
                     "the title collapses stray whitespace")
    }
}
