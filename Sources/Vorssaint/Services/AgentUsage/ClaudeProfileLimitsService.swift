// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

struct ClaudeProfileLimitsState: Equatable, Identifiable {
    var account: ClaudeMonitoredAccount
    var limits: AgentLimits?
    /// The canonical folder `limits` was read for; a relinked folder's
    /// reading belongs to its old target, not to whoever is there now.
    var folder: String?
    var plan: AgentPlan?
    var identity: ClaudeAccountProfile.Identity?
    /// When the profile `identity` came from was read (`Reading.observed`),
    /// so an older sighting of the folder's login never replaces a newer one.
    var identityObserved: TimeInterval?
    var failure: AgentClaudeServer.Failure?
    var checking = false
    var attempted: Date?
    var failures = 0
    var id: String { account.id }

    /// A login seen in an account's profile, dated like `Reading.observed`,
    /// with the plan the profile names for it.
    struct Login: Equatable {
        var identity: ClaudeAccountProfile.Identity?
        var observed: TimeInterval
        var plan: AgentPlan? = nil
    }

    /// The plan to show: this service's once it has read the profile, even
    /// none after a sign-out, and `fallback` only before that.
    func shownPlan(fallback: AgentPlan?) -> AgentPlan? {
        identityObserved == nil ? fallback : plan
    }

    /// The plan an account's Limits card shows: `snapshot` for an account
    /// this service does not list or whose profile it has not read yet.
    static func cardPlan(_ state: Self?, snapshot: AgentPlan?) -> AgentPlan? {
        guard let state else { return snapshot }
        return state.shownPlan(fallback: snapshot)
    }

    /// Whether a profile reading taken at `observed` is at least as new as
    /// the login shown.
    func accepts(_ observed: TimeInterval) -> Bool {
        identityObserved.map { observed >= $0 } ?? true
    }

    /// Shows a newer sighting's login. Returns true when it is another
    /// login, whose allowance the previous one's reading no longer shows.
    mutating func adopt(_ identity: ClaudeAccountProfile.Identity?, observed: TimeInterval) -> Bool {
        identityObserved = observed
        guard self.identity != identity else { return false }
        self.identity = identity
        limits = nil
        return true
    }

    /// Readings by the folder live sessions name their account with. `keys`
    /// comes from `limitKeys`, resolved off the main thread: a slow folder
    /// must not hold up the display.
    /// `logins` holds each account's login as the usage reader last saw it: a
    /// reading taken for another login, before someone signed in again in
    /// that folder, is left out. An older sighting changes nothing.
    static func readings(primary: ClaudeMonitoredAccount?, limits: AgentLimits?, additional: [Self],
                         keys: [String: String], logins: [String: Login] = [:]) -> [String: AgentLimits] {
        var readings: [String: AgentLimits] = [:]
        if let primary, let limits, let key = keys[primary.id] { readings[key] = limits }
        for state in additional {
            if let login = logins[state.id], login.identity != state.identity, state.accepts(login.observed) { continue }
            if let limits = state.limits, let key = keys[state.id], state.folder == key { readings[key] = limits }
        }
        return readings
    }

    /// Each account's canonical configuration folder, which reads the disk.
    static func limitKeys(_ accounts: [ClaudeMonitoredAccount], home: URL) -> [String: String] {
        var keys: [String: String] = [:]
        for account in accounts {
            keys[account.id] = AgentLogRoot.canonical(account.profile.configurationURL(home: home)).path
        }
        return keys
    }

    func isDue(at now: Date) -> Bool {
        attempted.map { now.timeIntervalSince($0) >= AgentClaudeServer.interval(after: failure,
            repeated: failures, pageVisible: true) } ?? true
    }
}

/// Additional profiles are checked serially while the AI page shows limits.
/// The first profile retains the existing background limits and alert behavior.
final class ClaudeProfileLimitsService: ObservableObject {
    struct Check {
        var metadata: ClaudeAccountProfile.Reading
        var result: Result<AgentClaudeServer.Summary, AgentClaudeServer.Failure>
        /// The profile named another login when the check started.
        var switched = false
    }
    typealias Reader = (ClaudeAccountProfile, AgentClaudeServer.Request) -> Check
    static let shared = ClaudeProfileLimitsService()
    @Published private(set) var states: [ClaudeProfileLimitsState] = []
    private(set) var timer: Timer?
    private let defaults: UserDefaults
    private let home: URL
    private let reader: Reader
    private final class MetadataToken {
        private let lock = NSLock()
        private var value = 0
        var current: Int { lock.withLock { value } }
        func advance() { lock.withLock { value += 1 } }
    }
    private let queue = DispatchQueue(label: "com.vorssaint.claude-profile-limits", qos: .utility)
    private let profileQueue = DispatchQueue(label: "com.vorssaint.claude-profile-metadata", qos: .utility)
    private var profiled: Set<String> = []
    private let profileToken = MetadataToken()
    private var profileRequest: [String: Int] = [:]
    /// Never reused, so a read for a folder removed and added again is stale.
    private var lastProfileRequest = 0
    private var metadataVersion: [String: Int] = [:]
    private var running: (id: String, request: AgentClaudeServer.Request)?
    private var waiting: [(id: String, asked: Bool)] = []
    private var visible = false
    private var online = true

