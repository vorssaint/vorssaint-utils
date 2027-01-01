// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads a GitHub account, on github.com or a GitHub Enterprise Server: one
/// GraphQL query for the profile, contributions and pull requests, one more
/// for the lines each commit in the window changed, and the REST API for
/// notifications, which GraphQL does not offer. All time adds a year of
/// contributions per slice and each repository's contributor statistics.
struct GitHubForgeClient: ForgeClient {
    let transport: ForgeTransport
    /// How long to wait before asking again for statistics GitHub is still counting.
    var statisticsDelay: TimeInterval = 2

    /// commitContributionsByRepository returns at most this many.
    static let maximumRepositories = 25
    /// History pages of a hundred commits read per repository, beyond the first.
    static let maximumExtraPages = 9
    static let listSize = 25
    /// A contributions collection spans at most a year; a slice stays inside it.
    static let sliceLength: TimeInterval = 365 * 86_400
    /// GitHub began in 2008: more slices than this reach before it.
    static let maximumSlices = 25
    static let slicesPerQuery = 4
    /// commitContributionsByRepository returns at most this many per slice.
    static let repositoriesPerSlice = 100
    /// Repositories whose statistics all time reads, the busiest first.
    static let maximumStatisticsRepositories = 60
    static let statisticsConcurrency = 6
    /// Rounds of asking for statistics GitHub was still counting.
    static let statisticsRounds = 3

    // MARK: Requests

    func profile(host: String, token: String) async throws -> ForgeProfile {
        let data: ViewerOnly = try await graphQL(host: host, token: token, query: Self.viewerQuery, variables: [:])
        return data.viewer.profile
    }

    func fetch(_ account: ForgeAccount, token: String, options: ForgeFetchOptions) async throws -> ForgeAccountData {
        let calendar = options.calendar
        let now = options.now
        let window = options.commitWindow.start(now: now, calendar: calendar)
        let year = ForgePeriod.year.start(now: now, calendar: calendar)
        let login = account.login
        var variables: [String: Any] = [
            "now": ForgeDate.string(now),
            "from": ForgeDate.string(year),
            "window": ForgeDate.string(window),
            "authored": "is:pr is:open archived:false author:\(login) sort:updated-desc",
            "review": "is:pr is:open archived:false review-requested:\(login) sort:updated-desc",
            "assigned": "is:issue is:open archived:false assignee:\(login) sort:updated-desc",
            "merged": "is:pr is:merged author:\(login) merged:>=\(ForgeDate.searchDay(window)) sort:updated-desc",
            "mergedYear": "is:pr is:merged author:\(login) merged:>=\(ForgeDate.searchDay(year))",
            "mergedAll": "is:pr is:merged author:\(login)",
            "list": Self.listSize,
        ]
        for period in [ForgePeriod.today, .week, .month] {
            variables[period.rawValue] = ForgeDate.string(period.start(now: now, calendar: calendar))
        }
        let overview: Overview = try await graphQL(host: account.host, token: token, query: Self.overviewQuery,
                                                   variables: variables)
        let viewer = overview.viewer
        var data = ForgeAccountData(profile: viewer.profile, fetched: now)
        data.calendar = viewer.year.contributionCalendar?.weeks.flatMap(\.contributionDays).map {
            ForgeContributionDay(day: $0.date, count: $0.contributionCount, level: Self.level($0.contributionLevel))
        } ?? []
        data.contributions = [.year: viewer.year.counts, .month: viewer.month.counts,
                              .week: viewer.week.counts, .today: viewer.today.counts]
        data.authored = overview.authored.nodes.compactMap { $0?.changeRequest(account: account.id) }
        data.reviewRequests = overview.review.nodes.compactMap { $0?.changeRequest(account: account.id) }
        data.assigned = overview.assigned.nodes.compactMap { $0?.issue(account: account.id) }
        data.merged = overview.merged.nodes.compactMap { $0?.changeRequest(account: account.id) }
        data.mergedYear = overview.mergedYear.issueCount
        data.mergedAll = overview.mergedAll?.issueCount ?? data.mergedYear
        data.repositories = viewer.repositories.nodes.compactMap { $0?.repository }
        data.languages = Self.languages(viewer.repositories.nodes.compactMap { $0 })
        data.rateLimit = overview.rateLimit?.limitValue

        let repositories = (viewer.window.commitContributionsByRepository ?? []).compactMap { $0.repository?.id }
        let history = try await commits(host: account.host, token: token, author: viewer.id,
                                        repositories: repositories, since: window)
        data.commits = history.commits.sorted { $0.date > $1.date }
        data.commitsSince = window
        // Twenty-five repositories may not be all of them: their commits
        // then fall short of the count the host gives for the window.
        let counted = (viewer.window.commitContributionsByRepository ?? []).reduce(0) { $0 + $1.contributions.totalCount }
        let reposCapped = repositories.count >= Self.maximumRepositories && counted < viewer.window.counts.commits
        data.commitsComplete = history.complete && !reposCapped
        if let limit = history.rateLimit { data.rateLimit = limit }

        data.notifications = try await notifications(account, token: token)
        return data
    }

