// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

struct ClaudeExtraAccountState: Equatable, Identifiable {
    var profile: ClaudeAccountProfile
    var identity: ClaudeAccountProfile.Identity?
    var limits: AgentLimits?
    var plan: String?
    /// Waiting for its turn or being checked.
    var checking = false
    var failure: AgentClaudeServer.Failure?
    var attempted: Date?
    var id: String { profile.id }

    /// An expired window is unknown, not a freshly replenished allowance.
    func currentLimits(at now: Date) -> AgentLimits? {
        guard var limits else { return nil }
        limits.windows.removeAll { $0.resetsAt.map { $0 <= now } ?? false }
        return limits.windows.isEmpty ? nil : limits
    }

    func isDue(at now: Date) -> Bool {
        guard let attempted else { return true }
        return now.timeIntervalSince(attempted) >= AgentClaudeServer.interval(after: failure, pageVisible: true)
    }

    /// The identifier the account's own profile gives it, the same one the
    /// signed-out memory is keyed by.
    var accountKey: String? { identity.flatMap { $0.account ?? $0.email } }
    var label: String? { identity.flatMap { $0.email ?? $0.account } }
}

/// The Claude folders the person added beside the one the island follows, each
/// with a limits card of its own, so two logins show together. Their limits
/// are checked one folder at a time, only while the AI page shows them and they
/// are due, in memory only, and never while the island is away or Claude is off.
final class ClaudeExtraAccountsService: ObservableObject {
    static let shared = ClaudeExtraAccountsService()
    static let maximum = 6

    @Published private(set) var states: [ClaudeExtraAccountState] = []
    private(set) var timer: Timer?

    private let queue = DispatchQueue(label: "com.vorssaint.claude-extra-accounts", qos: .utility)
    private let defaults: UserDefaults
    private let memory: AgentAccountMemory
    private var running: (id: String, request: AgentClaudeServer.Request)?
    private var waiting: [(id: String, asked: Bool)] = []
    private var visible = false

    init(defaults: UserDefaults = .standard, memory: AgentAccountMemory = .shared) {
        self.defaults = defaults
        self.memory = memory
    }

    var isEnabled: Bool {
        NotchAgentSupport.isEnabled(in: defaults) && NotchAgentSupport.providers().contains(.claude)
    }

    // MARK: Saved folders

    static func decode(_ value: String) -> [ClaudeAccountProfile] {
        guard value.utf8.count <= 64 * 1024,
              let paths = try? JSONDecoder().decode([String].self, from: Data(value.utf8)) else { return [] }
        var seen = Set<String>()
        return paths.prefix(maximum).filter { $0.hasPrefix("/") && seen.insert($0).inserted }
            .map { ClaudeAccountProfile(directory: $0) }
    }

