// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

struct AgentHubStatus: Equatable, Identifiable {
    var hub: AgentHub
    /// Nil until the hub is first asked.
    var state: AgentHubState?
    /// The hub's accounts as last listed, each with its latest reading. A hub
    /// that stops answering keeps them, so their cards can say how old they are.
    var accounts: [AgentHubAccount] = []
    /// The agents whose accounts the last listing read. Accounts of other
    /// agents keep their earlier readings.
    var readFor: Set<AgentProvider> = []
    var checking = false
    /// When the last reading began; nil until one has.
    var attempted: Date?
    var id: String { hub.id }

    /// A wrong key is never sent again on its own, since each one counts
    /// toward the hub's ban, and an insecure address never gets it; only
    /// adding the hub again asks it.
    func isDue(at now: Date) -> Bool {
        if state == .wrongKey || state == .insecure { return false }
        guard let attempted else { return true }
        let interval: TimeInterval
        switch state {
        case .wrongKey?, .insecure?: return false
        case .blocked?, .remoteDisabled?, .managementOff?: interval = AgentHubLimitsService.settledRetry
        case .ready?:
            // Only a window that renewed after its reading asks sooner.
            let renewed = accounts.contains { account in
                guard let limits = account.limits else { return false }
                return limits.windows.contains { $0.resetsAt.map { $0 > limits.observedAt && $0 <= now } ?? false }
            }
            interval = renewed ? AgentHubLimitsService.renewedInterval : AgentHubLimitsService.refreshInterval
        case .checking?, .unreachable?, .failed?, nil: interval = AgentHubLimitsService.refreshInterval
        }
        return now.timeIntervalSince(attempted) >= interval
    }
}

/// The accounts of each CLIProxyAPI hub the person added, with their limits,
/// kept in memory. Hubs are asked when the AI page shows them and they are
/// due, or when a card or Settings asks, and never while the island is away,
/// the section is off or the Limits card is hidden.
final class AgentHubLimitsService: ObservableObject {
    /// Reads a hub's accounts for the agents given.
    typealias Reader = @Sendable (AgentHub, Set<AgentProvider>) async -> AgentHubClient.Reading
    static let shared = AgentHubLimitsService()
    static let refreshInterval: TimeInterval = 5 * 60
    static let renewedInterval: TimeInterval = 60
    /// Only the person, or the hub's owner, can fix these.
    static let settledRetry: TimeInterval = 30 * 60

    @Published private(set) var hubs: [AgentHubStatus] = []
    /// Asks the due hubs again while the page shows any; nil otherwise.
    private(set) var timer: Timer?

    private let defaults: UserDefaults
    private let reader: Reader
    private let load: () -> [AgentHub]
    private let store: ([AgentHub]) -> Bool
    private var loaded = false
    private var visible = false
    private struct Running {
        let token: UUID
        let providers: Set<AgentProvider>
        /// Asked by the person, so a restart may run while the page is closed.
        let forced: Bool
        let task: Task<Void, Never>
        /// Stopped because the agents shown changed: asked again once it ends.
        var restart = false
    }

    private var running: [String: Running] = [:]
    /// A refused key whose flag could not be saved yet. Until it is, the
    /// key still is not sent, and each later sync tries the save again.
    private var refusalUnsaved = false

    init(defaults: UserDefaults = .standard,
         reader: @escaping Reader = { await AgentHubClient.read($0, providers: $1) },
         load: @escaping () -> [AgentHub] = { AgentHubStore.load() },
         store: @escaping ([AgentHub]) -> Bool = { AgentHubStore.save($0) }) {
        self.defaults = defaults
        self.reader = reader
        self.load = load
        self.store = store
    }

    /// Every hub account, whether or not its agent is on.
    var accounts: [AgentHubAccount] { hubs.flatMap(\.accounts) }

    /// Only while a hub account's card can show.
    var isEnabled: Bool {
        NotchAgentSupport.isEnabled(in: defaults) && NotchAgentSupport.showsHubAccounts(in: defaults)
    }

    func status(of account: AgentHubAccount) -> AgentHubStatus? { hubs.first { $0.id == account.hub } }

    /// Follows the saved hubs and the page's switches. Asks only what is due,
    /// and only while the page shows.
    func synchronize() {
        synchronizeLoaded()
        if !isEnabled { stopChecks() }
        // A reading for agents that were since switched on or off sends no
        // further request; once it ends, it is asked again for the agents
        // now shown. A hub last read without an agent now on is due at once.
        let shown = NotchAgentSupport.shownHubProviders(in: defaults)
        if isEnabled {
            for (id, entry) in running where entry.providers != shown {
                entry.task.cancel()
                running[id]?.restart = true
            }
            for index in hubs.indices where !hubs[index].checking && hubs[index].state?.isReady == true
                && !shown.isSubset(of: hubs[index].readFor) {
                hubs[index].attempted = nil
            }
        }
        syncTimer()
        if visible { refresh() }
    }

    /// A Settings preview shows what is known without asking.
    func pageDidAppear(preview: Bool = false) {
        if !preview { visible = true }
        synchronize()
    }

