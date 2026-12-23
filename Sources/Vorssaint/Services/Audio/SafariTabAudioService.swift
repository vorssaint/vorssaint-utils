// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreAudio
import os

private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint", category: "SafariTabAudio")

/// Lists the Safari tabs that play sound and controls each one through
/// Safari itself. All of Safari's audio leaves through one WebKit GPU
/// process, so a per-tab tap is impossible: tabs are found with
/// Accessibility, and volume, mute and play/pause go through page scripts
/// sent with Apple Events. Nothing runs while the setting is off, nothing
/// but two notification observers while Safari is closed, and only a light
/// Core Audio check every two seconds while Safari is silent.
@MainActor
final class SafariTabAudioService: ObservableObject {
    static let shared = SafariTabAudioService()

    /// Views that show the list. Scans run every second while one is up.
    static let viewTokens: Set<String> = ["mixerPanel", "notchMixer", "notchMusic"]

    @Published private(set) var tabs: [SafariAudioTab] = []
    @Published private(set) var safariPID: pid_t?
    @Published private(set) var javaScriptAvailable = false
    @Published private(set) var issue: SafariTabAudioIssue?

    private let worker = SafariTabAudioWorker()
    private let activity = SafariAudioActivityMonitor()
    private var enabled = false
    private var audioRunning = false
    private var visibleTokens = Set<String>()
    private var scanInFlight = false
    private var rescanRequested = false
    private var nextScan: DispatchWorkItem?
    /// Bumped whenever Safari or the setting changes, so late replies from
    /// the worker or Core Audio are ignored.
    private var generation = 0
    private var workspaceObservers: [NSObjectProtocol] = []
    private var defaultsObserver: NSObjectProtocol?
    private var syncScheduled = false
    private var volumeWrites: [String: DispatchWorkItem] = [:]
    /// Volumes chosen here that Safari has not confirmed yet; a scan in
    /// between must not move the slider back.
    private var pendingVolumes: [String: Double] = [:]
    private var lastSummary = ""

    private init() {}

    // MARK: - Lifecycle

    func syncWithPreferences() {
        if defaultsObserver == nil {
            // Same reasoning as the status item: a write is announced while
            // the writer still runs, so the reply waits for the next turn.
            defaultsObserver = DefaultsChangeObserver.observe { [weak self] in
                MainActor.assumeIsolated { self?.scheduleSync() }
            }
        }
        let wanted = Self.isWanted()
        guard wanted != enabled else { return }
        enabled = wanted
        if wanted { start() } else { stop() }
    }