    func markRead(_ notification: ForgeNotification, account: ForgeAccount, token: String) async throws {
        var request = restRequest(account.provider.apiURL(host: account.host)
            .appending(path: "notifications/threads/\(notification.thread)"), token: token)
        request.httpMethod = "PATCH"
        _ = try ForgeHTTP.checked(try await transport.send(request))
    }

    func markAllRead(account: ForgeAccount, token: String, before: Date) async throws {
        var request = restRequest(account.provider.apiURL(host: account.host).appending(path: "notifications"), token: token)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["last_read_at": ForgeDate.string(before), "read": true])
        _ = try ForgeHTTP.checked(try await transport.send(request))
    }

    // MARK: Commits

    private struct History {
        var commits: [ForgeCommit] = []
        var complete = true
        var rateLimit: ForgeRateLimit?
    }

    /// Every repository's default-branch history by the account, in one
    /// query, then the further pages of the busiest ones.
    private func commits(host: String, token: String, author: String, repositories: [String],
                         since: Date) async throws -> History {
        var history = History()
        guard !repositories.isEmpty else { return history }
        var variables: [String: Any] = ["since": ForgeDate.string(since), "author": author]
        for (index, id) in repositories.enumerated() { variables["r\(index)"] = id }
        let first: [String: HistoryRepository?] = try await graphQL(
            host: host, token: token, query: Self.historyQuery(count: repositories.count), variables: variables)
        var pending: [(id: String, cursor: String)] = []
        for (index, id) in repositories.enumerated() {
            guard let repository = first["r\(index)"] ?? nil, let page = repository.history else { continue }
            history.commits += page.commits(in: repository.nameWithOwner)
            if page.pageInfo.hasNextPage, let cursor = page.pageInfo.endCursor { pending.append((id, cursor)) }
        }
        history.rateLimit = (first["rateLimit"] ?? nil)?.rateLimit
        for (id, start) in pending {
            var cursor: String? = start
            var pages = 0
            while let after = cursor {
                guard pages < Self.maximumExtraPages else { history.complete = false; break }
                pages += 1
                let next: [String: HistoryRepository?] = try await graphQL(
                    host: host, token: token, query: Self.historyPageQuery,
                    variables: ["since": ForgeDate.string(since), "author": author, "id": id, "after": after])
                guard let repository = next["repository"] ?? nil, let page = repository.history else { break }
                history.commits += page.commits(in: repository.nameWithOwner)
                cursor = page.pageInfo.hasNextPage ? page.pageInfo.endCursor : nil
            }
        }
        return history
    }

    // MARK: History

    /// Year slices back from the regular reading's year to the account's
    /// first contribution, then the weekly statistics of every repository
    /// the account committed to.
    func history(_ account: ForgeAccount, token: String, options: ForgeFetchOptions) async throws -> ForgeHistory {
        let calendar = options.calendar
        let now = options.now
        let before = ForgePeriod.year.start(now: now, calendar: calendar)
        let start: HistoryStart = try await graphQL(host: account.host, token: token, query: Self.historyStartQuery,
                                                    variables: [:])
        let earliest = start.viewer.contributionsCollection.contributionYears.min()
            .flatMap { calendar.date(from: DateComponents(year: $0, month: 1, day: 1)) }
            ?? ForgeDate.parse(start.viewer.createdAt) ?? before
        var slices: [(from: Date, to: Date)] = []
        var end = before
        while end > earliest, slices.count < Self.maximumSlices {
            let from = end.addingTimeInterval(-Self.sliceLength)
            slices.append((from, end.addingTimeInterval(-1)))
            end = from
        }

        var history = ForgeHistory(before: before, fetched: now)
        var days: [String: Int] = [:]
        var commits: [String: Int] = [:]
        let chunks = stride(from: 0, to: max(1, slices.count), by: Self.slicesPerQuery).map {
            Array(slices[min($0, slices.count)..<min($0 + Self.slicesPerQuery, slices.count)])
        }
        for (index, chunk) in chunks.enumerated() {
            let current = index == 0
            var variables: [String: Any] = [:]
            if current {
                variables["before"] = ForgeDate.string(before)
                variables["now"] = ForgeDate.string(now)
            }
            for (slice, range) in chunk.enumerated() {
                variables["f\(slice)"] = ForgeDate.string(range.from)
                variables["t\(slice)"] = ForgeDate.string(range.to)
            }
            let data: HistoryChunk = try await graphQL(
                host: account.host, token: token, query: Self.historySlicesQuery(count: chunk.count, current: current),
                variables: variables)
            for (alias, collection) in data.viewer {
                if alias != "current" {
                    history.contributions = history.contributions + collection.counts
                    for day in collection.contributionCalendar?.weeks.flatMap(\.contributionDays) ?? []
                    where day.contributionCount > 0 {
                        days[day.date] = day.contributionCount
                    }
                }
                let repositories = collection.commitContributionsByRepository ?? []
                if repositories.count >= Self.repositoriesPerSlice { history.codeComplete = false }
                for entry in repositories {
                    guard let name = entry.repository?.nameWithOwner else { continue }
                    commits[name, default: 0] += entry.contributions.totalCount
                }
            }
        }
        history.days = days.keys.sorted().map { ForgeContributionDay(day: $0, count: days[$0] ?? 0, level: 0) }

        let ranked = commits.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        if ranked.count > Self.maximumStatisticsRepositories { history.codeComplete = false }
        var waiting = Array(ranked.prefix(Self.maximumStatisticsRepositories))
        var weeks: [ForgeCodeWeek] = []
        for round in 0..<Self.statisticsRounds where !waiting.isEmpty {
            if round > 0, statisticsDelay > 0 {
                try await Task.sleep(nanoseconds: UInt64(statisticsDelay * 1_000_000_000))
            }
            let results = try await statistics(waiting, account: account, token: token)
            waiting = []
            for (repository, result) in results {
                switch result {
                case .counted(let found, let lines):
                    weeks += found
                    if !lines { history.codeComplete = false }
                case .counting: waiting.append(repository)
                case .missing: history.codeComplete = false
                case .empty: break
                }
            }
        }
        if !waiting.isEmpty {
            history.codeComplete = false
            history.counting = true
        }
        history.weeks = weeks.sorted { $0.start != $1.start ? $0.start < $1.start : $0.repository < $1.repository }
        return history
    }

    enum Statistics: Equatable {
        /// The account's weeks; `lines` is false where GitHub counts commits
        /// but not their lines, as it does for repositories of 10,000 commits or more.
        case counted([ForgeCodeWeek], lines: Bool)
        /// GitHub is still counting and asks to be asked again.
        case counting
        /// Not readable, or the account is not among the contributors it lists.
        case missing
        case empty
    }

    /// Several repositories' statistics at once, a few requests at a time.
    private func statistics(_ repositories: [String], account: ForgeAccount,
                            token: String) async throws -> [(String, Statistics)] {
        try await withThrowingTaskGroup(of: (String, Statistics).self) { group in
            var queue = repositories[...]
            for _ in 0..<min(Self.statisticsConcurrency, queue.count) {
                guard let repository = queue.popFirst() else { break }
                group.addTask { (repository, try await self.statistics(of: repository, account: account, token: token)) }
            }
            var results: [(String, Statistics)] = []
            while let result = try await group.next() {
                results.append(result)
                if let repository = queue.popFirst() {
                    group.addTask { (repository, try await self.statistics(of: repository, account: account, token: token)) }
                }
            }
            return results
        }
    }

    /// One repository's weekly additions, deletions and commits by the
    /// account. Only a refused sign-in or a spent allowance stops the
    /// history; anything else leaves this repository out.
    func statistics(of repository: String, account: ForgeAccount, token: String) async throws -> Statistics {
        let url = account.provider.apiURL(host: account.host).appending(path: "repos/\(repository)/stats/contributors")
        let response = try await transport.send(restRequest(url, token: token))
        switch response.status {
        case 202: return .counting
        case 204: return .empty
        case 200: break
        default:
            switch ForgeHTTP.failure(response) {
            case .rateLimited(let until)?: throw ForgeFailure.rateLimited(until: until)
            case .signedOut? where response.status == 401: throw ForgeFailure.signedOut
            default: return .missing
            }
        }
        guard let contributors = try? JSONDecoder().decode([RESTContributor].self, from: response.body) else {
            return .missing
        }
        let login = account.login.lowercased()
        guard let mine = contributors.first(where: { $0.author?.login.lowercased() == login }) else { return .missing }
        let weeks = mine.weeks.filter { $0.c > 0 || $0.a > 0 || $0.d > 0 }.map {
            ForgeCodeWeek(repository: repository, start: Date(timeIntervalSince1970: $0.w),
                          commits: $0.c, additions: $0.a, deletions: $0.d)
        }
        let committed = weeks.contains { $0.commits > 0 }
        let lines = weeks.contains { $0.additions + $0.deletions > 0 }
        return .counted(weeks, lines: lines || !committed)
    }

    // MARK: Notifications

    /// Unread notifications; nil when this sign-in may not read them, as a
    /// fine-grained token may not.
    private func notifications(_ account: ForgeAccount, token: String) async throws -> [ForgeNotification]? {
        var components = URLComponents(url: account.provider.apiURL(host: account.host).appending(path: "notifications"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "per_page", value: "30")]
        guard let url = components?.url else { return nil }
        let response = try await transport.send(restRequest(url, token: token))
        if response.status == 403 || response.status == 404 {
            if case .rateLimited? = ForgeHTTP.failure(response) { throw ForgeHTTP.failure(response)! }
            return nil
        }
        _ = try ForgeHTTP.checked(response)
        guard let threads = try? JSONDecoder().decode([RESTNotification].self, from: response.body) else {
            throw ForgeFailure.unreadable
        }
        return threads.filter(\.unread).map { thread in
            ForgeNotification(thread: thread.id, title: thread.subject.title, repository: thread.repository.full_name,
                              kind: Self.kind(thread.subject.type), reason: thread.reason,
                              url: Self.webURL(subject: thread.subject.url, type: thread.subject.type,
                                               repository: thread.repository.html_url),
                              updated: ForgeDate.parse(thread.updated_at) ?? .distantPast, account: account.id)
        }
    }

    static func kind(_ type: String) -> ForgeNotificationKind {
        switch type {
        case "PullRequest": return .pullRequest
        case "Issue": return .issue
        case "Release": return .release
        case "Discussion": return .discussion
        case "CheckSuite", "WorkflowRun": return .checks
        case "Commit": return .commit
        default: return .other
        }
    }

    /// The web page a notification is about. Its subject names the API's
    /// address, which a browser cannot show; the repository's page stands in
    /// for subjects without one.
    static func webURL(subject: String?, type: String, repository: String) -> URL? {
        let page = URL(string: repository)
        guard let subject, let api = URL(string: subject) else {
            switch type {
            case "Discussion": return page?.appending(path: "discussions")
            case "CheckSuite", "WorkflowRun": return page?.appending(path: "actions")
            default: return page
            }
        }
        let parts = api.pathComponents
        guard let repos = parts.firstIndex(of: "repos"), parts.count > repos + 4 else { return page }
        let kind = parts[repos + 3], id = parts[repos + 4]
        switch kind {
        case "pulls": return page?.appending(path: "pull/\(id)")
        case "issues": return page?.appending(path: "issues/\(id)")
        case "commits": return page?.appending(path: "commit/\(id)")
        case "releases": return page?.appending(path: "releases")
        default: return page
        }
    }

    // MARK: Transport

    private func graphQLURL(host: String) -> URL {
        host == ForgeProvider.github.defaultHost ? URL(string: "https://api.github.com/graphql")!
            : ForgeProvider.github.webURL(host: host).appending(path: "api/graphql")
    }

    private func restRequest(_ url: URL, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        return request
    }

    private func graphQL<Result: Decodable>(host: String, token: String, query: String,
                                            variables: [String: Any]) async throws -> Result {
        var request = URLRequest(url: graphQLURL(host: host))
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        let response = try ForgeHTTP.checked(try await transport.send(request))
        guard let envelope = try? JSONDecoder().decode(GraphQLEnvelope<Result>.self, from: response.body) else {
            throw ForgeFailure.unreadable
        }
        // Partial data still reads: a repository behind single sign-on only
        // leaves its own nodes empty.
        if let data = envelope.data { return data }
        if envelope.errors?.contains(where: { $0.type == "RATE_LIMITED" }) == true { throw ForgeFailure.rateLimited(until: nil) }
        if envelope.errors?.contains(where: { $0.type == "INSUFFICIENT_SCOPES" || $0.type == "FORBIDDEN" }) == true {
            throw ForgeFailure.signedOut
        }
        throw ForgeFailure.unreadable
    }

    static func level(_ value: String?) -> Int {
        switch value {
        case "FIRST_QUARTILE": return 1
        case "SECOND_QUARTILE": return 2
        case "THIRD_QUARTILE": return 3
        case "FOURTH_QUARTILE": return 4
        default: return 0
        }
    }

    /// Bytes of each language across the account's own repositories.
    static func languages(_ repositories: [RepositoryNode]) -> [ForgeLanguage] {
        var sizes: [String: (size: Int, color: String?)] = [:]
        for repository in repositories {
            for edge in repository.languages?.edges ?? [] {
                sizes[edge.node.name, default: (0, edge.node.color)].size += edge.size
            }
        }
        return sizes.map { ForgeLanguage(name: $0.key, color: $0.value.color, size: $0.value.size) }
            .sorted { $0.size != $1.size ? $0.size > $1.size : $0.name < $1.name }
    }
}

