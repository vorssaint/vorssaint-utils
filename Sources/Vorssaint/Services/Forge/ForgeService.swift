// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation

/// A notice-worthy change and the account it happened on.
struct ForgeNotice: Equatable {
    let account: ForgeAccount
    let event: ForgeEvent
}

/// A browser sign-in under way: the code to approve, then the account it gave.
struct ForgeSignIn: Equatable {
    enum Stage: Equatable {
        case starting
        case waiting(ForgeDeviceFlow.Authorization)
        case verifying
        case failed(ForgeFailure)
        case finished(ForgeAccount)
    }

    let provider: ForgeProvider
    let host: String
    var stage: Stage
}

/// Whether a host's command-line tool can lend its sign-in.
enum ForgeCLIStatus: Equatable {
    case checking, missing, signedOut
    case ready(login: String)
}

/// Follows the accounts the person added: reads each one on its own
/// schedule while the Git section shows, faster while its page is open,
/// and says what changed between readings. Credentials never leave the
/// Keychain except in requests to the account's own host.
final class ForgeService: ObservableObject {
    static let shared = ForgeService()

    struct AccountState: Equatable {
        var data: ForgeAccountData?
        var refreshing = false
        var failure: ForgeFailure?
        var attempted: Date?
        /// Read only while all time shows; see `NotchForgeSupport.historyIsDue`.
        var history: ForgeHistory?
        var historyRefreshing = false
        var historyFailure: ForgeFailure?
        var historyAttempted: Date?
    }

    @Published private(set) var accounts: [ForgeAccount]
    @Published private(set) var states: [String: AccountState] = [:]
    @Published private(set) var signIn: ForgeSignIn?
    let events = PassthroughSubject<ForgeNotice, Never>()

    /// The timer only looks for accounts that are due; each account's own
    /// interval decides when it is read.
    private static let tick: TimeInterval = 30
    /// At most this many notices from one reading: a backlog arriving at
    /// once is not news worth a parade.
    private static let noticesPerRefresh = 3

    private let store: ForgeSecretStore
    private let transport: ForgeTransport
    private let defaults: UserDefaults
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private(set) var running = false
    private var pageVisible = false
    private var tasks: [String: Task<Void, Never>] = [:]
    private var historyTasks: [String: Task<Void, Never>] = [:]
    private var signInTask: Task<Void, Never>?
    /// Read from the Keychain once, then kept for the session.
    private var credentials: [String: ForgeCredential] = [:]

    init(store: ForgeSecretStore = ForgeKeychain.shared, transport: ForgeTransport = ForgeURLSessionTransport.shared,
         defaults: UserDefaults = .standard) {
        self.store = store
        self.transport = transport
        self.defaults = defaults
        accounts = NotchForgeSupport.accounts(in: defaults)
    }

    // MARK: Reading

    /// What the page shows: each account's last reading, with its history,
    /// in account order.
    var readings: [ForgeAccountData] {
        accounts.compactMap { account in
            guard let state = states[account.id], var data = state.data else { return nil }
            data.history = state.history
            return data
        }
    }

    /// Every account has been tried at least once.
    var loaded: Bool { accounts.allSatisfy { states[$0.id]?.data != nil || states[$0.id]?.failure != nil } }

    var refreshing: Bool { states.values.contains { $0.refreshing || $0.historyRefreshing } }

    /// An account that was read is still waiting for its first history.
    var historyPending: Bool {
        accounts.contains { account in
            guard let state = states[account.id], state.data != nil else { return false }
            return state.history == nil && state.historyFailure == nil
        }
    }

    /// Why an account's history could not be read, while none was.
    var historyFailure: (account: ForgeAccount, failure: ForgeFailure)? {
        for account in accounts {
            if let state = states[account.id], state.history == nil, let failure = state.historyFailure {
                return (account, failure)
            }
        }
        return nil
    }

