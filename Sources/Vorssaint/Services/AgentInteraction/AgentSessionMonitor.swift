// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure reducer for observed sessions. No file discovery, process inspection,
/// timers, persistence or UI side effects occur here.
struct AgentSessionMonitor {
    static let maximumSessions = 256
    static let staleInterval: TimeInterval = 24 * 60 * 60
    private var records: [AgentSessionKey: AgentSessionSnapshot] = [:]
    private var aliases: [AgentSessionKey: AgentSessionKey] = [:]
    private struct Closure {
        let date: Date
        let hadOpenCodeClient: Bool
    }
    private var closed: [AgentSessionKey: Closure] = [:]
    // The plugin buffers 16 transitions per session with a 2s helper timeout.
    // Fresh authenticated observations can resume the same ID immediately.
    static let openCodeServerGrace: TimeInterval = 35

    private var claudeRegistrations: [AgentSessionKey: ClaudeCLISession] = [:]
    private var registrationOnly: Set<AgentSessionKey> = []
    private var lastRegistrationPoll: Date?
    private struct OpenCodeDocument {
        var onlySource: Bool
        var lastRead: Date?
        var turn: OpenCodeDesktopTurn?
    }
    private var openCodeDocuments: [String: OpenCodeDocument] = [:]

    var sessions: [AgentSessionSnapshot] {
        records.values.map(withClientMetadata).sorted {
            if $0.needsAttention != $1.needsAttention { return $0.needsAttention }
            if let lhs = $0.attentionDate, let rhs = $1.attentionDate, lhs != rhs { return lhs > rhs }
            if rank($0.status) != rank($1.status) { return rank($0.status) < rank($1.status) }
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.key.id < $1.key.id
        }
    }

    func resolveKey(provider: AgentProvider, sessionID: String) -> AgentSessionKey {
        let nativeID = provider == .claude ? UUID(uuidString: sessionID)?.uuidString.lowercased() ?? sessionID : sessionID
        let key = AgentSessionKey(provider: provider, sessionID: nativeID)
        return aliases[key] ?? key
    }

    func session(provider: AgentProvider, sessionID: String) -> AgentSessionSnapshot? {
        records[resolveKey(provider: provider, sessionID: sessionID)].map(withClientMetadata)
    }

