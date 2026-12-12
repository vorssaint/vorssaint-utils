// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A service that hosts code, whose account work the Git page follows.
/// Raw values are kept with every saved account, so cases are never renamed.
///
/// A host joins by adding a case here. Every switch in this extension then
/// asks for what the host needs, `ForgeClients` asks for the client that
/// reads it, and the page, the service, sign-in and settings follow without
/// knowing which host they show.
enum ForgeProvider: String, CaseIterable, Codable, Identifiable {
    case github

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .github: return "GitHub"
        }
    }

    /// The host its public service runs on. A self-hosted server names its own.
    var defaultHost: String {
        switch self {
        case .github: return "github.com"
        }
    }

    /// What a self-hosted server of this kind is called, for the server field.
    var selfHostedName: String {
        switch self {
        case .github: return "GitHub Enterprise Server"
        }
    }

    /// What the page reads with. GitHub has no read-only form of `repo`,
    /// which private repositories' commits and pull requests need; the page
    /// only reads, and marks notifications read when asked to.
    var scopes: [String] {
        switch self {
        case .github: return ["repo", "read:org", "read:user", "notifications"]
        }
    }

    /// The host's command-line tool, whose own sign-in can be borrowed.
    var cli: ForgeCLI? {
        switch self {
        case .github:
            return ForgeCLI(executable: "gh", displayName: "GitHub CLI",
                            tokenArguments: { host in ["auth", "token", "--hostname", host] },
                            signInCommand: "gh auth login",
                            installURL: URL(string: "https://cli.github.com")!)
        }
    }

    /// An OAuth app registered for Vorssaint on the public host, whose client
    /// ID ships with the app. Without one, browser sign-in waits for an ID in
    /// Advanced settings, as a self-hosted server always needs.
    var builtInClientID: String? {
        switch self {
        case .github: return nil
        }
    }

    /// Where an OAuth app for browser sign-in is registered on `host`.
    func oauthAppRegistrationURL(host: String) -> URL {
        switch self {
        case .github: return webURL(host: host).appending(path: "settings/applications/new")
        }
    }

    func webURL(host: String) -> URL {
        URL(string: "https://" + host) ?? URL(string: "https://" + defaultHost)!
    }

    /// The root of the host's REST API.
    func apiURL(host: String) -> URL {
        switch self {
        case .github:
            return host == defaultHost ? URL(string: "https://api.github.com")!
                : webURL(host: host).appending(path: "api/v3")
        }
    }

    /// The page that creates a personal token, with the access already chosen.
    func tokenCreationURL(host: String) -> URL {
        switch self {
        case .github:
            var components = URLComponents(url: webURL(host: host).appending(path: "settings/tokens/new"),
                                           resolvingAgainstBaseURL: false)
            components?.queryItems = [URLQueryItem(name: "scopes", value: scopes.joined(separator: ",")),
                                      URLQueryItem(name: "description", value: "Vorssaint")]
            return components?.url ?? webURL(host: host)
        }
    }

    /// Where the host runs the OAuth device authorization grant (RFC 8628),
    /// the code a person approves in their browser.
    func deviceEndpoints(host: String) -> ForgeDeviceEndpoints {
        switch self {
        case .github:
            let web = webURL(host: host)
            return ForgeDeviceEndpoints(authorization: web.appending(path: "login/device/code"),
                                        token: web.appending(path: "login/oauth/access_token"),
                                        verification: web.appending(path: "login/device"))
        }
    }

    /// The profile page of an account on `host`.
    func profileURL(host: String, login: String) -> URL {
        switch self {
        case .github: return webURL(host: host).appending(path: login)
        }
    }

    /// The page listing the account's own notifications.
    func notificationsURL(host: String) -> URL {
        switch self {
        case .github: return webURL(host: host).appending(path: "notifications")
        }
    }
}

/// A host's command-line tool and how to ask it for the token it keeps.
struct ForgeCLI: Equatable {
    let executable: String
    let displayName: String
    let tokenArguments: (String) -> [String]
    let signInCommand: String
    let installURL: URL