    /// The tab list shows in the mixer and in the island, so either feature
    /// being installed keeps it going.
    private static func isWanted() -> Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.mixerSplitSafariTabs)
            && (AppFeature.mixer.isAvailable || AppFeature.notch.isAvailable)
    }

    private func scheduleSync() {
        guard !syncScheduled else { return }
        syncScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.syncScheduled = false
                self.syncWithPreferences()
            }
        }
    }

    private func start() {
        let center = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
        workspaceObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == SafariTabAudioSupport.bundleIdentifier else { return }
                MainActor.assumeIsolated { self?.refreshSafari() }
            }
        }
        log.info("Safari tab audio on")
        refreshSafari()
    }

    private func stop() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { center.removeObserver($0) }
        workspaceObservers = []
        detachSafari()
        safariPID = nil
        javaScriptAvailable = false
        issue = nil
        lastSummary = ""
        log.info("Safari tab audio off")
    }

    private func refreshSafari() {
        guard enabled else { return }
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: SafariTabAudioSupport.bundleIdentifier)
            .first { !$0.isTerminated }?.processIdentifier
        guard pid != safariPID else { return }
        detachSafari()
        safariPID = pid
        guard let pid else {
            log.info("Safari quit")
            return
        }
        log.info("Safari running, pid \(pid, privacy: .public)")
        let watched = generation
        activity.start(pid: pid) { [weak self] running in
            guard let self, watched == self.generation else { return }
            self.audioDidChange(running)
        }
    }

    /// Forgets everything about the Safari process that was watched.
    private func detachSafari() {
        generation += 1
        nextScan?.cancel()
        nextScan = nil
        rescanRequested = false
        volumeWrites.values.forEach { $0.cancel() }
        volumeWrites = [:]
        pendingVolumes = [:]
        activity.stop()
        worker.reset()
        audioRunning = false
        if !tabs.isEmpty { tabs = [] }
    }

    private func audioDidChange(_ running: Bool) {
        guard enabled, running != audioRunning else { return }
        audioRunning = running
        log.info("Safari audio \(running ? "started" : "stopped", privacy: .public)")
        // A last scan when the sound stops keeps only the tabs muted or
        // paused from here; with none left, scanning stops.
        requestScan(force: true)
    }

    func setViewVisible(_ visible: Bool, token: String) {
        let wasVisible = !visibleTokens.isEmpty
        if visible { visibleTokens.insert(token) } else { visibleTokens.remove(token) }
        guard enabled, wasVisible != !visibleTokens.isEmpty else { return }
        if visible {
            requestScan(force: false)
        } else if !scanInFlight {
            scheduleNextScan()
        }
    }

    // MARK: - Scanning

    private var currentInterval: TimeInterval? {
        SafariTabAudioSupport.scanInterval(enabled: enabled, safariRunning: safariPID != nil,
                                           audioRunning: audioRunning, retainsTabs: !tabs.isEmpty,
                                           viewVisible: !visibleTokens.isEmpty)
    }

    private func requestScan(force: Bool) {
        nextScan?.cancel()
        nextScan = nil
        guard enabled, let pid = safariPID, force || currentInterval != nil else { return }
        guard !scanInFlight else {
            rescanRequested = true
            return
        }
        scanInFlight = true
        let scanned = generation
        worker.scan(pid: pid, audioRunning: audioRunning) { [weak self] result in
            guard let self else { return }
            self.scanInFlight = false
            let current = scanned == self.generation
            if current { self.apply(result) }
            if self.rescanRequested {
                self.rescanRequested = false
                self.requestScan(force: true)
            } else if current {
                self.scheduleNextScan()
            }
        }
    }

    private func scheduleNextScan() {
        nextScan?.cancel()
        nextScan = nil
        guard let interval = currentInterval else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.requestScan(force: false) }
        }
        nextScan = item
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: item)
    }

    private func apply(_ result: SafariTabAudioWorker.ScanResult) {
        var scanned = result.tabs
        for index in scanned.indices {
            if let volume = pendingVolumes[scanned[index].id] { scanned[index].volume = volume }
        }
        let merged = SafariTabAudioSupport.merge(previous: tabs, scanned: scanned, now: Date())
        if merged != tabs { tabs = merged }
        let liveIDs = Set(merged.map(\.id))
        pendingVolumes = pendingVolumes.filter { liveIDs.contains($0.key) }
        publish(issue: result.issue, javaScriptAvailable: result.javaScriptAvailable)

        let summary = "\(merged.count) tab(s), \(result.mode), issue \(Self.name(of: result.issue))"
        if summary != lastSummary {
            lastSummary = summary
            log.info("Scan: \(summary, privacy: .public)")
        }
    }

    private func publish(issue newIssue: SafariTabAudioIssue?, javaScriptAvailable available: Bool) {
        if issue != newIssue { issue = newIssue }
        if javaScriptAvailable != available { javaScriptAvailable = available }
    }

    private static func name(of issue: SafariTabAudioIssue?) -> String {
        guard let issue else { return "none" }
        return "\(issue)"
    }

    // MARK: - Actions

    /// Updates the slider at once and sends the volume a moment later, so a
    /// drag becomes a few page scripts rather than one per step.
    func setVolume(_ volume: Double, for id: String) {
        guard enabled, let pid = safariPID, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let value = SafariTabAudioSupport.clampedVolume(volume)
        tabs[index].volume = value
        pendingVolumes[id] = value
        volumeWrites[id]?.cancel()
        let sent = generation
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, sent == self.generation else { return }
                self.volumeWrites[id] = nil
                self.worker.perform(.setVolume(value), on: id, pid: pid) { [weak self] outcome in
                    guard let self, sent == self.generation else { return }
                    if self.pendingVolumes[id] == value { self.pendingVolumes[id] = nil }
                    self.finish(outcome, id: id, action: "volume")
                }
            }
        }
        volumeWrites[id] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: item)
    }

    func toggleMute(_ id: String) {
        guard enabled, let pid = safariPID, let tab = tabs.first(where: { $0.id == id }) else { return }
        let sent = generation
        worker.perform(.toggleMute(currentlyMuted: tab.isMuted), on: id, pid: pid) { [weak self] outcome in
            guard let self, sent == self.generation else { return }
            self.finish(outcome, id: id, action: "mute")
        }
    }

    /// Needs page scripts; without them nothing happens and `issue` says why.
    func togglePlayPause(_ id: String) {
        guard enabled, let pid = safariPID, tabs.contains(where: { $0.id == id }) else { return }
        let sent = generation
        worker.perform(.togglePlayPause, on: id, pid: pid) { [weak self] outcome in
            guard let self, sent == self.generation else { return }
            self.finish(outcome, id: id, action: "play/pause")
        }
    }

    /// Selects the tab, raises its window and brings Safari forward.
    func reveal(_ id: String) {
        guard enabled, let pid = safariPID, tabs.contains(where: { $0.id == id }) else { return }
        let sent = generation
        worker.perform(.reveal, on: id, pid: pid) { [weak self] outcome in
            guard let self, sent == self.generation else { return }
            self.finish(outcome, id: id, action: "reveal")
            NSRunningApplication(processIdentifier: pid)?.activate()
        }
    }

    private func finish(_ outcome: SafariTabAudioWorker.Outcome, id: String, action: String) {
        log.info("Action \(action, privacy: .public) on \(id, privacy: .public): \(outcome.succeeded ? "done" : "failed", privacy: .public)")
        publish(issue: outcome.issue, javaScriptAvailable: outcome.javaScriptAvailable)
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        var tab = tabs[index]
        if let muted = outcome.isMuted {
            tab.isMuted = muted
            if muted { tab.isAudible = false }
        }
        if let paused = outcome.isPaused { tab.isPaused = paused }
        if tab != tabs[index] { tabs[index] = tab }
        // Safari changes its own speaker button a moment later.
        if outcome.succeeded, action != "volume" {
            let sent = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, sent == self.generation else { return }
                    self.requestScan(force: true)
                }
            }
        }
    }
}