    @discardableResult
    mutating func apply(_ update: AgentSessionUpdate, now: Date = Date()) -> Bool {
        guard validID(update.sessionID), now.timeIntervalSince1970.isFinite else { return false }
        let key = resolveKey(provider: update.provider, sessionID: update.sessionID)
        registrationOnly.remove(key)
        if update.provider == .opencode, update.process?.isValid != true {
            if !update.fromOpenCodeDesktop, let closure = closed[key], closure.hadOpenCodeClient,
               now.timeIntervalSince(closure.date) < Self.openCodeServerGrace { return false }
            if var row = records[key], update.state != .ended,
               row.process != nil || (!update.fromOpenCodeDesktop && (row.fromOpenCodeDesktop || openCodeDocuments[key.sessionID] != nil)) {
                // Multiple plugins see each transition on independent queues.
                // The selected TUI owns activity, then Desktop, then a bare server.
                if update.fromOpenCodeDesktop { row.fromOpenCodeDesktop = true }
                row.recordSubagent(update.isSubagent)
                openCodeDocuments[key.sessionID]?.onlySource = false
                if let title = metadata(update.title, limit: 512), !title.isEmpty { row.title = title }
                let changed = records[key] != row
                records[key] = row
                return changed
            }
        }
        if update.state == .ended {
            if update.provider == .opencode, records[key] == nil, closed[key] != nil { return false }
            if update.provider == .opencode, var row = records[key] {
                if update.fromOpenCodeDesktop, row.process != nil {
                    row.fromOpenCodeDesktop = false
                    records[key] = row
                    return true
                }
                if let process = update.process, !update.fromOpenCodeDesktop {
                    guard row.process == process else { return false }
                    if row.fromOpenCodeDesktop {
                        detachOpenCodeTerminal(from: &row)
                        records[key] = row
                        return true
                    }
                } else if !update.fromOpenCodeDesktop, row.process != nil || row.fromOpenCodeDesktop {
                    // Disposal of an unbound server cannot revoke a verified client.
                    return false
                }
            }
            return close(key, now: now)
        }

        var row = records[key] ?? blank(key, now: now)
        let mergesExistingAlias = update.aliases.prefix(32).contains { value in
            let alias = AgentSessionKey(provider: update.provider, sessionID: value)
            return validID(value) && alias != key && records[alias] != nil
                && (aliases[alias] == nil || aliases[alias] == key)
        }
        if records[key] == nil, !mergesExistingAlias, !makeRoom() { return false }
        let attachingToDocument = update.provider == .opencode && openCodeDocuments[key.sessionID] != nil &&
            row.process == nil && !row.fromOpenCodeDesktop
        if update.provider == .opencode { openCodeDocuments[key.sessionID]?.onlySource = false }
        closed.removeValue(forKey: key)
        closed.removeValue(forKey: update.key)

        // Collapse only explicitly proven aliases. A conflicting mapping stays
        // separate rather than moving another session's alert or origin.
        for value in update.aliases.prefix(32) where validID(value) {
            let alias = AgentSessionKey(provider: update.provider, sessionID: value)
            guard alias != key, aliases[alias] == nil || aliases[alias] == key,
                  aliases[key] == nil else { continue }
            if let prior = records.removeValue(forKey: alias) { merge(prior, into: &row) }
            for linked in aliases.keys.filter({ aliases[$0] == alias }) { aliases[linked] = key }
            aliases[alias] = key
            closed.removeValue(forKey: alias)
        }

        if let title = metadata(update.title, limit: 512) { row.title = title }
        if let project = metadata(update.project, limit: 4096) { row.project = project }
        if let detail = metadata(update.detail, limit: 2048) { row.detail = detail }
        // The Desktop sidecar can also serve an attached TUI. Keep its exact
        // pane when both sources report the same native conversation.
        if update.provider == .opencode, update.fromOpenCodeDesktop { row.fromOpenCodeDesktop = true }
        if let process = update.process, process.isValid, row.process != process {
            if row.process != nil {
                // A resumed conversation may now belong to a different terminal client.
                row.origin = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")
                row.claudeBackgroundWork = false
            }
            row.process = process
            row.presence = .observed
        }
        if let origin = update.origin, origin.canFocus || !row.origin.canFocus { row.origin = origin }
        if attachingToDocument, update.state == .opened {
            // Plugin registration alone says nothing about an already observed turn.
            row.recordSubagent(update.isSubagent)
            records[key] = row
            return true
        }
        if let start = update.startedAt, start.timeIntervalSince1970.isFinite, start <= now {
            row.startedAt = min(row.startedAt, start)
        }
        row.logTurnStart = nil
        row.updatedAt = max(row.updatedAt, now)
        if row.presence == .stale { row.presence = .observed }
        let last = row.lastConfirmedPhase
        switch update.state {
        case .opened: row.phase = .idle
        case .claudeBackgroundWork:
            row.claudeBackgroundWork = true
            row.phase = .working
        case .idle where row.claudeBackgroundWork: row.phase = .working
        case .idle:
            row.phase = [.working, .waiting, .completed].contains(last) ? .completed : .idle
        case .waiting where update.permissionOnly, .codexApproval:
            // A preliminary check must not replace an already confirmed question.
            row.phase = last == .waiting ? .waiting : .working
        case .waiting: row.phase = .waiting
        case .working: row.phase = .working
        case .completed, .newCompletedTurn: row.phase = .completed
        case .unverified: row.phase = .unknown
        case .ended: break // Already handled above.
        }
        if row.phase == .completed || row.phase == .idle { row.claudeBackgroundWork = false }
        row.confirmPhase(at: now, newTurn: update.state == .newCompletedTurn)
        row.recordSubagent(update.isSubagent)
        if update.provider == .opencode && update.permissionOnly && row.phase == .working {
            // Repeated snapshots of the same request must not restart its timer.
            row.pendingPermissionSince = row.pendingPermissionSince ?? now
        } else {
            row.pendingPermissionSince = nil
        }
        records[key] = row
        boundAliases()
        return true
    }

