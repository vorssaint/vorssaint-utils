// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One limit window of an account that is no longer signed in, as it stood
/// when the account was last seen.
struct RememberedWindow: Codable, Equatable {
    let id: String
    let kind: String
    let minutes: Int?
    let scope: String?
    let usedPercent: Double
    let resetsAt: Date?

    init(_ window: AgentLimitWindow) {
        id = window.id
        kind = window.kind.rawValue
        minutes = window.minutes
        scope = window.scope
        usedPercent = window.usedPercent
        resetsAt = window.resetsAt
    }

    var window: AgentLimitWindow {
        AgentLimitWindow(id: id, kind: AgentLimitWindow.Kind(rawValue: kind) ?? .other, minutes: minutes,
                         scope: scope, usedPercent: usedPercent, resetsAt: resetsAt)
    }
}

/// What the island knew about an account the moment it was signed out or
/// replaced by another. Only the visible label, the plan and the limit
/// windows are kept: no token, no identifier beyond the one the agent
/// itself keeps in its public profile, and no usage history.
struct RememberedAccount: Codable, Equatable, Identifiable {
    let provider: AgentProvider
    /// The agent's own identifier of the account.
    let id: String
    var label: String
    var plan: String?
    var windows: [RememberedWindow]
    /// When the windows were read.
    var observedAt: Date
    /// When the account was last the signed-in one.
    var lastSeen: Date

    /// A window whose renewal has passed is unknown, never a fresh
    /// allowance, so the card shows only what could still be true.
    func limits(at now: Date) -> AgentLimits? {
        let live = windows.map(\.window).filter { $0.resetsAt.map { $0 > now } ?? true }
        guard !live.isEmpty else { return nil }
        return AgentLimits(provider: provider, windows: live, observedAt: observedAt, source: .account)
    }
}

/// When an account became the signed-in one of an agent. Usage is told apart
/// by these moments: what was written between two of them belongs to the account
/// that was signed in, so the charts can split by login without any log naming one.
struct AgentAccountPeriod: Codable, Equatable {
    let provider: AgentProvider
    let account: String
    var label: String
    let from: Date
}

/// The accounts an agent was signed in to before, newest first. A pure
/// value, so every rule here is testable without a disk or a clock.
struct AgentAccountLedger: Codable, Equatable {
    static let maximum = 12
    static let maximumLabel = 120

    var accounts: [RememberedAccount] = []
    var periods: [AgentAccountPeriod] = []

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        accounts = try values.decodeIfPresent([RememberedAccount].self, forKey: .accounts) ?? []
        periods = try values.decodeIfPresent([AgentAccountPeriod].self, forKey: .periods) ?? []
    }

    static let maximumPeriods = 64

    /// Notes that `account` is the one signed in at `date`. The first account
    /// ever met owns everything written before, since nothing says otherwise.
    mutating func begin(provider: AgentProvider, account: String, label: String, at date: Date) {
        let clean = Self.clean(label)
        let account = String(account.prefix(Self.maximumLabel))
        guard !account.isEmpty, !clean.isEmpty else { return }
        if let index = periods.lastIndex(where: { $0.provider == provider }) {
            if periods[index].account == account {
                periods[index].label = clean
                return
            }
            periods.append(AgentAccountPeriod(provider: provider, account: account, label: clean, from: date))
        } else {
            periods.append(AgentAccountPeriod(provider: provider, account: account, label: clean, from: .distantPast))
        }
        if periods.count > Self.maximumPeriods { periods.removeFirst(periods.count - Self.maximumPeriods) }
    }

    /// The account that was signed in when something was written.
    func account(for provider: AgentProvider, at date: Date) -> String? {
        let own = periods.filter { $0.provider == provider }
        guard let first = own.first else { return nil }
        return own.last(where: { $0.from <= date })?.account ?? first.account
    }

    /// The distinct accounts an agent has had, in the order they appeared.
    func logins(for provider: AgentProvider) -> [(key: String, label: String)] {
        var seen = Set<String>()
        var result: [(key: String, label: String)] = []
        for period in periods where period.provider == provider {
            if let index = result.firstIndex(where: { $0.key == period.account }) {
                result[index].label = period.label
            } else if seen.insert(period.account).inserted {
                result.append((period.account, period.label))
            }
        }
        return result
    }

    /// Notes an account as it leaves the screen. The same account again
    /// replaces its earlier entry, so signing in and out never piles up.
    mutating func remember(provider: AgentProvider, id: String, label: String, plan: String?,
                           limits: AgentLimits?, lastSeen: Date) {
        let clean = Self.clean(label)
        let id = String(id.prefix(Self.maximumLabel))
        guard !id.isEmpty, !clean.isEmpty else { return }
        let windows = (limits?.windows ?? []).prefix(8).map(RememberedWindow.init)
        // An account left with nothing to show is still worth its name, so
        // the person can see which accounts the island has met.
        let entry = RememberedAccount(provider: provider, id: id, label: clean, plan: plan, windows: Array(windows),
                                      observedAt: limits?.observedAt ?? lastSeen, lastSeen: lastSeen)
        accounts.removeAll { $0.provider == provider && $0.id == id }
        accounts.insert(entry, at: 0)
        if accounts.count > Self.maximum { accounts.removeLast(accounts.count - Self.maximum) }
    }

    mutating func forget(provider: AgentProvider, id: String) {
        accounts.removeAll { $0.provider == provider && $0.id == id }
    }

    mutating func forgetAll() {
        accounts.removeAll()
        periods.removeAll()
    }

    /// Accounts of one provider other than the ones signed in right now.
    func signedOut(_ provider: AgentProvider, excluding active: Set<String>) -> [RememberedAccount] {
        accounts.filter { $0.provider == provider && !active.contains($0.id) }
    }

    static func clean(_ value: String) -> String {
        String(value.components(separatedBy: .controlCharacters).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumLabel))
    }

    static func decode(_ data: Data) -> Self {
        guard data.count <= 256 * 1024, var ledger = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        var seen = Set<String>()
        ledger.accounts = ledger.accounts.filter { seen.insert($0.provider.rawValue + "/" + $0.id).inserted }
            .prefix(maximum).map { entry in
                var entry = entry
                entry.label = clean(entry.label)
                return entry
            }.filter { !$0.label.isEmpty && !$0.id.isEmpty }
        ledger.periods = ledger.periods.suffix(maximumPeriods).filter { !$0.account.isEmpty }
        return ledger
    }
}