// MARK: - Accessibility and Apple Events

/// Does every Accessibility and Apple Event call, in order, on one serial
/// queue. Its stored properties are touched only on `queue`; results reach
/// the main actor as values.
private final class SafariTabAudioWorker {
    enum Action {
        case setVolume(Double)
        case toggleMute(currentlyMuted: Bool)
        case togglePlayPause
        case reveal
    }

    struct ScanResult {
        var tabs: [SafariAudioTab]
        var issue: SafariTabAudioIssue?
        var javaScriptAvailable: Bool
        var mode: String
    }

    struct Outcome {
        var succeeded: Bool
        var isMuted: Bool?
        var isPaused: Bool?
        var issue: SafariTabAudioIssue?
        var javaScriptAvailable: Bool
    }

    private enum MuteRoute { case script, accessibility }
    private enum Automation { case unknown, granted, undetermined, denied, unavailable }
    private enum ScriptReply {
        case ok(String)
        case mismatch
        case failed(SafariScriptFailure, Int)
    }

    /// A tab button inside its window, or the window itself when it has no
    /// tab bar. Elements compare by identity, which holds across queries.
    private struct TabKey: Hashable {
        let window: AXUIElement
        let tab: AXUIElement?
    }

    private struct FoundTab {
        let key: TabKey
        let title: String
        let windowIndex: Int
        let tabIndex: Int
        let isSingle: Bool
        let isActive: Bool
        let webContentPID: Int32?
        var soundButton: AXUIElement?
    }

    private static let axTimeout: Float = 0.5
    private static let eventTimeout: TimeInterval = 1
    private static let maxDepth = 3

    private let queue = DispatchQueue(label: "com.vorssaint.safari-tab-audio", qos: .utility)
    /// The consent prompt blocks until answered, so it waits here instead
    /// of holding up the scans.
    private let consentQueue = DispatchQueue(label: "com.vorssaint.safari-tab-audio-consent", qos: .userInitiated)

    private var pid: pid_t = 0
    private var identities = SafariTabIdentityTable<TabKey>()
    private var found: [String: FoundTab] = [:]
    private var mutedHere: [String: MuteRoute] = [:]
    private var pausedHere: [String: Date] = [:]
    /// When a tab last showed a speaker or a playing page: Safari hides the
    /// speaker for a moment after the volume or mute changes from here.
    private var listedAt: [String: Date] = [:]
    private var trusted = true
    private var automation = Automation.unknown
    private var javaScriptWorks = false
    private var javaScriptRefusedAt: Date?
    /// The Automation prompt is shown at most once per launch, and only for
    /// something the user did.
    private var consentRequested = false

    func reset() {
        queue.async { self.forget(pid: 0) }
    }

    private func forget(pid: pid_t) {
        self.pid = pid
        identities.removeAll()
        found = [:]
        mutedHere = [:]
        pausedHere = [:]
        listedAt = [:]
        automation = .unknown
        javaScriptWorks = false
        javaScriptRefusedAt = nil
    }

    private var issue: SafariTabAudioIssue? {
        if !trusted { return .accessibilityDenied }
        switch automation {
        case .denied: return .automationDenied
        case .undetermined: return .automationUndetermined
        default: break
        }
        return javaScriptRefusedAt == nil ? nil : .javaScriptDisabled
    }

    private var javaScriptAvailable: Bool {
        trusted && automation == .granted && javaScriptWorks && javaScriptRefusedAt == nil
    }

    // MARK: Scan