    func syncWithPreferences() {
        guard NotchForgeSupport.isEnabled(in: defaults) else { stop(); return }
        if !running {
            running = true
            let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in self?.refresh() }
            timer.tolerance = 10
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                // The network takes a moment to come back after sleep.
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self?.refresh() }
            }
        }
        refresh()
    }

    func stop() {
        guard running else { return }
        running = false
        pageVisible = false
        timer?.invalidate()
        timer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        historyTasks.values.forEach { $0.cancel() }
        historyTasks = [:]
        for id in states.keys {
            states[id]?.refreshing = false
            states[id]?.historyRefreshing = false
        }
    }

    func pageDidAppear(preview: Bool = false) {
        if !preview { pageVisible = true }
        refresh()
    }

    func pageDidDisappear() {
        pageVisible = false
    }

    /// A longer period may need commits from further back than were read,
    /// and all time its history.
    func periodDidChange(_ period: ForgePeriod) {
        guard running else { return }
        let start = NotchForgeSupport.commitWindow(for: period).start(now: Date())
        for account in accounts where (states[account.id]?.data?.commitsSince ?? .distantPast) > start {
            refresh(account)
        }
        refreshHistories(force: false)
    }

    /// Reads every account that is due, or all of them when forced.
    func refresh(force: Bool = false) {
        guard running else { return }
        let now = Date()
        for account in accounts where force || isDue(account, now: now) { refresh(account) }
        refreshHistories(force: force)
    }

    /// Histories are read only while all time shows. A forced refresh also
    /// retries one that failed or that the host was still counting; one
    /// that is merely incomplete would come back the same.
    private func refreshHistories(force: Bool) {
        guard NotchForgeSupport.period(in: defaults) == .all else { return }
        let now = Date()
        for account in accounts where historyTasks[account.id] == nil {
            guard let state = states[account.id], state.data != nil, state.failure?.needsSignIn != true else { continue }
            if case .rateLimited(let until)? = state.historyFailure, let until, until > now { continue }
            let retry = force && (state.historyFailure != nil || state.history?.counting == true)
            if retry || NotchForgeSupport.historyIsDue(state.history, attempted: state.historyAttempted,
                                                       failed: state.historyFailure != nil, now: now) {
                refreshHistory(account)
            }
        }
    }

    private func refreshHistory(_ account: ForgeAccount) {
        guard historyTasks[account.id] == nil, states[account.id] != nil else { return }
        states[account.id]?.historyRefreshing = true
        states[account.id]?.historyAttempted = Date()
        let options = ForgeFetchOptions(now: Date(), commitWindow: .month)
        let client = ForgeClients.client(for: account.provider, transport: transport)
        historyTasks[account.id] = Task { @MainActor [weak self] in
            guard let self else { return }
            let result: Result<ForgeHistory, ForgeFailure>
            do {
                let token = try await self.token(for: account)
                result = .success(try await client.history(account, token: token, options: options))
            } catch let failure as ForgeFailure {
                result = .failure(failure)
            } catch {
                result = .failure(.unreachable)
            }
            guard !Task.isCancelled else { return }
            self.historyTasks[account.id] = nil
            guard self.accounts.contains(where: { $0.id == account.id }), self.states[account.id] != nil else { return }
            self.states[account.id]?.historyRefreshing = false
            switch result {
            case .success(let history):
                self.states[account.id]?.history = history
                self.states[account.id]?.historyFailure = nil
            case .failure(let failure):
                if failure.needsSignIn { self.credentials[account.id] = nil }
                self.states[account.id]?.historyFailure = failure
            }
        }
    }

    func refresh(accountID: String) {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return }
        refresh(account)
    }

    private func isDue(_ account: ForgeAccount, now: Date) -> Bool {
        guard tasks[account.id] == nil else { return false }
        let state = states[account.id]
        if case .rateLimited(let until)? = state?.failure, let until, until > now { return false }
        // A refused sign-in waits for a new one, or for a deliberate retry.
        if state?.failure?.needsSignIn == true { return false }
        guard let attempted = state?.attempted else { return true }
        let interval = pageVisible ? NotchForgeSupport.pageFreshness : NotchForgeSupport.refreshInterval(in: defaults)
        return now.timeIntervalSince(attempted) >= interval
    }

    private func refresh(_ account: ForgeAccount) {
        guard tasks[account.id] == nil else { return }
        var state = states[account.id] ?? AccountState()
        state.refreshing = true
        state.attempted = Date()
        states[account.id] = state
        let options = ForgeFetchOptions(now: Date(), commitWindow: NotchForgeSupport.commitWindow(
            for: NotchForgeSupport.period(in: defaults)))
        let client = ForgeClients.client(for: account.provider, transport: transport)
        tasks[account.id] = Task { @MainActor [weak self] in
            guard let self else { return }
            let result: Result<ForgeAccountData, ForgeFailure>
            do {
                let token = try await self.token(for: account)
                result = .success(try await client.fetch(account, token: token, options: options))
            } catch let failure as ForgeFailure {
                result = .failure(failure)
            } catch {
                result = .failure(.unreachable)
            }
            guard !Task.isCancelled else { return }
            self.finish(account, result)
        }
    }

    private func finish(_ account: ForgeAccount, _ result: Result<ForgeAccountData, ForgeFailure>) {
        tasks[account.id] = nil
        // An account removed while it was read leaves nothing behind.
        guard accounts.contains(where: { $0.id == account.id }) else { states[account.id] = nil; return }
        var state = states[account.id] ?? AccountState()
        state.refreshing = false
        switch result {
        case .success(let data):
            let events = ForgeSummary.events(from: state.data, to: data)
            let first = state.data == nil
            state.data = data
            state.failure = nil
            states[account.id] = state
            keepProfile(account, data.profile)
            publish(events, for: account)
            // A history waits for the first reading, whose window it joins.
            if first { refreshHistories(force: false) }
        case .failure(let failure):
            let lostAccess = failure.needsSignIn && state.failure?.needsSignIn != true && state.data != nil
            if failure.needsSignIn { credentials[account.id] = nil }
            state.failure = failure
            states[account.id] = state
            if lostAccess { publish([.signedOut(account)], for: account) }
        }
    }

    private func publish(_ events: [ForgeEvent], for account: ForgeAccount) {
        guard running else { return }
        for event in events.filter({ NotchForgeSupport.alerts($0.kind, in: defaults) }).prefix(Self.noticesPerRefresh) {
            self.events.send(ForgeNotice(account: account, event: event))
        }
    }

    /// A renamed account or a new picture follows it into Settings.
    private func keepProfile(_ account: ForgeAccount, _ profile: ForgeProfile) {
        guard account.name != profile.name || account.avatarURL != profile.avatarURL,
              let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        var updated = accounts
        updated[index].name = profile.name
        updated[index].avatarURL = profile.avatarURL
        save(updated)
    }

    // MARK: Credentials

    /// On the main actor, like everything else that touches the cache.
    @MainActor
    private func token(for account: ForgeAccount) async throws -> String {
        switch account.method {
        case .cli:
            guard let cli = account.provider.cli else { throw ForgeFailure.cliMissing }
            let host = account.host
            return try await Task.detached(priority: .utility) { ForgeCLIToken.token(cli, host: host) }.value.get()
        case .browser, .token:
            var credential: ForgeCredential
            if let cached = credentials[account.id] {
                credential = cached
            } else {
                let store = store, id = account.id
                guard let read = await Task.detached(priority: .utility, operation: {
                    ForgeCredentials.read(id, store: store)
                }).value else { throw ForgeFailure.missingCredential }
                credential = read
            }
            if credential.isExpired(at: Date()) {
                guard let clientID = NotchForgeSupport.clientID(for: account.provider, host: account.host, in: defaults)
                else { throw ForgeFailure.signedOut }
                credential = try await ForgeDeviceFlow(endpoints: account.provider.deviceEndpoints(host: account.host),
                                                       clientID: clientID, scopes: account.provider.scopes,
                                                       transport: transport).refresh(credential)
                guard ForgeCredentials.save(credential, for: account.id, store: store) else { throw ForgeFailure.keychain }
            }
            credentials[account.id] = credential
            return credential.accessToken
        }
    }

    // MARK: Accounts

    private func save(_ accounts: [ForgeAccount]) {
        self.accounts = accounts
        defaults.set(ForgeAccountList.encode(accounts), forKey: DefaultsKey.notchForgeAccounts)
    }

    func remove(_ account: ForgeAccount) {
        tasks[account.id]?.cancel()
        tasks[account.id] = nil
        historyTasks[account.id]?.cancel()
        historyTasks[account.id] = nil
        store.delete(account.id)
        credentials[account.id] = nil
        states[account.id] = nil
        save(accounts.filter { $0.id != account.id })
    }

    /// Checks a credential with the host, then keeps the account it belongs
    /// to, replacing that account's earlier sign-in.
    @MainActor
    private func add(provider: ForgeProvider, host: String, method: ForgeSignInMethod, token: String,
                     credential: ForgeCredential?) async throws -> ForgeAccount {
        let profile = try await ForgeClients.client(for: provider, transport: transport).profile(host: host, token: token)
        let account = ForgeAccount(provider: provider, host: host, login: profile.login, name: profile.name,
                                   avatarURL: profile.avatarURL, method: method)
        tasks[account.id]?.cancel()
        tasks[account.id] = nil
        historyTasks[account.id]?.cancel()
        historyTasks[account.id] = nil
        if let credential {
            guard ForgeCredentials.save(credential, for: account.id, store: store) else { throw ForgeFailure.keychain }
            credentials[account.id] = credential
        } else {
            // A borrowed sign-in keeps nothing; an earlier own one goes.
            store.delete(account.id)
            credentials[account.id] = nil
        }
        states[account.id] = AccountState()
        save(ForgeAccountList.adding(account, to: accounts))
        if running { refresh(account) }
        return account
    }

    /// A pasted personal token, checked before it is kept. nil when it was.
    @MainActor
    func addToken(_ text: String, provider: ForgeProvider, host: String) async -> ForgeFailure? {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ForgeCLIToken.plausible(token) else { return .signedOut }
        do {
            _ = try await add(provider: provider, host: host, method: .token, token: token,
                              credential: ForgeCredential(accessToken: token, scopes: []))
            return nil
        } catch let failure as ForgeFailure {
            return failure
        } catch {
            return .unreachable
        }
    }

    /// The command-line tool's sign-in, borrowed. nil when it worked.
    @MainActor
    func addCLI(provider: ForgeProvider, host: String) async -> ForgeFailure? {
        guard let cli = provider.cli else { return .cliMissing }
        do {
            let token = try await Task.detached(priority: .userInitiated) { ForgeCLIToken.token(cli, host: host) }.value.get()
            _ = try await add(provider: provider, host: host, method: .cli, token: token, credential: nil)
            return nil
        } catch let failure as ForgeFailure {
            return failure
        } catch {
            return .unreachable
        }
    }

    /// Whether the tool is there and signed in to `host`, and as whom.
    @MainActor
    func cliStatus(provider: ForgeProvider, host: String) async -> ForgeCLIStatus {
        guard let cli = provider.cli else { return .missing }
        let result = await Task.detached(priority: .userInitiated) { ForgeCLIToken.token(cli, host: host) }.value
        switch result {
        case .failure(.cliMissing): return .missing
        case .failure: return .signedOut
        case .success(let token):
            let client = ForgeClients.client(for: provider, transport: transport)
            guard let profile = try? await client.profile(host: host, token: token) else { return .signedOut }
            return .ready(login: profile.login)
        }
    }

    // MARK: Browser sign-in

    func beginBrowserSignIn(provider: ForgeProvider, host: String) {
        cancelSignIn()
        guard let clientID = NotchForgeSupport.clientID(for: provider, host: host, in: defaults) else {
            signIn = ForgeSignIn(provider: provider, host: host, stage: .failed(.noClientID))
            return
        }
        let flow = ForgeDeviceFlow(endpoints: provider.deviceEndpoints(host: host), clientID: clientID,
                                   scopes: provider.scopes, transport: transport)
        signIn = ForgeSignIn(provider: provider, host: host, stage: .starting)
        signInTask = Task { @MainActor [weak self] in
            do {
                var authorization = try await flow.start()
                guard !Task.isCancelled else { return }
                self?.signIn?.stage = .waiting(authorization)
                while true {
                    try await Task.sleep(nanoseconds: UInt64(authorization.interval * 1_000_000_000))
                    guard Date() < authorization.expires else { throw ForgeFailure.expired }
                    switch try await flow.poll(authorization) {
                    case .pending: continue
                    case .slowDown:
                        authorization.interval += 5
                    case .granted(let credential):
                        guard let self, !Task.isCancelled else { return }
                        self.signIn?.stage = .verifying
                        let account = try await self.add(provider: provider, host: host, method: .browser,
                                                         token: credential.accessToken, credential: credential)
                        guard !Task.isCancelled else { return }
                        self.signIn?.stage = .finished(account)
                        return
                    }
                }
            } catch let failure as ForgeFailure {
                guard !Task.isCancelled else { return }
                self?.signIn?.stage = .failed(failure)
            } catch {
                guard !Task.isCancelled else { return }
                self?.signIn?.stage = .failed(.unreachable)
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        signIn = nil
    }

    // MARK: Notifications

    /// Opens what a notification is about and marks it read, as opening it
    /// on the host would.
    func open(_ notification: ForgeNotification) {
        if let url = notification.url { NSWorkspace.shared.open(url) }
        markRead(notification)
    }

    func markRead(_ notification: ForgeNotification) {
        guard let account = accounts.first(where: { $0.id == notification.account }) else { return }
        states[account.id]?.data?.notifications?.removeAll { $0.id == notification.id }
        let client = ForgeClients.client(for: account.provider, transport: transport)
        Task { @MainActor [weak self] in
            guard let self, let token = try? await self.token(for: account) else { return }
            try? await client.markRead(notification, account: account, token: token)
        }
    }

    func markAllRead() {
        let now = Date()
        for account in accounts where states[account.id]?.data?.notifications?.isEmpty == false {
            states[account.id]?.data?.notifications = []
            let client = ForgeClients.client(for: account.provider, transport: transport)
            Task { @MainActor [weak self] in
                guard let self, let token = try? await self.token(for: account) else { return }
                try? await client.markAllRead(account: account, token: token, before: now)
            }
        }
    }
}
