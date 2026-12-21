// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The production app shortcut and Dock window rotation run against a small
/// desktop double: one app, its windows, and the order they sit in on screen.
enum CommandBarAppShortcutContract {
    typealias AXUIElement = Element
    final class Element {
        let id: CGWindowID?
        init(_ id: CGWindowID?) { self.id = id }
    }

    /// Windows of the app under test, and what the shortcut did to them.
    enum Desktop {
        static let pid: pid_t = 501
        static var windows: [Element] = []
        /// Front to back, this Space only, as the window server lists them.
        static var onScreen: [CGWindowID] = []
        static var hasFullscreen = false
        static var ownsFrontWindow = true
        static var trusted = true
        static var cycles = true
        static var hides = 0
        static var opens = 0
        static var requests = 0

        static func reset(windows ids: [CGWindowID], onScreen visible: [CGWindowID]? = nil) {
            windows = ids.map { Element($0) }
            onScreen = visible ?? ids
            hasFullscreen = false
            ownsFrontWindow = true
            trusted = true
            cycles = true
            hides = 0
            opens = 0
            requests = 0
        }
    }

    final class Running {
        let isActive = true
        let isHidden = false
        let processIdentifier = Desktop.pid
        func hide() { Desktop.hides += 1 }
    }
    enum NSWorkspace {
        final class Shared { let frontmostApplication: Running? = Running() }
        static let shared = Shared()
    }
    enum NSSound { static func beep() {} }
    enum WindowServerSupport {
        static func onScreenWindowInfo() -> [[String: Any]] { [] }
        static func frontWindowOwner(in windows: [[String: Any]]) -> pid_t? {
            Desktop.ownsFrontWindow ? Desktop.pid : nil
        }
    }
    final class Permissions {
        static let shared = Permissions()
        func requestAccessibility() { Desktop.requests += 1 }
    }
    enum UserDefaults {
        final class Store {
            func data(forKey key: String) -> Data? { nil }
            func bool(forKey key: String) -> Bool {
                key == DefaultsKey.commandBarAppShortcutCyclesWindows && Desktop.cycles
            }
        }
        static let standard = Store()
    }
    enum AppFeature {
        struct Feature { let isAvailable = true }
        static let commandBar = Feature()
    }
    enum CommandBarCatalog { static func runScriptDirectly(_ link: CommandBarLink) {} }
    enum AXWindowResolver { static func windowID(for window: Element) -> CGWindowID? { window.id } }

    static func AXIsProcessTrusted() -> Bool { Desktop.trusted }
    static func AXUIElementCreateApplication(_ pid: pid_t) -> Element { Element(nil) }
    static func AXUIElementSetMessagingTimeout(_ element: Element, _ timeout: Float) {}
    static func AXUIElementSetAttributeValue(_ element: Element, _ attribute: CFString, _ value: Element) {}
    static func AXUIElementPerformAction(_ element: Element, _ action: CFString) {
        guard let id = element.id else { return }
        Desktop.onScreen.removeAll { $0 == id }
        Desktop.onScreen.insert(id, at: 0)
    }

    struct Entry { let needsPrompt = false, keepsBarOpen = false }
    class Fixture {
        static let key = "app.bundle.com.example.editor"
        var pendingAppShortcut = CommandBarRowShortcuts.PendingAppLaunch()
        let rowShortcuts = [Fixture.key: GlobalShortcut(keyCode: 18, modifiers: [.option])]
        let presentationID = UUID()
        let hiddenCache: Set<String> = []
        var isVisible = false
        func freshFullEntry(forStableKey key: String) -> Entry? { Entry() }
        func loadAppsIfNeeded(for id: UUID) {}
        func isEnabled(_ source: CommandBarSource) -> Bool { true }
        func show(promptingFor key: String?) {}
        func hide() { isVisible = false }
        func installedApp(for entry: Entry) -> String? { "Editor" }
        func runningApplication(for app: String) -> Running? { Running() }
        func finish(_ entry: Entry, value: Int?) { Desktop.opens += 1 }
    }

    static func run(_ suite: TestSuite) {
        let bar = Service()
        func press() { bar.runRow(withStableKey: Fixture.key) }

        Desktop.reset(windows: [1, 2, 3])
        var shown: [CGWindowID] = []
        for _ in 0..<4 {
            press()
            shown.append(Desktop.onScreen[0])
        }
        suite.expect(shown == [3, 2, 1, 3] && Desktop.hides == 0 && Desktop.opens == 0,
                     "repeated presses visit every window of the app in front and start over: \(shown)")

        Desktop.reset(windows: [1, 2, 3])
        Desktop.cycles = false
        press()
        suite.expect(Desktop.hides == 1 && Desktop.onScreen == [1, 2, 3],
                     "with the switch off, the shortcut still hides the app in front")

        Desktop.reset(windows: [1])
        press()
        suite.expect(Desktop.hides == 1, "an app with one window still hides")

        Desktop.reset(windows: [1, 2], onScreen: [1])
        press()
        suite.expect(Desktop.hides == 1 && Desktop.onScreen == [1],
                     "a window on another Space is never raised, so the app hides")

        Desktop.reset(windows: [1, 2])
        Desktop.hasFullscreen = true
        press()
        suite.expect(Desktop.hides == 1 && Desktop.onScreen == [1, 2],
                     "an app with a full-screen window does not rotate")

        Desktop.reset(windows: [1, 2])
        Desktop.trusted = false
        press()
        suite.expect(Desktop.requests == 1 && Desktop.hides == 0 && Desktop.onScreen == [1, 2],
                     "without Accessibility the shortcut asks for it instead of hiding the app")

        Desktop.reset(windows: [1, 2])
        Desktop.ownsFrontWindow = false
        press()
        suite.expect(Desktop.opens == 1 && Desktop.hides == 0 && Desktop.onScreen == [1, 2],
                     "an app behind another one comes forward before its windows rotate")

        Desktop.reset(windows: [1, 2])
        bar.isVisible = true
        press()
        suite.expect(Desktop.opens == 1 && !bar.isVisible && Desktop.onScreen == [1, 2],
                     "with the bar open the shortcut opens the app instead of rotating its windows")
    }
}