    func scan(pid: pid_t, audioRunning: Bool, completion: @escaping @MainActor (ScanResult) -> Void) {
        queue.async {
            let result = self.runScan(pid: pid, audioRunning: audioRunning, now: Date())
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(result) } }
        }
    }

    private func runScan(pid: pid_t, audioRunning: Bool, now: Date) -> ScanResult {
        if pid != self.pid { forget(pid: pid) }
        trusted = AXIsProcessTrusted()
        guard trusted else {
            identities.removeAll()
            found = [:]
            return ScanResult(tabs: [], issue: issue, javaScriptAvailable: false, mode: "none")
        }

        let all = collect(pid: pid)
        let ids = identities.update(all.map(\.key))
        found = Dictionary(zip(ids, all), uniquingKeysWith: { first, _ in first })
        mutedHere = mutedHere.filter { found[$0.key] != nil }
        pausedHere = pausedHere.filter {
            found[$0.key] != nil && now.timeIntervalSince($0.value) < SafariTabAudioSupport.pausedRetention
        }
        listedAt = listedAt.filter { found[$0.key] != nil }

        let candidates = zip(ids, all).filter { id, tab in
            SafariTabAudioSupport.isListed(hasSoundButton: tab.soundButton != nil, audioRunning: audioRunning,
                                           mutedHere: mutedHere[id] != nil, pausedHereAt: pausedHere[id],
                                           listedAt: listedAt[id], now: now)
        }
        if !candidates.isEmpty { automation = Self.automationStatus(pid: pid, prompt: false) }

        // Every page is read before any is judged: a window without a tab bar
        // depends on what the other tabs answered.
        var states: [String: SafariTabPageState] = [:]
        for (id, tab) in candidates {
            guard scriptReady(now: now) else { break }
            switch runScript(SafariTabAudioSupport.readStateScript, on: tab, pid: pid, now: now) {
            case .ok(let json): states[id] = SafariTabAudioSupport.pageState(fromJSON: json)
            case .mismatch, .failed: break
            }
        }
        // A page that plays muted on its own makes no sound; one muted from here still counts.
        func pagePlaying(_ id: String) -> Bool? {
            states[id].flatMap { $0.mediaCount > 0 ? $0.playing && (!$0.muted || mutedHere[id] != nil) : nil }
        }
        let barSpeaker = all.contains { !$0.isSingle && $0.soundButton != nil }
        let playingWindows = Set(candidates.filter { $0.1.isSingle && pagePlaying($0.0) == true }.map(\.0))

        var tabs: [SafariAudioTab] = []
        for (id, tab) in candidates {
            let state = states[id]
            if let state {
                if state.playing || state.mediaCount == 0 { pausedHere[id] = nil }
                if mutedHere[id] == .script && (!state.muted || state.mediaCount == 0) { mutedHere[id] = nil }
            }
            let hasSpeaker = SafariTabAudioSupport.hasOwnSpeaker(
                isSingle: tab.isSingle, hasIndicator: tab.soundButton != nil, pagePlaying: pagePlaying(id),
                otherTabHasSpeaker: barSpeaker || !playingWindows.subtracting([id]).isEmpty)
            // Another tab's indicator is never pressed, except to undo a mute made with it.
            if !hasSpeaker && mutedHere[id] != .accessibility { found[id]?.soundButton = nil }
            let route = mutedHere[id]
            let isMuted = (state?.muted ?? false) || route == .accessibility || (route == .script && state == nil)
            let withinGrace = listedAt[id].map { now.timeIntervalSince($0) < SafariTabAudioSupport.listedGrace } ?? false
            guard hasSpeaker || route != nil || pausedHere[id] != nil || withinGrace else { continue }
            if hasSpeaker || state?.playing == true { listedAt[id] = now }
            let isAudible = hasSpeaker && audioRunning && !isMuted && (pagePlaying(id) ?? true)
            let isPaused: Bool? = state.flatMap { $0.mediaCount > 0 ? !$0.playing : nil }
                ?? (pausedHere[id] != nil ? true : nil)
            tabs.append(SafariAudioTab(id: id,
                                       title: SafariTabAudioSupport.displayName(title: tab.title, pid: tab.webContentPID),
                                       webContentPID: tab.webContentPID, windowIndex: tab.windowIndex,
                                       tabIndex: tab.tabIndex, isSingleTabWindow: tab.isSingle,
                                       isActive: tab.isActive, isAudible: isAudible, isMuted: isMuted,
                                       volume: state?.volume, isPaused: isPaused, mediaTitle: state?.mediaTitle,
                                       mediaArtist: state?.mediaArtist, lastAudibleAt: now))
            let pidText = tab.webContentPID.map(String.init) ?? "-"
            log.debug("Tab \(tab.windowIndex, privacy: .public):\(tab.tabIndex, privacy: .public) pid \(pidText, privacy: .public) audible \(isAudible, privacy: .public) muted \(isMuted, privacy: .public) \(tab.title, privacy: .private)")
        }
        return ScanResult(tabs: tabs, issue: issue, javaScriptAvailable: javaScriptAvailable,
                          mode: javaScriptAvailable ? "scripts" : "accessibility only")
    }

    /// Windows front to back, like AppleScript's; tabs in tab bar order.
    private func collect(pid: pid_t) -> [FoundTab] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.axTimeout)
        var tabs: [FoundTab] = []
        for (offset, window) in Self.elements(app, kAXWindowsAttribute).enumerated() {
            AXUIElementSetMessagingTimeout(window, Self.axTimeout)
            let windowIndex = offset + 1
            let children = Self.elements(window, kAXChildrenAttribute)
            let processID = Self.webContentPID(in: children)
            let tabBar = Self.first(in: children, depth: 1) {
                Self.string($0, kAXIdentifierAttribute)?.hasPrefix("TabBar?") == true
            }
            let buttons = tabBar.map(Self.tabButtons(in:)) ?? []
            if buttons.isEmpty {
                let toolbar = children.first { Self.string($0, kAXRoleAttribute) == kAXToolbarRole }
                let indicator = toolbar.flatMap { toolbar in
                    Self.first(in: Self.elements(toolbar, kAXChildrenAttribute), depth: 2) {
                        Self.string($0, kAXIdentifierAttribute) == SafariTabAudioSupport.audioIndicatorIdentifier
                    }
                }
                // A window with neither a page nor a tab bar is not a browser window.
                guard processID != nil || indicator != nil else { continue }
                tabs.append(FoundTab(key: TabKey(window: window, tab: nil),
                                     title: Self.string(window, kAXTitleAttribute) ?? "",
                                     windowIndex: windowIndex, tabIndex: 1, isSingle: true, isActive: true,
                                     webContentPID: processID, soundButton: indicator))
                continue
            }
            for (tabOffset, button) in buttons.enumerated() {
                AXUIElementSetMessagingTimeout(button, Self.axTimeout)
                let identifier = Self.string(button, kAXIdentifierAttribute) ?? ""
                let isActive = SafariTabAudioSupport.tabBarAttributes(identifier)?.isActive
                    ?? (Self.number(button, kAXValueAttribute) == 1)
                let speaker = Self.elements(button, kAXChildrenAttribute).first {
                    Self.string($0, kAXRoleAttribute) == kAXButtonRole
                }
                tabs.append(FoundTab(key: TabKey(window: window, tab: button),
                                     title: Self.string(button, kAXTitleAttribute) ?? "",
                                     windowIndex: windowIndex, tabIndex: tabOffset + 1, isSingle: false,
                                     isActive: isActive, webContentPID: isActive ? processID : nil,
                                     soundButton: speaker))
            }
        }
        return tabs
    }

    // MARK: Actions

    func perform(_ action: Action, on id: String, pid: pid_t, completion: @escaping @MainActor (Outcome) -> Void) {
        queue.async { self.run(action, on: id, pid: pid, mayAsk: true, completion: completion) }
    }

    private func run(_ action: Action, on id: String, pid: pid_t, mayAsk: Bool,
                     completion: @escaping @MainActor (Outcome) -> Void) {
        let now = Date()
        guard pid == self.pid, let tab = found[id] else {
            return deliver(Outcome(succeeded: false, issue: issue, javaScriptAvailable: javaScriptAvailable), completion)
        }
        if case .reveal = action {
            if let button = tab.key.tab { _ = Self.press(button) }
            let raised = AXUIElementPerformAction(tab.key.window, kAXRaiseAction as CFString) == .success
            return deliver(Outcome(succeeded: raised, issue: issue, javaScriptAvailable: javaScriptAvailable), completion)
        }

        automation = Self.automationStatus(pid: pid, prompt: false)
        if automation == .undetermined, mayAsk, !consentRequested {
            consentRequested = true
            log.info("Asking for permission to control Safari")
            consentQueue.async {
                let answer = Self.automationStatus(pid: pid, prompt: true)
                log.info("Permission to control Safari: \(String(describing: answer), privacy: .public)")
                self.queue.async { self.run(action, on: id, pid: pid, mayAsk: false, completion: completion) }
            }
            return
        }

        var outcome = Outcome(succeeded: false, issue: nil, javaScriptAvailable: false)
        switch action {
        case .setVolume(let volume):
            if scriptReady(now: now), case .ok(let json) = runScript(SafariTabAudioSupport.setVolumeScript(volume),
                                                                     on: tab, pid: pid, now: now) {
                outcome.succeeded = SafariTabAudioSupport.actionSucceeded(json)
            }
        case .toggleMute(let currentlyMuted):
            outcome = toggleMute(id: id, tab: tab, currentlyMuted: currentlyMuted, pid: pid, now: now)
            // Safari draws the speaker again a moment later: keep the tab listed until then.
            if outcome.succeeded && outcome.isMuted == false { listedAt[id] = now }
        case .togglePlayPause:
            if scriptReady(now: now), case .ok(let json) = runScript(SafariTabAudioSupport.togglePlayPauseScript,
                                                                     on: tab, pid: pid, now: now),
               let playing = SafariTabAudioSupport.playingAfterToggle(json) {
                outcome.succeeded = true
                outcome.isPaused = !playing
                pausedHere[id] = playing ? nil : now
                if playing { listedAt[id] = now }
            }
        case .reveal:
            break
        }
        outcome.issue = issue
        outcome.javaScriptAvailable = javaScriptAvailable
        deliver(outcome, completion)
    }

    /// Page scripts first; Safari's own speaker button when they cannot run.
    /// Unmuting goes back the way the mute went.
    private func toggleMute(id: String, tab: FoundTab, currentlyMuted: Bool, pid: pid_t, now: Date) -> Outcome {
        var outcome = Outcome(succeeded: false, issue: nil, javaScriptAvailable: false)
        let route = mutedHere[id]
        let mute = route == nil && !currentlyMuted
        if !mute, route == .accessibility {
            if let speaker = tab.soundButton, Self.press(speaker) {
                mutedHere[id] = nil
                outcome.succeeded = true
                outcome.isMuted = false
            }
            return outcome
        }
        if scriptReady(now: now),
           case .ok(let json) = runScript(SafariTabAudioSupport.setMutedScript(mute), on: tab, pid: pid, now: now),
           SafariTabAudioSupport.actionSucceeded(json) {
            mutedHere[id] = mute ? .script : nil
            outcome.succeeded = true
            outcome.isMuted = mute
            return outcome
        }
        // Safari's button cannot undo a mute made by a page script.
        guard mute || route == nil, let speaker = tab.soundButton, Self.press(speaker) else { return outcome }
        mutedHere[id] = mute ? .accessibility : nil
        outcome.succeeded = true
        outcome.isMuted = mute
        return outcome
    }

    private func deliver(_ outcome: Outcome, _ completion: @escaping @MainActor (Outcome) -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { completion(outcome) } }
    }

    // MARK: Page scripts

    /// Scripts need permission to control Safari and Safari's "Allow
    /// JavaScript from Apple Events"; a refusal is tried again a minute later.
    private func scriptReady(now: Date) -> Bool {
        guard automation == .granted else { return false }
        guard let refused = javaScriptRefusedAt else { return true }
        return now.timeIntervalSince(refused) >= SafariTabAudioSupport.javaScriptRetryInterval
    }

    /// Runs a script in the tab at the AppleScript indexes found by
    /// Accessibility, after checking the tab there has the same title.
    private func runScript(_ source: String, on tab: FoundTab, pid: pid_t, now: Date) -> ScriptReply {
        guard let specifier = Self.tabSpecifier(window: tab.windowIndex, tab: tab.tabIndex) else {
            return .failed(.transient, 0)
        }
        let target = NSAppleEventDescriptor(processIdentifier: pid)

        let nameEvent = Self.event(kAECoreSuite, kAEGetData, target: target)
        guard let name = Self.property("pnam", of: specifier) else { return .failed(.transient, 0) }
        nameEvent.setParam(name, forKeyword: keyDirectObject)
        let named: NSAppleEventDescriptor
        switch Self.send(nameEvent) {
        case .failure(let code):
            // Reading a name never needs page scripts, so a refusal here
            // only ever means consent.
            var failure = SafariTabAudioSupport.scriptFailure(errorNumber: code)
            if failure == .javaScriptDisabled { failure = .transient }
            return record(failure, code: code, tab: tab)
        case .success(let reply):
            named = reply
        }
        let scriptName = named.paramDescriptor(forKeyword: keyDirectObject)?.stringValue ?? ""
        guard SafariTabAudioSupport.titlesMatch(accessibility: tab.title, script: scriptName) else {
            log.info("Tab \(tab.windowIndex, privacy: .public):\(tab.tabIndex, privacy: .public) differs between Accessibility and AppleScript, skipped")
            return .mismatch
        }

        let scriptEvent = Self.event(Self.code("sfri"), Self.code("dojs"), target: target)
        scriptEvent.setParam(NSAppleEventDescriptor(string: source), forKeyword: keyDirectObject)
        scriptEvent.setParam(specifier, forKeyword: Self.code("dcnm"))
        switch Self.send(scriptEvent) {
        case .failure(let code):
            return record(SafariTabAudioSupport.scriptFailure(errorNumber: code), code: code, tab: tab)
        case .success(let reply):
            javaScriptWorks = true
            if javaScriptRefusedAt != nil {
                javaScriptRefusedAt = nil
                log.info("Safari runs page scripts again")
            }
            return .ok(reply.paramDescriptor(forKeyword: keyDirectObject)?.stringValue ?? "")
        }
    }

    private func record(_ failure: SafariScriptFailure, code: Int, tab: FoundTab) -> ScriptReply {
        switch failure {
        case .automationDenied: automation = .denied
        case .automationUndetermined: automation = .undetermined
        case .javaScriptDisabled:
            javaScriptWorks = false
            javaScriptRefusedAt = Date()
        case .transient: break
        }
        log.error("Script in tab \(tab.windowIndex, privacy: .public):\(tab.tabIndex, privacy: .public) failed: \(String(describing: failure), privacy: .public), OSStatus \(code, privacy: .public)")
        return .failed(failure, code)
    }

    // MARK: Apple Event helpers

    private static func automationStatus(pid: pid_t, prompt: Bool) -> Automation {
        let address = NSAppleEventDescriptor(processIdentifier: pid)
        switch AEDeterminePermissionToAutomateTarget(address.aeDesc, typeWildCard, typeWildCard, prompt) {
        case noErr: return .granted
        case OSStatus(errAEEventWouldRequireUserConsent): return .undetermined
        case OSStatus(errAEEventNotPermitted): return .denied
        default: return .unavailable
        }
    }

    private static func code(_ text: String) -> FourCharCode {
        text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }

    private static func event(_ eventClass: AEEventClass, _ eventID: AEEventID,
                              target: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(eventClass: eventClass, eventID: eventID, targetDescriptor: target,
                               returnID: AEReturnID(kAutoGenerateReturnID),
                               transactionID: AETransactionID(kAnyTransactionID))
    }

    /// `tab T of window W`.
    private static func tabSpecifier(window: Int, tab: Int) -> NSAppleEventDescriptor? {
        guard let window = element("cwin", index: window, in: .null()) else { return nil }
        return element("bTab", index: tab, in: window)
    }

    private static func element(_ kind: String, index: Int,
                                in container: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let specifier = NSAppleEventDescriptor.record()
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: code(kind)), forKeyword: AEKeyword(keyAEDesiredClass))
        specifier.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formAbsolutePosition)), forKeyword: AEKeyword(keyAEKeyForm))
        specifier.setDescriptor(NSAppleEventDescriptor(int32: Int32(clamping: index)), forKeyword: AEKeyword(keyAEKeyData))
        specifier.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return specifier.coerce(toDescriptorType: typeObjectSpecifier)
    }

    private static func property(_ name: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let specifier = NSAppleEventDescriptor.record()
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: typeProperty), forKeyword: AEKeyword(keyAEDesiredClass))
        specifier.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: code(name)), forKeyword: AEKeyword(keyAEKeyData))
        specifier.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return specifier.coerce(toDescriptorType: typeObjectSpecifier)
    }

    private enum SendResult {
        case success(NSAppleEventDescriptor)
        case failure(Int)
    }

    /// Never interacts: consent is asked separately, and only for an action.
    private static func send(_ event: NSAppleEventDescriptor) -> SendResult {
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord],
                                            timeout: eventTimeout)
            let status = Int(reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0)
            return status == 0 ? .success(reply) : .failure(status)
        } catch {
            return .failure((error as NSError).code)
        }
    }

    // MARK: Accessibility helpers

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    private static func number(_ element: AXUIElement, _ attribute: String) -> Int? {
        (value(element, attribute) as? NSNumber)?.intValue
    }

    private static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        value(element, attribute) as? [AXUIElement] ?? []
    }

    private static func press(_ element: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(element, axTimeout)
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    /// Page content is never entered: web areas and the browser view are
    /// skipped whole, so no page text is ever read.
    private static func isPageContent(_ element: AXUIElement) -> Bool {
        if string(element, kAXRoleAttribute) == "AXWebArea" { return true }
        return string(element, kAXIdentifierAttribute)?.hasPrefix(SafariTabAudioSupport.webViewIdentifierPrefix) == true
    }

    /// Breadth first, `depth` levels below `elements`, outside page content.
    private static func first(in elements: [AXUIElement], depth: Int,
                              where matches: (AXUIElement) -> Bool) -> AXUIElement? {
        var level = elements
        for remaining in stride(from: depth, through: 0, by: -1) {
            var next: [AXUIElement] = []
            for element in level {
                AXUIElementSetMessagingTimeout(element, axTimeout)
                if matches(element) { return element }
                if remaining > 0, !isPageContent(element) {
                    next += self.elements(element, kAXChildrenAttribute)
                }
            }
            level = next
        }
        return nil
    }

    private static func tabButtons(in tabBar: AXUIElement) -> [AXUIElement] {
        var buttons: [AXUIElement] = []
        var level = elements(tabBar, kAXChildrenAttribute)
        for _ in 0..<2 {
            var next: [AXUIElement] = []
            for element in level {
                let role = string(element, kAXRoleAttribute)
                if role == kAXRadioButtonRole, string(element, kAXSubroleAttribute) == SafariTabAudioSupport.tabButtonSubrole {
                    buttons.append(element)
                } else if role == kAXGroupRole || role == kAXListRole || role == "AXOpaqueProviderGroup" {
                    next += elements(element, kAXChildrenAttribute)
                }
            }
            guard !next.isEmpty else { break }
            level = next
        }
        return buttons
    }

    /// The pid in the browser view's identifier, found through the split
    /// group and tab group that hold it.
    private static func webContentPID(in children: [AXUIElement]) -> Int32? {
        var level = children
        for _ in 0...maxDepth {
            var next: [AXUIElement] = []
            for element in level {
                let role = string(element, kAXRoleAttribute)
                guard role == kAXSplitGroupRole || role == kAXTabGroupRole || role == kAXGroupRole else { continue }
                if let identifier = string(element, kAXIdentifierAttribute),
                   identifier.hasPrefix(SafariTabAudioSupport.webViewIdentifierPrefix) {
                    return SafariTabAudioSupport.webViewProcessID(identifier)
                }
                next += elements(element, kAXChildrenAttribute)
            }
            level = next
        }
        return nil
    }
}

