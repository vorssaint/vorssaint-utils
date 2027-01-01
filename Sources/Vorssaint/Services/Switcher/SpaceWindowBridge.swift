// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// Window-server queries and requests around Spaces, resolved at runtime so a
/// macOS that drops a symbol degrades to the previous behavior (windows on
/// other Spaces stay invisible and unreachable) instead of failing to launch.
///
/// Accessibility cannot describe a window parked on a Space that is not
/// visible: the app's window list omits it and direct element access is
/// refused (measured on macOS 26 and 27). The window server is the only
/// witness that such a window exists, and the only reliable tell between a
/// real parked window and a stale leftover surface: real windows normally
/// belong to at least one Space, leftovers belong to none. Some auxiliary
/// surfaces share a Space with a real window but explicitly opt out of window
/// cycling, so their window-server tag is checked separately.
enum SpaceWindowBridge {
    private typealias ConnectionID = UInt32

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2) /* RTLD_DEFAULT */, name)
    }

    // The public C API stores integer IDs in pointer slots, not CFNumbers;
    // Swift therefore marks it unavailable. Read the slots without bridging.
    private typealias CreateWindowListFunction =
        @convention(c) (UInt32, CGWindowID) -> Unmanaged<CFArray>?
    private static let createWindowList: CreateWindowListFunction? = {
        guard let symbol = symbol("CGWindowListCreate") else { return nil }
        return unsafeBitCast(symbol, to: CreateWindowListFunction.self)
    }()

    /// Opaque C array of integer IDs in pointer slots; never bridge to NSArray.
    static func windowIDList() -> CFArray? {
        createWindowList?(CGWindowListOption.optionAll.rawValue,
                          kCGNullWindowID)?.takeRetainedValue()
    }

    static func allWindowIDs() -> Set<CGWindowID>? {
        guard let list = windowIDList(),
              CFArrayGetCount(list) > 0 else { return nil }
        var ids: Set<CGWindowID> = []
        ids.reserveCapacity(CFArrayGetCount(list))
        for index in 0..<CFArrayGetCount(list) {
            guard let id = CGWindowID(exactly: UInt(bitPattern: CFArrayGetValueAtIndex(list, index))),
                  id != kCGNullWindowID else { return nil }
            ids.insert(id)
        }
        return ids
    }

    private static let connection: ConnectionID = {
        typealias Function = @convention(c) () -> ConnectionID
        guard let symbol = symbol("CGSMainConnectionID") else { return 0 }
        return unsafeBitCast(symbol, to: Function.self)()
    }()

    private typealias GetWindowTagsFunction =
        @convention(c) (ConnectionID, CGWindowID, UnsafeMutablePointer<UInt32>, Int) -> CGError
    private static let getWindowTags: GetWindowTagsFunction? = {
        guard let symbol = symbol("CGSGetWindowTags") else { return nil }
        return unsafeBitCast(symbol, to: GetWindowTagsFunction.self)
    }()

    private typealias WindowIsOrderedInFunction =
        @convention(c) (ConnectionID, CGWindowID, UnsafeMutablePointer<UInt8>) -> CGError
    private static let windowIsOrderedIn: WindowIsOrderedInFunction? = {
        guard let symbol = symbol("CGSWindowIsOrderedIn") else { return nil }
        return unsafeBitCast(symbol, to: WindowIsOrderedInFunction.self)
    }()

    /// Unlike on-screen visibility, ordering survives a move to another desktop.
    /// A dismissed surface can retain its desktop assignment without being ordered.
    /// Keep an unavailable query distinct from an explicit ordered-out answer.
    static func isWindowOrderedIn(_ windowID: CGWindowID) -> Bool? {
        guard connection != 0, let windowIsOrderedIn else { return nil }
        var ordered: UInt8 = 0
        guard windowIsOrderedIn(connection, windowID, &ordered) == .success else { return nil }
        return ordered != 0
    }

    // MARK: - Space membership

    private typealias CopySpacesFunction =
        @convention(c) (ConnectionID, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let copySpacesForWindows: CopySpacesFunction? = {
        guard let symbol = symbol("CGSCopySpacesForWindows") else { return nil }
        return unsafeBitCast(symbol, to: CopySpacesFunction.self)
    }()

    /// Whether `spaces(of:)` can actually answer in this session. Callers use
    /// it to tell "this surface belongs to no Space" (the leftover signature)
    /// apart from "the Space queries are unavailable here", so a macOS that
    /// drops the private symbol keeps the pre-existing behavior instead of
    /// misreading every window as a leftover (issue #807).
    static var canResolveSpaces: Bool {
        connection != 0 && copySpacesForWindows != nil
    }

    /// Every Space (user desktops and fullscreen Spaces alike) containing the
    /// window. Empty for leftover surfaces, and when the query is unavailable.
    static func spaces(of windowID: CGWindowID) -> [UInt64] {
        resolvedSpaces(of: windowID) ?? []
    }

    /// An empty answer confirms a surface belongs to no Space. Nil means the
    /// query is unavailable or failed for this window; callers deciding whether
    /// to quit an app must not mistake that uncertainty for a closed window.
    static func resolvedSpaces(of windowID: CGWindowID) -> [UInt64]? {
        guard connection != 0, let copySpacesForWindows else { return nil }
        let mask: Int32 = 0x7
        guard let array = copySpacesForWindows(connection, mask,
                                               [NSNumber(value: windowID)] as CFArray)?
            .takeRetainedValue() as? [NSNumber]
        else { return nil }
        return array.map(\.uint64Value)
    }

    // MARK: - Display topology

    private typealias CopyDisplaySpacesFunction = @convention(c) (ConnectionID) -> Unmanaged<CFArray>?
    private static let copyManagedDisplaySpaces: CopyDisplaySpacesFunction? = {
        guard let symbol = symbol("CGSCopyManagedDisplaySpaces") else { return nil }
        return unsafeBitCast(symbol, to: CopyDisplaySpacesFunction.self)
    }()

    struct Topology {
        struct DisplayInfo {
            let displayID: CGDirectDisplayID?
            let spaces: [UInt64]
            let fullscreenSpaces: Set<UInt64>
            let currentSpace: UInt64?
        }

        /// With separate Spaces, only the island's display controls visibility.
        /// A shared Space applies to every display even if its UUID is absent.
        func isFullscreen(on displayID: CGDirectDisplayID, separateSpaces: Bool) -> Bool {
            let candidates = separateSpaces ? displays.filter { $0.displayID == displayID } : displays
            return candidates.contains { display in
                display.currentSpace.map { display.fullscreenSpaces.contains($0) } == true
            }
        }

        /// Displays in order.
        let displays: [DisplayInfo]
        /// Space ids in left-to-right order, one row per display.
        var orderedSpacesPerDisplay: [[UInt64]] { displays.map(\.spaces) }
        /// The Space currently showing on each display.
        var visibleSpaces: Set<UInt64> { Set(displays.compactMap(\.currentSpace)) }
        /// Native fullscreen Spaces. Managed-display dictionaries use type 4
        /// for these and type 0 for ordinary desktops on current macOS.
        var fullscreenSpaces: Set<UInt64> {
            displays.reduce(into: []) { $0.formUnion($1.fullscreenSpaces) }
        }

        /// Where one window sits in the desktop layout: its Space ordinal
        /// (1-based, counted along its own display's row) and the ordinal of
        /// the display holding that Space (1-based, in the order this topology
        /// reports displays).
        ///
        /// Nil for a window on several Spaces: it appears on every desktop, so
        /// neither a number nor a display describes it. Also nil for a window
        /// whose Space this topology no longer lists, and for a window with no
        /// Space at all, so an unanswerable query keeps the previous look
        /// instead of inventing a position.
        func spaceMarkers(for windowSpaces: [UInt64]) -> (displayIndex: Int, spaceIndex: Int)? {
            guard windowSpaces.count == 1, let spaceID = windowSpaces.first else { return nil }
            for (displayOffset, display) in displays.enumerated() {
                guard let spaceOffset = display.spaces.firstIndex(of: spaceID) else { continue }
                return (displayOffset + 1, spaceOffset + 1)
            }
            return nil
        }
    }

    /// Captures AppKit's display identity while the caller is on main. The
    /// resulting values are safe to carry to window-enumeration workers.
    static func displayIDsByUUID() -> [String: CGDirectDisplayID] {
        var map: [String: CGDirectDisplayID] = [:]
        for screen in NSScreen.screens {
            guard let screenNum = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(screenNum)?.takeRetainedValue(),
                  let uuidStr = CFUUIDCreateString(nil, uuid) as String?
            else { continue }
            map[uuidStr] = screenNum
        }
        return map
    }

    /// Main-thread callers can keep using the AppKit-backed display mapping.
    static func topology() -> Topology? {
        topology(displayIDsByUUID: displayIDsByUUID())
    }

    /// Resolves Space topology using display values captured by the caller.
    /// This overload does not access AppKit and is safe for worker queues.
    static func topology(displayIDsByUUID: [String: CGDirectDisplayID]) -> Topology? {
        guard connection != 0, let copyManagedDisplaySpaces,
              let displayDicts = copyManagedDisplaySpaces(connection)?
                .takeRetainedValue() as? [[String: Any]],
              !displayDicts.isEmpty
        else { return nil }

        var displays: [Topology.DisplayInfo] = []
        for display in displayDicts {
            let spaceDictionaries = display["Spaces"] as? [[String: Any]] ?? []
            let row = spaceDictionaries
                .compactMap { ($0["id64"] as? NSNumber)?.uint64Value }
            guard !row.isEmpty else { continue }
            let fullscreenSpaces = Set(spaceDictionaries.compactMap { space -> UInt64? in
                guard (space["type"] as? NSNumber)?.intValue == 4 else { return nil }
                return (space["id64"] as? NSNumber)?.uint64Value
            })
            let current = (display["Current Space"] as? [String: Any])?["id64"] as? NSNumber
            let uuidStr = display["Display Identifier"] as? String
            let displayID = uuidStr.flatMap { displayIDsByUUID[$0] }
            displays.append(Topology.DisplayInfo(displayID: displayID,
                                                 spaces: row,
                                                 fullscreenSpaces: fullscreenSpaces,
                                                 currentSpace: current?.uint64Value))
        }
        guard !displays.isEmpty else { return nil }
        return Topology(displays: displays)
    }

    private typealias MoveWindowsToSpaceFunction =
        @convention(c) (ConnectionID, CFArray, UInt64) -> Void
    private static let moveWindowsToManagedSpace: MoveWindowsToSpaceFunction? = {
        guard let symbol = symbol("CGSMoveWindowsToManagedSpace") else { return nil }
        return unsafeBitCast(symbol, to: MoveWindowsToSpaceFunction.self)
    }()

    /// The Space showing on the display under `pointer`, an AppKit screen
    /// point. Nil when the Space queries are unavailable, so callers can carry
    /// on without moving anything rather than guessing at a destination.
    static func visibleSpace(near pointer: CGPoint) -> UInt64? {
        guard let topology = topology() else { return nil }
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        if let number = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value,
           let display = topology.displays.first(where: { $0.displayID == number }) {
            return display.currentSpace
        }
        return topology.displays.first?.currentSpace
    }

    /// Brings one window onto the Space the pointer's display is showing. A
    /// window dropped from another desktop otherwise takes the position it was
    /// given and stays where nobody can see it.
    @discardableResult
    static func moveToVisibleSpace(_ windowID: CGWindowID, near pointer: CGPoint) -> Bool {
        guard connection != 0,
              let moveWindowsToManagedSpace,
              let destination = visibleSpace(near: pointer)
        else { return false }
        guard !spaces(of: windowID).contains(destination) else { return true }
        moveWindowsToManagedSpace(connection, [NSNumber(value: windowID)] as CFArray, destination)
        return true
    }

    /// Whether the window sits on at least one Space and none of them is
    /// visible. False when the Space queries are unavailable, so every caller
    /// falls back to the pre-existing behavior.
    static func isParkedOnHiddenSpace(_ windowID: CGWindowID, visibleSpaces: Set<UInt64>? = nil) -> Bool {
        guard let visible = visibleSpaces ?? topology()?.visibleSpaces else { return false }
        return SpaceHopSupport.isParkedOnHiddenSpace(windowSpaces: spaces(of: windowID),
                                                     visibleSpaces: visible)
    }

    // MARK: - Window tags

    // The last argument is a set of options, not a window count. Bit 0 asks
    // for titles, which nothing here reads.
    private typealias WindowQueryFunction =
        @convention(c) (ConnectionID, CFArray, UInt64) -> Unmanaged<CFTypeRef>?
    private typealias WindowQueryResultFunction = @convention(c) (CFTypeRef) -> Unmanaged<CFTypeRef>?
    private typealias IteratorAdvanceFunction = @convention(c) (CFTypeRef) -> Bool
    private typealias IteratorWindowIDFunction = @convention(c) (CFTypeRef) -> UInt32
    private typealias IteratorTagsFunction = @convention(c) (CFTypeRef) -> UInt64

    private struct WindowQuery {
        let query: WindowQueryFunction
        let windows: WindowQueryResultFunction
        let advance: IteratorAdvanceFunction
        let windowID: IteratorWindowIDFunction
        let tags: IteratorTagsFunction
    }

    private static let windowQuery: WindowQuery? = {
        guard let query = symbol("SLSWindowQueryWindows"),
              let windows = symbol("SLSWindowQueryResultCopyWindows"),
              let advance = symbol("SLSWindowIteratorAdvance"),
              let windowID = symbol("SLSWindowIteratorGetWindowID"),
              let tags = symbol("SLSWindowIteratorGetTags")
        else { return nil }
        return WindowQuery(query: unsafeBitCast(query, to: WindowQueryFunction.self),
                           windows: unsafeBitCast(windows, to: WindowQueryResultFunction.self),
                           advance: unsafeBitCast(advance, to: IteratorAdvanceFunction.self),
                           windowID: unsafeBitCast(windowID, to: IteratorWindowIDFunction.self),
                           tags: unsafeBitCast(tags, to: IteratorTagsFunction.self))
    }()

    /// The window server's tags for each window among `windowIDs` that still
    /// exists. On macOS 27 `CGSGetWindowTags` reads zeros for any window of
    /// another app, so the tags come from one batched window query, which
    /// still answers for every app. Nil when that query is missing.
    private static func windowTags(of windowIDs: [CGWindowID]) -> [CGWindowID: UInt64]? {
        guard connection != 0, let windowQuery else { return nil }
        // An empty list would answer with unrelated windows.
        guard !windowIDs.isEmpty else { return [:] }
        guard let query = windowQuery.query(connection, windowIDs.map { NSNumber(value: $0) } as CFArray,
                                            0)?.takeRetainedValue(),
              let iterator = windowQuery.windows(query)?.takeRetainedValue()
        else { return nil }
        var tags: [CGWindowID: UInt64] = [:]
        while windowQuery.advance(iterator) {
            tags[windowQuery.windowID(iterator)] = windowQuery.tags(iterator)
        }
        return tags
    }

    /// False when the window server cannot answer, preserving the existing
    /// cross-Space behavior instead of hiding a legitimate window on a guess.
    static func isExcludedFromWindowCycle(_ windowID: CGWindowID) -> Bool {
        if let tags = windowTags(of: [windowID])?[windowID], tags != 0 {
            return SpaceHopSupport.isExcludedFromWindowCycle(windowTags: tags)
        }
        // The batched query was measured on macOS 27 only. Without its
        // answer, or with one of zeros, the per-window read keeps the flag
        // where it answered before; on macOS 27 it reads zeros for other
        // apps, so nothing hides.
        guard connection != 0, let getWindowTags else { return false }
        var tags = [UInt32](repeating: 0, count: 2)
        return tags.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress,
                  getWindowTags(connection, windowID, base,
                                MemoryLayout<UnsafeRawPointer>.size * 8) == .success
            else { return false }
            return SpaceHopSupport.isExcludedFromWindowCycle(
                windowTags: UInt64(buffer[0]) | UInt64(buffer[1]) << 32)
        }
    }

    /// The windows among `windowIDs` that the window server hid along with
    /// their app. Nil when the window query is missing or answers without any
    /// tag, and before macOS 26, where the tag has not been observed, so
    /// callers keep their earlier behavior.
    static func windowsHiddenWithApp(among windowIDs: [CGWindowID]) -> Set<CGWindowID>? {
        guard #available(macOS 26.0, *), let tags = windowTags(of: windowIDs) else { return nil }
        return SpaceHopSupport.windowsHiddenWithApp(windowTags: tags)
    }

    /// Whether the window server holds the window minimized in the Dock, even
    /// for an app Accessibility cannot read. Nil when the query is unavailable
    /// or withholds tags. False before macOS 26, where the tag has not been
    /// observed. A window absent from a successful query no longer exists.
    static func isMinimized(_ windowID: CGWindowID) -> Bool? {
        guard #available(macOS 26.0, *) else { return false }
        guard let windows = windowTags(of: [windowID]) else { return nil }
        guard let tags = windows[windowID] else { return false }
        guard tags != 0 else { return nil }
        return SpaceHopSupport.isMinimized(windowTags: tags)
    }

    /// Whether the window server holds the window minimized in the Dock, when
    /// it answers. Nil when the answer is unknown: the query is unavailable,
    /// the system is older than the tag, the server withheld the answer, or
    /// the window is not among the answered ones. The two-valued
    /// `isMinimized(_:)` keeps its earlier "false when unknown" contract;
    /// this one keeps an unknown answer apart from a restored window.
    static func minimizedState(of windowID: CGWindowID) -> Bool? {
        guard #available(macOS 26.0, *),
              let tags = windowTags(of: [windowID])?[windowID],
              tags != 0 else { return nil }
        return SpaceHopSupport.isMinimized(windowTags: tags)
    }

    /// Whether a window its app no longer lists was closed and kept by the
    /// app. The window server answers first, and for nearly every window the
    /// ordering alone settles it. `isMinimized` asks the window itself, and
    /// only where the window server keeps no minimized tag.
    static func unlistedWindowWasClosed(_ windowID: CGWindowID, ownerPID: pid_t,
                                        isMinimized: () -> Bool?) -> Bool {
        let isOrderedIn = isWindowOrderedIn(windowID)
        guard isOrderedIn == false else { return false }
        return SpaceHopSupport.unlistedWindowWasClosed(
            isOrderedIn: isOrderedIn,
            appIsHidden: NSRunningApplication(processIdentifier: ownerPID)?.isHidden == true,
            isHiddenWithApp: windowsHiddenWithApp(among: [windowID])?.contains(windowID),
            isMinimized: { minimizedState(of: windowID) ?? isMinimized() })
    }

    // MARK: - Child windows

    private typealias IteratorParentIDFunction = @convention(c) (CFTypeRef) -> UInt32
    private static let iteratorParentID: IteratorParentIDFunction? = {
        guard let symbol = symbol("SLSWindowIteratorGetParentID") else { return nil }
        return unsafeBitCast(symbol, to: IteratorParentIDFunction.self)
    }()

    /// The window `windowID` is attached to as a child window, such as the
    /// browser window under its address bar suggestions or the window a
    /// popover hangs from. Accessibility lists a child window as one more
    /// window of the app and cannot tell the two apart. Nil for a window
    /// attached to nothing, and when the window server cannot answer.
    static func parentWindowID(of windowID: CGWindowID) -> CGWindowID? {
        guard connection != 0, let windowQuery, let iteratorParentID,
              let query = windowQuery.query(connection, [NSNumber(value: windowID)] as CFArray,
                                            0)?.takeRetainedValue(),
              let iterator = windowQuery.windows(query)?.takeRetainedValue()
        else { return nil }
        while windowQuery.advance(iterator) {
            guard windowQuery.windowID(iterator) == windowID else { continue }
            let parentID = iteratorParentID(iterator)
            return parentID == kCGNullWindowID ? nil : parentID
        }
        return nil
    }

    // MARK: - Fronting a specific window

    private typealias SetFrontFunction =
        @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private static let setFrontProcess: SetFrontFunction? = {
        guard let symbol = symbol("_SLPSSetFrontProcessWithOptions") else { return nil }
        return unsafeBitCast(symbol, to: SetFrontFunction.self)
    }()

    private typealias PostEventRecordFunction =
        @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private static let postEventRecord: PostEventRecordFunction? = {
        guard let symbol = symbol("SLPSPostEventRecordTo") else { return nil }
        return unsafeBitCast(symbol, to: PostEventRecordFunction.self)
    }()

    private typealias ProcessForPIDFunction =
        @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private static let processForPID: ProcessForPIDFunction? = {
        guard let symbol = symbol("GetProcessForPID") else { return nil }
        return unsafeBitCast(symbol, to: ProcessForPIDFunction.self)
    }()

    // On macOS 27 the server can accept a focus record without giving
    // the window keyboard focus. Keep the workaround out of explicit
    // selections and older systems.
    private static let needsFocusPress: Bool = {
        if #available(macOS 27, *) { return true }
        return false
    }()

    /// Asks the window server to bring the process forward with this exact
    /// window as the one that comes up front, marked as user-initiated. Older
    /// macOS also travels to the window's Space; current macOS ignores the
    /// Space part, which is why SpaceHop verifies the outcome and escalates.
    /// Native apps also receive a lone press to make the window key, aimed
    /// far past the bottom-right of any window. Wine must never receive this
    /// press: a game capturing the mouse treats it as a button held down. A
    /// point just outside the frame lands on the invisible resize border, and
    /// the repeated focus pass then finished a resize that dragged the
    /// window's top-left corner to the screen's own. An all-ones (NaN) point
    /// is turned back into (0, 0) by some apps, which then click whatever sits
    /// at their top-left corner; a far positive point keeps any such fallback
    /// on the opposite corner.
    /// Returns false when the window server did not take the request, so the
    /// caller can fall back to app-level activation.
    @discardableResult
    static func frontWindow(_ windowID: CGWindowID, ownerPID: pid_t) -> Bool {
        guard let setFrontProcess, let processForPID else { return false }
        let app = NSRunningApplication(processIdentifier: ownerPID)
        let usesClick = SwitcherSupport.usesActivationClick(executablePath: app?.executableURL?.path,
                                                          localizedName: app?.localizedName)
        guard !usesClick || postEventRecord != nil else { return false }
        var psn = ProcessSerialNumber()
        guard processForPID(ownerPID, &psn) == noErr else { return false }
        let userGenerated: UInt32 = 0x200
        guard setFrontProcess(&psn, windowID, userGenerated) == .success else { return false }
        guard usesClick else { return true }
        guard let postEventRecord else { return false }
        var targetID = windowID
        var record = [UInt8](repeating: 0, count: 0x100)
        record[0x04] = 0xf8 // declared record length
        record[0x3a] = 0x10
        withUnsafeBytes(of: &targetID) { record.replaceSubrange(0x3c..<0x3c + $0.count, with: $0) }
        // Window-relative location, far past the bottom-right of any window.
        var farPoint = CGPoint(x: 300_000, y: 300_000)
        withUnsafeBytes(of: &farPoint) { record.replaceSubrange(0x20..<0x20 + $0.count, with: $0) }
        record[0x08] = 0x01 // left mouse down alone makes the window key
        return postEventRecord(&psn, &record) == .success
    }

    /// Hands the keyboard to a window and leaves the stacking order alone,
    /// with the focus handoff window managers use for this. Within the app
    /// already in front, the window server moves focus only once the old
    /// window hears it lost focus and the new one that it gained it. Some apps
    /// miss the pair when it arrives at once, so the second half waits 40 ms
    /// without blocking the main thread. If the hover is no longer current
    /// when it ends, the old window gets its focus back only if it still
    /// verifiably holds it.
    static func focusWithoutRaise(_ windowID: CGWindowID, ownerPID: pid_t,
                                  replacing focusedWindowID: CGWindowID?,
                                  readDesktopFocus: ((@escaping (Bool, Bool) -> Void) -> Void)? = nil,
                                  while isCurrent: @escaping () -> Bool,
                                  canFocus: @escaping (CGWindowID) -> Bool = { _ in true },
                                  completion: @escaping (Bool) -> Void) {
        // The no-raise activation is optional. The focus-record handoff still
        // needs the process and the event transport.
        guard isCurrent(), processForPID != nil, postEventRecord != nil,
              !needsFocusPress || canFocus(windowID) else {
            completion(false)
            return
        }
        if let readDesktopFocus {
            // Finder does not list the desktop in AXWindows. Only its original
            // focus and the on-screen desktop can justify this handoff.
            func inFront() -> Bool {
                NSWorkspace.shared.frontmostApplication?.processIdentifier == ownerPID
            }
            guard let desktopID = focusedWindowID, desktopID != windowID,
                  inFront(), canFocus(desktopID), canFocus(windowID),
                  postFocusRecord(desktopID, ownerPID: ownerPID, gained: false) else {
                completion(false)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                guard inFront(), canFocus(desktopID) else {
                    completion(false)
                    return
                }
                readDesktopFocus { stillFocused, targetListed in
                    guard stillFocused, inFront(), canFocus(desktopID) else {
                        completion(false)
                        return
                    }
                    let deliver = isCurrent() && targetListed && canFocus(windowID)
                    let destination = deliver ? windowID : desktopID
                    let sent = needsFocusPress
                        ? makeKeyWithPress(destination, ownerPID: ownerPID, handoff: true) == .delivered
                        : makeKeyWithoutRaise(destination, ownerPID: ownerPID)
                    guard deliver, !sent, inFront(), canFocus(desktopID) else {
                        completion(deliver && sent)
                        return
                    }
                    // The attempt itself may have moved focus. Read it again.
                    // A failed press or release must never trigger another down.
                    readDesktopFocus { stillFocused, _ in
                        if stillFocused, inFront(), canFocus(desktopID) {
                            postFocusRecord(desktopID, ownerPID: ownerPID, gained: true)
                        }
                        completion(false)
                    }
                }
            }
            return
        }
        guard let focusedWindowID else {
            if needsFocusPress {
                completion(makeKeyWithPress(windowID, ownerPID: ownerPID, handoff: false) == .delivered)
            } else {
                completion(makeKeyWithoutRaise(windowID, ownerPID: ownerPID))
            }
            return
        }
        guard postFocusRecord(focusedWindowID, ownerPID: ownerPID, gained: false) else {
            completion(false)
            return
        }
        if needsFocusPress {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                finishFocusHandoff(windowID, ownerPID: ownerPID, replacing: focusedWindowID,
                                   while: isCurrent, canFocus: canFocus, completion: completion)
            }
            return
        }
        let restoreFocus = {
            if FocusFollowsMouseSupport.shouldRestoreFocus(
                to: focusedWindowID,
                reportedFocusedWindowID: WindowActivator.focusedWindowID(for: ownerPID),
                appIsFrontmost: NSWorkspace.shared.frontmostApplication?.processIdentifier == ownerPID) {
                postFocusRecord(focusedWindowID, ownerPID: ownerPID, gained: true)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            guard isCurrent() else {
                restoreFocus()
                completion(false)
                return
            }
            let succeeded = makeKeyWithoutRaise(windowID, ownerPID: ownerPID)
            if !succeeded { restoreFocus() }
            completion(succeeded)
        }
    }

    /// Tries activation without ordering windows, then sends the focus record
    /// even when that activation is unavailable or refused. Failure must not
    /// fall back to frontWindow: its user-generated activation and mouse press
    /// can raise the window when the user disabled raising.
    private static func makeKeyWithoutRaise(_ windowID: CGWindowID, ownerPID: pid_t) -> Bool {
        if let setFrontProcess, let processForPID, postEventRecord != nil {
            var psn = ProcessSerialNumber()
            if processForPID(ownerPID, &psn) == noErr {
                let noWindows: UInt32 = 0x400 // kCPSNoWindows
                _ = setFrontProcess(&psn, windowID, noWindows)
            }
        }
        return postFocusRecord(windowID, ownerPID: ownerPID, gained: true)
    }

    /// The pointer can still hit a closing window throughout the delay.
    /// Check the app's published list again before either half of a recovery.
    /// Moving the pointer cancels the target but may still require restoring
    /// the old window. A disabled feature or a newer activation cancels both.
    private static func finishFocusHandoff(_ windowID: CGWindowID, ownerPID: pid_t,
                                           replacing oldID: CGWindowID,
                                           while isCurrent: @escaping () -> Bool,
                                           canFocus: @escaping (CGWindowID) -> Bool,
                                           completion: @escaping (Bool) -> Void) {
        func inFront() -> Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == ownerPID
        }
        guard inFront(), canFocus(windowID) || canFocus(oldID) else {
            completion(false)
            return
        }
        func restore(_ focused: CGWindowID?, _ listed: Set<CGWindowID>, after attempt: FocusAttempt? = nil) {
            if listed.contains(oldID), canFocus(oldID),
               FocusFollowsMouseSupport.shouldRestoreFocus(to: oldID, reportedFocusedWindowID: focused,
                                                           appIsFrontmost: inFront()) {
                // Never send a second down while a release is unconfirmed.
                if attempt == .releaseFailed {
                    postFocusRecord(oldID, ownerPID: ownerPID, gained: true)
                } else {
                    _ = makeKeyWithPress(oldID, ownerPID: ownerPID, handoff: true)
                }
            }
            completion(false)
        }
        WindowActivator.readFocusWindows(for: ownerPID) { focused, listed in
            guard isCurrent(), inFront(), canFocus(windowID), listed.contains(windowID),
                  focused == nil || focused == oldID else {
                restore(focused, listed)
                return
            }
            let attempt = makeKeyWithPress(windowID, ownerPID: ownerPID, handoff: true)
            if attempt == .delivered {
                completion(true)
            } else {
                // The request itself may have moved focus. Never restore from
                // the snapshot taken before that request.
                WindowActivator.readFocusWindows(for: ownerPID) { restore($0, $1, after: attempt) }
            }
        }
    }

    private enum FocusAttempt {
        case delivered, failed, releaseFailed
    }

    /// Within one app the focus gain precedes activation. If activation is
    /// unavailable, use that result once, without sending another gain.
    private static func makeKeyWithPress(_ windowID: CGWindowID, ownerPID: pid_t, handoff: Bool) -> FocusAttempt {
        guard let app = NSRunningApplication(processIdentifier: ownerPID),
              !app.isTerminated, !app.isHidden else { return .failed }
        let gained = handoff ? postFocusRecord(windowID, ownerPID: ownerPID, gained: true) : nil
        var psn = ProcessSerialNumber()
        let userGenerated: UInt32 = 0x200
        guard let setFrontProcess, let processForPID,
              processForPID(ownerPID, &psn) == noErr,
              setFrontProcess(&psn, windowID, userGenerated) == .success else {
            let delivered = gained ?? postFocusRecord(windowID, ownerPID: ownerPID, gained: true)
            return delivered ? .delivered : .failed
        }
        guard SwitcherSupport.usesActivationClick(executablePath: app.executableURL?.path,
                                                  localizedName: app.localizedName) else { return .delivered }
        return postKeyPress(windowID, psn: &psn)
    }

    /// Both the screen and the window coordinates must miss the content
    /// and resize border. Release only a delivered press, on the same PSN.
    private static func postKeyPress(_ windowID: CGWindowID, psn: inout ProcessSerialNumber) -> FocusAttempt {
        guard let postEventRecord else { return .failed }
        var targetID = windowID
        var farPoint = CGPoint(x: 300_000, y: 300_000)
        for type: UInt8 in [0x01, 0x02] {
            var record = [UInt8](repeating: 0, count: 0x100)
            record[0x04] = 0xf8
            record[0x08] = type
            record[0x3a] = 0x10
            withUnsafeBytes(of: &targetID) { record.replaceSubrange(0x3c..<0x3c + $0.count, with: $0) }
            for offset in [0x10, 0x20] {
                withUnsafeBytes(of: &farPoint) { record.replaceSubrange(offset..<offset + $0.count, with: $0) }
            }
            guard postEventRecord(&psn, &record) == .success else {
                return type == 0x02 ? .releaseFailed : .failed
            }
        }
        return .delivered
    }

    @discardableResult
    private static func postFocusRecord(_ windowID: CGWindowID, ownerPID: pid_t, gained: Bool) -> Bool {
        guard let processForPID, let postEventRecord else { return false }
        var psn = ProcessSerialNumber()
        guard processForPID(ownerPID, &psn) == noErr else { return false }
        var targetID = windowID
        var record = [UInt8](repeating: 0, count: 0x100)
        record[0x04] = 0xf8 // declared record length
        record[0x08] = 0x0d
        record[0x8a] = gained ? 0x01 : 0x02
        withUnsafeBytes(of: &targetID) { record.replaceSubrange(0x3c..<0x3c + $0.count, with: $0) }
        return postEventRecord(&psn, &record) == .success
    }

    // MARK: - The user's "move a space" shortcut

    private typealias HotKeyValueFunction =
        @convention(c) (Int32, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>) -> CGError
    private static let symbolicHotKeyValue: HotKeyValueFunction? = {
        guard let symbol = symbol("CGSGetSymbolicHotKeyValue") else { return nil }
        return unsafeBitCast(symbol, to: HotKeyValueFunction.self)
    }()

    private typealias HotKeyEnabledFunction = @convention(c) (Int32) -> Bool
    private static let symbolicHotKeyEnabled: HotKeyEnabledFunction? = {
        guard let symbol = symbol("CGSIsSymbolicHotKeyEnabled") else { return nil }
        return unsafeBitCast(symbol, to: HotKeyEnabledFunction.self)
    }()

    enum SpaceDirection {
        case left
        case right

        /// System symbolic hotkey ids for "Move left/right a space".
        fileprivate var hotKeyID: Int32 { self == .left ? 79 : 81 }
    }

    /// The two Mission Control overviews, by their system symbolic hotkey ids
    /// (32 is "Mission Control", 33 is "Application windows"). The window
    /// server refuses software-simulated touch gestures, so an overview is
    /// opened the same way the keyboard opens it (issue #1012).
    enum SpaceOverview {
        case missionControl
        case appExpose

        fileprivate var hotKeyID: Int32 { self == .missionControl ? 32 : 33 }
    }

    struct SpaceShortcut {
        let keyCode: CGKeyCode
        let flags: CGEventFlags
    }

    /// The key combination the system itself has registered for moving one
    /// Space over, honoring user remaps. Nil when the shortcut is disabled or
    /// unreadable, in which case no synthetic travel is attempted.
    static func spaceShortcut(_ direction: SpaceDirection) -> SpaceShortcut? {
        registeredShortcut(direction.hotKeyID)
    }

    /// The same lookup for the overviews. Nil when the user switched that
    /// shortcut off in System Settings, which is the one honest answer: with
    /// no registered combination there is nothing to press.
    static func overviewShortcut(_ overview: SpaceOverview) -> SpaceShortcut? {
        registeredShortcut(overview.hotKeyID)
    }

    private static func registeredShortcut(_ hotKeyID: Int32) -> SpaceShortcut? {
        guard let symbolicHotKeyValue, let symbolicHotKeyEnabled,
              symbolicHotKeyEnabled(hotKeyID) else { return nil }
        var options: UInt32 = 0
        var keyCode: UInt32 = 0
        var modifiers: UInt32 = 0
        guard symbolicHotKeyValue(hotKeyID, &options, &keyCode, &modifiers) == .success,
              keyCode != 0
        else { return nil }
        return SpaceShortcut(keyCode: CGKeyCode(keyCode),
                             flags: SpaceHopSupport.eventFlags(fromCarbonModifiers: modifiers))
    }

    /// Replays one press of a Spaces shortcut. The modifiers must match the
    /// registered combination exactly or the system ignores the press.
    static func pressSpaceShortcut(_ shortcut: SpaceShortcut) {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: false)
        else { return }
        down.flags = shortcut.flags
        up.flags = shortcut.flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