    static func == (lhs: ForgeCLI, rhs: ForgeCLI) -> Bool {
        lhs.executable == rhs.executable && lhs.installURL == rhs.installURL
    }
}

struct ForgeDeviceEndpoints: Equatable {
    let authorization: URL
    let token: URL
    let verification: URL
}

/// How an account signed in. The browser's and a pasted token's credential
/// stays in the Keychain; a borrowed CLI sign-in is asked again on every
/// refresh, so signing out there signs out here too.
enum ForgeSignInMethod: String, Codable, CaseIterable, Identifiable {
    case browser, cli, token
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .browser: return "safari"
        case .cli: return "terminal"
        case .token: return "key"
        }
    }
}

/// An account the page follows. Its credential is kept apart, never here.
struct ForgeAccount: Codable, Hashable, Identifiable {
    let provider: ForgeProvider
    let host: String
    let login: String
    var name: String?
    var avatarURL: URL?
    var method: ForgeSignInMethod

    var id: String { Self.id(provider: provider, host: host, login: login) }

    static func id(provider: ForgeProvider, host: String, login: String) -> String {
        provider.rawValue + ":" + host.lowercased() + ":" + login.lowercased()
    }

    /// The host is said only when it is not the provider's own.
    var usesDefaultHost: Bool { host == provider.defaultHost }
    var profileURL: URL { provider.profileURL(host: host, login: login) }
}

enum ForgeAccountList {
    /// Accounts in the order they were added; an unreadable list is empty.
    static func decode(_ text: String?) -> [ForgeAccount] {
        guard let data = text?.data(using: .utf8), !data.isEmpty,
              let accounts = try? JSONDecoder().decode([ForgeAccount].self, from: data) else { return [] }
        var seen = Set<String>()
        return accounts.filter { seen.insert($0.id).inserted }
    }

    static func encode(_ accounts: [ForgeAccount]) -> String {
        guard let data = try? JSONEncoder().encode(accounts) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The account added, or the same account signed in again, in its place.
    static func adding(_ account: ForgeAccount, to accounts: [ForgeAccount]) -> [ForgeAccount] {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return accounts + [account] }
        var updated = accounts
        updated[index] = account
        return updated
    }
}

/// A server address as typed, reduced to its host: a scheme, a path or a
/// trailing slash are dropped; nil for anything that is not a host.
enum ForgeHost {
    static func normalized(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for scheme in ["https://", "http://"] where text.hasPrefix(scheme) { text.removeFirst(scheme.count) }
        if let slash = text.firstIndex(of: "/") { text = String(text[..<slash]) }
        guard !text.isEmpty, !text.contains("@"), !text.contains(" "),
              let host = URL(string: "https://" + text)?.host, !host.isEmpty else { return nil }
        let port = URL(string: "https://" + text)?.port.map { ":\($0)" } ?? ""
        guard host + port == text, host.contains(".") || host == "localhost" else { return nil }
        return text
    }
}

/// The span the page's period cards cover, ending now. Raw values are
/// stored as the chosen period, so cases are never renamed.
enum ForgePeriod: String, CaseIterable, Identifiable {
    case today, week, month, year, all
    var id: String { rawValue }

    /// Days the period spans, today included; all time has no bound.
    var days: Int? {
        switch self {
        case .today: return 1
        case .week: return 7
        case .month: return 30
        case .year: return 365
        case .all: return nil
        }
    }

    func start(now: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        guard let days else { return .distantPast }
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
    }
}