// MARK: Queries

extension GitHubForgeClient {
    static let viewerQuery = """
    query { viewer { \(viewerFields) } }
    """

    private static let viewerFields = """
    id login name avatarUrl createdAt followers { totalCount } following { totalCount }
    """

    static let overviewQuery = """
    query($now: DateTime!, $from: DateTime!, $today: DateTime!, $week: DateTime!, $month: DateTime!, \
    $window: DateTime!, $authored: String!, $review: String!, $assigned: String!, $merged: String!, \
    $mergedYear: String!, $mergedAll: String!, $list: Int!) {
      rateLimit { remaining limit resetAt }
      viewer {
        \(viewerFields)
        repositories(first: 100, ownerAffiliations: OWNER, isFork: false, \
    orderBy: {field: STARGAZERS, direction: DESC}) {
          totalCount
          nodes { nameWithOwner url stargazerCount forkCount primaryLanguage { name color }
            languages(first: 8, orderBy: {field: SIZE, direction: DESC}) { edges { size node { name color } } } }
        }
        year: contributionsCollection(from: $from, to: $now) { ...counts
          contributionCalendar { weeks { contributionDays { date contributionCount contributionLevel } } } }
        month: contributionsCollection(from: $month, to: $now) { ...counts }
        week: contributionsCollection(from: $week, to: $now) { ...counts }
        today: contributionsCollection(from: $today, to: $now) { ...counts }
        window: contributionsCollection(from: $window, to: $now) { ...counts
          commitContributionsByRepository(maxRepositories: 25) { repository { id } contributions { totalCount } } }
      }
      authored: search(query: $authored, type: ISSUE, first: $list) { issueCount nodes { ...change } }
      review: search(query: $review, type: ISSUE, first: $list) { issueCount nodes { ...change } }
      assigned: search(query: $assigned, type: ISSUE, first: $list) { issueCount nodes {
        ... on Issue { id number title url updatedAt repository { nameWithOwner } } } }
      merged: search(query: $merged, type: ISSUE, first: 50) { issueCount nodes { ...change } }
      mergedYear: search(query: $mergedYear, type: ISSUE, first: 1) { issueCount }
      mergedAll: search(query: $mergedAll, type: ISSUE, first: 1) { issueCount }
    }
    \(countsFragment)
    fragment change on PullRequest { id number title url isDraft updatedAt mergedAt additions deletions \
    reviewDecision repository { nameWithOwner } commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } }
    """

