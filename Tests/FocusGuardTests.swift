// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum FocusGuardTests {
    private static let editor: pid_t = 10
    private static let docker: pid_t = 20

    static func run(_ suite: TestSuite) {
        /// What happens when an app comes forward at 100 s while the user is in the editor.
        func decide(_ actions: [(TimeInterval, FocusGuardState.Intent)] = [], launchedAt: TimeInterval? = 0,
                    guarded: Bool = true, homeIsUsable: Bool = true) -> FocusGuardState.Decision {
            var state = FocusGuardState(home: editor)
            actions.forEach { state.record($0.1, at: $0.0) }
            return state.decide(.init(processID: docker, launchedAt: launchedAt, isGuarded: guarded),
                                at: 100, homeIsUsable: homeIsUsable)
        }
        let sentBack = FocusGuardState.Decision.sendBack(to: editor)

        suite.expect(decide() == sentBack, "an app nobody asked for is sent back")
        suite.expect(decide(launchedAt: nil) == sentBack, "an unknown launch time does not excuse an app")
        suite.expect(decide([(99.5, .switching)]) == .accept, "a shortcut or a Dock click lets the app forward")
        suite.expect(decide([(90, .switching)]) == sentBack, "an old shortcut does not")
        suite.expect(decide([(99, .working)]) == .accept, "a link clicked in the current app may open a running app")

        suite.expect(decide([(69, .switching)], launchedAt: 70) == .accept,
                     "an app the user launched may take its time to show a window")
        suite.expect(decide([(94, .working)], launchedAt: 95) == .accept,
                     "a launch started from inside the current app counts too")
        suite.expect(decide([(99, .working)], launchedAt: 92) == sentBack,
                     "working in the editor does not excuse an app something else just launched")
        suite.expect(decide([(99, .switching)], launchedAt: 92) == .accept,
                     "switching to that app does")

        suite.expect(decide(guarded: false) == .accept, "allowed apps and system dialogs come forward")
        suite.expect(decide(homeIsUsable: false) == .accept, "quitting or hiding an app may bring up the next one")

        var returning = FocusGuardState(home: editor)
        returning.record(.switching, at: 69)
        let launched = FocusGuardState.Activation(processID: docker, launchedAt: 70, isGuarded: true)
        let arrival = returning.decide(launched, at: 71, homeIsUsable: true)
        returning.record(.switching, at: 75)
        _ = returning.decide(.init(processID: editor, launchedAt: 0, isGuarded: true), at: 75, homeIsUsable: true)
        suite.expect(arrival == .accept && returning.decide(launched, at: 90, homeIsUsable: true) == sentBack,
                     "a launch excuses the app's first appearance, not its later ones")

        var waking = FocusGuardState(home: editor)
        waking.allowEverything(until: 101)
        suite.expect(waking.decide(.init(processID: docker, launchedAt: 0, isGuarded: true), at: 100,
                                   homeIsUsable: true) == .accept, "waking the Mac moves apps by itself")

        var stubborn = FocusGuardState(home: editor)
        let results = (0..<6).map { step in
            stubborn.decide(.init(processID: docker, launchedAt: 0, isGuarded: true),
                            at: 100 + Double(step), homeIsUsable: true)
        }
        suite.expect(results == Array(repeating: sentBack, count: 4) + [.accept, .accept],
                     "an app that keeps coming back is let through instead of flickering")
        suite.expect(stubborn.home == docker, "the app let through becomes the one in use")
        suite.expect(stubborn.decide(.init(processID: editor, launchedAt: 0, isGuarded: true), at: 120,
                                     homeIsUsable: true) == .sendBack(to: docker),
                     "and is then protected in turn")

        func intent(_ type: CGEventType, _ key: Int64 = 0, _ flags: CGEventFlags = []) -> FocusGuardState.Intent? {
            FocusGuardSupport.intent(type: type, keyCode: key, flags: flags)
        }
        suite.expect(intent(.keyDown, 0) == nil && intent(.keyDown, 0, .maskShift) == nil, "typing is not switching")
        suite.expect(intent(.keyDown, 36) == .working, "Return may open something")
        suite.expect(intent(.keyDown, 48, .maskCommand) == .switching && intent(.flagsChanged, 55) == .switching,
                     "Command-Tab counts when pressed and when released")
        suite.expect(intent(.flagsChanged, 56) == nil, "Shift does not")
        suite.expect(intent(.keyDown, 160) == .switching, "the Mission Control key counts")
        suite.expect(intent(FocusGuardSupport.desktopSwipe) == .switching, "a swipe between desktops counts")

        func guarded(_ id: String?, regular: Bool = true) -> Bool {
            FocusGuardSupport.isGuarded(bundleIdentifier: id, isRegularApp: regular, allowed: ["com.example.allowed"])
        }
        suite.expect(guarded("com.docker.docker"), "ordinary apps are guarded")
        suite.expect(!guarded("com.example.allowed") && !guarded("com.apple.SecurityAgent")
                        && !guarded("com.example.agent", regular: false) && !guarded(nil),
                     "allowed apps, password prompts and background agents are not")
    }
}