// MARK: - Core Audio

/// Says whether any audio process Safari is responsible for (its WebKit GPU
/// process, in practice) is sending sound out. Listeners and the poll exist
/// only while Safari runs and the setting is on.
private final class SafariAudioActivityMonitor {
    private let queue = DispatchQueue(label: "com.vorssaint.safari-tab-audio-activity", qos: .utility)
    // Touched only on `queue`.
    private var safariPID: pid_t = 0
    private var onChange: (@MainActor (Bool) -> Void)?
    private var listListener: AudioObjectPropertyListenerBlock?
    private var outputListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var safariOwned: [AudioObjectID: Bool] = [:]
    private var running = false
    private var poll: DispatchSourceTimer?

    /// Some HAL versions change IsRunningOutput without notifying its
    /// listeners, so IsRunning and the output device list are watched too,
    /// and a slow poll catches whatever still slips through.
    private static let watchedAddresses: [AudioObjectPropertyAddress] = [
        AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain),
        AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunning,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain),
        AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyDevices,
                                   mScope: kAudioObjectPropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain),
    ]
    private static let pollInterval: TimeInterval = 2

    private static let processListAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    func start(pid: pid_t, onChange: @escaping @MainActor (Bool) -> Void) {
        queue.async {
            self.teardown()
            self.safariPID = pid
            self.onChange = onChange
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.refresh() }
            var address = Self.processListAddress
            let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address,
                                                             self.queue, listener)
            if status == noErr {
                self.listListener = listener
            } else {
                log.error("Process list listener failed, OSStatus \(status, privacy: .public)")
            }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + Self.pollInterval, repeating: Self.pollInterval, leeway: .milliseconds(500))
            timer.setEventHandler { [weak self] in self?.evaluate() }
            timer.resume()
            self.poll = timer
            self.refresh()
        }
    }

    func stop() {
        queue.async { self.teardown() }
    }

    private func teardown() {
        if let listener = listListener {
            var address = Self.processListAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
        }
        listListener = nil
        poll?.cancel()
        poll = nil
        for (object, listener) in outputListeners { removeListeners(object, listener) }
        outputListeners = [:]
        safariOwned = [:]
        safariPID = 0
        onChange = nil
        running = false
    }

    private func refresh() {
        guard safariPID > 0 else { return }
        let objects = Self.processObjects()
        let present = Set(objects)
        for (object, listener) in outputListeners where !present.contains(object) {
            removeListeners(object, listener)
            outputListeners[object] = nil
        }
        safariOwned = safariOwned.filter { present.contains($0.key) }

        var anyRunning = false
        for object in objects {
            let owned: Bool
            if let known = safariOwned[object] {
                owned = known
            } else {
                var processID: pid_t = 0
                owned = Self.read(object, kAudioProcessPropertyPID, &processID) && processID > 0
                    && (processID == safariPID || ResponsibleProcess.owner(of: processID) == safariPID)
                safariOwned[object] = owned
            }
            guard owned else { continue }
            if outputListeners[object] == nil {
                let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.evaluate() }
                var added = false
                for watched in Self.watchedAddresses {
                    var address = watched
                    if AudioObjectAddPropertyListenerBlock(object, &address, queue, listener) == noErr { added = true }
                }
                // Kept even when no listener took: the poll still reads it.
                outputListeners[object] = listener
                if !added { log.debug("No audio listener on Safari process object \(object, privacy: .public)") }
            }
            var isRunning: UInt32 = 0
            if Self.read(object, kAudioProcessPropertyIsRunningOutput, &isRunning), isRunning != 0 { anyRunning = true }
        }
        report(anyRunning)
    }

    private func evaluate() {
        guard safariPID > 0 else { return }
        let anyRunning = outputListeners.keys.contains { object in
            var isRunning: UInt32 = 0
            return Self.read(object, kAudioProcessPropertyIsRunningOutput, &isRunning) && isRunning != 0
        }
        report(anyRunning)
    }

    private func removeListeners(_ object: AudioObjectID, _ listener: @escaping AudioObjectPropertyListenerBlock) {
        for watched in Self.watchedAddresses {
            var address = watched
            AudioObjectRemovePropertyListenerBlock(object, &address, queue, listener)
        }
    }

    private func report(_ anyRunning: Bool) {
        guard anyRunning != running else { return }
        running = anyRunning
        guard let onChange else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { onChange(anyRunning) } }
    }

    private static func processObjects() -> [AudioObjectID] {
        var address = processListAddress
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    @discardableResult
    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                _ value: inout T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, UnsafeMutableRawPointer(pointer)) == noErr
        }
    }
}