    private static let countsFragment = """
    fragment counts on ContributionsCollection { totalCommitContributions totalPullRequestContributions \
    totalPullRequestReviewContributions totalIssueContributions restrictedContributionsCount }
    """

    static let historyStartQuery = """
    query { viewer { createdAt contributionsCollection { contributionYears } } }
    """

    private static let repositoryCommits = """
    commitContributionsByRepository(maxRepositories: 100) { repository { nameWithOwner } contributions { totalCount } }
    """

    /// A year of contributions per slice, `$fN` to `$tN`; the first query
    /// also lists the repositories of the regular reading's year, whose
    /// statistics reach back as far as any.
    static func historySlicesQuery(count: Int, current: Bool) -> String {
        var arguments = (0..<count).map { "$f\($0): DateTime!, $t\($0): DateTime!" }
        var fields = (0..<count).map {
            "s\($0): contributionsCollection(from: $f\($0), to: $t\($0)) { ...counts "
                + "contributionCalendar { weeks { contributionDays { date contributionCount } } } \(repositoryCommits) }"
        }
        if current {
            arguments.insert("$before: DateTime!, $now: DateTime!", at: 0)
            fields.insert("current: contributionsCollection(from: $before, to: $now) { ...counts \(repositoryCommits) }", at: 0)
        }
        return "query(\(arguments.joined(separator: ", "))) {\nrateLimit { remaining limit resetAt }\nviewer {\n"
            + fields.joined(separator: "\n") + "\n}\n}\n" + countsFragment
    }

