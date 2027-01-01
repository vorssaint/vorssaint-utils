// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// One opt-in key, memory-only readings and page-owned polling. The
/// provider-monitoring approach draws on NotchyLimit; presentation is native
/// to Vorssaint. https://github.com/I-N-SILVA/NOTCHYLIMIT
final class OpenRouterBudgetService: ObservableObject {
    static let shared = OpenRouterBudgetService()
    @Published private(set) var connected = false
    @Published private(set) var reading: OpenRouterBudgetReading?
    @Published private(set) var checking = false
    @Published private(set) var connecting = false
    @Published private(set) var failure: OpenRouterBudgetError?

    private let credentials: OpenRouterBudgetCredentialStore
    private let reader: (String) async throws -> OpenRouterBudgetReading
    private let eligible: () -> Bool
    private var key: String?
    private var task: Task<Void, Never>?
    private var generation = 0
    private(set) var timer: Timer?
    private var visible = false
    private var attempted: Date?
    private var failures = 0
    private var retryAfter: TimeInterval = 300

    init(credentials: OpenRouterBudgetCredentialStore = OpenRouterBudgetKeychain(),
         eligible: @escaping () -> Bool = {
             NotchAgentSupport.isEnabled() && !NotchAgentSupport.hiddenCards().contains(.limits)
         }, reader: @escaping (String) async throws -> OpenRouterBudgetReading = { try await OpenRouterBudgetReader.fetch(key: $0) }) {
        self.credentials = credentials
        self.eligible = eligible
        self.reader = reader
        // A stored item is the connection record. No key or reference enters
        // UserDefaults, settings exports or the agent usage archive.
        do {
            key = try credentials.load()
            connected = key != nil
        } catch { failure = .storage }
    }

    var isEnabled: Bool { eligible() }
    var showsCard: Bool { connected && eligible() }

    func pageDidAppear(preview: Bool = false) {
        guard !preview else { return }
        visible = true
        synchronize()
    }

    func synchronize() {
        guard eligible() else { stopRequests(); return }
        guard visible, connected else { return }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
        }
        refresh()
    }

    func pause() {
        visible = false
        stopRequests()
    }

    /// Eligibility can change while the AI page stays mounted. Stop work
    /// without forgetting that page, so showing Limits resumes its polling.
    private func stopRequests() {
        timer?.invalidate(); timer = nil
        cancel()
    }

    func cancelConnection() {
        if connecting { cancel() }
    }

    private func cancel() {
        if checking { attempted = nil }
        generation += 1
        task?.cancel(); task = nil
        checking = false
        connecting = false
    }

    func connect(_ rawKey: String) {
        guard eligible() else { return }
        guard let key = OpenRouterBudgetReader.normalizedKey(rawKey) else { failure = .invalidKey; return }
        begin(key: key, saving: true)
    }

    func disconnect() {
        cancel()
        do { try credentials.delete() }
        catch { failure = .storage; return }
        timer?.invalidate(); timer = nil
        key = nil
        connected = false
        reading = nil
        failure = nil
        attempted = nil
        failures = 0
    }

    func refresh(force: Bool = false, now: Date = Date()) {
        guard eligible(), connected, visible, task == nil, let key else { return }
        // A reset asks for a new reading, never replenishes one locally.
        let renewed = reading?.resetsAt.map { $0 > (reading?.observedAt ?? now) && $0 <= now } ?? false
        let interval = renewed && failures == 0 ? 60 : retryAfter
        guard force || attempted.map({ now.timeIntervalSince($0) >= interval }) ?? true else { return }
        begin(key: key, saving: false)
    }

    private func begin(key candidate: String, saving: Bool) {
        cancel()
        let token = generation
        checking = true
        connecting = saving
        failure = nil
        attempted = Date()
        task = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.generation == token else { return }
            guard self.eligible() else { self.stopRequests(); return }
            do {
                let value = try await self.reader(candidate)
                guard !Task.isCancelled, self.generation == token else { return }
                guard self.eligible() else { self.stopRequests(); return }
                if saving {
                    do { try self.credentials.save(candidate) }
                    catch { throw OpenRouterBudgetError.storage }
                    self.key = candidate
                    self.connected = true
                }
                self.reading = value
                self.failure = nil
                self.failures = 0
                self.retryAfter = 300
            } catch {
                guard !Task.isCancelled, self.generation == token else { return }
                let failure = error as? OpenRouterBudgetError ?? .unavailable
                self.failure = failure
                self.failures = min(4, self.failures + 1)
                if case .rateLimited(let delay) = failure { self.retryAfter = delay }
                else { self.retryAfter = min(1800, 300 * pow(2, Double(self.failures - 1))) }
            }
            guard self.generation == token else { return }
            self.task = nil
            self.checking = false
            self.connecting = false
            if self.visible { self.synchronize() }
        }
    }
}
