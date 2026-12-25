// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import UniformTypeIdentifiers
#if VORSSAINT_DEVELOPMENT
import os
#endif

/// Returns the user to the app they were using when another one comes to the
/// front without being asked. It reacts after the switch, because macOS offers
/// no way to refuse one. Requires Accessibility.
final class FocusGuardService: ObservableObject {
    static let shared = FocusGuardService()

    struct Stopped: Identifiable {
        let bundleIdentifier: String
        let time: Date
        var id: String { bundleIdentifier }
    }

    @Published private(set) var isRunning = false
    @Published private(set) var allowedApps: [String] = []
    /// The latest apps sent back, newest first, so a wrong guess is one click
    /// to correct. Never saved.
    @Published private(set) var recentlyStopped: [Stopped] = []

    private var state = FocusGuardState(home: nil)
    private var eventTap: EventTap?
    private var observers: [NSObjectProtocol] = []
    private var browsers: Set<String> = []
    #if VORSSAINT_DEVELOPMENT
    private static let log = Logger(subsystem: "com.vorssaint.focus-guard", category: "decisions")
    #endif
    private static let wakeGrace: TimeInterval = 3
    private static let confirmationDelay: TimeInterval = 0.5

    private init() {
        reloadAllowedApps()
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    private static var isWanted: Bool {
        AppFeature.focusGuard.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.focusGuardEnabled)
    }

    func syncWithPreferences() {
        reloadAllowedApps()
        if SessionActivitySupport.tapShouldRun(featureWanted: Self.isWanted,
                                               accessibilityGranted: AXIsProcessTrusted(),
                                               sessionIsActive: SessionActivity.shared.isActive) {
            start()
        } else {
            stop()
        }
    }

    func suspend() { stop() }

    func allow(_ bundleIdentifier: String) {
        save(allowedApps + [bundleIdentifier])
        recentlyStopped.removeAll { $0.bundleIdentifier == bundleIdentifier }
    }

    func removeAllowed(_ bundleIdentifier: String) {
        save(allowedApps.filter { $0 != bundleIdentifier })
    }

    private func save(_ apps: [String]) {
        UserDefaults.standard.set(Defaults.sanitizedBundleIdentifierList(apps), forKey: DefaultsKey.focusGuardAllowedApps)
        reloadAllowedApps()
    }

    private func reloadAllowedApps() {
        let saved = UserDefaults.standard.stringArray(forKey: DefaultsKey.focusGuardAllowedApps) ?? []
        if saved != allowedApps { allowedApps = saved }
    }

    // MARK: Lifecycle

    private func start() {
        if let eventTap {
            guard !eventTap.isActive else { return }
            stop()
        }
        let tap = EventTap(
            options: .listenOnly,
            mask: FocusGuardSupport.eventMask,
            onRearmRefused: { [weak self] refused in
                guard let self, self.eventTap === refused else { return }
                self.stop()
                self.syncWithPreferences()
            },
            handler: { [weak self] type, event in
                self?.observe(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            rearm: {
                SessionActivitySupport.tapShouldRun(featureWanted: Self.isWanted,
                                                    accessibilityGranted: AXIsProcessTrusted(),
                                                    sessionIsActive: SessionActivity.shared.isActive)
            })
        guard tap.install() else { return }
        eventTap = tap
        state = FocusGuardState(home: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        state.allowEverything(until: Self.now + Self.wakeGrace)

        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                               object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                else { return }
                self?.appCameForward(app)
            },
        ]
        observers += [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification].map {
            center.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                self?.state.allowEverything(until: Self.now + Self.wakeGrace)
            }
        }
        browsers = Self.installedBrowsers()
        isRunning = true
    }