    private static let historyFields = """
    ... on Repository { nameWithOwner defaultBranchRef { target { ... on Commit {
      history(first: 100, since: $since, author: {id: $author}HISTORY_AFTER) {
        pageInfo { hasNextPage endCursor } nodes { oid committedDate additions deletions changedFilesIfAvailable } } } } } }
    """

    /// One aliased node per repository, its id passed as a variable.
    static func historyQuery(count: Int) -> String {
        let ids = (0..<count).map { ", $r\($0): ID!" }.joined()
        let nodes = (0..<count).map { "r\($0): node(id: $r\($0)) { \(historyFields.replacingOccurrences(of: "HISTORY_AFTER", with: "")) }" }
            .joined(separator: "\n")
        return "query($since: GitTimestamp!, $author: ID!\(ids)) {\nrateLimit { remaining limit resetAt }\n\(nodes)\n}"
    }

    static let historyPageQuery = """
    query($since: GitTimestamp!, $author: ID!, $id: ID!, $after: String!) {
      repository: node(id: $id) { \(historyFields.replacingOccurrences(of: "HISTORY_AFTER", with: ", after: $after")) }
    }
    """
}

// MARK: Decoding

extension GitHubForgeClient {
    struct GraphQLEnvelope<Result: Decodable>: Decodable {
        struct Problem: Decodable { let type: String?; let message: String? }
        let data: Result?
        let errors: [Problem]?
    }