    static func encode(_ profiles: [ClaudeAccountProfile]) -> String {
        (try? JSONEncoder().encode(profiles.map(\.directory))).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// Folders to check: the saved ones, then every other signed-in login found
    /// in the usual places, unless the person removed it. Never the default
    /// login or the folder the island already follows, which have their cards,
    /// and never one login twice. Read again while the page shows, so a login
    /// added, switched or signed out changes the card without a visit to Settings.
    func wanted(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [ClaudeAccountProfile] {
        let followed = ClaudeAccountProfile.selected(in: defaults)
        let saved = Self.decode(defaults.string(forKey: DefaultsKey.notchAgentsClaudeExtraProfiles) ?? "")
            .filter { !$0.isDefault && $0 != followed }
        guard defaults.bool(forKey: DefaultsKey.notchAgentsClaudeFindAccounts) else { return saved }
        let hidden = Set(Self.decode(defaults.string(forKey: DefaultsKey.notchAgentsClaudeHiddenProfiles) ?? "").map(\.directory))
        let usual = ClaudeAccountProfile().configurationURL(home: home).standardizedFileURL.path
        func key(_ profile: ClaudeAccountProfile) -> String? {
            profile.read(home: home).identity.flatMap { $0.account ?? $0.email }
        }
        var logins = Set(([followed] + saved).compactMap(key))
        var result = saved
        for profile in ClaudeAccountProfile.discover(home: home) where result.count < Self.maximum {
            guard !result.contains(profile), profile != followed, !hidden.contains(profile.directory),
                  URL(fileURLWithPath: profile.directory).standardizedFileURL.path != usual,
                  let login = key(profile), logins.insert(login).inserted else { continue }
            result.append(profile)
        }
        return result
    }

    /// Takes a folder off the page: a saved one is forgotten, a found one is
    /// not shown again until the person looks for folders.
    func remove(_ profile: ClaudeAccountProfile) {
        let saved = Self.decode(defaults.string(forKey: DefaultsKey.notchAgentsClaudeExtraProfiles) ?? "")
        defaults.set(Self.encode(saved.filter { $0 != profile }), forKey: DefaultsKey.notchAgentsClaudeExtraProfiles)
        let hidden = Self.decode(defaults.string(forKey: DefaultsKey.notchAgentsClaudeHiddenProfiles) ?? "")
        if !hidden.contains(profile) {
            defaults.set(Self.encode(hidden + [profile]), forKey: DefaultsKey.notchAgentsClaudeHiddenProfiles)
        }
        synchronize()
    }

    // MARK: Lifecycle

    func synchronize() {
        if !isEnabled { cancelChecks() }
        let wanted = wanted()
        if states.map(\.profile) != wanted {
            let previous = states
            states = wanted.map { profile in
                previous.first(where: { $0.id == profile.id }) ?? ClaudeExtraAccountState(profile: profile)
            }
            let kept = Set(states.filter(\.checking).map(\.id))
            waiting.removeAll { !kept.contains($0.id) }
            if let running, !kept.contains(running.id) {
                running.request.cancel()
                self.running = nil
                startNext()
            }
        }
        syncTimer()
        if visible { refresh() }
    }

    func pageDidAppear(preview: Bool = false) {
        if !preview { visible = true }
        synchronize()
    }

    func pageDidDisappear() {
        visible = false
        syncTimer()
        let dropped = Set(waiting.filter { !$0.asked }.map(\.id))
        guard !dropped.isEmpty else { return }
        waiting.removeAll { !$0.asked }
        for index in states.indices where dropped.contains(states[index].id) { states[index].checking = false }
    }

    func pause() {
        visible = false
        cancelChecks()
        syncTimer()
    }

    func refresh(id: String? = nil, force: Bool = false, now: Date = Date()) {
        guard isEnabled, visible || force else { return }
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

    /// The accounts signed in right now across the folders, so the memory
    /// never shows one of them twice.
    var activeKeys: Set<String> { Set(states.compactMap(\.accountKey)) }

    // MARK: Checks

    private func startNext() {
        guard running == nil, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        guard let index = states.firstIndex(where: { $0.id == next.id }) else { return startNext() }
        let profile = states[index].profile
        states[index].attempted = Date()
        let request = AgentClaudeServer.Request()
        running = (next.id, request)
        queue.async { [weak self] in
            let home = FileManager.default.homeDirectoryForCurrentUser
            let result: Result<AgentClaudeServer.Summary, AgentClaudeServer.Failure>
            if let executable = AgentClaudeServer.executable(home: home, searchPath: ProcessInfo.processInfo.environment["PATH"]) {
                var environment = AgentCodexServer.environment(for: executable, searchPath: nil)
                environment["PATH"] = AgentClaudeServer.searchPath(after: environment["PATH"] ?? "", home: home)
                result = request.run(executable, home: home, environment: environment, profile: profile)
            } else { result = .failure(.missing) }
            let reading = profile.read(home: home)
            DispatchQueue.main.async {
                guard let self, self.running?.request === request else { return }
                self.running = nil
                self.finish(profile, result, reading: reading)
                self.startNext()
            }
        }
    }

    private func finish(_ profile: ClaudeAccountProfile, _ result: Result<AgentClaudeServer.Summary, AgentClaudeServer.Failure>,
                        reading: ClaudeAccountProfile.Reading) {
        guard let index = states.firstIndex(where: { $0.id == profile.id }) else { return }
        var state = states[index]
        state.checking = false
        switch result {
        case .success(let summary):
            // Another login behind the same folder: the one that left is kept.
            if let identity = summary.identity, state.identity != nil, state.identity != identity { archive(state) }
            state.identity = summary.identity ?? reading.identity
            state.limits = summary.limits
            state.plan = reading.plan?.name
            state.failure = nil
        case .failure(let failure):
            // Signed out, or replaced by another login: the one that left is kept.
            let left = state.identity != nil && (failure == .needsSignIn || reading.identity != state.identity)
            if left {
                archive(state)
                state.limits = nil
                state.plan = nil
            }
            if left || state.identity == nil { state.identity = reading.identity }
            state.failure = failure
        }
        states[index] = state
    }

    /// The account leaving a folder goes to the memory with what was known.
    private func archive(_ state: ClaudeExtraAccountState) {
        guard let key = state.accountKey, let label = state.label else { return }
        memory.remember(provider: .claude, id: key, label: label, plan: state.plan, limits: state.limits)
    }

    private func cancelChecks() {
        guard running != nil || !waiting.isEmpty else { return }
        if let running {
            running.request.cancel()
            if let index = states.firstIndex(where: { $0.id == running.id }) { states[index].attempted = nil }
        }
        running = nil
        waiting.removeAll()
        for index in states.indices where states[index].checking { states[index].checking = false }
    }

    private func syncTimer() {
        // With finding on, the page keeps looking even before a second login exists.
        let looking = !states.isEmpty || defaults.bool(forKey: DefaultsKey.notchAgentsClaudeFindAccounts)
        guard visible, isEnabled, looking else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        // Each tick reads the folders again, then asks the ones that are due.
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.synchronize() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
