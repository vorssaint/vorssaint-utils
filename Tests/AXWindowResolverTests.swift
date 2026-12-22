// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import CoreGraphics
import Foundation

/// Runs the production resolver against simulated AX replies and a monotonic
/// clock. No remote process, Accessibility permission or WindowServer is used.
enum AXWindowResolverTests {
    final class Element: NSObject {
        let pid: pid_t
        let windowID: CGWindowID
        var role = kAXWindowRole as String
        var windowResult: AXError = .success
        var roleResult: AXError = .success
        var pidResult: AXError = .success
        var windowDuration: TimeInterval = 0
        var roleDuration: TimeInterval = 0
        var timeout: Float?
        var timeoutResult: AXError = .success
        var minimized: Bool?

        init(pid: pid_t = 10, windowID: CGWindowID) {
            self.pid = pid
            self.windowID = windowID
        }
    }

    enum Resolver {
        typealias AXUIElement = Element
        struct ProcessInfo {
            static var processInfo = ProcessInfo()
            let processIdentifier: pid_t = 99
            var systemUptime: TimeInterval = 10
        }
        struct Call {
            let element: Element
            let operation: String
            let started: TimeInterval
            let timeout: Float?
        }
        /// The window server's side of the question, answered from a table.
        /// The decision itself is the production one.
        enum SpaceWindowBridge {
            static var orderedIn: [CGWindowID: Bool] = [:]
            static var hiddenApps: Set<pid_t> = []
            static var hiddenWithApp: Set<CGWindowID>?
            static var minimizedTags: [CGWindowID: Bool] = [:]

            static func reset() {
                orderedIn = [:]
                hiddenApps = []
                hiddenWithApp = nil
                minimizedTags = [:]
            }

            static func unlistedWindowWasClosed(_ windowID: CGWindowID, ownerPID: pid_t,
                                                isMinimized: () -> Bool?) -> Bool {
                SpaceHopSupport.unlistedWindowWasClosed(
                    isOrderedIn: orderedIn[windowID],
                    appIsHidden: hiddenApps.contains(ownerPID),
                    isHiddenWithApp: hiddenWithApp?.contains(windowID),
                    isMinimized: { minimizedTags[windowID] ?? isMinimized() })
            }
        }
        /// The app each pid belongs to, answered from a table.
        static var bundleIdentifiers: [pid_t: String] = [:]
        static func bundleIdentifier(of pid: pid_t) -> String? { bundleIdentifiers[pid] }
        static var published: [Element] = []
        static var main: Element?
        static var focused: Element?
        static var publishedResult: AXError = .success
        static var remote: [UInt64: Element] = [:]
        static var remoteDefault: Element?
        static var hiddenWindows = HiddenWindowMemory<Element>()
        static var tokens: [[UInt8]] = []
        static var calls: [Call] = []
        static var createWithRemoteToken: ((CFData) -> Unmanaged<Element>?)? = createRemote

        static func reset() {
            ProcessInfo.processInfo = ProcessInfo()
            bundleIdentifiers = [:]
            published = []
            main = nil
            focused = nil
            publishedResult = .success
            remote = [:]
            remoteDefault = nil
            hiddenWindows = HiddenWindowMemory()
            tokens = []
            calls = []
            createWithRemoteToken = createRemote
            SpaceWindowBridge.reset()
        }

        static func createRemote(_ data: CFData) -> Unmanaged<Element>? {
            let bytes = [UInt8](data as Data)
            tokens.append(bytes)
            guard bytes.count == 20 else { return nil }
            let identifier = bytes[12..<20].enumerated().reduce(UInt64(0)) {
                $0 | UInt64($1.element) << UInt64($1.offset * 8)
            }
            guard let element = remote[identifier] ?? remoteDefault else { return nil }
            return Unmanaged.passRetained(element)
        }

        static func AXUIElementGetPid(_ element: Element, _ pid: inout pid_t) -> AXError {
            pid = element.pid
            return element.pidResult
        }

        @discardableResult
        static func AXUIElementSetMessagingTimeout(_ element: Element, _ timeout: Float) -> AXError {
            element.timeout = timeout
            return element.timeoutResult
        }

        static func _AXUIElementGetWindow(_ element: Element, _ id: inout CGWindowID) -> AXError {
            calls.append(Call(element: element, operation: "window",
                              started: ProcessInfo.processInfo.systemUptime, timeout: element.timeout))
            ProcessInfo.processInfo.systemUptime += element.windowDuration
            id = element.windowID
            return element.windowResult
        }