    mutating func acknowledge(_ key: AgentSessionKey) {
        let key = resolveKey(provider: key.provider, sessionID: key.sessionID)
        records[key]?.attentionDate = nil
    }

    mutating func confirmOpenCodePermission(_ key: AgentSessionKey, requested: Date, now: Date = Date()) {
        guard key.provider == .opencode, var row = records[key],
              row.pendingPermissionSince == requested, row.phase == .working else { return }
        row.pendingPermissionSince = nil
        row.phase = .waiting
        row.confirmPhase(at: now)
        row.updatedAt = max(now, row.updatedAt)
        records[key] = row
    }

    /// Native metadata fills gaps in hook rows. A registry sample advances a
    /// hook's status only on a newer, observed transition for the same process.
    mutating func syncClaudeCLI(_ samples: [ClaudeCLISession], now: Date = Date()) {
        let prior = claudeRegistrations
        let priorPoll = lastRegistrationPoll
        lastRegistrationPoll = now
        claudeRegistrations.removeAll(keepingCapacity: true)
        for sample in samples {
            let key = resolveKey(provider: .claude, sessionID: sample.id)
            guard sample.started > (closed[key]?.date ?? .distantPast) else { continue }
            if registrationOnly.contains(key), prior[key]?.process != sample.process {
                records.removeValue(forKey: key)
                registrationOnly.remove(key)
            }
            if let row = records[key] {
                guard row.process == nil || row.process == sample.process else { continue }
                if row.origin.canFocus {
                    guard row.origin.terminal == sample.origin.terminal,
                          !AgentPromptOrigin.validTTY(row.origin.tty) || row.origin.tty == sample.origin.tty else { continue }
                }
            }
            let previous = prior[key]
            let initial = records[key] == nil
            if initial {
                guard makeRoom() else { continue }
                registrationOnly.insert(key)
            }
            var row = records[key] ?? blank(key, now: sample.started)
            row.process = sample.process
            row.presence = .verified
            let newerTransition = previous?.process == sample.process && previous?.state != sample.state
                && sample.statusDate > (previous?.statusDate ?? .distantFuture) && sample.statusDate > row.updatedAt
            if initial || newerTransition {
                let previousPhase = row.phase
                let fresh = priorPoll.map { now.timeIntervalSince($0) < 15 && sample.statusDate >= $0.addingTimeInterval(-1) } ?? false
                switch sample.state {
                case .working: row.phase = .working
                case .waiting: row.phase = .waiting
                case .idle where row.claudeBackgroundWork:
                    // The registry goes idle even when a monitor is still running.
                    row.phase = .working
                case .idle:
                    // Stop may already have confirmed and dated this same turn.
                    if row.phase != .completed {
                        row.phase = !initial && fresh && (previous?.state == .working || previous?.state == .waiting)
                            && (row.phase == .working || row.phase == .waiting) ? .completed : .idle
                    }
                default:
                    if registrationOnly.contains(key) { row.phase = .unknown }
                }
                row.confirmPhase(at: sample.statusDate)
                if row.phase != previousPhase { row.updatedAt = max(row.updatedAt, sample.statusDate) }
            }
            if registrationOnly.contains(key) { row.updatedAt = max(row.updatedAt, sample.updated) }
            records[key] = row
            claudeRegistrations[key] = sample
        }
        // Claude can switch conversations inside an existing process. Its new
        // UUID retires that process's old registration even if hooks saw it.
        for (oldKey, old) in prior where claudeRegistrations[oldKey] == nil
            && records[oldKey]?.process == old.process && samples.contains(where: { $0.process == old.process && $0.id != old.id }) {
            records.removeValue(forKey: oldKey)
            registrationOnly.remove(oldKey)
        }
        for key in registrationOnly.subtracting(claudeRegistrations.keys) {
            records.removeValue(forKey: key)
            registrationOnly.remove(key)
        }
    }