    struct Count: Decodable { let totalCount: Int }

    struct ViewerOnly: Decodable { let viewer: Viewer }

    struct Viewer: Decodable {
        let id: String
        let login: String
        let name: String?
        let avatarUrl: URL?
        let createdAt: String?
        let followers: Count
        let following: Count

        var profile: ForgeProfile {
            ForgeProfile(login: login, name: name?.isEmpty == false ? name : nil, avatarURL: avatarUrl,
                         followers: followers.totalCount, following: following.totalCount,
                         created: ForgeDate.parse(createdAt))
        }
    }

    struct Overview: Decodable {
        let rateLimit: RateLimit?
        let viewer: OverviewViewer
        let authored: Search<ChangeNode>
        let review: Search<ChangeNode>
        let assigned: Search<IssueNode>
        let merged: Search<ChangeNode>
        let mergedYear: SearchCount
        let mergedAll: SearchCount?
    }

    struct HistoryStart: Decodable {
        struct Viewer: Decodable {
            struct Years: Decodable { let contributionYears: [Int] }
            let createdAt: String?
            let contributionsCollection: Years
        }
        let viewer: Viewer
    }

    /// Each slice under its alias.
    struct HistoryChunk: Decodable {
        let viewer: [String: Collection]
    }

    struct RESTContributor: Decodable {
        struct Author: Decodable { let login: String }
        /// `w` is the week's first second, `a` and `d` its lines, `c` its commits.
        struct Week: Decodable { let w: TimeInterval; let a: Int; let d: Int; let c: Int }
        let author: Author?
        let weeks: [Week]
    }