        static func AXUIElementCopyAttributeValue(_ element: Element, _ attribute: CFString,
                                                  _ value: inout CFTypeRef?) -> AXError {
            let attribute = attribute as String
            calls.append(Call(element: element, operation: attribute,
                              started: ProcessInfo.processInfo.systemUptime, timeout: element.timeout))
            if attribute == (kAXWindowsAttribute as String) {
                value = published as NSArray
                return publishedResult
            }
            if attribute == (kAXMainWindowAttribute as String) {
                value = main
                return main == nil ? .noValue : .success
            }
            if attribute == (kAXFocusedWindowAttribute as String) {
                value = focused
                return focused == nil ? .noValue : .success
            }
            if attribute == (kAXRoleAttribute as String) {
                ProcessInfo.processInfo.systemUptime += element.roleDuration
                value = element.role as NSString
                return element.roleResult
            }
            if attribute == (kAXMinimizedAttribute as String), let minimized = element.minimized {
                value = minimized as NSNumber
                return .success
            }
            return .attributeUnsupported
        }

        static func CFGetTypeID(_ value: CFTypeRef) -> CFTypeID { value is Element ? 42 : 0 }
        static func AXUIElementGetTypeID() -> CFTypeID { 42 }
    }

    static func run(_ suite: TestSuite) {
        defer { Resolver.reset() }
        let app = Element(windowID: 0)
        let target = Element(windowID: 77)
        let sibling = Element(windowID: 88)

        Resolver.reset()
        Resolver.published = [sibling, target]
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === target && Resolver.tokens.isEmpty,
                     "a published exact window resolves without a remote probe or sibling substitution")
        suite.expect(target.timeout == Float(0.35),
                     "a published window receives its own ordinary action timeout")