    init(defaults: UserDefaults = .standard,
         home: URL = FileManager.default.homeDirectoryForCurrentUser,
         reader: @escaping Reader = ClaudeProfileLimitsService.read) {
        self.defaults = defaults
        self.home = home
        self.reader = reader
    }

    var readsMetadata: Bool {
        NotchAgentSupport.isEnabled(in: defaults) && NotchAgentSupport.providers(in: defaults).contains(.claude)
    }

    var isEnabled: Bool {
        readsMetadata && !NotchAgentSupport.hiddenCards(in: defaults).contains(.limits)
    }

    func synchronize() {
        if !isEnabled { cancelChecks() }
        let wanted = Array(ClaudeMonitoredAccount.configured(in: defaults).dropFirst())
        if states.map(\.account) != wanted {
            states = wanted.map { account in
                var state = states.first { $0.id == account.id } ?? ClaudeProfileLimitsState(account: account)
                state.account = account
                return state
            }
            let ids = Set(states.map(\.id))
            profiled.formIntersection(ids)
            profileRequest = profileRequest.filter { ids.contains($0.key) }
            metadataVersion = metadataVersion.filter { ids.contains($0.key) }
            waiting.removeAll { item in !states.contains { $0.id == item.id } }
            if let running, !states.contains(where: { $0.id == running.id }) {
                running.request.cancel()
                self.running = nil
                startNext()
            }
        }
        if readsMetadata {
            readProfiles(force: visible)
        } else {
            profileToken.advance()
            profiled.removeAll()
        }
        syncTimer()
        refresh()
    }

    /// The usage reader saw another login in this folder: what was checked,
    /// and the email shown, belong to the previous one. A queued or running
    /// check shows the new login at once and reads its allowance itself.
    func loginChanged(to login: ClaudeProfileLimitsState.Login, for id: String) {
        guard profiled.contains(id), let index = states.firstIndex(where: { $0.id == id }),
              states[index].accepts(login.observed),
              states[index].adopt(login.identity, observed: login.observed) else { return }
        states[index].plan = login.plan
        // The previous login's failures set no delay for this one.
        states[index].failure = nil
        states[index].failures = 0
        guard !states[index].checking else { return }
        states[index].attempted = nil
        refresh(id: id)
    }

    /// Reads profile metadata for listed accounts on a separate queue so
    /// Settings, cards and the account menu show their email and plan before
    /// a CLI limits check runs, and refresh when a profile's login changes.
    func readProfiles(force: Bool = false) {
        guard force ? NotchAgentSupport.providers(in: defaults).contains(.claude) : readsMetadata else { return }
        let pending = states.filter { force || !profiled.contains($0.id) }.map(\.account)
        guard !pending.isEmpty else { return }
        let token = profileToken
        let generation = token.current
        var requests: [String: Int] = [:]
        var versions: [String: Int] = [:]
        for account in pending {
            lastProfileRequest += 1
            profileRequest[account.id] = lastProfileRequest
            requests[account.id] = lastProfileRequest
            versions[account.id] = metadataVersion[account.id, default: 0]
        }
        let home = self.home
        profileQueue.async { [weak self] in
            var readings: [(String, ClaudeAccountProfile.Reading)] = []
            for account in pending {
                guard token.current == generation else { return }
                readings.append((account.id, account.profile.read(home: home)))
            }
            DispatchQueue.main.async {
                guard let self, self.profileToken.current == generation else { return }
                for (id, reading) in readings {
                    // A queued check shows the new login while it waits;
                    // only the running one's reading supersedes this read.
                    guard let index = self.states.firstIndex(where: { $0.id == id }),
                          self.profileRequest[id] == requests[id],
                          self.metadataVersion[id, default: 0] == versions[id] else { continue }
                    self.profiled.insert(id)
                    guard self.states[index].accepts(reading.observed) else { continue }
                    self.states[index].plan = reading.plan
                    if self.states[index].adopt(reading.identity, observed: reading.observed) {
                        self.states[index].failure = nil
                        self.states[index].failures = 0
                        self.states[index].attempted = nil
                        self.refresh(id: id)
                    }
                }
            }
        }
    }

    func pageDidAppear(preview: Bool = false) {
        if !preview { visible = true }
        synchronize()
        if preview && readsMetadata { readProfiles(force: true) }
    }