    struct OverviewViewer: Decodable {
        let id: String
        let login: String
        let name: String?
        let avatarUrl: URL?
        let createdAt: String?
        let followers: Count
        let following: Count
        let repositories: Repositories
        let year: Collection
        let month: Collection
        let week: Collection
        let today: Collection
        let window: Collection

        var profile: ForgeProfile {
            var profile = Viewer(id: id, login: login, name: name, avatarUrl: avatarUrl, createdAt: createdAt,
                                 followers: followers, following: following).profile
            profile.repositories = repositories.totalCount
            profile.stars = repositories.nodes.compactMap { $0?.stargazerCount }.reduce(0, +)
            return profile
        }
    }

    struct RateLimit: Decodable {
        let remaining: Int
        let limit: Int
        let resetAt: String

        var limitValue: ForgeRateLimit? {
            ForgeDate.parse(resetAt).map { ForgeRateLimit(remaining: remaining, limit: limit, resets: $0) }
        }
    }

    struct Repositories: Decodable {
        let totalCount: Int
        let nodes: [RepositoryNode?]
    }

    struct Language: Decodable { let name: String; let color: String? }

    struct RepositoryNode: Decodable {
        struct Languages: Decodable {
            struct Edge: Decodable { let size: Int; let node: Language }
            let edges: [Edge]
        }
        let nameWithOwner: String
        let url: URL?
        let stargazerCount: Int
        let forkCount: Int
        let primaryLanguage: Language?
        let languages: Languages?

        var repository: ForgeRepository {
            ForgeRepository(name: nameWithOwner, url: url, stars: stargazerCount, forks: forkCount,
                            language: primaryLanguage?.name, languageColor: primaryLanguage?.color)
        }
    }

    struct Collection: Decodable {
        struct Calendar: Decodable {
            struct Week: Decodable { let contributionDays: [Day] }
            struct Day: Decodable { let date: String; let contributionCount: Int; let contributionLevel: String? }
            let weeks: [Week]
        }
        struct RepositoryCommits: Decodable {
            struct Reference: Decodable { let id: String?; let nameWithOwner: String? }
            let repository: Reference?
            let contributions: Count
        }
        let totalCommitContributions: Int
        let totalPullRequestContributions: Int
        let totalPullRequestReviewContributions: Int
        let totalIssueContributions: Int
        let restrictedContributionsCount: Int
        let contributionCalendar: Calendar?
        let commitContributionsByRepository: [RepositoryCommits]?

        var counts: ForgeContributionCounts {
            ForgeContributionCounts(commits: totalCommitContributions, pullRequests: totalPullRequestContributions,
                                    reviews: totalPullRequestReviewContributions, issues: totalIssueContributions,
                                    restricted: restrictedContributionsCount)
        }
    }

    struct Search<Node: Decodable>: Decodable {
        let issueCount: Int
        let nodes: [Node?]
    }

    struct SearchCount: Decodable { let issueCount: Int }

    struct ChangeNode: Decodable {
        struct Repository: Decodable { let nameWithOwner: String }
        struct Commits: Decodable {
            struct Node: Decodable {
                struct Commit: Decodable {
                    struct Rollup: Decodable { let state: String }
                    let statusCheckRollup: Rollup?
                }
                let commit: Commit
            }
            let nodes: [Node?]
        }
        // Search nodes that are not pull requests decode with nothing set.
        let id: String?
        let number: Int?
        let title: String?
        let url: URL?
        let isDraft: Bool?
        let updatedAt: String?
        let mergedAt: String?
        let additions: Int?
        let deletions: Int?
        let reviewDecision: String?
        let repository: Repository?
        let commits: Commits?

