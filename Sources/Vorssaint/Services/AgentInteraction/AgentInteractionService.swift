// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine
import Foundation
import os.log

enum AgentSessionOpenResult {
    case opened, unavailable, automationDenied, accessibilityDenied
}

/// Tracks session lifecycle metadata. Decisions and answers stay in the originating client.
final class AgentInteractionService: ObservableObject {
    static let shared = AgentInteractionService()
    private static let terminalLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint", category: "AgentTerminalFocus")
    @Published private(set) var sessions: [AgentSessionSnapshot] = []
    private var monitor = AgentSessionMonitor()
    @Published private(set) var failure: String?
    @Published private(set) var installedProviders: Set<AgentProvider> = []
    @Published private(set) var configurationFailures: Set<AgentProvider> = []
    private var server: AgentInteractionSocket?
    private var generation = 0
    private var latestFocusRequest = UUID()
    private var noticeTimer: Timer?
    private var claudeCLITimer: DispatchSourceTimer?
    private var claudeCLIGeneration = UUID()
    private var openCodeTimer: DispatchSourceTimer?
    private var openCodeGeneration = UUID()
    private var desktopClient: ClaudeDesktopSessions?
    private var desktopGeneration = UUID()
    private var desktopSessions: [String: ClaudeDesktopSession] = [:]
    private var desktopCodeWindows = ClaudeDesktopCodeWindows()
    private var desktopMessageCursors: [String: ClaudeDesktopMessage.Cursor] = [:]
    private var codexClient: CodexInteractionClient?
    private var sharedCodexThreads = Set<String>()
    private var codexGeneration = UUID()
    private var codexLogSubscriptions: Set<AnyCancellable> = []
    private init() {}

    private var enabled: Bool {
        NotchAgentSupport.isEnabled() && !NotchAgentSupport.providers().isEmpty
            && UserDefaults.standard.bool(forKey: DefaultsKey.notchAgentSessionMonitor)
    }

    /// Settings can inspect and remove hooks even while the island is off.
    /// Reading configuration must not start a listener outside its lifecycle.
    func refreshHookStatus() {
        installedProviders = Set(AgentProvider.allCases.filter { installer(for: $0).isInstalled })
    }