    private func stop() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        eventTap?.stop()
        eventTap = nil
        if isRunning { isRunning = false }
    }

    /// Apps that open both web addresses and web pages. Terminals claim only
    /// the first and text editors only the second.
    private static func installedBrowsers() -> Set<String> {
        guard let address = URL(string: "https://example.com") else { return [] }
        let opensAddresses = Set(NSWorkspace.shared.urlsForApplications(toOpen: address))
        return Set(NSWorkspace.shared.urlsForApplications(toOpen: UTType.html)
            .filter(opensAddresses.contains).compactMap { Bundle(url: $0)?.bundleIdentifier })
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: What the user does

    private func observe(type: CGEventType, event: CGEvent) {
        // Events another program posts are not the user acting: an agent that
        // clicks around must not count. Our own reposted clicks do.
        let source = event.getIntegerValueField(.eventSourceUnixProcessID)
        guard source == 0 || source == Int64(getpid()) else { return }
        switch type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown:
            state.record(isInsideHome(event.location) ? .working : .switching, at: Self.now)
        default:
            state.recordKey(type: type, keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                            flags: event.flags, character: type == .keyDown ? Self.character(of: event) : "",
                            at: Self.now)
        }
    }

    /// The typed character, so shortcuts are recognized on every keyboard layout.
    private static func character(of event: CGEvent) -> String {
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: buffer.count, actualStringLength: &length,
                                       unicodeString: &buffer)
        return String(utf16CodeUnits: buffer, count: length)
    }

    private func isInsideHome(_ point: CGPoint) -> Bool {
        guard let home = state.home, let owner = Self.windowOwner(at: point) else { return false }
        return owner == home
    }

    private static func windowOwner(at point: CGPoint) -> pid_t? {
        guard let window = WindowServerSupport.receivingWindow(at: point),
              let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String: Any]]
        else { return nil }
        return info.first?[kCGWindowOwnerPID as String] as? pid_t
    }

    // MARK: What apps do

    private func appCameForward(_ app: NSRunningApplication) {
        // Vorssaint takes focus for an instant while it hands it to another app.
        let isSelf = app.processIdentifier == getpid()
        if isSelf, ActivationHandoff.isHandingOff { return }

        let now = Self.now
        let home = state.home.flatMap(NSRunningApplication.init(processIdentifier:))
        let guarded = !isSelf && !followsPointer(app)
            && FocusGuardSupport.isGuarded(bundleIdentifier: app.bundleIdentifier, bundlePath: app.bundleURL?.path,
                                           isRegularApp: app.activationPolicy == .regular, allowed: allowedApps)
        let decision = state.decide(
            .init(processID: app.processIdentifier,
                  launchedAt: app.launchDate.map { now + $0.timeIntervalSinceNow },
                  isGuarded: guarded,
                  involvesBrowser: [app, home].contains { $0?.bundleIdentifier.map(browsers.contains) ?? false }),
            at: now,
            // Hiding or quitting an app always brings another one forward.
            homeIsUsable: home.map { !$0.isTerminated && !$0.isHidden } ?? false)
        #if VORSSAINT_DEVELOPMENT
        let last = state.lastIntent.map { "\($0.kind) \(Int((now - $0.time) * 1000)) ms ago" } ?? "none"
        Self.log.notice("""
            \(app.bundleIdentifier ?? "?", privacy: .public) came forward over \
            \(home?.bundleIdentifier ?? "?", privacy: .public): \(String(describing: decision), privacy: .public), \
            guarded \(guarded), last action \(last, privacy: .public)
            """)
        #endif
        guard case .sendBack = decision, let home else { return }
        noteStopped(app)
        sendBack(to: home, from: app, at: now)
    }

    /// With focus follows mouse, resting the pointer on a window is the request.
    private func followsPointer(_ app: NSRunningApplication) -> Bool {
        guard AppFeature.focusFollowsMouse.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.focusFollowsMouseEnabled),
              let point = CGEvent(source: nil)?.location else { return false }
        return Self.windowOwner(at: point) == app.processIdentifier
    }

    private func sendBack(to home: NSRunningApplication, from intruder: NSRunningApplication, at time: TimeInterval) {
        WindowActivator.activate(pid: home.processIdentifier,
                                 windowID: WindowActivator.focusedWindowID(for: home.processIdentifier),
                                 appName: home.localizedName ?? "",
                                 retry: false)
        // An app that is still launching can take focus again without a second
        // notification. Ask once more, unless the user has moved on.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.confirmationDelay) { [weak self] in
            guard let self, self.isRunning, self.state.home == home.processIdentifier,
                  !self.state.hasActed(after: time), !home.isTerminated, !home.isHidden,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == intruder.processIdentifier
            else { return }
            ActivationHandoff.yield(to: home)
            home.activate()
        }
    }

    private func noteStopped(_ app: NSRunningApplication) {
        guard let bundleIdentifier = app.bundleIdentifier else { return }
        let entry = Stopped(bundleIdentifier: bundleIdentifier, time: Date())
        recentlyStopped = Array(([entry] + recentlyStopped.filter { $0.id != entry.id }).prefix(5))
    }
}