    private func withClientMetadata(_ row: AgentSessionSnapshot) -> AgentSessionSnapshot {
        if row.provider == .opencode, let document = openCodeDocuments[row.sessionID] {
            var result = row
            result.fromOpenCodeDesktop = true
            // An idle client may have attached after the last stored turn ended.
            if row.lastConfirmedPhase == .idle, row.finishedAt == nil {
                result.finishedAt = document.turn?.completed
            }
            return result
        }
        guard let sample = claudeRegistrations[row.key], sample.process == row.process else { return row }
        var result = row
        if result.title.isEmpty { result.title = metadata(sample.title, limit: 512) ?? "" }
        if result.project.isEmpty { result.project = metadata(sample.project, limit: 4096) ?? "" }
        if !result.origin.canFocus { result.origin = sample.origin }
        return result
    }

    /// AX enrolls exact displayed IDs. When no plugin owns the row, compare
    /// their latest parent turn across polls. Opening an old document is silent.
    mutating func syncOpenCodeDocuments(_ ids: Set<String>, metadata: [String: OpenCodeDesktopSessionMetadata],
                                        complete: Bool, now: Date = Date()) {
        if complete {
            for id in Set(openCodeDocuments.keys).subtracting(ids) {
                if openCodeDocuments.removeValue(forKey: id)?.onlySource == true {
                    records.removeValue(forKey: .init(provider: .opencode, sessionID: id))
                }
            }
        }
        for id in ids.sorted().prefix(Self.maximumSessions) where OpenCodeDesktopJump.validID(id) {
            let key = AgentSessionKey(provider: .opencode, sessionID: id)
            let initial = records[key] == nil
            if initial, !makeRoom() { continue }
            var row = records[key] ?? blank(key, now: now)
            var document = openCodeDocuments[id] ?? OpenCodeDocument(onlySource: initial)
            defer {
                row.recordSubagent(metadata[id]?.isSubagent == true)
                openCodeDocuments[id] = document
                records[key] = row
            }
            guard let sample = metadata[id] else {
                if row.process == nil, !row.fromOpenCodeDesktop { row.phase = .unknown }
                continue
            }
            if let title = self.metadata(sample.title, limit: 512), !title.isEmpty,
               row.title.isEmpty || document.onlySource { row.title = title }
            let previousRead = document.lastRead
            document.lastRead = now
            guard let turn = sample.turn else {
                if row.process == nil, !row.fromOpenCodeDesktop { row.phase = .unknown }
                continue
            }
            let previous = document.turn
            if let previous, turn.started < previous.started { continue }
            document.turn = turn
            guard row.process == nil, !row.fromOpenCodeDesktop else { continue }
            let phase: AgentSessionStatus = turn.interrupted ? .idle : turn.completed == nil ? .working : .completed
            let newTurn = previous?.messageID != turn.messageID
            let changed = newTurn || phase != row.lastConfirmedPhase
            guard changed else { row.phase = phase; continue }
            row.phase = phase
            row.lastConfirmedPhase = phase
            row.finishedAt = turn.completed
            row.updatedAt = turn.completed ?? turn.started
            if document.onlySource && previous == nil { row.startedAt = min(turn.started, now) }
            let sawStart = previous?.messageID == turn.messageID && previous?.completed == nil
            let beganBetweenPolls = previousRead.map { turn.started >= $0 } == true && newTurn
            row.attentionDate = phase == .completed && (sawStart || beganBetweenPolls) ? turn.completed : nil
        }
    }