    private func installer(for provider: AgentProvider) -> any AgentInteractionInstalling {
        switch provider {
        case .claude: return AgentInteractionInstaller()
        case .codex:
            let path = ProcessInfo.processInfo.environment["CODEX_HOME"]
            let directory = path.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil }
            return AgentInteractionInstaller(provider: .codex, configurationDirectory: directory)
        case .opencode: return AgentOpenCodeInstaller()
        case .copilot: return AgentCopilotInstaller()
        case .cursor: return AgentCursorInstaller()
        }
    }

    func syncWithPreferences() {
        guard enabled else { stop(); return }
        let active = Set(NotchAgentSupport.providers())
        for provider in AgentProvider.allCases where !active.contains(provider) { monitor.remove(provider: provider) }
        syncCodexLogSubscriptions(enabled: active.contains(.codex))
        syncSessions()
        syncClaudeCLI(enabled: active.contains(.claude))
        syncOpenCodeDesktop(enabled: active.contains(.opencode) && AgentOpenCodeInstaller().isInstalled)
        syncClaudeDesktop()
        guard server == nil else { syncCodexClient(); return }
        generation += 1
        let current = generation
        let connection = AgentInteractionSocket()
        connection.receive = { [weak self] data in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == current, self.enabled, self.server != nil else { return }
                self.receive(data)
            }
        }
        do {
            try connection.start()
            server = connection
            failure = nil
            noticeTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.monitor.prune(now: Date(), processStatus: AgentSessionProcess.status)
                self.syncSessions()
            }
            syncCodexClient()
        } catch { failure = error.localizedDescription }
    }

    func stop() {
        codexLogSubscriptions.removeAll()
        syncClaudeCLI(enabled: false)
        syncOpenCodeDesktop(enabled: false)
        stopClaudeDesktop()
        generation += 1
        codexGeneration = UUID()
        noticeTimer?.invalidate(); noticeTimer = nil
        server?.stop(); server = nil
        codexClient?.stop(); codexClient = nil
        sharedCodexThreads.removeAll()
        monitor.reset()
        sessions.removeAll()
    }

    func pause() { stop() }

    func configureSessions(for provider: AgentProvider) {
        guard provider.supportsSessionSetup else { return }
        try? updateConfiguration(for: provider) {
            try provider.configureSessions(using: installer(for: provider))
        }
    }

    func install(_ provider: AgentProvider) throws {
        try updateConfiguration(for: provider) {
            try installer(for: provider).install()
        }
    }

    func uninstall(_ provider: AgentProvider) throws {
        try updateConfiguration(for: provider) {
            try installer(for: provider).uninstall()
        }
        monitor.remove(provider: provider, keeping: provider == .claude ? Set(desktopSessions.keys) : [])
        syncSessions()
    }

    private func updateConfiguration(for provider: AgentProvider, _ update: () throws -> Void) rethrows {
        defer {
            refreshHookStatus()
            if provider == .opencode {
                syncOpenCodeDesktop(enabled: enabled && NotchAgentSupport.providers().contains(.opencode)
                                    && installedProviders.contains(.opencode))
            }
        }
        do {
            try update()
            configurationFailures.remove(provider)
        } catch {
            configurationFailures.insert(provider)
            throw error
        }
    }

    private func receive(_ data: Data) {
        guard let update = AgentSessionEventDecoder.packet(data), enabled,
              NotchAgentSupport.providers().contains(update.provider) else { return }
        updateSession(update)
        syncSessions()
    }

    private func updateSession(_ update: AgentSessionUpdate) {
        let now = Date()
        guard monitor.apply(update, now: now) else { return }
        if update.provider == .opencode, update.permissionOnly,
           monitor.session(provider: .opencode, sessionID: update.sessionID)?.pendingPermissionSince == now {
            // OpenCode reports a request and its reply separately. Give automatic
            // replies time to arrive without delaying questions or forms.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.monitor.confirmOpenCodePermission(update.key, requested: now)
                self?.syncSessions()
            }
        }
        guard case .codexApproval(let sessionID) = update.state else { return }
        let owner = monitor.resolveKey(provider: .codex, sessionID: sessionID)
        AgentUsageService.shared.checkCodexAutoReview(threadID: owner.sessionID) { [weak self] automatic in
            // A tool result, question, or closed session supersedes the pending check.
            guard !automatic, let self,
                  let row = self.monitor.session(provider: .codex, sessionID: update.sessionID),
                  row.updatedAt == now, row.phase == .working else { return }
            self.monitor.apply(.init(provider: .codex, sessionID: row.sessionID, state: .waiting))
            self.syncSessions()
        }
    }

    func syncSessions(now: Date = Date(), hideAfter delay: AgentSessionHideDelay = .saved()) {
        var next: [AgentSessionSnapshot] = []
        for session in desktopCodeWindows.applying(to: monitor.sessions) {
            if session.isVisible(at: now, hideAfter: delay) {
                next.append(session)
            } else if session.needsAttention && session.lastConfirmedPhase == .completed {
                // Expire the alert with the card. Increasing the delay later must
                // bring back the conversation without replaying its sound or banner.
                monitor.acknowledge(session.key)
            }
        }
        if next != sessions { sessions = next }
    }

    func acknowledgeSession(_ key: AgentSessionKey) {
        monitor.acknowledge(key)
        syncSessions()
    }

    private func syncOpenCodeDesktop(enabled: Bool) {
        guard enabled else {
            openCodeGeneration = UUID()
            openCodeTimer?.cancel(); openCodeTimer = nil
            monitor.syncOpenCodeDocuments([], metadata: [:], complete: true)
            syncSessions()
            return
        }
        guard openCodeTimer == nil else { return }
        let token = UUID()
        openCodeGeneration = token
        let queue = DispatchQueue(label: "com.vorssaint.opencode-documents", qos: .utility)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(2), leeway: .milliseconds(300))
        timer.setEventHandler { [weak self] in
            let documents = OpenCodeDesktopJump.openedDocuments()
            var metadata: [String: OpenCodeDesktopSessionMetadata] = [:]
            for id in documents.ids { metadata[id] = OpenCodeDesktopTurnReader.snapshot(sessionID: id) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.openCodeGeneration == token, self.enabled else { return }
                self.monitor.syncOpenCodeDocuments(documents.ids, metadata: metadata, complete: documents.complete)
                self.syncSessions()
            }
        }
        openCodeTimer = timer
        timer.resume()
    }

    private func syncClaudeCLI(enabled: Bool) {
        guard enabled else {
            claudeCLIGeneration = UUID()
            claudeCLITimer?.cancel()
            claudeCLITimer = nil
            monitor.syncClaudeCLI([])
            return
        }
        guard claudeCLITimer == nil else { return }
        do { try AgentInteractionInstaller().refreshInstalledHelper() }
        catch { configurationFailures.insert(.claude) }
        let token = UUID()
        claudeCLIGeneration = token
        let queue = DispatchQueue(label: "vorssaint.claude-cli-sessions", qos: .utility)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(3), leeway: .milliseconds(500))
        timer.setEventHandler { [weak self] in
            let profile = ClaudeAccountProfile.selected()
            let samples = ClaudeCLISessions.scan(profile: profile)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.claudeCLIGeneration == token, self.enabled,
                      NotchAgentSupport.providers().contains(.claude), profile == ClaudeAccountProfile.selected() else { return }
                self.monitor.syncClaudeCLI(samples)
                self.syncSessions()
            }
        }
        claudeCLITimer = timer
        timer.resume()
    }

    private func syncClaudeDesktop() {
        guard NotchAgentSupport.providers().contains(.claude),
              UserDefaults.standard.bool(forKey: DefaultsKey.notchAgentsClaudeDesktop) else {
            stopClaudeDesktop()
            return
        }
        guard desktopClient == nil else { return }
        let token = UUID()
        desktopGeneration = token
        desktopClient = ClaudeDesktopSessions { [weak self] snapshots, complete in
            guard let self, self.desktopGeneration == token, self.enabled else { return }
            self.receiveDesktop(snapshots, complete: complete)
        }
    }

    private func stopClaudeDesktop() {
        guard desktopClient != nil else { return }
        desktopGeneration = UUID()
        desktopClient?.stop()
        desktopClient = nil
        receiveDesktop([], complete: true)
    }

    private func receiveDesktop(_ snapshots: [ClaudeDesktopSession], complete: Bool) {
        let codeChanged = desktopCodeWindows.update(snapshots, complete: complete)
        let conversations = snapshots.filter { $0.codeLocalID == nil }
        let visible = Set(conversations.map(\.id))
        let removed = complete ? desktopSessions.keys.filter { !visible.contains($0) } : []
        var changed = codeChanged || !removed.isEmpty
        for id in removed {
            desktopSessions.removeValue(forKey: id)
            desktopMessageCursors.removeValue(forKey: id)
            updateSession(.init(provider: .claude, sessionID: id, state: .ended))
        }
        for var snapshot in conversations {
            let previous = desktopSessions[snapshot.id]
            let previousOrdinal = desktopMessageCursors[snapshot.id]?.ordinal
            let newFinishedReply = desktopMessageCursors[snapshot.id, default: .init()].finishedNewReply(in: snapshot)
            if !snapshot.controlsRead, let previous {
                snapshot.working = snapshot.working || previous.working
                snapshot.waitingForInput = snapshot.waitingForInput || previous.waitingForInput
            }
            guard previous != snapshot else { continue }
            changed = true
            desktopSessions[snapshot.id] = snapshot
            let state: AgentSessionActivity
            if snapshot.statusUnverified { state = .unverified }
            else if snapshot.waitingForInput { state = .waiting }
            else if snapshot.working { state = .working }
            else if newFinishedReply { state = .newCompletedTurn }
            else if previousOrdinal != nil, let phase = monitor.session(provider: .claude, sessionID: snapshot.id)?.lastConfirmedPhase,
                    phase == .working || phase == .waiting {
                // Once numbered messages are available, disappearing controls
                // alone cannot prove the reply finished. Wait for its marker.
                state = .unverified
            }
            else { state = .idle }
            updateSession(.init(provider: .claude, sessionID: snapshot.id, state: state,
                                title: snapshot.title, project: "Claude " + snapshot.surface))
        }
        if changed { syncSessions() }
    }

    private func syncCodexLogSubscriptions(enabled: Bool) {
        guard enabled else { codexLogSubscriptions.removeAll(); return }
        guard codexLogSubscriptions.isEmpty else { return }
        let since = Date()
        let usage = AgentUsageService.shared
        usage.$codexLogTurns.sink { [weak self] turns in
            guard let self else { return }
            self.monitor.syncCodexLogTurns(turns)
            self.syncSessions()
        }.store(in: &codexLogSubscriptions)
        usage.codexTurnEnded.sink { [weak self] event in
            guard let self, event.date >= since else { return }
            self.monitor.applyCodexLogTurn(event.turn, state: event.completed ? .completed : .opened, now: event.date)
            self.syncSessions()
        }.store(in: &codexLogSubscriptions)
    }

    private func syncCodexClient() {
        guard enabled, NotchAgentSupport.providers().contains(.codex),
              UserDefaults.standard.bool(forKey: DefaultsKey.notchAgentSharedCodexSessions) else {
            codexGeneration = UUID()
            codexClient?.stop(); codexClient = nil
            sharedCodexThreads.removeAll()
            return
        }
        guard codexClient == nil else { return }
        let token = UUID()
        codexGeneration = token
        let client = CodexInteractionClient { [weak self] update in
            guard let self, self.enabled, self.codexGeneration == token else { return }
            if update.state == .ended || update.state == .unverified {
                self.sharedCodexThreads.remove(update.sessionID)
            } else {
                self.sharedCodexThreads.insert(update.sessionID)
            }
            self.updateSession(update)
            self.syncSessions()
        }
        codexClient = client
        client.start()
    }

    private enum SessionDestination {
        case claudeDesktop(String), codex, terminal, openCodeDesktop
    }

    private func destination(for session: AgentSessionSnapshot, codexInstalled: Bool) -> SessionDestination? {
        if session.provider == .claude {
            if let id = session.claudeCodeWindowID { return .claudeDesktop(id) }
            if desktopSessions[session.sessionID] != nil { return .claudeDesktop(session.sessionID) }
        }
        if session.provider == .codex, sharedCodexThreads.contains(session.sessionID) { return .codex }
        if session.canFocus, session.presence != .stale,
           session.provider != .opencode || session.process?.isValid == true { return .terminal }
        if session.provider == .opencode, session.fromOpenCodeDesktop,
           OpenCodeDesktopJump.validID(session.sessionID) { return .openCodeDesktop }
        if session.provider == .codex, codexInstalled,
           CodexInteractionProtocol.desktopURL(threadID: session.sessionID) != nil { return .codex }
        return nil
    }

    func canFocusSession(_ session: AgentSessionSnapshot, codexInstalled: Bool) -> Bool {
        destination(for: session, codexInstalled: codexInstalled) != nil
    }

    func focusSession(_ key: AgentSessionKey, completion: @escaping (AgentSessionOpenResult) -> Void = { _ in }) {
        let request = UUID()
        latestFocusRequest = request
        guard enabled, NotchAgentSupport.providers().contains(key.provider),
              let session = sessions.first(where: { $0.key == key }),
              let target = destination(for: session, codexInstalled: key.provider == .codex && CodexDesktopJump.applicationURL != nil) else {
            if key.provider == .opencode { OpenCodeDesktopJump.log.info("Session has no current focus destination") }
            completion(.unavailable)
            return
        }
        let current = generation
        let finish: (AgentSessionOpenResult) -> Void = { [weak self] result in
            guard let self, self.generation == current, self.latestFocusRequest == request else { completion(.unavailable); return }
            // A second task can finish while macOS is bringing forward the first.
            if result == .opened, session.needsAttention,
               self.sessions.first(where: { $0.key == key })?.attentionDate == session.attentionDate {
                self.acknowledgeSession(key)
            }
            completion(result)
        }
        let didOpen: (Bool) -> Void = { finish($0 ? .opened : .unavailable) }
        switch target {
        case .claudeDesktop(let windowID):
            guard let desktopClient else { completion(.unavailable); return }
            desktopClient.focus(windowID, codeSessionID: session.claudeCodeWindowID == nil ? nil : key.sessionID, completion: didOpen)
        case .codex:
            focusCodex(session, request: request, completion: finish)
        case .openCodeDesktop:
            OpenCodeDesktopJump.log.info("Desktop destination selected")
            guard AXIsProcessTrusted() else {
                OpenCodeDesktopJump.log.info("Accessibility permission unavailable")
                finish(.accessibilityDenied)
                return
            }
            OpenCodeDesktopJump.open(key.sessionID, isCurrent: { [weak self] in
                guard let self, self.enabled, self.generation == current, self.latestFocusRequest == request,
                      let row = self.sessions.first(where: { $0.key == key }),
                      case .openCodeDesktop? = self.destination(for: row, codexInstalled: false) else { return false }
                return true
            }, completion: didOpen)
        case .terminal:
            focus(terminal: session, request: request, completion: finish)
        }
    }

    private struct CodexTerminal {
        let port: UInt16
        let process: AgentSessionProcessIdentity
        let origin: AgentPromptOrigin
    }

    private func focusCodex(_ session: AgentSessionSnapshot, request: UUID, completion: @escaping (AgentSessionOpenResult) -> Void) {
        let openKnownDestination = {
            if session.canFocus, session.presence != .stale {
                self.focus(terminal: session, request: request, completion: completion)
            } else {
                CodexDesktopJump.open(threadID: session.sessionID) { completion($0 ? .opened : .unavailable) }
            }
        }
        guard let client = codexClient else { openKnownDestination(); return }
        let current = generation
        client.terminalEndpoint(for: session.sessionID) { endpoint in
            guard self.generation == current, self.latestFocusRequest == request, self.codexClient === client,
                  self.sessions.contains(where: { $0.key == session.key }) else { completion(.unavailable); return }
            switch endpoint {
            case .absent: openKnownDestination()
            case .unavailable: completion(.unavailable)
            case .port(let port):
                DispatchQueue.global(qos: .userInitiated).async {
                    let owner = AgentSessionProcess.codexTerminal(listeningPort: port)
                    DispatchQueue.main.async {
                        guard let owner, self.generation == current, self.latestFocusRequest == request,
                              self.codexClient === client else { completion(.unavailable); return }
                        let terminal = CodexTerminal(port: port, process: owner.process, origin: owner.origin)
                        self.focus(terminal: session, request: request, codex: terminal, completion: completion)
                    }
                }
            }
        }
    }

    private func focus(terminal session: AgentSessionSnapshot, request: UUID, codex: CodexTerminal? = nil,
                       completion: @escaping (AgentSessionOpenResult) -> Void) {
        let current = generation
        let origin = codex?.origin ?? session.origin
        let process = codex?.process ?? session.process
        let client = codex == nil ? nil : codexClient
        let profile = ClaudeAccountProfile.selected()
        let terminal: Permissions.AutomationTarget = origin.terminal == "Apple_Terminal" ? .terminal : .iTerm
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: terminal.rawValue)
        guard origin.canFocus, !running.isEmpty else {
            Self.terminalLog.error("Terminal application unavailable")
            completion(.unavailable)
            return
        }
        let script: String
        let arguments: [String]
        if origin.terminal == "Apple_Terminal" {
            arguments = [origin.tty]
            script = """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is item 1 of argv then
                            set selected tab of w to t
                            set index of w to 1
                            activate
                            repeat 20 times
                                if (tty of selected tab of front window) is item 1 of argv then return 0
                                delay 0.05
                            end repeat
                            return -27002
                        end if
                    end repeat
                end repeat
            end tell
            """
        } else {
            let hasID = UUID(uuidString: origin.terminalSession) != nil
            arguments = [hasID ? origin.terminalSession : origin.tty, origin.tty]
            let property = hasID ? "unique id" : "tty"
            let ttyCondition = hasID && AgentPromptOrigin.validTTY(origin.tty) ? " and (tty of s is item 2 of argv)" : ""
            script = """
            tell application id "com.googlecode.iterm2"
                repeat with w in (get windows)
                    repeat with t in (get tabs of w)
                        repeat with s in (get sessions of t)
                            if (\(property) of s is item 1 of argv)\(ttyCondition) then
                                set wantedWindowID to id of w
                                set wantedGUID to unique id of s
                                if is hotkey window of w then
                                    tell w to reveal hotkey window
                                else
                                    activate
                                    select w
                                end if
                                select t
                                select s
                                repeat 25 times
                                    try
                                        if (id of current window) is wantedWindowID and (unique id of current session of current window) is wantedGUID then return 0
                                    end try
                                    delay 0.06
                                end repeat
                                return -27002
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            """
        }
        let command = """
        on run argv
            try
                with timeout of 3 seconds
                    \(script)
                    return -27001
                end timeout
            on error number errorCode
                return errorCode
            end try
        end run
        """
        let workQueue = DispatchQueue.global(qos: .userInitiated)
        let select = {
            func destinationIsCurrent() -> Bool {
                if let codex {
                    guard let owner = AgentSessionProcess.codexTerminal(listeningPort: codex.port),
                          owner.process == codex.process, owner.origin == origin else { return false }
                } else if session.provider == .opencode {
                    guard let process, AgentSessionProcess.status(process) == .running else { return false }
                } else if let process, AgentSessionProcess.status(process) == .ended { return false }
                if session.provider == .claude && origin.verifiedRegistryTTY {
                    guard profile == ClaudeAccountProfile.selected(), ClaudeCLISessions.scan(profile: profile).contains(where: {
                        $0.id == session.sessionID && $0.process == session.process && $0.origin == origin
                    }) else { return false }
                }
                return DispatchQueue.main.sync {
                    guard let row = self.sessions.first(where: { $0.key == session.key }) else { return false }
                    return self.latestFocusRequest == request && self.generation == current && self.enabled &&
                        NotchAgentSupport.providers().contains(session.provider) &&
                        (codex == nil || self.codexClient === client) &&
                        row.origin == session.origin && (session.provider != .opencode || row.process == process)
                }
            }
            guard destinationIsCurrent() else {
                DispatchQueue.main.async { completion(.unavailable) }
                return
            }
            let result = BoundedProcessRunner.run("/usr/bin/osascript", ["-e", command, "--"] + arguments, timeout: 6, maxOutputBytes: 1024)
            let code = String(decoding: result.output, as: UTF8.self).split(whereSeparator: \.isNewline).last.flatMap { Int32($0) }
            var succeeded = !result.timedOut && result.status == 0 && code == 0
            if !result.timedOut, result.status == 0, code == -27001, origin.terminal == "iTerm.app", running.count == 1,
               let app = running.first, let hidden = ITermHiddenSession.lookup(origin: origin, app: app) {
                if destinationIsCurrent(), process.map({ AgentSessionProcess.status($0) == .running }) ?? true,
                   hidden.reveal(in: app) {
                    succeeded = hidden.confirmed(in: app)
                    if !succeeded { Self.terminalLog.error("iTerm received reveal; selected pane unconfirmed") }
                }
            }
            if !succeeded {
                // -27001 is an absent target, -27002 is an unconfirmed selection.
                // Everything else comes from Apple Events or the process runner.
                Self.terminalLog.error("Terminal selection failed: exit \(result.status, privacy: .public), AppleScript \(code ?? -1, privacy: .public), timeout \(result.timedOut, privacy: .public)")
            }
            let failure: AgentSessionOpenResult = code == OSStatus(errAEEventNotPermitted) ? .automationDenied : .unavailable
            let outcome: AgentSessionOpenResult = succeeded ? .opened : failure
            DispatchQueue.main.async { completion(outcome) }
        }
        workQueue.async {
            if let process, AgentSessionProcess.status(process) == .ended {
                DispatchQueue.main.async { completion(.unavailable) }
                return
            }
            let permission = Permissions.automationStatus(for: terminal)
            if permission == .granted { select(); return }
            if permission == .denied || Permissions.automationStatus(for: terminal, askUserIfNeeded: true) == .denied {
                DispatchQueue.main.async { completion(.automationDenied) }
                return
            }
            // The thread can move to another client while a consent dialog is open.
            if let codex, let client {
                client.terminalEndpoint(for: session.sessionID) { endpoint in
                    guard case .port(codex.port) = endpoint else { completion(.unavailable); return }
                    workQueue.async { select() }
                }
            } else { select() }
        }
    }
}

extension AgentCopilotInstaller: AgentInteractionInstalling {}
extension AgentCursorInstaller: AgentInteractionInstalling {}