        Resolver.reset()
        let publishedChild = Element(windowID: 77)
        publishedChild.role = kAXGroupRole as String
        Resolver.published = [publishedChild, target]
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === target && Resolver.tokens.isEmpty,
                     "a published child with the correct containing-window id cannot replace its window root")

        Resolver.reset()
        Resolver.main = publishedChild
        Resolver.focused = target
        suite.expect(Resolver.element(for: 77, in: app) === target && Resolver.tokens.isEmpty,
                     "a main reference with the wrong role does not hide the exact focused window root")

        // A few media apps give their main window the layout area role
        // (issue #2231). In any other app a layout area is a child like any
        // other, and it reports its containing window's id.
        let layoutArea = Element(windowID: 77)
        layoutArea.role = "AXLayoutArea"
        for owner in [nil, "com.example.editor", "com.electron.lark"] as [String?] {
            Resolver.reset()
            Resolver.bundleIdentifiers[10] = owner
            Resolver.published = [layoutArea, target]
            suite.expect(Resolver.element(for: 77, in: app, pid: 10) === target && Resolver.tokens.isEmpty,
                         "a published layout area of an unknown or unrelated app cannot replace its window root")
            Resolver.published = [layoutArea]
            Resolver.main = layoutArea
            Resolver.focused = layoutArea
            suite.expect(Resolver.element(for: 77, in: app) == nil,
                         "a layout area alone is no action target outside the supported media apps")
        }
        Resolver.reset()
        Resolver.bundleIdentifiers[10] = "com.adobe.PremierePro.26"
        Resolver.published = [sibling, layoutArea]
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === layoutArea && Resolver.tokens.isEmpty
                        && layoutArea.timeout == Float(0.35),
                     "a supported media app's published layout area resolves as its window")
        Resolver.published = []
        Resolver.focused = layoutArea
        suite.expect(Resolver.element(for: 77, in: app) === layoutArea,
                     "a supported media app's focused layout area resolves as its window")
        Resolver.reset()
        Resolver.bundleIdentifiers[10] = "com.adobe.PremierePro.26"
        Resolver.published = [publishedChild, target]
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === target,
                     "a supported media app's other child roles still cannot replace a window root")

        Resolver.reset()
        let unansweredRole = Element(windowID: 77)
        unansweredRole.roleResult = .cannotComplete
        Resolver.published = [unansweredRole]
        Resolver.focused = target
        suite.expect(Resolver.element(for: 77, in: app) === target,
                     "an unanswered published role does not prevent the focused-window fallback")

        Resolver.reset()
        Resolver.main = target
        suite.expect(Resolver.element(for: 77, in: app) === target && Resolver.tokens.isEmpty,
                     "the main-window reference resolves even without remote probing enabled")
        suite.expect(Resolver.calls.map(\.operation) == [kAXWindowsAttribute as String,
                                                        kAXMainWindowAttribute as String,
                                                        "window", kAXRoleAttribute as String],
                     "main-window resolution reads its own reference and role without consulting focused-window")
        Resolver.reset()
        Resolver.main = sibling
        Resolver.focused = target
        suite.expect(Resolver.element(for: 77, in: app) === target && Resolver.tokens.isEmpty,
                     "a sibling main window cannot replace the exact focused target")
        suite.expect(Resolver.calls.map(\.operation) == [kAXWindowsAttribute as String,
                                                        kAXMainWindowAttribute as String, "window",
                                                        kAXFocusedWindowAttribute as String,
                                                        "window", kAXRoleAttribute as String],
                     "focused-window resolution follows the main reference and reads the target's distinct role")

        Resolver.reset()
        Resolver.publishedResult = .cannotComplete
        Resolver.focused = target
        suite.expect(Resolver.element(for: 77, in: app) === target,
                     "a failed published list still permits an exact focused-window reference")

        Resolver.reset()
        Resolver.remote[0] = target
        suite.expect(Resolver.element(for: 77, in: app) == nil && Resolver.tokens.isEmpty,
                     "ordinary reads do not opt into remote enumeration")

        for (windowID, owner, requestedPID) in [(CGWindowID(0), pid_t(10), pid_t(10)),
                                               (77, 99, 99), (77, 0, 0), (77, 10, 20)] {
            Resolver.reset()
            Resolver.published = [target]
            suite.expect(Resolver.element(for: windowID, in: Element(pid: owner, windowID: 0),
                                          pid: requestedPID) == nil
                            && Resolver.calls.isEmpty && Resolver.tokens.isEmpty,
                         "zero window IDs, own/invalid owners and mismatched PIDs stop before any AX query")
        }
        Resolver.reset()
        let invalidApp = Element(windowID: 0)
        invalidApp.pidResult = .invalidUIElement
        suite.expect(Resolver.element(for: 77, in: invalidApp, pid: 10) == nil && Resolver.calls.isEmpty,
                     "an unresolved owner stops before inspecting its Accessibility tree")

        Resolver.reset()
        Resolver.createWithRemoteToken = nil
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) == nil && Resolver.tokens.isEmpty,
                     "a missing private symbol leaves the normal fallback available")

        Resolver.reset()
        let child = Element(windowID: 77)
        child.role = kAXButtonRole as String
        Resolver.remote = [0: sibling, 1: child, 2: target]
        let resolved = Resolver.element(for: 77, in: app, pid: 10)
        let bytes = Resolver.tokens.first ?? []
        suite.expect(resolved === target && Resolver.tokens.count == 3,
                     "remote resolution skips sibling IDs and child elements with the target window ID")
        suite.expect(bytes.count == 20 && Array(bytes.prefix(4)) == [10, 0, 0, 0]
                        && Array(bytes[8..<12]) == [0x6f, 0x63, 0x6f, 0x63],
                     "remote tokens encode the requested owner and the expected Cocoa token marker")
        suite.expect(target.timeout == Float(0.35),
                     "a resolved window restores the ordinary timeout before subsequent activation work")
        let remoteCalls = Resolver.calls.filter { $0.element !== app }
        suite.expect(!remoteCalls.isEmpty && remoteCalls.allSatisfy {
            guard let timeout = $0.timeout else { return false }
            return timeout > 0 && timeout <= 0.05
        }, "every remote window and role read has its own short nonzero timeout")

        Resolver.reset()
        let invalidRemote = Element(windowID: 77)
        invalidRemote.timeoutResult = .invalidUIElement
        Resolver.remote = [0: invalidRemote, 1: target]
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === target
                        && !Resolver.calls.contains { $0.element === invalidRemote },
                     "an element that refuses a timeout is never queried and cannot block the fallback candidate")

        Resolver.reset()
        let hung = Element(windowID: 77)
        hung.windowResult = .cannotComplete
        Resolver.remoteDefault = hung
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) == nil && Resolver.tokens.count == 1,
                     "an unresponsive remote process stops the probe after its first failed message")

        Resolver.reset()
        let hungRole = Element(windowID: 77)
        hungRole.roleResult = .cannotComplete
        Resolver.remoteDefault = hungRole
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) == nil && Resolver.tokens.count == 1,
                     "a timed-out role read does not continue enumerating the same unresponsive process")

        Resolver.reset()
        let slow = Element(windowID: 88)
        slow.windowDuration = 0.06
        Resolver.remoteDefault = slow
        func slowLookup(searchesLonger: Bool, budget: TimeInterval) -> Bool {
            Resolver.tokens = []
            Resolver.calls = []
            let candidates = Int((budget / 0.06).rounded(.up))
            let found = Resolver.element(for: 77, in: app, pid: 10, searchesLonger: searchesLonger)
            let last = Resolver.calls.last { $0.element === slow }?.timeout
            return found == nil && Resolver.tokens.count == candidates && last.map { $0 > 0 && $0 < 0.031 } == true
        }
        suite.expect(slowLookup(searchesLonger: false, budget: Resolver.remoteLookupBudget)
                        && slowLookup(searchesLonger: true, budget: Resolver.chosenWindowBudget),
                     "the remote deadline is checked per candidate and the last one receives only the remaining budget")

        // A window the user picked can sit behind more elements than the
        // switcher's shared title budget reaches: Safari's private window
        // answered after 0.17 s on 26.7. A close that polls must not block
        // the main thread for that long on every try.
        for searchesLonger in [true, false] {
            Resolver.reset()
            let older = Element(windowID: 88)
            older.windowDuration = 0.03
            Resolver.remoteDefault = older
            Resolver.remote[10] = target
            let found = Resolver.element(for: 77, in: app, pid: 10, searchesLonger: searchesLonger)
            suite.expect(searchesLonger ? found === target : found == nil,
                         searchesLonger ? "the chosen window is found past the switcher's shared title budget"
                            : "a lookup that can repeat keeps the short budget")
        }

        // A busy app misses single answers. A search nobody waits for keeps
        // what it has and goes on; one that a click waits for gives up.
        for outlasts in [true, false] {
            Resolver.reset()
            let first = Element(windowID: 77), last = Element(windowID: 78), busy = Element(windowID: 90)
            busy.windowResult = .cannotComplete
            Resolver.remote = [0: first, 1: busy, 2: last]
            let found = Resolver.elementsOnHiddenSpace(windowIDs: [77, 78], pid: 10, outlastsTimeouts: outlasts)
            suite.expect(outlasts ? found[77] === first && found[78] === last : found.isEmpty,
                         outlasts ? "a background search survives a missed answer" : "a waited-for search stops at one")
        }

        // Found while the preview opened, the window needs no search at all.
        func remember(_ element: Element) {
            Resolver.reset()
            let wanted = Resolver.hiddenWindows.beginSearch(hidden: [77], current: [77], pid: 10, now: 0)
            Resolver.hiddenWindows.finishSearch(for: wanted, found: [77: element], pid: 10, now: 0)
        }
        let known = Element(windowID: 77)
        remember(known)
        suite.expect(Resolver.element(for: 77, in: app, pid: 10, searchesLonger: true) === known
                        && Resolver.tokens.isEmpty,
                     "a window found ahead of the click is raised without another search")
        let rebuilt = Element(windowID: 77)
        rebuilt.windowResult = .invalidUIElement
        remember(rebuilt)
        Resolver.remote[3] = known
        suite.expect(Resolver.element(for: 77, in: app, pid: 10, searchesLonger: true) === known
                        && Resolver.hiddenWindows.element(for: 77, pid: 10) == nil,
                     "an element its app replaced is forgotten and searched for again")
        remember(known)
        known.minimized = false
        Resolver.SpaceWindowBridge.orderedIn[77] = false
        suite.expect(Resolver.element(for: 77, in: app, pid: 10, searchesLonger: true) == nil,
                     "a remembered window that was closed since stays closed")
        known.minimized = nil

        let memory = HiddenWindowMemory<Element>()
        let retry = HiddenWindowMemory<Element>.retryInterval
        suite.expect(memory.beginSearch(hidden: [1, 2], current: [1, 2, 3], pid: 10, now: 0) == [1, 2]
                        && memory.beginSearch(hidden: [1, 2], current: [1, 2, 3], pid: 10, now: 0).isEmpty
                        && memory.beginSearch(hidden: [5], current: [5], pid: 11, now: 0) == [5],
                     "each app is searched once at a time")
        memory.finishSearch(for: [1, 2], found: [1: known], pid: 10, now: 0)
        suite.expect(memory.element(for: 1, pid: 10) === known && memory.element(for: 1, pid: 11) == nil,
                     "a window is only known for the app that owns it")
        suite.expect(memory.beginSearch(hidden: [1, 2], current: [1, 2, 3], pid: 10, now: retry / 2).isEmpty
                        && memory.beginSearch(hidden: [1, 2], current: [1, 2, 3], pid: 10, now: retry) == [2],
                     "a known window is not searched for again, a missed one only after a while")
        memory.finishSearch(for: [2], found: [:], pid: 10, now: retry)
        _ = memory.beginSearch(hidden: [], current: [2, 3], pid: 10, now: retry)
        suite.expect(memory.element(for: 1, pid: 10) == nil, "a window the app no longer has is dropped")

        Resolver.reset()
        let expired = Element(windowID: 77)
        expired.windowDuration = Resolver.chosenWindowBudget + 0.05
        Resolver.remoteDefault = expired
        suite.expect(Resolver.element(for: 77, in: app, pid: 10, searchesLonger: true) == nil
                        && !Resolver.calls.contains { $0.element === expired && $0.operation == kAXRoleAttribute as String },
                     "a spent deadline prevents a role query and never publishes a partial match")

        for (searchesLonger, limit) in [(false, Resolver.remoteElementIDLimit), (true, Resolver.chosenWindowIDLimit)] {
            Resolver.reset()
            suite.expect(Resolver.element(for: 77, in: app, pid: 10, searchesLonger: searchesLonger) == nil
                            && Resolver.tokens.count == Int(limit),
                         "fast absent candidates still stop at the bounded probe count")
        }

        // Issue #4939. An app stops listing a window it closed, yet keeps the
        // window and its element alive. Measured on macOS 27.2: the window
        // server holds such a window ordered out, as it does a minimized one
        // or one hidden with its app, and a raise puts it back on screen.
        func unlisted(minimized: Bool?) -> Element {
            Resolver.reset()
            let window = Element(windowID: 77)
            window.minimized = minimized
            Resolver.remote = [0: window]
            return window
        }
        var window = unlisted(minimized: false)
        Resolver.SpaceWindowBridge.orderedIn[77] = false
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) == nil,
                     "a window its app closed and kept resolves to nothing, so nothing can raise it back")
        suite.expect(Resolver.calls.last.map { $0.element === window
                        && $0.operation == kAXMinimizedAttribute as String && $0.timeout == Float(0.35) } == true,
                     "the closed window is asked for its minimized state once it is found, on its ordinary timeout")

        window = unlisted(minimized: false)
        Resolver.SpaceWindowBridge.orderedIn[77] = true
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === window
                        && !Resolver.calls.contains { $0.operation == kAXMinimizedAttribute as String },
                     "a window parked on another Space stays ordered in and resolves without a further question")

        window = unlisted(minimized: false)
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === window
                        && !Resolver.calls.contains { $0.operation == kAXMinimizedAttribute as String },
                     "a window server that cannot say how the window is ordered leaves the lookup as it was")

        window = unlisted(minimized: true)
        Resolver.SpaceWindowBridge.orderedIn[77] = false
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === window,
                     "a minimized window an app leaves out of its list is still there to restore")

        window = unlisted(minimized: nil)
        Resolver.SpaceWindowBridge.orderedIn[77] = false
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === window,
                     "a window that does not answer for its minimized state is not taken for a closed one")

        window = unlisted(minimized: false)
        Resolver.SpaceWindowBridge.orderedIn[77] = false
        Resolver.SpaceWindowBridge.minimizedTags[77] = true
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === window
                        && !Resolver.calls.contains { $0.operation == kAXMinimizedAttribute as String },
                     "the window server's minimized tag answers before the window is asked")

        window = unlisted(minimized: false)
        Resolver.SpaceWindowBridge.orderedIn[77] = false
        Resolver.SpaceWindowBridge.hiddenApps = [10]
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === window
                        && !Resolver.calls.contains { $0.operation == kAXMinimizedAttribute as String },
                     "the windows of a hidden app are ordered out without being closed")

        window = unlisted(minimized: false)
        Resolver.SpaceWindowBridge.orderedIn[77] = false
        Resolver.SpaceWindowBridge.hiddenApps = [10]
        Resolver.SpaceWindowBridge.hiddenWithApp = [88]
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) == nil,
                     "a window of a hidden app that the window server did not hide with it was closed before")

        Resolver.reset()
        Resolver.published = [target]
        Resolver.SpaceWindowBridge.orderedIn[77] = false
        target.minimized = false
        suite.expect(Resolver.element(for: 77, in: app, pid: 10) === target
                        && !Resolver.calls.contains { $0.operation == kAXMinimizedAttribute as String },
                     "a window its app still lists is never second-guessed")
        target.minimized = nil
    }
}