/// The ledger on disk, kept in this app's own folder, and what the cards read.
/// Off, it keeps and shows nothing, and what was kept is deleted.
final class AgentAccountMemory: ObservableObject {
    static let shared = AgentAccountMemory()

    @Published private(set) var ledger = AgentAccountLedger()

    private let url: URL?
    private let defaults: UserDefaults
    private let queue = DispatchQueue(label: "com.vorssaint.agent-accounts", qos: .utility)
    /// A copy of the periods the usage reader may take from its own queue.
    private let lock = NSLock()
    private var periodsCopy: [AgentAccountPeriod] = []

    init(directory: URL? = AgentAccountMemory.defaultDirectory(), defaults: UserDefaults = .standard) {
        url = directory?.appendingPathComponent("agent-accounts.json")
        self.defaults = defaults
        if isEnabled, let url, let data = try? Data(contentsOf: url) {
            ledger = AgentAccountLedger.decode(data)
            lock.withLock { periodsCopy = ledger.periods }
        }
    }

    /// Which logins an agent has had, and since when. Safe from any thread.
    func periods() -> [AgentAccountPeriod] { lock.withLock { periodsCopy } }

    /// An account is signed in now: the usage written from here on is its own.
    func began(provider: AgentProvider, account: String, label: String, at date: Date = Date()) {
        guard isEnabled else { return }
        var next = ledger
        next.begin(provider: provider, account: account, label: label, at: date)
        if next != ledger { apply(next) }
    }

    var isEnabled: Bool { defaults.bool(forKey: DefaultsKey.notchAgentsRememberAccounts) }

    /// The accounts the person can still see and remove, in order.
    func signedOut(_ provider: AgentProvider, excluding active: Set<String>) -> [RememberedAccount] {
        isEnabled ? ledger.signedOut(provider, excluding: active) : []
    }

    func remember(provider: AgentProvider, id: String, label: String, plan: String?, limits: AgentLimits?,
                  lastSeen: Date = Date()) {
        guard isEnabled else { return }
        var next = ledger
        next.remember(provider: provider, id: id, label: label, plan: plan, limits: limits, lastSeen: lastSeen)
        apply(next)
    }

    func forget(provider: AgentProvider, id: String) {
        var next = ledger
        next.forget(provider: provider, id: id)
        apply(next)
    }

    func forgetAll() {
        apply(AgentAccountLedger())
    }

    /// Turning the option off deletes the file as well as hiding it.
    func synchronize() {
        if isEnabled {
            if ledger.accounts.isEmpty && ledger.periods.isEmpty, let url, let data = try? Data(contentsOf: url) {
                let loaded = AgentAccountLedger.decode(data)
                if loaded != ledger { DispatchQueue.main.async { self.ledger = loaded } }
            }
        } else if !ledger.accounts.isEmpty || !ledger.periods.isEmpty || url.map({ FileManager.default.fileExists(atPath: $0.path) }) == true {
            forgetAll()
        }
    }

    private func apply(_ next: AgentAccountLedger) {
        lock.withLock { periodsCopy = next.periods }
        let publish = { [self] in if ledger != next { ledger = next } }
        if Thread.isMainThread { publish() } else { DispatchQueue.main.async(execute: publish) }
        guard let url else { return }
        queue.async {
            if next.accounts.isEmpty && next.periods.isEmpty {
                try? FileManager.default.removeItem(at: url)
                return
            }
            guard let data = try? JSONEncoder().encode(next) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    static func defaultDirectory() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.vorssaint.utils", isDirectory: true)
    }
}
