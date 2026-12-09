// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Git page: accounts and hosts, the figures it shows, how GitHub is
/// read and signed in to, and the notices a refresh can raise.
enum ForgeTests {
    static func run(_ suite: TestSuite) {
        hosts(suite)
        accounts(suite)
        periods(suite)
        streaks(suite)
        calendars(suite)
        code(suite)
        trend(suite)
        allTime(suite)
        events(suite)
        http(suite)
        notificationPages(suite)
        credentials(suite)
        layout(suite)
        preferences(suite)
        strings(suite)
        catalog(suite)

        var finished = false
        Task { @MainActor in
            await gitHub(suite)
            await gitHubErrors(suite)
            await gitHubHistory(suite)
            await deviceFlow(suite)
            finished = true
        }
        let deadline = Date().addingTimeInterval(10)
        while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
        suite.expect(finished, "the Git client checks finish")
    }

    // MARK: Fixtures

    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 1
        return calendar
    }()

    static let now = ForgeDate.parse("2026-12-07T15:00:00Z")!

    static func date(_ text: String) -> Date { ForgeDate.parse(text)! }

    static func account(_ login: String = "octo", host: String = "github.com",
                        method: ForgeSignInMethod = .browser) -> ForgeAccount {
        ForgeAccount(provider: .github, host: host, login: login, name: nil, avatarURL: nil, method: method)
    }

    static func data(fetched: Date = now) -> ForgeAccountData {
        ForgeAccountData(profile: ForgeProfile(login: "octo"), fetched: fetched)
    }

    static func change(_ id: String, checks: ForgeChecks = .none, review: ForgeReview = .none,
                       merged: Date? = nil) -> ForgeChangeRequest {
        ForgeChangeRequest(id: id, number: 7, title: "Change \(id)", repository: "octo/app",
                           url: URL(string: "https://github.com/octo/app/pull/7")!, checks: checks, review: review,
                           updated: now, merged: merged)
    }

    static func commit(_ id: String, _ when: String, repository: String = "octo/app",
                       additions: Int = 1, deletions: Int = 1, files: Int = 1) -> ForgeCommit {
        ForgeCommit(id: id, repository: repository, date: date(when), additions: additions, deletions: deletions,
                    files: files)
    }

    static func days(_ counts: [Int], from first: String) -> [ForgeContributionDay] {
        let start = ForgeDay.date(first, calendar: utc)!
        return counts.enumerated().map { offset, count in
            let day = utc.date(byAdding: .day, value: offset, to: start)!
            return ForgeContributionDay(day: ForgeDay.key(day, calendar: utc), count: count, level: min(4, count))
        }
    }

    // MARK: Pure logic

    static func hosts(_ suite: TestSuite) {
        suite.expect(ForgeHost.normalized(" https://GHE.Example.com/login/ ") == "ghe.example.com",
                     "a server address keeps only its host")
        suite.expect(ForgeHost.normalized("git.example.com:8443") == "git.example.com:8443", "a port is kept")
        suite.expect(ForgeHost.normalized("localhost") == "localhost", "localhost is a host")
        for invalid in ["", "intranet", "user@evil.example.com", "two words.com", "https://"] {
            suite.expect(ForgeHost.normalized(invalid) == nil, "“\(invalid)” is not a server")
        }
        let github = ForgeProvider.github
        suite.expect(github.apiURL(host: "github.com").absoluteString == "https://api.github.com",
                     "github.com is read through api.github.com")
        suite.expect(github.apiURL(host: "ghe.example.com").absoluteString == "https://ghe.example.com/api/v3",
                     "an Enterprise Server is read through its own API path")
        suite.expect(github.deviceEndpoints(host: "github.com").authorization.absoluteString
                        == "https://github.com/login/device/code",
                     "the device flow starts on the host's sign-in server")
        suite.expect(github.profileURL(host: "github.com", login: "octo").absoluteString == "https://github.com/octo",
                     "a profile opens on the host")
        let creation = github.tokenCreationURL(host: "github.com").absoluteString
        suite.expect(creation.hasPrefix("https://github.com/settings/tokens/new")
                        && github.scopes.allSatisfy { creation.contains($0) },
                     "creating a token asks for every scope the page reads with")
    }

    static func accounts(_ suite: TestSuite) {
        suite.expect(ForgeAccountList.decode(nil).isEmpty && ForgeAccountList.decode("not json").isEmpty,
                     "an unreadable account list is empty")
        var first = account("Octo")
        first.name = "Octo Cat"
        let other = account("hubot", host: "ghe.example.com", method: .token)
        let encoded = ForgeAccountList.encode([first, other])
        suite.expect(ForgeAccountList.decode(encoded) == [first, other], "accounts survive saving, in order")
        suite.expect(account("OCTO").id == account("octo").id, "a login is one account whatever its case")
        suite.expect(ForgeAccountList.decode(ForgeAccountList.encode([first, account("octo")])).count == 1,
                     "a saved list keeps one of each account")
        let signedInAgain = account("octo", method: .cli)
        let updated = ForgeAccountList.adding(signedInAgain, to: [first, other])
        suite.expect(updated.count == 2 && updated[0].method == .cli,
                     "signing in to an account again replaces it in its place")
        suite.expect(!other.usesDefaultHost && first.usesDefaultHost, "only another server is named")
    }

    static func periods(_ suite: TestSuite) {
        suite.expect(ForgePeriod.today.start(now: now, calendar: utc) == date("2026-12-07T00:00:00Z"),
                     "today starts at midnight")
        suite.expect(ForgePeriod.week.start(now: now, calendar: utc) == date("2026-12-01T00:00:00Z"),
                     "seven days include today")
        suite.expect(ForgePeriod.month.start(now: now, calendar: utc) == date("2026-11-08T00:00:00Z"),
                     "thirty days include today")
        suite.expect(ForgeDay.key(now, calendar: utc) == "2026-12-07"
                        && ForgeDay.date("2026-12-07", calendar: utc) == date("2026-12-07T00:00:00Z"),
                     "a day reads and writes as the host keeps it")
        suite.expect(ForgeDate.searchDay(date("2026-12-07T23:30:00Z")) == "2026-12-07", "a search day is in UTC")
        suite.expect(ForgeDate.parse("2026-12-07T15:00:00.123Z") != nil, "dates with fractions of a second read")
        suite.expect(NotchForgeSupport.commitWindow(for: .year) == .year
                        && NotchForgeSupport.commitWindow(for: .week) == .month
                        && NotchForgeSupport.commitWindow(for: .all) == .month,
                     "commits are read back a month, or a year while the year shows")
        suite.expect(ForgePeriod.all.days == nil && ForgePeriod.all.start(now: now, calendar: utc) == .distantPast,
                     "all time has no bound")
    }

    static func streaks(_ suite: TestSuite) {
        let week = days([1, 0, 2, 3, 1, 1, 0], from: "2026-12-01")
        let streak = ForgeSummary.streak(week, today: "2026-12-07")
        suite.expect(streak.current == 4 && streak.longest == 4,
                     "a today without a contribution yet keeps the run: got \(streak)")
        let broken = ForgeSummary.streak(days([1, 1, 0, 0], from: "2026-12-04"), today: "2026-12-07")
        suite.expect(broken.current == 0 && broken.longest == 2, "a day missed before today ends the run: got \(broken)")
        let future = ForgeSummary.streak(days([1, 1, 5], from: "2026-12-06"), today: "2026-12-07")
        suite.expect(future.current == 2, "days after today do not count: got \(future)")

        let sparse = ["2026-10-31", "2026-11-01", "2026-11-02", "2026-12-04", "2026-12-06"].map {
            ForgeContributionDay(day: $0, count: 1, level: 0)
        }
        let gaps = ForgeSummary.streak(sparse, today: "2026-12-07", calendar: utc)
        suite.expect(gaps.current == 1 && gaps.longest == 3,
                     "a day the list leaves out breaks a run, which carries across a month: got \(gaps)")
        suite.expect(ForgeSummary.streak(sparse, today: "2026-12-07", since: "2026-11-02", calendar: utc).longest == 3,
                     "a run that reaches the period counts whole")
        suite.expect(ForgeSummary.streak(sparse, today: "2026-12-07", since: "2026-11-03", calendar: utc).longest == 1,
                     "a run over before the period does not count")
        let ongoing = ForgeSummary.streak(days([1, 1, 1, 0], from: "2026-12-04"), today: "2026-12-07",
                                          since: "2026-12-07", calendar: utc)
        suite.expect(ongoing.current == 3 && ongoing.longest == 3,
                     "the run going on now reaches today's period, even before today's first contribution: got \(ongoing)")
    }

    static func calendars(_ suite: TestSuite) {
        var one = data()
        one.calendar = days([0, 3, 9], from: "2026-12-05")
        suite.expect(ForgeSummary.calendar([one]) == one.calendar, "a single account keeps its host's shades")
        var two = data()
        two.calendar = days([4, 0, 1], from: "2026-12-05")
        let merged = ForgeSummary.calendar([one, two])
        suite.expect(merged.map(\.count) == [4, 3, 10], "accounts add up by day")
        suite.expect(merged.map(\.level) == [2, 1, 4],
                     "the sum is shaded again by its quartiles, the busiest day darkest: got \(merged.map(\.level))")
        suite.expect(merged.allSatisfy { $0.count == 0 ? $0.level == 0 : $0.level > 0 }, "only an empty day has no shade")

        var counts = data()
        counts.contributions = [.week: ForgeContributionCounts(commits: 3, pullRequests: 1, reviews: 2, issues: 0, restricted: 1)]
        let total = ForgeSummary.contributions([counts, counts], period: .week)
        suite.expect(total.commits == 6 && total.total == 14, "contribution counts add across accounts")
        suite.expect(ForgeSummary.contributions([counts], period: .today).total == 0, "a period not read counts nothing")
        calendarFigures(suite)
    }

    static func calendarFigures(_ suite: TestSuite) {
        var reading = data()
        reading.calendar = days([5, 0, 0, 1, 1, 1, 0, 2, 3, 0], from: "2026-11-28")
        reading.contributions = [.today: ForgeContributionCounts(), .week: ForgeContributionCounts(commits: 6, reviews: 2),
                                 .month: ForgeContributionCounts(commits: 13), .year: ForgeContributionCounts(commits: 20)]
        let week = ForgeSummary.calendarFigures([reading], period: .week, now: now, calendar: utc)
        suite.expect(week.first == "2026-12-01" && week.total == 8 && !week.floor,
                     "the week's figures start on its first day and add its counts: got \(week)")
        suite.expect(week.current == 2 && week.longest == 3 && week.busiest?.day == "2026-12-06",
                     "the week's streaks and busiest day stay inside it: got \(week)")
        let month = ForgeSummary.calendarFigures([reading], period: .month, now: now, calendar: utc)
        suite.expect(month.first == "2026-11-08" && month.total == 13 && month.busiest?.day == "2026-11-28",
                     "a longer period reaches a busier day: got \(month)")
        let today = ForgeSummary.calendarFigures([reading], period: .today, now: now, calendar: utc)
        suite.expect(today.first == "2026-12-07" && today.total == 0 && today.busiest == nil && today.current == 2,
                     "a today without a contribution has no busiest day, but the run goes on: got \(today)")
        suite.expect(ForgeSummary.calendarFigures([reading], period: .year, now: now, calendar: utc).first == "2025-12-08",
                     "the year starts 364 days back")

        let pending = ForgeSummary.calendarFigures([reading], period: .all, now: now, calendar: utc)
        suite.expect(pending.first.isEmpty && pending.floor && pending.total == 20,
                     "all time without its history is the year's floor: got \(pending)")
        reading.history = ForgeHistory(
            before: date("2025-12-08T00:00:00Z"),
            days: ["2024-05-01", "2024-05-02", "2024-05-03", "2024-05-04"].map {
                ForgeContributionDay(day: $0, count: 7, level: 0)
            },
            contributions: ForgeContributionCounts(commits: 28), fetched: now)
        let all = ForgeSummary.calendarFigures([reading], period: .all, now: now, calendar: utc)
        suite.expect(!all.floor && all.total == 48 && all.longest == 4 && all.current == 2 && all.busiest?.count == 7,
                     "all time reaches into the history for its streaks and busiest day: got \(all)")

        suite.expect(NotchForgeCard.allCases.filter(\.followsPeriod) == [.profile, .code, .activity, .calendar, .trend,
                                                                         .repositories],
                     "the profile and the calendar follow the period too")
        suite.expect(NotchForgeCard.allCases.filter(\.waitsForHistory) == [.code, .activity, .calendar, .trend, .repositories],
                     "every card that follows the period but the profile waits for all time's history")
    }

    static func code(_ suite: TestSuite) {
        var reading = data()
        reading.commitsSince = ForgePeriod.month.start(now: now, calendar: utc)
        reading.commits = [commit("a", "2026-12-07T10:00:00Z", additions: 10, deletions: 2, files: 1),
                           commit("b", "2026-12-03T09:00:00Z", additions: 5, deletions: 5, files: 2),
                           commit("c", "2026-11-20T09:00:00Z", additions: 100, deletions: 0, files: 3),
                           commit("d", "2026-12-06T12:00:00Z", repository: "octo/site")]
        let week = ForgeSummary.code([reading], period: .week, now: now, calendar: utc)
        suite.expect(week == ForgeCodeTotals(commits: 3, additions: 16, deletions: 8, files: 4, repositories: 2, partial: false),
                     "the week counts its own commits and lines: got \(week)")
        suite.expect(ForgeSummary.code([reading], period: .month, now: now, calendar: utc).additions == 116,
                     "the month reaches the older commit")
        suite.expect(ForgeSummary.code([reading], period: .year, now: now, calendar: utc).partial,
                     "a year read back only a month is a floor")
        var capped = reading
        capped.commitsComplete = false
        suite.expect(ForgeSummary.code([capped], period: .week, now: now, calendar: utc).partial,
                     "more commits than were read make a floor")

        let repositories = ForgeSummary.repositories([reading], period: .week, now: now, calendar: utc)
        suite.expect(repositories.map(\.name) == ["octo/app", "octo/site"] && repositories[0].commits == 2,
                     "repositories rank by their commits")

        var merges = data()
        merges.merged = [change("m1", merged: date("2026-12-05T00:00:00Z")), change("m2", merged: date("2026-11-10T00:00:00Z"))]
        merges.mergedYear = 17
        suite.expect(ForgeSummary.merged([merges], period: .week, now: now, calendar: utc) == 1
                        && ForgeSummary.merged([merges], period: .month, now: now, calendar: utc) == 2
                        && ForgeSummary.merged([merges], period: .year, now: now, calendar: utc) == 17,
                     "merged pull requests follow the period; the year's is the host's count")

        var languages = data()
        languages.languages = [ForgeLanguage(name: "Swift", color: "#F05138", size: 900),
                               ForgeLanguage(name: "Shell", color: nil, size: 400)]
        let summed = ForgeSummary.languages([languages, languages])
        suite.expect(summed.map(\.name) == ["Swift", "Shell"] && summed[0].size == 1800,
                     "languages add up and rank by size")
        suite.expect(ForgeFormat.rgb("#ff8000").map { $0.red == 1 && $0.blue == 0 } == true && ForgeFormat.rgb("red") == nil,
                     "a host's color reads as red, green and blue")
        suite.expect(ForgeFormat.count(842, locale: Locale(identifier: "en_US")) == "842"
                        && ForgeFormat.count(4_250, locale: Locale(identifier: "en_US")) == "4.2K"
                        && ForgeFormat.count(1_200_000, locale: Locale(identifier: "en_US")) == "1.2M",
                     "counts shorten to fit a card")
        suite.expect(ForgeFormat.shortName("octo/app") == "app", "a repository is named without its owner")
    }

    static func trend(_ suite: TestSuite) {
        var reading = data()
        reading.calendar = days([2, 0, 0, 0, 0, 0, 5], from: "2026-12-01")
        reading.commits = [commit("a", "2026-12-07T10:30:00Z", additions: 4, deletions: 1),
                           commit("b", "2026-12-07T10:45:00Z"), commit("c", "2026-12-01T08:00:00Z")]
        let today = ForgeSummary.trend([reading], period: .today, now: now, calendar: utc)
        suite.expect(today.count == 24 && today[10].commits == 2 && today[10].additions == 5,
                     "today is read by the hour from its commits")
        let week = ForgeSummary.trend([reading], period: .week, now: now, calendar: utc)
        suite.expect(week.count == 7 && week.first?.contributions == 2 && week.last?.contributions == 5
                        && week.first?.commits == 1 && week.last?.commits == 2,
                     "a week is read by the day, from the calendar and the commits")
        let year = ForgeSummary.trend([reading], period: .year, now: now, calendar: utc)
        suite.expect((52...54).contains(year.count) && year.reduce(0) { $0 + $1.contributions } == 7
                        && year.reduce(0) { $0 + $1.commits } == 3 && year.allSatisfy { $0.span == .weekOfYear },
                     "a year is read by the week, its commits with it")
        suite.expect(today.allSatisfy { $0.span == .hour } && week.allSatisfy { $0.span == .day },
                     "each bar says what it covers")
    }

    static func week(_ repository: String, _ start: String, commits: Int, additions: Int, deletions: Int) -> ForgeCodeWeek {
        ForgeCodeWeek(repository: repository, start: date(start + "T00:00:00Z"), commits: commits,
                      additions: additions, deletions: deletions)
    }

    static func allTime(_ suite: TestSuite) {
        var reading = data()
        reading.commitsSince = date("2026-11-10T00:00:00Z")
        reading.commits = [commit("a", "2026-12-07T10:00:00Z", additions: 10, deletions: 2, files: 1),
                           commit("b", "2026-11-12T09:00:00Z", additions: 50, deletions: 50, files: 2)]
        reading.calendar = days([3, 0, 1], from: "2025-12-08")
        reading.contributions = [.year: ForgeContributionCounts(commits: 10, pullRequests: 1, reviews: 1)]
        reading.mergedYear = 6
        reading.mergedAll = 30

        let noHistory = ForgeSummary.code([reading], period: .all, now: now, calendar: utc)
        suite.expect(noHistory.commits == 2 && noHistory.partial && noHistory.filesCounted,
                     "all time without its history counts only the commits read, as a floor: got \(noHistory)")
        suite.expect(ForgeSummary.historyMissing([reading], period: .all)
                        && !ForgeSummary.historyMissing([reading], period: .year),
                     "only all time needs a history")

        let weeks = [week("octo/app", "2021-02-28", commits: 3, additions: 300, deletions: 30),
                     week("octo/lib", "2026-11-08", commits: 2, additions: 20, deletions: 5),
                     week("octo/app", "2026-11-15", commits: 9, additions: 999, deletions: 999)]
        suite.expect(ForgeSummary.handover(weeks, commitsSince: reading.commitsSince) == date("2026-11-15T00:00:00Z"),
                     "statistics hand over at the first week boundary after the commits begin")
        suite.expect(ForgeSummary.handover([], commitsSince: reading.commitsSince) == reading.commitsSince,
                     "without statistics the commits cover everything")
        reading.history = ForgeHistory(
            before: date("2025-12-08T00:00:00Z"),
            days: [ForgeContributionDay(day: "2021-03-01", count: 2, level: 0),
                   ForgeContributionDay(day: "2025-12-07", count: 4, level: 0),
                   ForgeContributionDay(day: "2025-12-08", count: 9, level: 0)],
            contributions: ForgeContributionCounts(commits: 40, pullRequests: 5, reviews: 3, issues: 2),
            weeks: weeks, fetched: now)

        let code = ForgeSummary.code([reading], period: .all, now: now, calendar: utc)
        suite.expect(code.commits == 6 && code.additions == 330 && code.deletions == 37 && code.repositories == 2,
                     "weeks before the handover and commits after it count once each: got \(code)")
        suite.expect(!code.partial && !code.filesCounted, "complete statistics are no floor, but count no files")
        var incomplete = reading
        incomplete.history?.codeComplete = false
        suite.expect(ForgeSummary.code([incomplete], period: .all, now: now, calendar: utc).partial,
                     "statistics that left a repository out make a floor")
        suite.expect(ForgeSummary.code([reading], period: .week, now: now, calendar: utc).commits == 1,
                     "a bounded period ignores the history")
        let repositories = ForgeSummary.repositories([reading], period: .all, now: now, calendar: utc)
        suite.expect(repositories.map(\.name) == ["octo/app", "octo/lib"] && repositories[0].commits == 4
                        && repositories[0].additions == 310,
                     "all time ranks repositories over their whole history")

        let counts = ForgeSummary.contributions([reading], period: .all)
        suite.expect(counts.commits == 50 && counts.total == 62, "all time adds the history to the last year: got \(counts)")
        suite.expect(ForgeSummary.merged([reading], period: .all, now: now, calendar: utc) == 30,
                     "all time's merges are the host's count")
        suite.expect(ForgeSummary.allDays(reading).map(\.count) == [2, 4, 3, 0, 1],
                     "the history's days give way to the calendar where it begins")

        let years = ForgeSummary.trend([reading], period: .all, now: now, calendar: utc)
        suite.expect(years.count == 6 && years.allSatisfy { $0.span == .year }
                        && years.first?.start == date("2021-01-01T00:00:00Z"),
                     "more than five years are drawn a bar a year: got \(years.count)")
        suite.expect(years.map(\.contributions) == [2, 0, 0, 0, 8, 0] && years.map(\.commits) == [3, 0, 0, 0, 0, 3]
                        && years.first?.additions == 300,
                     "each year sums its days, weeks and commits: got \(years.map(\.contributions)), \(years.map(\.commits))")

        var recent = reading
        recent.history?.days = [ForgeContributionDay(day: "2025-12-07", count: 4, level: 0)]
        recent.history?.weeks = [weeks[1]]
        let months = ForgeSummary.trend([recent], period: .all, now: now, calendar: utc)
        suite.expect(months.count == 13 && months.allSatisfy { $0.span == .month }
                        && months.first?.start == date("2025-12-01T00:00:00Z"),
                     "a shorter history is drawn a bar a month, from its first: got \(months.count)")
        suite.expect(months.first?.contributions == 8 && months[11].commits == 2 && months[12].commits == 1
                        && months[12].additions == 10,
                     "each month sums its days, weeks and commits")
        let empty = ForgeSummary.trend([data()], period: .all, now: now, calendar: utc)
        suite.expect(empty.count == 1 && empty.first?.span == .month, "nothing yet is this month alone")

        let fresh = ForgeHistory(before: ForgePeriod.year.start(now: now, calendar: utc), fetched: now.addingTimeInterval(-3600))
        suite.expect(NotchForgeSupport.historyIsDue(nil, attempted: nil, failed: false, now: now, calendar: utc),
                     "a missing history is read")
        suite.expect(!NotchForgeSupport.historyIsDue(fresh, attempted: now.addingTimeInterval(-3600), failed: false,
                                                    now: now, calendar: utc),
                     "a history from today is kept")
        var yesterday = fresh
        yesterday.before = date("2025-12-07T00:00:00Z")
        suite.expect(NotchForgeSupport.historyIsDue(yesterday, attempted: nil, failed: false, now: now, calendar: utc),
                     "a new day reads it again, as the year moved past it")
        var counting = fresh
        counting.counting = true
        suite.expect(!NotchForgeSupport.historyIsDue(counting, attempted: now.addingTimeInterval(-30), failed: false,
                                                    now: now, calendar: utc)
                        && NotchForgeSupport.historyIsDue(counting, attempted: now.addingTimeInterval(-300), failed: false,
                                                          now: now, calendar: utc),
                     "one the host was still counting is asked again after a pause")
        suite.expect(!NotchForgeSupport.historyIsDue(nil, attempted: now.addingTimeInterval(-30), failed: true,
                                                    now: now, calendar: utc),
                     "a failed one waits before another try")
    }

    static func events(_ suite: TestSuite) {
        var before = data(fetched: now.addingTimeInterval(-300))
        before.authored = [change("p1", checks: .running), change("p2", checks: .passing), change("p3")]
        before.reviewRequests = [change("r1")]
        before.notifications = []
        suite.expect(ForgeSummary.events(from: nil, to: before).isEmpty, "the first refresh announces nothing")

        var after = data()
        after.authored = [change("p1", checks: .passing), change("p2", checks: .failing),
                          change("p3", review: .approved), change("p4", checks: .failing)]
        after.reviewRequests = [change("r1"), change("r2")]
        after.merged = [change("m1", merged: now.addingTimeInterval(-120)),
                        change("m0", merged: now.addingTimeInterval(-86_400))]
        let thread = ForgeNotification(thread: "T1", title: "Fix", repository: "octo/app", kind: .pullRequest,
                                       reason: "mention", url: nil, updated: now.addingTimeInterval(-30))
        let stale = ForgeNotification(thread: "T0", title: "Old", repository: "octo/app", kind: .issue,
                                      reason: "subscribed", url: nil, updated: now.addingTimeInterval(-86_400))
        after.notifications = [thread, stale]
        let events = ForgeSummary.events(from: before, to: after)
        suite.expect(events.contains(.reviewRequested(change("r2"))) && !events.contains(.reviewRequested(change("r1"))),
                     "only a new review request is news")
        suite.expect(events.contains(.checksPassed(change("p1", checks: .passing))), "checks seen running then passing")
        suite.expect(events.contains(.checksFailed(change("p2", checks: .failing))), "checks newly failing")
        suite.expect(!events.contains(.checksFailed(change("p4", checks: .failing))),
                     "a pull request not seen before announces nothing about its checks")
        suite.expect(events.contains(.approved(change("p3", review: .approved))), "an approval")
        suite.expect(events.contains { if case .merged(let pull) = $0 { return pull.id == "m1" }; return false }
                        && !events.contains { if case .merged(let pull) = $0 { return pull.id == "m0" }; return false },
                     "a merge found late is not news")
        suite.expect(events.contains(.notifications(count: 1, latest: thread)), "only notifications that just arrived")

        var unreadable = after
        unreadable.notifications = nil
        suite.expect(!ForgeSummary.events(from: before, to: unreadable).contains {
            if case .notifications = $0 { return true }; return false
        }, "a list the host could not read stays quiet")
        suite.expect(ForgeEvent.checksPassed(change("x")).kind == .checks && ForgeEvent.merged(change("x")).kind == .pullRequests,
                     "events sort into the alerts that allow them")
    }

    static func http(_ suite: TestSuite) {
        func response(_ status: Int, _ headers: [String: String] = [:]) -> ForgeHTTPResponse {
            ForgeHTTPResponse(status: status, headers: headers, body: Data())
        }
        suite.expect(ForgeHTTP.failure(response(200)) == nil && ForgeHTTP.failure(response(304)) == nil, "success")
        suite.expect(ForgeHTTP.failure(response(401)) == .signedOut, "a refused credential signs out")
        suite.expect(ForgeHTTP.failure(response(403, ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "1800000000"]))
                        == .rateLimited(until: Date(timeIntervalSince1970: 1_800_000_000)),
                     "a spent allowance waits for its reset")
        suite.expect(ForgeHTTP.failure(response(429, ["retry-after": "30"]), now: now)
                        == .rateLimited(until: now.addingTimeInterval(30)),
                     "a secondary limit waits as long as it asks")
        suite.expect(ForgeHTTP.failure(response(403)) == .signedOut, "missing access needs a new sign-in")
        suite.expect(ForgeHTTP.failure(response(502)) == .server(status: 502), "a server error is the host's")
        suite.expect(ForgeHTTP.failure(response(404)) == .unreadable, "anything else is unreadable")
        suite.expect(String(decoding: ForgeHTTP.form([("scope", "repo read:org"), ("client_id", "Iv1.a&b")]), as: UTF8.self)
                        == "scope=repo%20read%3Aorg&client_id=Iv1.a%26b",
                     "form fields are escaped")
        suite.expect(ForgeFailure.signedOut.needsSignIn && ForgeFailure.missingCredential.needsSignIn
                        && !ForgeFailure.unreachable.needsSignIn,
                     "only a lost credential needs a sign-in")
    }

    static func notificationPages(_ suite: TestSuite) {
        let repository = "https://github.com/octo/app"
        func page(_ subject: String?, _ type: String) -> String? {
            GitHubForgeClient.webURL(subject: subject, type: type, repository: repository)?.absoluteString
        }
        suite.expect(page("https://api.github.com/repos/octo/app/pulls/7", "PullRequest") == repository + "/pull/7",
                     "a pull request opens its page")
        suite.expect(page("https://api.github.com/repos/octo/app/issues/9", "Issue") == repository + "/issues/9",
                     "an issue opens its page")
        suite.expect(page("https://ghe.example.com/api/v3/repos/octo/app/commits/abc", "Commit") == repository + "/commit/abc",
                     "a commit opens its page, on any server")
        suite.expect(page("https://api.github.com/repos/octo/app/releases/1", "Release") == repository + "/releases",
                     "a release opens the releases")
        suite.expect(page(nil, "Discussion") == repository + "/discussions"
                        && page(nil, "CheckSuite") == repository + "/actions" && page(nil, "RepositoryInvitation") == repository,
                     "a subject without a page opens its repository's")
        suite.expect(GitHubForgeClient.kind("WorkflowRun") == .checks && GitHubForgeClient.kind("Gist") == .other,
                     "notification kinds")
        suite.expect(GitHubForgeClient.checks("ERROR") == .failing && GitHubForgeClient.checks("EXPECTED") == .running
                        && GitHubForgeClient.checks(nil) == .none,
                     "check rollups")
        suite.expect(GitHubForgeClient.review("CHANGES_REQUESTED") == .changesRequested
                        && GitHubForgeClient.level("FOURTH_QUARTILE") == 4 && GitHubForgeClient.level("NONE") == 0,
                     "review decisions and calendar shades")
    }

    static func credentials(_ suite: TestSuite) {
        suite.expect(ForgeCLIToken.plausible("gho_16C7e42F292c6912E7710c838347Ae178B4a")
                        && ForgeCLIToken.plausible("glpat-abc.DEF_123"),
                     "tokens of every host look like tokens")
        suite.expect(!ForgeCLIToken.plausible("") && !ForgeCLIToken.plausible("no oauth token found for github.com")
                        && !ForgeCLIToken.plausible("gho_a\ngho_b"),
                     "a message from the tool is not a token")
        let store = ForgeMemorySecretStore()
        let credential = ForgeCredential(accessToken: "gho_x", refreshToken: "ghr_y", expires: now, scopes: ["repo"])
        suite.expect(ForgeCredentials.save(credential, for: "github:github.com:octo", store: store)
                        && ForgeCredentials.read("github:github.com:octo", store: store) == credential,
                     "a credential is kept whole")
        suite.expect(ForgeCredentials.read("github:github.com:other", store: store) == nil, "each account has its own")
        suite.expect(credential.isExpired(at: now.addingTimeInterval(-30)) && !credential.isExpired(at: now.addingTimeInterval(-120))
                        && !ForgeCredential(accessToken: "t").isExpired(at: .distantFuture),
                     "a token is renewed a minute early, and one without an expiry never is")
    }

    static func layout(_ suite: TestSuite) {
        let tiles = NotchForgeSupport.tiles(cards: [.profile, .code, .activity, .calendar, .pullRequests], accounts: ["a", "b"])
        suite.expect(tiles.map(\.id) == ["profile.a", "profile.b", "code", "activity", "calendar", "pullRequests"],
                     "every account has its own profile card")
        let rows = NotchForgeSupport.rows(tiles, width: 500)
        suite.expect(rows.map { $0.map(\.id) } == [["profile.a", "profile.b"], ["code", "activity"], ["calendar"], ["pullRequests"]],
                     "cards pair up; a chart takes its own row")
        // Two card rows, a chart and a list, with the spacing between them.
        let expected: CGFloat = 96 + 96 + 118 + 116 + 30
        suite.expect(NotchForgeSupport.contentHeight(rows) == expected, "the page is as tall as its rows")
        suite.expect(NotchForgeSupport.rows(tiles, width: 300).count == tiles.count, "a narrow island stacks every card")
        let orphan = NotchForgeSupport.rows([NotchForgeTile(card: .code), NotchForgeTile(card: .trend),
                                             NotchForgeTile(card: .activity)], width: 500)
        suite.expect(orphan.map { $0.map(\.id) } == [["code"], ["trend"], ["activity"]],
                     "a card left without a partner before a chart stands alone")
        suite.expect(NotchForgeSupport.contentHeight([]) == 0, "no cards, no height")
        let weeks = NotchForgeSupport.calendarWeeks(width: 560, height: 118)
        suite.expect((20...53).contains(weeks), "the calendar shows the weeks that fit: got \(weeks)")
        suite.expect(NotchForgeSupport.calendarWeeks(width: 100, height: 118) == 4, "and at least a month")
        suite.expect(NotchForgeSupport.calendarColumns(days([1, 1, 1, 1, 1, 1, 1, 1], from: "2026-11-29"), weeks: 53, calendar: utc)
                        .map { $0.compactMap { $0?.day } }
                        == [["2026-11-29", "2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05"],
                            ["2026-12-06"]],
                     "each calendar column is a week from the first weekday")
    }

    static func preferences(_ suite: TestSuite) {
        let defaults = UserDefaults(suiteName: "com.vorssaint.tests.forge")!
        defaults.removePersistentDomain(forName: "com.vorssaint.tests.forge")
        defer { defaults.removePersistentDomain(forName: "com.vorssaint.tests.forge") }
        suite.expect(NotchForgeSupport.orderedCards(in: defaults) == NotchForgeCard.allCases, "every card, in its own order")
        defaults.set("trend,code,missing,trend", forKey: DefaultsKey.notchForgeCardOrder)
        defaults.set("languages,missing", forKey: DefaultsKey.notchForgeHiddenCards)
        let ordered = NotchForgeSupport.orderedCards(in: defaults)
        suite.expect(Array(ordered.prefix(2)) == [.trend, .code] && ordered.count == NotchForgeCard.allCases.count,
                     "a saved order leads; cards it does not name follow")
        suite.expect(!NotchForgeSupport.cards(in: defaults).contains(.languages), "a hidden card is not shown")

        suite.expect(NotchForgeSupport.alerts(.reviews, in: defaults) && NotchForgeSupport.alerts(.checks, in: defaults)
                        && !NotchForgeSupport.alerts(.notifications, in: defaults),
                     "pull request alerts start on; notifications, which can be many, start off")
        defaults.set(false, forKey: DefaultsKey.notchForgeAlertReviews)
        suite.expect(!NotchForgeSupport.alerts(.reviews, in: defaults) && NotchForgeSupport.alerts(.account, in: defaults),
                     "an alert turned off stays off; losing access always says so")

        suite.expect(NotchForgeSupport.clientID(for: .github, host: "github.com", in: defaults)
                        == ForgeProvider.github.builtInClientID,
                     "github.com signs in with the app that ships, if any")
        suite.expect(NotchForgeSupport.clientID(for: .github, host: "ghe.example.com", in: defaults) == nil,
                     "another server has no app of ours")
        defaults.set("  Iv1.custom \n", forKey: DefaultsKey.notchForgeClientID(.github))
        suite.expect(NotchForgeSupport.clientID(for: .github, host: "ghe.example.com", in: defaults) == "Iv1.custom",
                     "an app named in Advanced is used on any server")

        suite.expect(NotchForgeSupport.refreshInterval(in: defaults) == 300, "refreshes every five minutes at first")
        defaults.set(0.0, forKey: DefaultsKey.notchForgeRefreshMinutes)
        suite.expect(NotchForgeSupport.refreshInterval(in: defaults) == 60, "never more often than a minute")
        suite.expect(NotchForgeSupport.period(in: defaults) == .week, "the page starts on the week")
        suite.expect(NotchForgeSupport.trendMetric(in: defaults) == .contributions, "the trend starts on contributions")
        defaults.set("lines", forKey: DefaultsKey.notchForgeTrendMetric)
        suite.expect(NotchForgeSupport.trendMetric(in: defaults) == .lines, "a chosen metric is kept")
        defaults.set("bogus", forKey: DefaultsKey.notchForgeTrendMetric)
        suite.expect(NotchForgeSupport.trendMetric(in: defaults) == .contributions, "an unknown metric falls back")
        suite.expect(ForgeTrendMetric.contributions.shown(for: .today) == .commits
                        && ForgeTrendMetric.lines.shown(for: .today) == .lines
                        && ForgeTrendMetric.contributions.shown(for: .all) == .contributions,
                     "today's contributions are the commits it can time")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchForgeTrendMetric] as? String == "contributions",
                     "the metric has a default")
    }

    static func strings(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let text = FeatureStrings.forge(language)
            let formatted = [text.failureSignedOut("ZQ"), text.cliSignedOut("ZQ"), text.failureCLIMissing("ZQ"),
                             text.failureUnreachable("ZQ"), text.failureServer("ZQ"), text.failureUnreadable("ZQ"),
                             text.openOn("ZQ"), text.commits("ZQ"), text.files("ZQ"), text.repositories("ZQ"),
                             text.contributions("ZQ"), text.updated("ZQ"), text.viaCLI("ZQ"), text.removeTitle("ZQ"),
                             text.removeDetail("ZQ"), text.clientID("ZQ"), text.serverHint("ZQ"), text.codePrompt("ZQ"),
                             text.copyAndOpen("ZQ"), text.signedIn("ZQ"), text.cliDetail("ZQ"), text.tokenDetail("ZQ"),
                             text.newNotifications("ZQ")]
            suite.expect(formatted.allSatisfy { $0.components(separatedBy: "ZQ").count == 2 && !$0.contains("%") },
                         "\(language.rawValue): every Git format names its value once")
            let limit = text.rateLimit("111", "222")
            suite.expect(limit.contains("111") && limit.contains("222") && !limit.contains("%"),
                         "\(language.rawValue): the rate limit names both numbers")
            suite.expect(Set(NotchForgeCard.allCases.map(text.card)).count == NotchForgeCard.allCases.count
                            && Set(ForgePeriod.allCases.map(text.period)).count == ForgePeriod.allCases.count
                            && Set(ForgeTrendMetric.allCases.map(text.metric)).count == ForgeTrendMetric.allCases.count
                            && Set(ForgePeriod.allCases.map(text.contributionsIn)).count == ForgePeriod.allCases.count,
                         "\(language.rawValue): cards, periods, metrics and each period's contributions have names of their own")
        }
    }

    static func catalog(_ suite: TestSuite) {
        suite.expect(!AppFeature.notchForge.installedByDefault
                        && !AppFeature.dynamicIslandInitialExtensions.contains(.notchForge)
                        && AppFeature.notchForge.group == .dynamicIsland,
                     "Git signs in to an account, so it is installed only by choice")
        suite.expect(Set(NotchModule.allCases.map(\.shortcutKey)).count == NotchModule.allCases.count,
                     "every island page keeps a key of its own")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchForgeEnabled] as? Bool == false
                        && Defaults.registeredDefaults[DefaultsKey.notchForgeAlertNotifications] as? Bool == false
                        && Defaults.registeredDefaults[DefaultsKey.notchForgeClientID(.github)] as? String == "",
                     "the Git section starts off")
        suite.expect(SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.notchForgeAccounts)
                        && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchForgeAccounts),
                     "accounts, whose sign-ins stay in this Mac's Keychain, are not exported")
        suite.expect(NotchEvent.forge.preferenceKey == DefaultsKey.notchForgeEnabled, "Git notices follow its switch")
    }

    // MARK: GitHub

    final class FakeTransport: ForgeTransport {
        private let lock = NSLock()
        private var sent: [URLRequest] = []
        let answer: (URLRequest, String) -> (Int, Any)

        init(answer: @escaping (URLRequest, String) -> (Int, Any)) { self.answer = answer }

        var requests: [URLRequest] { lock.withLock { sent } }

        func send(_ request: URLRequest) async throws -> ForgeHTTPResponse {
            lock.withLock { sent.append(request) }
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let query = (body?["query"] as? String) ?? String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            let (status, json) = answer(request, query)
            return ForgeHTTPResponse(status: status, headers: [:],
                                     body: (try? JSONSerialization.data(withJSONObject: json)) ?? Data())
        }
    }

    static let counts: [String: Any] = ["totalCommitContributions": 5, "totalPullRequestContributions": 1,
                                        "totalPullRequestReviewContributions": 2, "totalIssueContributions": 0,
                                        "restrictedContributionsCount": 1]

    /// JSON has null where Swift has nil.
    static func json(_ value: Any?) -> Any { value ?? NSNull() }

    static func pullNode(_ id: String, rollup: String?, decision: String?, merged: String? = nil) -> [String: Any] {
        ["id": id, "number": 7, "title": "Make it fast", "url": "https://github.com/octo/app/pull/7", "isDraft": false,
         "updatedAt": "2026-12-07T12:00:00Z", "mergedAt": json(merged), "additions": 30, "deletions": 4,
         "reviewDecision": json(decision), "repository": ["nameWithOwner": "octo/app"],
         "commits": ["nodes": [["commit": ["statusCheckRollup": json(rollup.map { ["state": $0] })]]]]]
    }

    static let overview: [String: Any] = {
        var year = counts
        year["contributionCalendar"] = ["weeks": [["contributionDays": [
            ["date": "2026-12-06", "contributionCount": 2, "contributionLevel": "SECOND_QUARTILE"],
            ["date": "2026-12-07", "contributionCount": 0, "contributionLevel": "NONE"]]]]]
        var window = counts
        window["commitContributionsByRepository"] = [["repository": ["id": "R_1"], "contributions": ["totalCount": 3]],
                                                     ["repository": ["id": "R_2"], "contributions": ["totalCount": 1]]]
        let viewer: [String: Any] = [
            "id": "U_1", "login": "octo", "name": "Octo Cat", "avatarUrl": "https://avatars.githubusercontent.com/u/1",
            "createdAt": "2015-01-01T00:00:00Z", "followers": ["totalCount": 12], "following": ["totalCount": 3],
            "repositories": ["totalCount": 2, "nodes": [
                ["nameWithOwner": "octo/app", "url": "https://github.com/octo/app", "stargazerCount": 40, "forkCount": 2,
                 "primaryLanguage": ["name": "Swift", "color": "#F05138"],
                 "languages": ["edges": [["size": 900, "node": ["name": "Swift", "color": "#F05138"]],
                                         ["size": 100, "node": ["name": "Shell", "color": "#89e051"]]]]],
                ["nameWithOwner": "octo/site", "url": "https://github.com/octo/site", "stargazerCount": 2, "forkCount": 0,
                 "primaryLanguage": NSNull(),
                 "languages": ["edges": [["size": 300, "node": ["name": "Shell", "color": "#89e051"]]]]]]],
            "year": year, "month": counts, "week": counts, "today": counts, "window": window]
        return ["data": [
            "rateLimit": ["remaining": 4990, "limit": 5000, "resetAt": "2026-12-07T16:00:00Z"],
            "viewer": viewer,
            "authored": ["issueCount": 1, "nodes": [pullNode("PR_1", rollup: "FAILURE", decision: "APPROVED")]],
            // A search result that is not a pull request decodes as nothing.
            "review": ["issueCount": 2, "nodes": [[String: Any](), pullNode("PR_2", rollup: "PENDING", decision: "REVIEW_REQUIRED")]],
            "assigned": ["issueCount": 1, "nodes": [["id": "I_1", "number": 9, "title": "Crash", "url": "https://github.com/octo/app/issues/9",
                                                     "updatedAt": "2026-12-06T10:00:00Z", "repository": ["nameWithOwner": "octo/app"]]]],
            "merged": ["issueCount": 1, "nodes": [pullNode("PR_3", rollup: "SUCCESS", decision: nil, merged: "2026-12-05T09:00:00Z")]],
            "mergedYear": ["issueCount": 17], "mergedAll": ["issueCount": 40]]]
    }()

    static func historyNode(_ name: String, next: String?, commits: [(String, String, Int, Int)]) -> [String: Any] {
        ["nameWithOwner": name, "defaultBranchRef": ["target": ["history": [
            "pageInfo": ["hasNextPage": next != nil, "endCursor": json(next)],
            "nodes": commits.map { ["oid": $0.0, "committedDate": $0.1, "additions": $0.2, "deletions": $0.3,
                                    "changedFilesIfAvailable": 1] }]]]]
    }

    static func gitHubAnswer(_ request: URLRequest, _ query: String) -> (Int, Any) {
        if request.url?.path.hasSuffix("/notifications") == true {
            let thread: (String, Bool) -> [String: Any] = { id, unread in
                ["id": id, "unread": unread, "reason": "review_requested", "updated_at": "2026-12-07T14:00:00Z",
                 "subject": ["title": "Make it fast", "url": "https://api.github.com/repos/octo/app/pulls/7", "type": "PullRequest"],
                 "repository": ["full_name": "octo/app", "html_url": "https://github.com/octo/app"]]
            }
            return (200, [thread("T1", true), thread("T2", false)])
        }
        if query.contains("contributionsCollection") { return (200, overview) }
        if query.contains("$after") {
            return (200, ["data": ["repository": historyNode("octo/app", next: nil, commits: [("c3", "2026-11-20T09:00:00Z", 100, 0)])]])
        }
        if query.contains("$r0") {
            return (200, ["data": [
                "rateLimit": ["remaining": 4980, "limit": 5000, "resetAt": "2026-12-07T16:00:00Z"],
                "r0": historyNode("octo/app", next: "C1", commits: [("c1", "2026-12-07T10:00:00Z", 10, 2),
                                                                     ("c2", "2026-12-03T09:00:00Z", 5, 5)]),
                "r1": historyNode("octo/site", next: nil, commits: [("c4", "2026-12-06T12:00:00Z", 1, 1)])]])
        }
        return (200, ["data": ["viewer": ["id": "U_1", "login": "octo", "name": "", "avatarUrl": NSNull(),
                                          "createdAt": NSNull(), "followers": ["totalCount": 1], "following": ["totalCount": 0]]]])
    }

    @MainActor static func gitHub(_ suite: TestSuite) async {
        let transport = FakeTransport(answer: gitHubAnswer)
        let client = ForgeClients.client(for: .github, transport: transport)
        let options = ForgeFetchOptions(now: now, commitWindow: .month, calendar: utc)
        guard let reading = try? await client.fetch(account(), token: "gho_token", options: options) else {
            suite.expect(false, "a GitHub account reads")
            return
        }
        suite.expect(reading.profile.login == "octo" && reading.profile.name == "Octo Cat" && reading.profile.followers == 12
                        && reading.profile.stars == 42 && reading.profile.repositories == 2,
                     "the profile reads, its stars summed over the account's repositories")
        suite.expect(reading.calendar.map(\.level) == [2, 0] && reading.contributions[.year]?.total == 9,
                     "the calendar and the contribution counts read")
        suite.expect(reading.commits.map(\.id) == ["c1", "c4", "c2", "c3"] && reading.commitsComplete
                        && reading.commitsSince == ForgePeriod.month.start(now: now, calendar: utc),
                     "every repository's commits read, with their further pages, newest first")
        let lines = ForgeSummary.code([reading], period: .month, now: now, calendar: utc)
        suite.expect(lines.additions == 116 && lines.deletions == 8 && lines.repositories == 2 && !lines.partial,
                     "lines of code add up across repositories: got \(lines)")
        suite.expect(reading.authored.first?.checks == .failing && reading.authored.first?.review == .approved
                        && reading.authored.first?.account == account().id,
                     "an authored pull request has its checks and review")
        suite.expect(reading.reviewRequests.map(\.id) == ["PR_2"] && reading.reviewRequests.first?.checks == .running,
                     "review requests skip results that are not pull requests")
        suite.expect(reading.assigned.map(\.number) == [9] && reading.merged.first?.merged != nil && reading.mergedYear == 17
                        && reading.mergedAll == 40,
                     "issues and merges read")
        suite.expect(reading.languages.map(\.name) == ["Swift", "Shell"] && reading.languages.last?.size == 400,
                     "languages add up across repositories")
        suite.expect(reading.notifications?.map(\.thread) == ["T1"]
                        && reading.notifications?.first?.url?.absoluteString == "https://github.com/octo/app/pull/7",
                     "unread notifications read, each with its web page")
        suite.expect(reading.rateLimit?.remaining == 4980, "the latest rate limit is kept")

        let requests = transport.requests
        suite.expect(requests.count == 4, "one overview, one history query, one further page, notifications: got \(requests.count)")
        suite.expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer gho_token"
                        && $0.url?.host == "api.github.com" },
                     "every request goes to the account's own host, signed")

        let enterprise = FakeTransport(answer: gitHubAnswer)
        let profile = try? await ForgeClients.client(for: .github, transport: enterprise).profile(host: "ghe.example.com", token: "t")
        suite.expect(profile?.login == "octo" && profile?.name == nil, "a sign-in is checked against its profile")
        suite.expect(enterprise.requests.first?.url?.absoluteString == "https://ghe.example.com/api/graphql",
                     "an Enterprise Server is asked at its own address")
    }

    @MainActor static func gitHubErrors(_ suite: TestSuite) async {
        func failure(_ answer: @escaping (URLRequest, String) -> (Int, Any)) async -> ForgeFailure? {
            do {
                _ = try await ForgeClients.client(for: .github, transport: FakeTransport(answer: answer))
                    .fetch(account(), token: "t", options: ForgeFetchOptions(now: now, commitWindow: .month, calendar: utc))
                return nil
            } catch {
                return error as? ForgeFailure
            }
        }
        let rateLimited: [String: Any] = ["data": NSNull(), "errors": [["type": "RATE_LIMITED", "message": "slow"]]]
        let missingScopes: [String: Any] = ["errors": [["type": "INSUFFICIENT_SCOPES", "message": "no"]]]
        let badCredentials: [String: Any] = ["message": "Bad credentials"]
        let limited = await failure { (_: URLRequest, _: String) -> (Int, Any) in (200, rateLimited) }
        suite.expect(limited == .rateLimited(until: nil), "a GraphQL rate limit is one")
        let scopes = await failure { (_: URLRequest, _: String) -> (Int, Any) in (200, missingScopes) }
        suite.expect(scopes == .signedOut, "a sign-in without the scopes needs a new one")
        let revoked = await failure { (_: URLRequest, _: String) -> (Int, Any) in (401, badCredentials) }
        suite.expect(revoked == .signedOut, "a revoked token signs out")

        let notAllowed: [String: Any] = ["message": "Resource not accessible"]
        let fineGrained = FakeTransport { (request: URLRequest, query: String) -> (Int, Any) in
            if request.url?.path.hasSuffix("/notifications") == true { return (403, notAllowed) }
            return gitHubAnswer(request, query)
        }
        let reading = try? await ForgeClients.client(for: .github, transport: fineGrained)
            .fetch(account(), token: "t", options: ForgeFetchOptions(now: now, commitWindow: .month, calendar: utc))
        suite.expect(reading != nil && reading?.notifications == nil,
                     "a sign-in that may not read notifications still reads everything else")
    }

    /// Counts each request to a path, from any thread.
    final class Tally {
        private let lock = NSLock()
        private var counts: [String: Int] = [:]

        func next(_ key: String) -> Int {
            lock.withLock {
                counts[key, default: 0] += 1
                return counts[key] ?? 0
            }
        }
    }

    static func slice(_ commits: Int, days: [(String, Int)], repositories: [(String, Int)]) -> [String: Any] {
        var slice = counts
        slice["totalCommitContributions"] = commits
        slice["contributionCalendar"] = ["weeks": [["contributionDays": days.map { ["date": $0.0, "contributionCount": $0.1] as [String: Any] }]]]
        slice["commitContributionsByRepository"] = repositories.map {
            ["repository": ["nameWithOwner": $0.0], "contributions": ["totalCount": $0.1]] as [String: Any]
        }
        return slice
    }

    static let historyStart: [String: Any] = ["data": ["viewer": [
        "createdAt": "2015-01-01T00:00:00Z", "contributionsCollection": ["contributionYears": [2026, 2025, 2024]]]]]

    static let historySlices: [String: Any] = {
        var current = counts
        current["commitContributionsByRepository"] = [["repository": ["nameWithOwner": "octo/app"],
                                                       "contributions": ["totalCount": 30]]]
        return ["data": ["rateLimit": ["remaining": 4900, "limit": 5000, "resetAt": "2026-12-07T16:00:00Z"], "viewer": [
            "current": current,
            "s0": slice(5, days: [("2025-01-02", 3), ("2025-01-03", 0)], repositories: [("octo/app", 10), ("octo/big", 50)]),
            "s1": slice(4, days: [("2024-02-01", 1)], repositories: [("octo/gone", 2)])]]]
    }()

    static func contributors(_ login: String, weeks: [(TimeInterval, Int, Int, Int)]) -> [[String: Any]] {
        [["author": ["login": "someone"], "total": 1, "weeks": [["w": 1609632000.0, "a": 7, "d": 7, "c": 1]]],
         ["author": ["login": login], "total": weeks.reduce(0) { $0 + $1.3 },
          "weeks": weeks.map { ["w": $0.0, "a": $0.1, "d": $0.2, "c": $0.3] as [String: Any] }]]
    }

    static func historyAnswer(tally: Tally, appCounting: Bool) -> (URLRequest, String) -> (Int, Any) {
        let app = contributors("OCTO", weeks: [(1609632000, 100, 10, 4), (1610236800, 0, 0, 0)])
        let big = contributors("octo", weeks: [(1610236800, 0, 0, 5)])
        let missing: [String: Any] = ["message": "Not Found"]
        return { (request: URLRequest, query: String) -> (Int, Any) in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/stats/contributors") {
                let calls = tally.next(path)
                switch path {
                case "/repos/octo/app/stats/contributors": return appCounting || calls == 1 ? (202, [String: Any]() as Any) : (200, app as Any)
                case "/repos/octo/big/stats/contributors": return (200, big)
                default: return (404, missing)
                }
            }
            if query.contains("contributionYears") { return (200, historyStart) }
            if query.contains("$f0") { return (200, historySlices) }
            return (500, missing)
        }
    }

    @MainActor static func gitHubHistory(_ suite: TestSuite) async {
        suite.expect(GitHubForgeClient.historySlicesQuery(count: 0, current: true).contains("$before")
                        && !GitHubForgeClient.historySlicesQuery(count: 0, current: true).contains("$f0")
                        && !GitHubForgeClient.historySlicesQuery(count: 2, current: false).contains("$before")
                        && GitHubForgeClient.historySlicesQuery(count: 2, current: false).contains("$t1"),
                     "a slices query declares only the variables it uses")

        let tally = Tally()
        let transport = FakeTransport(answer: historyAnswer(tally: tally, appCounting: false))
        let client = GitHubForgeClient(transport: transport, statisticsDelay: 0)
        let options = ForgeFetchOptions(now: now, commitWindow: .month, calendar: utc)
        guard let history = try? await client.history(account(), token: "gho_token", options: options) else {
            suite.expect(false, "a GitHub history reads")
            return
        }
        suite.expect(history.before == ForgePeriod.year.start(now: now, calendar: utc),
                     "the history ends where the regular reading's year begins")
        suite.expect(history.contributions.commits == 9 && history.contributions.total == 17,
                     "every slice's contributions add up, the regular year's left out: got \(history.contributions)")
        suite.expect(history.days.map(\.day) == ["2024-02-01", "2025-01-02"] && history.days.map(\.count) == [1, 3],
                     "days with a contribution are kept, oldest first")
        suite.expect(history.weeks.count == 2 && history.weeks[0].repository == "octo/app"
                        && history.weeks[0].start == date("2021-01-03T00:00:00Z") && history.weeks[0].additions == 100
                        && history.weeks[0].commits == 4 && history.weeks[1].repository == "octo/big",
                     "each repository's weeks with work are kept, for the account alone, whatever its login's case")
        suite.expect(!history.codeComplete && !history.counting,
                     "a repository without lines, or one that cannot be read, leaves the code incomplete")
        let requests = transport.requests
        suite.expect(requests.filter { $0.url?.path == "/repos/octo/app/stats/contributors" }.count == 2,
                     "statistics still being counted are asked for again")
        suite.expect(requests.count == 6, "a start, one slices query and four statistics requests: got \(requests.count)")
        suite.expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer gho_token"
                        && $0.url?.host == "api.github.com" },
                     "every history request goes to the account's own host, signed")
        let sliceBody = requests.compactMap { $0.httpBody }.map { String(decoding: $0, as: UTF8.self) }
            .first { $0.contains("$f0") } ?? ""
        suite.expect(sliceBody.contains("$f1") && !sliceBody.contains("$f2") && sliceBody.contains("$before"),
                     "slices reach back a year at a time to the first contribution year")

        let busy = Tally()
        let counting = try? await GitHubForgeClient(transport: FakeTransport(answer: historyAnswer(tally: busy, appCounting: true)),
                                                    statisticsDelay: 0)
            .history(account(), token: "t", options: options)
        suite.expect(counting?.counting == true && counting?.codeComplete == false
                        && busy.next("/repos/octo/app/stats/contributors") == GitHubForgeClient.statisticsRounds + 1,
                     "statistics never ready leave the history counting, after a few rounds")
    }

    @MainActor static func deviceFlow(_ suite: TestSuite) async {
        let granted: [String: Any] = ["access_token": "gho_granted", "token_type": "bearer", "scope": "repo,read:org"]
        let denied: [String: Any] = ["error": "access_denied"]
        let code: [String: Any] = ["device_code": "D1", "user_code": "ABCD-1234",
                                   "verification_uri": "https://github.com/login/device", "expires_in": 900, "interval": 5]
        var polls: [[String: Any]] = [["error": "authorization_pending"], ["error": "slow_down"], granted]
        let transport = FakeTransport { (request: URLRequest, _: String) -> (Int, Any) in
            if request.url?.path == "/login/device/code" { return (200, code) }
            if polls.isEmpty { return (200, denied) }
            return (200, polls.removeFirst())
        }
        let flow = ForgeDeviceFlow(endpoints: ForgeProvider.github.deviceEndpoints(host: "github.com"), clientID: "Iv1.test",
                                   scopes: ForgeProvider.github.scopes, transport: transport)
        guard let authorization = try? await flow.start(now: now) else {
            suite.expect(false, "a device code is issued")
            return
        }
        suite.expect(authorization.userCode == "ABCD-1234" && authorization.interval == 5
                        && authorization.expires == now.addingTimeInterval(900)
                        && authorization.verification.absoluteString == "https://github.com/login/device",
                     "the code, its page and its lifetime read")
        let first = try? await flow.poll(authorization, now: now)
        let second = try? await flow.poll(authorization, now: now)
        let third = try? await flow.poll(authorization, now: now)
        suite.expect(first == .pending && second == .slowDown
                        && third == .granted(ForgeCredential(accessToken: "gho_granted", refreshToken: nil, expires: nil,
                                                             scopes: ["repo", "read:org"])),
                     "polling waits, slows down, then receives the token")
        do {
            _ = try await flow.poll(authorization, now: now)
            suite.expect(false, "a declined sign-in fails")
        } catch {
            suite.expect(error as? ForgeFailure == .denied, "a declined sign-in says so")
        }
        let sent: Data? = transport.requests.first?.httpBody
        let body = sent.map { String(decoding: $0, as: UTF8.self) } ?? ""
        suite.expect(body.contains("client_id=Iv1.test") && body.contains("scope=repo%20read%3Aorg%20read%3Auser%20notifications"),
                     "the device code is asked for with the app and every scope")
        suite.expect(ForgeDeviceFlow.failure("device_flow_disabled") == .noClientID
                        && ForgeDeviceFlow.failure("expired_token") == .expired,
                     "an app without the device flow, and an expired code, say so")

        let renewedBody: [String: Any] = ["access_token": "glpat_new", "expires_in": 7200]
        let renewal = FakeTransport { (_: URLRequest, _: String) -> (Int, Any) in (200, renewedBody) }
        let renewing = ForgeDeviceFlow(endpoints: ForgeProvider.github.deviceEndpoints(host: "github.com"), clientID: "c",
                                       scopes: [], transport: renewal)
        let renewed = try? await renewing.refresh(ForgeCredential(accessToken: "old", refreshToken: "keep"), now: now)
        suite.expect(renewed?.accessToken == "glpat_new" && renewed?.refreshToken == "keep"
                        && renewed?.expires == now.addingTimeInterval(7200),
                     "a renewed token keeps the refresh token the host did not replace")
        let none = try? await renewing.refresh(ForgeCredential(accessToken: "old"), now: now)
        suite.expect(none == nil, "a token without a refresh token cannot be renewed")
    }
}