/// A calendar day as the host keeps it, "2026-12-07": a day in the
/// account's own time zone, compared as text and read on this Mac's calendar.
enum ForgeDay {
    static func key(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(_ key: String, calendar: Calendar = .autoupdatingCurrent) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

struct ForgeContributionDay: Hashable, Identifiable {
    let day: String
    let count: Int
    /// The host's own shade, none to most: 0 to 4.
    let level: Int
    var id: String { day }
}

/// What the host counts as contributions over one period.
struct ForgeContributionCounts: Equatable {
    var commits = 0
    var pullRequests = 0
    var reviews = 0
    var issues = 0
    /// Contributions in places this sign-in cannot see, as an organization
    /// that requires single sign-on.
    var restricted = 0

    var total: Int { commits + pullRequests + reviews + issues + restricted }

    static func + (lhs: Self, rhs: Self) -> Self {
        ForgeContributionCounts(commits: lhs.commits + rhs.commits, pullRequests: lhs.pullRequests + rhs.pullRequests,
                                reviews: lhs.reviews + rhs.reviews, issues: lhs.issues + rhs.issues,
                                restricted: lhs.restricted + rhs.restricted)
    }
}

/// One of the account's commits on a repository's default branch, with the
/// lines it changed as the host counts them.
struct ForgeCommit: Hashable, Identifiable {
    let id: String
    let repository: String
    let date: Date
    let additions: Int
    let deletions: Int
    let files: Int
}

/// A week of the account's commits to one repository, as the host's
/// repository statistics count them: years of work without reading each commit.
struct ForgeCodeWeek: Hashable {
    let repository: String
    let start: Date
    var commits = 0
    var additions = 0
    var deletions = 0
}

/// What an account did before its regular reading: contributions before
/// that reading's year, and every week of commits by the host's repository
/// statistics. Read while all time shows, about once a day; the regular
/// reading covers the recent part, so the page stays current in between.
struct ForgeHistory: Equatable {
    /// Where the regular reading's year begins. The days and counts here
    /// are all before it.
    var before: Date
    /// Days with a contribution before `before`, oldest first.
    var days: [ForgeContributionDay] = []
    var contributions = ForgeContributionCounts()
    /// Weeks with a commit, oldest first.
    var weeks: [ForgeCodeWeek] = []
    /// The host's statistics covered every repository committed to.
    var codeComplete = true
    /// The host was still counting some repositories: asking again soon
    /// completes them.
    var counting = false
    var fetched: Date
}

struct ForgeCodeTotals: Equatable {
    var commits = 0
    var additions = 0
    var deletions = 0
    var files = 0
    var repositories = 0
    /// More commits than were read: the totals are a floor.
    var partial = false
    /// Repository statistics count lines but not files, so a span they
    /// cover has no file count.
    var filesCounted = true

    var changed: Int { additions + deletions }
}

enum ForgeChecks: String, Codable {
    case passing, failing, running, none
}

enum ForgeReview: String, Codable {
    case approved, changesRequested, required, none
}

/// A pull request, or what another host calls a merge request.
struct ForgeChangeRequest: Hashable, Identifiable {
    let id: String
    let number: Int
    let title: String
    let repository: String
    let url: URL
    var draft = false
    var checks = ForgeChecks.none
    var review = ForgeReview.none
    let updated: Date
    var merged: Date? = nil
    var additions = 0
    var deletions = 0
    /// The account that reported it.
    var account = ""
}

struct ForgeIssue: Hashable, Identifiable {
    let id: String
    let number: Int
    let title: String
    let repository: String
    let url: URL
    let updated: Date
    var account = ""
}

enum ForgeNotificationKind: String {
    case pullRequest, issue, release, discussion, checks, commit, other

    var symbol: String {
        switch self {
        case .pullRequest: return "arrow.triangle.pull"
        case .issue: return "smallcircle.filled.circle"
        case .release: return "tag"
        case .discussion: return "bubble.left.and.bubble.right"
        case .checks: return "checkmark.seal"
        case .commit: return "point.3.connected.trianglepath.dotted"
        case .other: return "bell"
        }
    }
}

struct ForgeNotification: Hashable, Identifiable {
    /// The host's thread id, which marks it read.
    let thread: String
    let title: String
    let repository: String
    let kind: ForgeNotificationKind
    let reason: String
    let url: URL?
    let updated: Date
    var account = ""

    var id: String { account + "#" + thread }
}

struct ForgeLanguage: Hashable, Identifiable {
    let name: String
    /// "#3178c6", as the host colors it.
    let color: String?
    let size: Int
    var id: String { name }
}

struct ForgeRepository: Hashable, Identifiable {
    let name: String
    let url: URL?
    let stars: Int
    let forks: Int
    let language: String?
    let languageColor: String?
    var id: String { name }
}

struct ForgeProfile: Hashable {
    let login: String
    var name: String?
    var avatarURL: URL?
    var followers = 0
    var following = 0
    var repositories = 0
    var stars = 0
    var created: Date?
}

struct ForgeRateLimit: Hashable {
    let remaining: Int
    let limit: Int
    let resets: Date
}

/// Everything one refresh of one account learned.
struct ForgeAccountData: Equatable {
    var profile: ForgeProfile
    /// About a year of days, oldest first.
    var calendar: [ForgeContributionDay] = []
    var contributions: [ForgePeriod: ForgeContributionCounts] = [:]
    /// Commits since `commitsSince`, newest first.
    var commits: [ForgeCommit] = []
    var commitsSince: Date = .distantFuture
    /// False when the account committed more than was read.
    var commitsComplete = true
    /// Open, by the account.
    var authored: [ForgeChangeRequest] = []
    /// Open, waiting on the account's review.
    var reviewRequests: [ForgeChangeRequest] = []
    /// Open, assigned to the account.
    var assigned: [ForgeIssue] = []
    /// By the account, merged since the commit window began.
    var merged: [ForgeChangeRequest] = []
    /// By the account, merged over the last year.
    var mergedYear = 0
    /// By the account, merged ever.
    var mergedAll = 0
    /// Unread; nil while this sign-in cannot read them.
    var notifications: [ForgeNotification]? = nil
    var languages: [ForgeLanguage] = []
    /// The account's own, most starred first.
    var repositories: [ForgeRepository] = []
    var rateLimit: ForgeRateLimit?
    var fetched: Date
    /// Read on its own schedule and joined to the reading by the service.
    var history: ForgeHistory? = nil
}

/// Why an account could not be read. Each says what fixes it.
enum ForgeFailure: Error, Equatable {
    /// The host refused the credential: revoked, expired or missing access.
    case signedOut
    /// Nothing to sign in with: no Keychain item, or the CLI signed out.
    case missingCredential
    case cliMissing
    case rateLimited(until: Date?)
    case unreachable
    case server(status: Int)
    case unreadable
    /// Browser sign-in has no OAuth app to ask for.
    case noClientID
    case denied
    case expired
    /// The Keychain would not keep the credential.
    case keychain

    /// Signing in again is the only way forward.
    var needsSignIn: Bool { self == .signedOut || self == .missingCredential }
}

/// Fetch options a refresh passes to a client.
struct ForgeFetchOptions {
    var now: Date
    /// Commits, with their lines, are read back to this period's start.
    var commitWindow: ForgePeriod
    var calendar: Calendar = .autoupdatingCurrent
}

/// Something worth a notice, found between two refreshes of one account.
enum ForgeEvent: Equatable {
    case reviewRequested(ForgeChangeRequest)
    case checksFailed(ForgeChangeRequest)
    case checksPassed(ForgeChangeRequest)
    case approved(ForgeChangeRequest)
    case changesRequested(ForgeChangeRequest)
    case merged(ForgeChangeRequest)
    case notifications(count: Int, latest: ForgeNotification)
    case signedOut(ForgeAccount)

    enum Kind: String, CaseIterable {
        case reviews, checks, pullRequests, notifications, account
    }

    var kind: Kind {
        switch self {
        case .reviewRequested: return .reviews
        case .checksFailed, .checksPassed: return .checks
        case .approved, .changesRequested, .merged: return .pullRequests
        case .notifications: return .notifications
        case .signedOut: return .account
        }
    }
}
