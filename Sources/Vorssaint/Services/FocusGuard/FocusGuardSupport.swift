// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Decides whether an app that just came to the front was brought there by the
/// user. macOS does not say who asked, so the answer is inferred from what the
/// user did just before. Times are system uptimes.
struct FocusGuardState {
    enum Intent {
        /// A shortcut, a desktop swipe, or a click outside the app in use: the
        /// Dock, the menu bar, another app's window.
        case switching
        /// A click or Return inside the app in use. It can open another app,
        /// as a link does, but most of the time it is just work.
        case working
    }

    struct Activation {
        let processID: pid_t
        /// Nil when the launch time is unknown.
        let launchedAt: TimeInterval?
        /// False for system dialogs, allowed apps and anything else that may
        /// always come forward.
        let isGuarded: Bool
    }

    enum Decision: Equatable {
        case accept
        case sendBack(to: pid_t)
    }

    /// How long after an action an app may still come forward because of it.
    static let responseWindow: TimeInterval = 2
    /// A launch the user asked for can take much longer to show a window.
    static let launchWindow: TimeInterval = 60
    /// Work in the current app does not excuse an app that launched on its own
    /// this recently.
    static let settlingWindow: TimeInterval = 15
    /// An app that keeps coming back wins, so the two never fight.
    static let maxSendBacks = 4
    static let sendBackPeriod: TimeInterval = 10

    /// The app the user is working in.
    private(set) var home: pid_t?
    private var intents: [(time: TimeInterval, kind: Intent)] = []
    private var sentBack: [(time: TimeInterval, processID: pid_t)] = []
    /// Launch times of apps that have already come forward once.
    private var arrived: [pid_t: TimeInterval] = [:]
    private var quietUntil: TimeInterval = 0

    init(home: pid_t?) { self.home = home }

    mutating func record(_ kind: Intent, at time: TimeInterval) {
        intents.removeAll { $0.time < time - Self.launchWindow - Self.responseWindow }
        // Key repeat and fast clicking add nothing to the last entry.
        if let last = intents.last, last.kind == kind, time - last.time < 0.1 { intents.removeLast() }
        intents.append((time, kind))
    }

    /// Waking or unlocking brings apps forward by itself.
    mutating func allowEverything(until time: TimeInterval) { quietUntil = max(quietUntil, time) }

    var lastIntent: (time: TimeInterval, kind: Intent)? { intents.last }

    func hasActed(after time: TimeInterval) -> Bool { intents.contains { $0.time > time } }

    mutating func decide(_ app: Activation, at now: TimeInterval, homeIsUsable: Bool) -> Decision {
        guard let home, app.processID != home else { return accept(app, at: now) }
        sentBack.removeAll { $0.time < now - Self.sendBackPeriod }
        let attempts = sentBack.filter { $0.processID == app.processID }.count
        guard app.isGuarded, homeIsUsable, now >= quietUntil,
              attempts < Self.maxSendBacks, !wasAskedFor(app, at: now)
        else { return accept(app, at: now) }
        sentBack.append((now, app.processID))
        return .sendBack(to: home)
    }

    private mutating func accept(_ app: Activation, at now: TimeInterval) -> Decision {
        home = app.processID
        arrived = arrived.filter { now - $0.value < Self.launchWindow }
        arrived[app.processID] = app.launchedAt
        return .accept
    }

    private func wasAskedFor(_ app: Activation, at now: TimeInterval) -> Bool {
        func acted(before time: TimeInterval, _ kinds: [Intent]) -> Bool {
            intents.contains { $0.time <= time && $0.time >= time - Self.responseWindow && kinds.contains($0.kind) }
        }
        if acted(before: now, [.switching]) { return true }
        // Process ids are reused, so the launch has to match too.
        let hasArrived = arrived[app.processID].map { abs($0 - (app.launchedAt ?? 0)) < 1 } ?? false
        if !hasArrived, let launchedAt = app.launchedAt, now - launchedAt < Self.launchWindow {
            if acted(before: launchedAt, [.switching, .working]) { return true }
            if now - launchedAt < Self.settlingWindow { return false }
        }
        return acted(before: now, [.working])
    }
}

enum FocusGuardSupport {
    /// What the system sends for a swipe between desktops or into Mission
    /// Control. It has no public name.
    static let desktopSwipe = CGEventType(rawValue: 30)!

    static let eventMask: CGEventMask = [CGEventType.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown,
                                         .keyDown, .flagsChanged, desktopSwipe]
        .reduce(0) { $0 | CGEventMask(1) << CGEventMask($1.rawValue) }

    /// System dialogs that need an answer. Holding them back would hide a
    /// question from the user.
    static let alwaysAllowed: Set<String> = [
        "com.apple.loginwindow", "com.apple.SecurityAgent", "com.apple.coreservices.uiagent",
        "com.apple.UserNotificationCenter", "com.apple.ScreenSaver.Engine", "com.apple.dock",
    ]

    private static let returnKeys: Set<Int64> = [36, 76]
    /// F1 to F12, then the Mission Control, Launchpad and Spotlight keys.
    private static let functionKeys: Set<Int64> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 160, 131, 177]
    /// Command, Option, Control and Globe. Releasing one ends the app switcher.
    private static let modifierKeys: Set<Int64> = [54, 55, 58, 61, 59, 62, 63]

    /// Nil for keys that never switch apps, such as plain typing.
    static func intent(type: CGEventType, keyCode: Int64, flags: CGEventFlags) -> FocusGuardState.Intent? {
        switch type {
        case desktopSwipe: return .switching
        case .flagsChanged: return modifierKeys.contains(keyCode) ? .switching : nil
        case .keyDown:
            if functionKeys.contains(keyCode)
                || !flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) { return .switching }
            return returnKeys.contains(keyCode) ? .working : nil
        default: return nil
        }
    }

    static func isGuarded(bundleIdentifier: String?, isRegularApp: Bool, allowed: [String]) -> Bool {
        guard isRegularApp, let bundleIdentifier else { return false }
        return !alwaysAllowed.contains(bundleIdentifier) && !allowed.contains(bundleIdentifier)
    }
}