    /// Hooks and shared-server updates own their rows as soon as they arrive.
    /// The usage reader can fill a missing thread and retire its own working
    /// indicator when the log goes quiet, without guessing that a task finished.
    mutating func syncCodexLogTurns(_ turns: [String: CodexLogTurn], now: Date = Date()) {
        for (key, row) in records where row.logTurnStart != nil && row.phase == .working && turns[key.sessionID] == nil {
            records[key]?.phase = .unknown
        }
        for turn in turns.values {
            applyCodexLogTurn(turn, state: .working, now: now)
        }
    }

    mutating func applyCodexLogTurn(_ turn: CodexLogTurn, state: AgentSessionActivity, now: Date) {
        let key = resolveKey(provider: .codex, sessionID: turn.threadID)
        guard turn.started > (closed[key]?.date ?? .distantPast) else { return }
        if let row = records[key] {
            guard let previous = row.logTurnStart, previous <= turn.started else { return }
            if previous == turn.started {
                guard row.phase != .completed, row.phase != .idle,
                      !(state == .working && row.phase == .working) else { return }
            } else if state == .completed {
                // Two short turns can finish between snapshots. Give the
                // second completion its own transition after the first.
                _ = apply(.init(provider: .codex, sessionID: turn.threadID, state: .working), now: now)
            }
        }
        if apply(.init(provider: .codex, sessionID: turn.threadID, state: state,
                       project: turn.project, startedAt: turn.started), now: now) {
            records[key]?.logTurnStart = turn.started
        }
    }

    /// Unknown liveness only changes the label. Silence never turns a possibly
    /// open session into a confirmed closure or silently removes its request.
    mutating func prune(now: Date = Date(),
                        processStatus: (AgentSessionProcessIdentity) -> AgentSessionProcessStatus = { _ in .unknown }) {
        for (key, var row) in records {
            if let process = row.process {
                switch processStatus(process) {
                case .ended:
                    if row.fromOpenCodeDesktop {
                        detachOpenCodeTerminal(from: &row)
                        records[key] = row
                        continue
                    }
                    _ = close(key, now: now)
                    continue
                case .running:
                    row.presence = .verified
                    records[key] = row
                    continue
                case .unknown: break
                }
            }
            let displayed = key.provider == .opencode && openCodeDocuments[key.sessionID] != nil
            row.presence = !displayed && row.lastConfirmedPhase != .waiting && now.timeIntervalSince(row.updatedAt) >= Self.staleInterval
                ? .stale : .observed
            records[key] = row
        }
    }

    mutating func remove(provider: AgentProvider, keeping sessionIDs: Set<String> = []) {
        func keep(_ key: AgentSessionKey) -> Bool { key.provider != provider || sessionIDs.contains(key.sessionID) }
        claudeRegistrations = claudeRegistrations.filter { keep($0.key) }
        registrationOnly = registrationOnly.filter(keep)
        records = records.filter { keep($0.key) }
        aliases = aliases.filter { keep($0.key) && keep($0.value) }
        closed = closed.filter { keep($0.key) }
        if provider == .opencode { openCodeDocuments = openCodeDocuments.filter { sessionIDs.contains($0.key) } }
    }

    mutating func reset() {
        claudeRegistrations.removeAll()
        registrationOnly.removeAll()
        lastRegistrationPoll = nil
        records.removeAll()
        aliases.removeAll()
        closed.removeAll()
        openCodeDocuments.removeAll()
    }

    private func blank(_ key: AgentSessionKey, now: Date) -> AgentSessionSnapshot {
        AgentSessionSnapshot(key: key, title: "", project: "", detail: "",
            origin: AgentPromptOrigin(terminal: "", tty: "", terminalSession: ""), process: nil,
            startedAt: now, updatedAt: now, presence: .observed, phase: .unknown)
    }

    private func detachOpenCodeTerminal(from row: inout AgentSessionSnapshot) {
        row.pendingPermissionSince = nil
        row.origin = AgentPromptOrigin(terminal: "", tty: "", terminalSession: "")
        row.process = nil
        row.presence = .observed
    }