    /// A reading under way finishes, so looking at the page again does not
    /// start it over.
    func pageDidDisappear() {
        visible = false
        syncTimer()
    }

    /// The island is away, the section stops or the Limits card is hidden:
    /// nothing new starts, and a reading under way sends no further request.
    func pause() {
        visible = false
        stopChecks()
        syncTimer()
    }

    /// Asks the hubs that are due, or, when the person asks, `id` or every
    /// hub. One under way is not asked twice.
    func refresh(id: String? = nil, force: Bool = false, now: Date = Date()) {
        synchronizeLoaded()
        guard isEnabled, visible || force else { return }
        for status in hubs where id == nil || status.id == id {
            let barred = status.state == .wrongKey || status.state == .insecure
            guard !status.checking, force ? !barred : status.isDue(at: now) else { continue }
            start(status.hub, forced: force, now: now)
        }
    }

    /// Saves a hub, replacing one at the same address, and asks it at once
    /// when its cards can show. False when the file could not be written.
    @discardableResult
    func add(_ hub: AgentHub) -> Bool {
        synchronizeLoaded()
        var saved = hubs.map(\.hub)
        if let index = saved.firstIndex(where: { $0.id == hub.id }) {
            saved[index] = hub
        } else {
            guard saved.count < AgentHub.maximum else { return false }
            saved.append(hub)
        }
        guard store(saved) else { return false }
        cancel(hub.id)
        if let index = hubs.firstIndex(where: { $0.id == hub.id }) {
            hubs[index] = AgentHubStatus(hub: hub)
        } else {
            hubs.append(AgentHubStatus(hub: hub))
        }
        syncTimer()
        refresh(id: hub.id, force: true)
        return true
    }

    @discardableResult
    func remove(id: String) -> Bool {
        synchronizeLoaded()
        guard store(hubs.map(\.hub).filter { $0.id != id }) else { return false }
        cancel(id)
        hubs.removeAll { $0.id == id }
        syncTimer()
        return true
    }

    private func synchronizeLoaded() {
        if refusalUnsaved { refusalUnsaved = !store(hubs.map(\.hub)) }
        guard !loaded else { return }
        loaded = true
        hubs = load().map { hub in
            AgentHubStatus(hub: hub, state: hub.keyRefused ? .wrongKey : AgentHub.carriesKeySafely(hub.url) ? nil : .insecure)
        }
    }

    private func start(_ hub: AgentHub, forced: Bool, now: Date) {
        guard let index = hubs.firstIndex(where: { $0.hub == hub }) else { return }
        hubs[index].checking = true
        hubs[index].attempted = now
        let token = UUID()
        let read = reader
        let providers = NotchAgentSupport.shownHubProviders(in: defaults)
        let task = Task { @MainActor [weak self] in
            let reading = await read(hub, providers)
            self?.finish(hub, token: token, reading: reading)
        }
        running[hub.id] = Running(token: token, providers: providers, forced: forced, task: task)
    }

    private func finish(_ hub: AgentHub, token: UUID, reading: AgentHubClient.Reading) {
        guard let entry = running[hub.id], entry.token == token else { return }
        running[hub.id] = nil
        guard let index = hubs.firstIndex(where: { $0.id == hub.id && $0.hub.key == hub.key }) else { return }
        var status = hubs[index]
        status.checking = false
        // Stopped before it learned anything: asked again once checks can
        // run, or at once when only the agents shown changed.
        guard reading.state != .checking else {
            status.attempted = nil
            hubs[index] = status
            if entry.restart { refresh(id: hub.id, force: entry.forced) }
            return
        }
        status.state = reading.state
        if reading.state == .wrongKey, !status.hub.keyRefused {
            status.hub.keyRefused = true
            var saved = hubs.map(\.hub)
            saved[index] = status.hub
            refusalUnsaved = !store(saved)
        }
        if let fresh = reading.accounts {
            // An account whose check failed keeps its last reading, and so
            // does an account of an agent this reading left out.
            let previous = status.accounts
            let read = fresh.map { account in
                guard account.failure != nil, let old = previous.first(where: { $0.id == account.id }) else { return account }
                var kept = account
                kept.limits = old.limits
                kept.plan = account.plan ?? old.plan
                return kept
            }
            status.accounts = (read + previous.filter { !entry.providers.contains($0.provider) })
                .sorted { $0.provider != $1.provider ? $0.provider == .claude : $0.name < $1.name }
            status.readFor = entry.providers
            if case .ready = reading.state { status.state = .ready(accounts: status.accounts.count) }
        }
        hubs[index] = status
    }

    /// Drops a reading for a hub that was removed or given a new key.
    private func cancel(_ id: String) {
        running.removeValue(forKey: id)?.task.cancel()
    }

    /// Readings under way start no further request but still report what they
    /// learned: the hub may already have counted a wrong key, and the next
    /// reading must not send it again.
    private func stopChecks() {
        for id in Array(running.keys) {
            running[id]?.task.cancel()
            running[id]?.restart = false
        }
    }

    private func syncTimer() {
        guard visible, isEnabled, !hubs.isEmpty else {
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
}