    func pageDidDisappear() {
        visible = false
        let dropped = Set(waiting.filter { !$0.asked }.map(\.id))
        waiting.removeAll { !$0.asked }
        for index in states.indices where dropped.contains(states[index].id) { states[index].checking = false }
        syncTimer()
    }

    func pause() {
        visible = false
        profileToken.advance()
        profiled.removeAll()
        cancelChecks()
        syncTimer()
    }

    func setOnline(_ value: Bool) {
        online = value
        if !value {
            cancelChecks()
            if visible && readsMetadata { readProfiles(force: true) }
        } else {
            for index in states.indices { states[index].failures = 0 }
        }
    }

    func refresh(id: String? = nil, force: Bool = false, now: Date = Date()) {
        guard isEnabled, online, visible || force else { return }
        for index in states.indices where id == nil || states[index].id == id {
            let state = states[index]
            if state.checking {
                if force, let place = waiting.firstIndex(where: { $0.id == state.id }) { waiting[place].asked = true }
                continue
            }
            guard force || state.isDue(at: now) else { continue }
            states[index].checking = true
            waiting.append((state.id, force))
        }
        startNext()
    }

    private func startNext() {
        guard running == nil, !waiting.isEmpty, isEnabled, online else { return }
        let next = waiting.removeFirst()
        guard let index = states.firstIndex(where: { $0.id == next.id }) else { return startNext() }
        let profile = states[index].account.profile
        states[index].attempted = Date()
        metadataVersion[next.id, default: 0] += 1
        let request = AgentClaudeServer.Request()
        running = (next.id, request)
        let read = reader
        let home = self.home
        queue.async { [weak self] in
            let folder = AgentLogRoot.canonical(profile.configurationURL(home: home)).path
            let check = read(profile, request)
            DispatchQueue.main.async {
                guard let self, self.running?.request === request else { return }
                self.running = nil
                var retry = false
                self.metadataVersion[next.id, default: 0] += 1
                if let index = self.states.firstIndex(where: { $0.id == next.id }) {
                    self.profiled.insert(next.id)
                    var state = self.states[index]
                    state.checking = false
                    let current = state.accepts(check.metadata.observed)
                    if current {
                        if state.adopt(check.metadata.identity, observed: check.metadata.observed) {
                            state.failure = nil
                            state.failures = 0
                        }
                        state.plan = check.metadata.plan
                    }
                    // Someone signed in again in the folder while this ran:
                    // a failure, too, belongs to the previous login.
                    let superseded = !current || check.switched
                    switch check.result {
                    case .success(let reading) where reading.identity == state.identity:
                        state.limits = reading.limits
                        state.folder = folder
                        state.failure = nil
                        state.failures = 0
                    case _ where superseded:
                        // The outcome is the previous login's: check again.
                        state.limits = nil
                        state.failure = nil
                        state.failures = 0
                        state.attempted = nil
                        retry = true
                    case .success:
                        state.limits = nil
                        state.failure = .unreachable
                        state.failures += 1
                    case .failure(let failure):
                        if failure == .needsSignIn { state.limits = nil }
                        state.failure = failure
                        state.failures = failure == .unreachable ? state.failures + 1 : 0
                    }
                    self.states[index] = state
                }
                // Only a check someone asked for runs again with the page closed.
                if retry { self.refresh(id: next.id, force: next.asked) }
                self.startNext()
            }
        }
    }

    private func cancelChecks() {
        running?.request.cancel()
        if let running, let index = states.firstIndex(where: { $0.id == running.id }) { states[index].attempted = nil }
        running = nil
        waiting.removeAll()
        for index in states.indices { states[index].checking = false }
    }

    private func syncTimer() {
        guard visible, isEnabled, !states.isEmpty else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func read(_ profile: ClaudeAccountProfile, _ request: AgentClaudeServer.Request) -> Check {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return check(profile, home: home) {
            guard let executable = AgentClaudeServer.executable(home: home,
                                                                searchPath: ProcessInfo.processInfo.environment["PATH"]) else {
                return .failure(.missing)
            }
            var environment = AgentCodexServer.environment(for: executable, searchPath: nil)
            environment["PATH"] = AgentClaudeServer.searchPath(after: environment["PATH"] ?? "", home: home)
            return request.run(executable, home: home, environment: environment, profile: profile)
        }
    }

    /// Runs `ask` between two reads of the profile, so a check that started
    /// under another login is known as one.
    static func check(_ profile: ClaudeAccountProfile, home: URL,
                      ask: () -> Result<AgentClaudeServer.Summary, AgentClaudeServer.Failure>) -> Check {
        let started = profile.read(home: home).identity
        let result = ask()
        let metadata = profile.read(home: home)
        return Check(metadata: metadata, result: result, switched: metadata.identity != started)
    }
}