        func changeRequest(account: String) -> ForgeChangeRequest? {
            guard let id, let number, let title, let url, let repository else { return nil }
            let rollup = commits?.nodes.last??.commit.statusCheckRollup?.state
            return ForgeChangeRequest(id: id, number: number, title: title, repository: repository.nameWithOwner, url: url,
                                      draft: isDraft ?? false, checks: GitHubForgeClient.checks(rollup),
                                      review: GitHubForgeClient.review(reviewDecision),
                                      updated: ForgeDate.parse(updatedAt) ?? .distantPast,
                                      merged: ForgeDate.parse(mergedAt), additions: additions ?? 0,
                                      deletions: deletions ?? 0, account: account)
        }
    }

    struct IssueNode: Decodable {
        let id: String?
        let number: Int?
        let title: String?
        let url: URL?
        let updatedAt: String?
        let repository: ChangeNode.Repository?

        func issue(account: String) -> ForgeIssue? {
            guard let id, let number, let title, let url, let repository else { return nil }
            return ForgeIssue(id: id, number: number, title: title, repository: repository.nameWithOwner, url: url,
                              updated: ForgeDate.parse(updatedAt) ?? .distantPast, account: account)
        }
    }

    /// One repository's history page, or the rate limit beside them, which
    /// shares their dictionary in the batched query.
    struct HistoryRepository: Decodable {
        struct Branch: Decodable {
            struct Target: Decodable { let history: Page? }
            let target: Target?
        }
        let nameWithOwner: String
        let defaultBranchRef: Branch?
        let rateLimit: ForgeRateLimit?

        var history: Page? { defaultBranchRef?.target?.history }

        private enum Keys: String, CodingKey { case nameWithOwner, defaultBranchRef, remaining, limit, resetAt }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            if let remaining = try container.decodeIfPresent(Int.self, forKey: .remaining),
               let limit = try container.decodeIfPresent(Int.self, forKey: .limit),
               let reset = ForgeDate.parse(try container.decodeIfPresent(String.self, forKey: .resetAt)) {
                nameWithOwner = ""
                defaultBranchRef = nil
                rateLimit = ForgeRateLimit(remaining: remaining, limit: limit, resets: reset)
                return
            }
            nameWithOwner = try container.decode(String.self, forKey: .nameWithOwner)
            defaultBranchRef = try container.decodeIfPresent(Branch.self, forKey: .defaultBranchRef)
            rateLimit = nil
        }
    }

    struct Page: Decodable {
        struct Info: Decodable { let hasNextPage: Bool; let endCursor: String? }
        struct Node: Decodable {
            let oid: String
            let committedDate: String
            let additions: Int
            let deletions: Int
            let changedFilesIfAvailable: Int?
        }
        let pageInfo: Info
        let nodes: [Node?]

        func commits(in repository: String) -> [ForgeCommit] {
            nodes.compactMap { node in
                guard let node, let date = ForgeDate.parse(node.committedDate) else { return nil }
                return ForgeCommit(id: node.oid, repository: repository, date: date, additions: node.additions,
                                   deletions: node.deletions, files: node.changedFilesIfAvailable ?? 0)
            }
        }
    }

    struct RESTNotification: Decodable {
        struct Subject: Decodable { let title: String; let url: String?; let type: String }
        struct Repository: Decodable { let full_name: String; let html_url: String }
        let id: String
        let unread: Bool
        let reason: String
        let updated_at: String
        let subject: Subject
        let repository: Repository
    }

    static func checks(_ state: String?) -> ForgeChecks {
        switch state {
        case "SUCCESS": return .passing
        case "FAILURE", "ERROR": return .failing
        case "PENDING", "EXPECTED": return .running
        default: return .none
        }
    }

    static func review(_ decision: String?) -> ForgeReview {
        switch decision {
        case "APPROVED": return .approved
        case "CHANGES_REQUESTED": return .changesRequested
        case "REVIEW_REQUIRED": return .required
        default: return .none
        }
    }
}