    private mutating func close(_ key: AgentSessionKey, now: Date) -> Bool {
        if key.provider == .opencode, var row = records[key], openCodeDocuments[key.sessionID] != nil {
            // The native document remains open when its terminal or plugin goes away.
            if openCodeDocuments[key.sessionID]?.onlySource == true { return false }
            detachOpenCodeTerminal(from: &row)
            row.fromOpenCodeDesktop = false
            records[key] = row
            openCodeDocuments[key.sessionID]?.onlySource = true
            return true
        }
        let row = records.removeValue(forKey: key)
        let closure = Closure(date: now, hadOpenCodeClient: key.provider == .opencode &&
                              (row?.process != nil || row?.fromOpenCodeDesktop == true))
        closed[key] = closure
        for alias in aliases.keys.filter({ aliases[$0] == key }) {
            closed[alias] = closure
            aliases.removeValue(forKey: alias)
        }
        if closed.count > Self.maximumSessions * 2 {
            for key in closed.sorted(by: { $0.value.date < $1.value.date }).prefix(closed.count - Self.maximumSessions * 2).map(\.key) {
                closed.removeValue(forKey: key)
            }
        }
        return row != nil
    }

    private mutating func makeRoom() -> Bool {
        guard records.count >= Self.maximumSessions else { return true }
        let candidate = records.values.filter { $0.lastConfirmedPhase != .waiting }.min {
            if ($0.presence == .stale) != ($1.presence == .stale) { return $0.presence == .stale }
            if rank($0.status) != rank($1.status) { return rank($0.status) > rank($1.status) }
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
            return $0.key.id < $1.key.id
        }
        guard let candidate else { return false }
        registrationOnly.remove(candidate.key)
        records.removeValue(forKey: candidate.key)
        if candidate.provider == .opencode { openCodeDocuments.removeValue(forKey: candidate.sessionID) }
        aliases = aliases.filter { $0.value != candidate.key }
        return true
    }

    private func merge(_ prior: AgentSessionSnapshot, into row: inout AgentSessionSnapshot) {
        if prior.isSubagent { row.isSubagent = true }
        if row.title.isEmpty { row.title = prior.title }
        if row.project.isEmpty { row.project = prior.project }
        if row.detail.isEmpty { row.detail = prior.detail }
        if !row.origin.canFocus, prior.origin.canFocus { row.origin = prior.origin }
        if row.process == nil { row.process = prior.process }
        if row.lastConfirmedPhase == .unknown || prior.updatedAt > row.updatedAt {
            row.phase = prior.phase
            row.lastConfirmedPhase = prior.lastConfirmedPhase
            row.finishedAt = prior.finishedAt
            row.attentionDate = prior.attentionDate
        }
        row.startedAt = min(row.startedAt, prior.startedAt)
        row.updatedAt = max(row.updatedAt, prior.updatedAt)
    }

    private mutating func boundAliases() {
        guard aliases.count > Self.maximumSessions * 4 else { return }
        // Drop aliases before sessions. The canonical session remains
        // intact even if an integration sends excessive alias metadata.
        for key in aliases.keys.sorted(by: { $0.id < $1.id }).prefix(aliases.count - Self.maximumSessions * 4) {
            aliases.removeValue(forKey: key)
        }
    }

    private func validID(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 1024 && !value.unicodeScalars.contains { $0.value == 0 || $0.value < 32 }
    }

    private func metadata(_ value: String?, limit: Int) -> String? {
        guard let value, value.utf8.count <= limit,
              !value.unicodeScalars.contains(where: { $0.value == 0 }) else { return nil }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func rank(_ status: AgentSessionStatus) -> Int {
        switch status {
        case .waiting: return 0
        case .working: return 1
        case .idle: return 2
        case .completed: return 3
        case .unknown: return 4
        }
    }
}
