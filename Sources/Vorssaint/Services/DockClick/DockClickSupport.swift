// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum DockClickAction: Equatable {
    case minimize
    case restore
    case hide
    case cycleWindows
    case newWindow
    case passThrough
}

enum MinimizeMenuOutcome: Equatable {
    /// A menu action ran: the app is animating its own batch.
    case performed
    /// Nothing ran and the synthetic shortcut is unsafe (conflicting or
    /// disabled item); only per-window sets may proceed.
    case shortcutUnsafe
    /// The menu hierarchy exposed no usable action; the shortcut is a
    /// safe last resort alongside the per-window sets.
    case unavailable
}

/// What a click should do given the app's last handled click.
enum DockClickRepeatDecision: Equatable {
    /// Inside the double-click gap: do nothing, or an accidental double-click
    /// would toggle twice and look like the click bounced.
    case swallow
    /// The opposite of the last action, taken from our own record: while the
    /// animation settles the AX minimized state is ambiguous and deriving the
    /// action from it re-fires the SAME action instead of toggling back.
    case toggle(DockClickAction)
    /// No recent action: derive from the app's actual window state.
    case deriveFromState
}

/// One running process behind a Dock tile, reduced to what pairing a tile with
/// an instance needs.
struct DockAppInstance: Equatable {
    let pid: pid_t
    /// Seconds since the reference date, or nil when the process will not say.
    /// A missing time sorts oldest so the entry keeps a stable slot instead of
    /// drifting through the order between clicks.
    let launchTime: TimeInterval?
}

/// A Dock tile and the process it was paired with.
struct DockTilePairing<Tile> {
    let tile: Tile
    let pid: pid_t
    /// The process's start time, so a pid the system later hands to another
    /// instance does not inherit the tile.
    let launchTime: TimeInterval?
}

extension DockTilePairing: Equatable where Tile: Equatable {}

enum DockClickSupport {
    /// Both local and published builds may be running during development.
    /// Neither is ever a valid target for the other's global Dock click tap.
    static func isOwnBundleIdentifier(_ bundleIdentifier: String?) -> Bool {
        bundleIdentifier == "com.vorssaint.utils"
            || bundleIdentifier == "com.vorssaint.utils.dev"
    }

    /// The Option-Command-M chord is not unique to Minimize All. Only the
    /// standard menu action identifier proves that pressing it is safe.
    static func isVerifiedMinimizeAll(commandCharacter: String?,
                                      modifiers: Int?,
                                      identifier: String?) -> Bool {
        commandCharacter?.uppercased() == "M"
            && modifiers == 2
            && identifier == "miniaturizeAll:"
    }

    /// Standard Cocoa action identifiers for opening a new window.
    static func isVerifiedNewWindow(identifier: String?) -> Bool {
        identifier == "newWindow:" || identifier == "newWindowForTab:"
    }

    /// Whether a menu item carries the standard ⌘N (New / New Window) shortcut
    /// with no extra modifiers (Shift, Option, Control or No-Command bit).
    static func isPlainNewCommand(commandCharacter: String?,
                                  modifiers: Int?) -> Bool {
        commandCharacter?.uppercased() == "N" && (modifiers ?? 0) == 0
    }

    /// The frontmost window in `after` that was not listed in `before`: the
    /// window a New Window command just opened across any Space.
    static func newlyOpenedWindowID(before: Set<CGWindowID>,
                                    afterFrontToBack after: [CGWindowID]) -> CGWindowID? {
        after.first { !before.contains($0) }
    }

    /// Normal-layer (`kCGWindowLayer == 0`) window IDs owned by `pid` from a
    /// `CGWindowListCopyWindowInfo` snapshot, preserving front-to-back order.
    static func normalWindowIDs(pid: pid_t, windowInfo: [[String: Any]]) -> [CGWindowID] {
        windowInfo.compactMap { entry -> CGWindowID? in
            guard entry[kCGWindowOwnerPID as String] as? pid_t == pid,
                  entry[kCGWindowLayer as String] as? Int == 0,
                  let number = entry[kCGWindowNumber as String] as? CGWindowID else { return nil }
            return number
        }
    }

    /// Only poll for a newly created window when a New Window command was
    /// actually sent (menu press succeeded, or fallback shortcut was posted).
    static func shouldPollForNewWindow(menuOutcome: MinimizeMenuOutcome,
                                       shortcutSent: Bool) -> Bool {
        switch menuOutcome {
        case .performed:
            return true
        case .shortcutUnsafe:
            return false
        case .unavailable:
            return shortcutSent
        }
    }

    /// Clicks closer together than this count as one intent.
    static let repeatClickGap: TimeInterval = 0.25

    /// After a handled click, how long a follow-up click keeps toggling from
    /// our own record instead of trusting the still-settling AX state.
    static let toggleIntentWindow: TimeInterval = 1.5

    /// How far the cursor may wander during a press and still count as a
    /// click. Past this the press is a Dock icon drag: the down is replayed
    /// to the Dock and no action runs. Clicks jitter a pixel or two; a real
    /// drag crosses this within its first frames.
    static let dragSlop: CGFloat = 6

    /// Whether a press that started at `origin` has moved far enough at
    /// `point` to be a drag rather than a click.
    static func isDragMovement(from origin: CGPoint, to point: CGPoint) -> Bool {
        let dx = point.x - origin.x, dy = point.y - origin.y
        return (dx * dx + dy * dy).squareRoot() > dragSlop
    }

    /// Delay before sweeping up windows the Minimize All shortcut left behind
    /// (apps without the standard binding). Long enough for the batched
    /// animation to finish so the sweep sees the settled state.
    static let minimizeSweepDelay: TimeInterval = 0.9

    /// How long after a successful Minimize All menu press the per-window
    /// check runs for apps that report success but leave their windows
    /// untouched. Short enough to feel immediate, long enough for an honest
    /// app's batch to have flipped every window's AX state.
    static let minimizeMenuVerifyDelay: TimeInterval = 0.35

    /// Delay before re-asserting a restore on windows whose minimize was still
    /// in flight when the restore clicked in.
    static let restoreSweepDelay: TimeInterval = 0.6

    /// The order a restore should walk a batch of minimized windows: indices
    /// into `ids`, first restored to last, with duplicate windows dropped.
    ///
    /// `frontToBack` is the app's real window order captured from the
    /// WindowServer while the windows were still up, so the window that was
    /// frontmost — the one the user was working in — comes LAST. Restoring it
    /// last lets it animate in over the others and land on top on its own,
    /// which is the whole point: raising it afterwards to fix the stacking is
    /// exactly the flick the user sees (issue #357). The AX windows array
    /// order is deliberately not used to decide this; it does not reliably
    /// report the focused window first.
    ///
    /// `preferredFront` covers batches with no captured order (the app was
    /// minimized by other means): the caller's best guess at the front window
    /// is moved to the end and everything else keeps its given order.
    static func restoreSequence(ids: [CGWindowID?],
                                frontToBack: [CGWindowID],
                                preferredFront: CGWindowID? = nil) -> [Int] {
        var seen = Set<CGWindowID>()
        var candidates: [Int] = []
        for (index, id) in ids.enumerated() {
            if let id {
                guard !seen.contains(id) else { continue }
                seen.insert(id)
            }
            candidates.append(index)
        }

        guard !frontToBack.isEmpty else {
            guard let preferredFront,
                  let frontSlot = candidates.firstIndex(where: { ids[$0] == preferredFront })
            else { return candidates }
            candidates.append(candidates.remove(at: frontSlot))
            return candidates
        }

        // Windows missing from the captured order count as rearmost, so the
        // captured stacking always decides the top of the pile.
        func depth(_ index: Int) -> Int {
            guard let id = ids[index], let depth = frontToBack.firstIndex(of: id)
            else { return frontToBack.count }
            return depth
        }
        return candidates.sorted { first, second in
            let firstDepth = depth(first), secondDepth = depth(second)
            if firstDepth != secondDepth { return firstDepth > secondDepth }
            return first < second
        }
    }

    /// Whether a captured minimize still speaks for the app's current state.
    ///
    /// The capture is written when this feature minimizes an app and consumed
    /// when it restores one, so anything that brings those windows back some
    /// other way — the App Switcher, the window menu, the app itself — leaves
    /// it behind. Acting on a leftover later would claim a minimize this
    /// feature never performed, which is exactly what `ownsMinimize` exists to
    /// prevent. The capture holds only while at least one window it named is
    /// still down.
    static func capturedMinimizeStillHolds(captured: [CGWindowID],
                                           stillMinimized: Set<CGWindowID>) -> Bool {
        captured.contains { stillMinimized.contains($0) }
    }

    static func repeatDecision(lastAction: DockClickAction?,
                               elapsed: TimeInterval?) -> DockClickRepeatDecision {
        guard let lastAction, let elapsed, elapsed < toggleIntentWindow else { return .deriveFromState }
        if elapsed < repeatClickGap { return .swallow }
        switch lastAction {
        case .minimize: return .toggle(.restore)
        case .restore: return .toggle(.minimize)
        case .hide, .cycleWindows, .newWindow: return .deriveFromState
        case .passThrough: return .deriveFromState
        }
    }

    /// Dock click actions for the active app. Hide works at app level, while
    /// minimize acts on visible windows and restores them on the next click.
    ///
    /// Restore only reclaims what this feature itself put away — `ownsMinimize`.
    /// The toggle it advertises is that pair and nothing else, so a window the
    /// user minimized some other way (⌘M, the window's own button, the app)
    /// keeps the Dock's native restore. Taking those over bought nothing: the
    /// stacking this batch is rebuilt from was never captured for them, which
    /// the restore walk itself has to paper over by guessing at a front window.
    /// Modifier clicks always keep the
    /// Dock's native behaviors (⌘ reveals in Finder, ⌥ hides the previous
    /// app, ⌃ opens the menu). Fullscreen windows can't minimize, and restoring
    /// siblings from inside a fullscreen Space would yank the user to another
    /// Space, so fullscreen windows keep only the app-level hide action.
    /// Whether the click should treat the app as having windows to minimize.
    /// Apps with a busy or unresponsive accessibility server (Java and
    /// Eclipse apps like DBeaver, issue #200) answer the AX window list with
    /// nothing while the window server plainly shows their windows on
    /// screen. In that blind spot the minimize path must still engage — it
    /// runs through the app's own Minimize All menu item, which needs no
    /// per-window AX at all.
    static func effectiveHasUnminimized(unminimizedCount: Int,
                                        minimizedCount: Int,
                                        windowServerSeesWindows: Bool) -> Bool {
        unminimizedCount > 0 || (minimizedCount == 0 && windowServerSeesWindows)
    }

    /// Which of the app's windows a cycling click can rotate through, as
    /// indices into `windowIDs`, front to back.
    ///
    /// `windowIDs` are the app's unminimized windows in Accessibility order
    /// (nil where the id could not be resolved); `onScreenFrontToBack` is the
    /// window server's on-screen list, which holds only the Space the user is
    /// looking at. A window parked on another Space therefore has no place in
    /// the result and can never be raised.
    ///
    /// This is the single list behind both halves of the feature: `action`
    /// only promises `.cycleWindows` when it holds more than one window, and
    /// the raise takes its last element. Deciding from one set of windows and
    /// raising from another is what made a Dock click either loop over two
    /// windows forever or jump to a different desktop (issue #1204).
    static func cycleCandidateIndices(windowIDs: [CGWindowID?],
                                      onScreenFrontToBack: [CGWindowID]) -> [Int] {
        var depths: [(index: Int, depth: Int)] = []
        for (index, id) in windowIDs.enumerated() {
            guard let id, let depth = onScreenFrontToBack.firstIndex(of: id) else { continue }
            depths.append((index, depth))
        }
        return depths.sorted { $0.depth < $1.depth }.map(\.index)
    }

    static func action(appIsFrontmost: Bool,
                       hasUnminimizedWindows: Bool,
                       hasMinimizedWindows: Bool,
                       hasFullscreenWindows: Bool,
                       hasModifiers: Bool,
                       minimizeEnabled: Bool = true,
                       hideEnabled: Bool = false,
                       cycleWindowsEnabled: Bool = false,
                       cycleCandidateCount: Int = 0,
                       ownsMinimize: Bool = false) -> DockClickAction {
        guard !hasModifiers else { return .passThrough }
        // Counted on the current Space only: a click must not advertise a
        // rotation the raise cannot perform without changing desktops.
        if cycleWindowsEnabled, appIsFrontmost, !hasFullscreenWindows, cycleCandidateCount > 1 {
            return .cycleWindows
        }
        // A frontmost app with no windows at all (Finder after a desktop
        // click) has nothing to hide: the click belongs to the Dock, which
        // opens a new window. Hiding it would make that take a second click.
        if hideEnabled, appIsFrontmost, hasUnminimizedWindows || hasMinimizedWindows { return .hide }
        guard !hasFullscreenWindows else { return .passThrough }
        if minimizeEnabled, appIsFrontmost, hasUnminimizedWindows { return .minimize }
        if minimizeEnabled, ownsMinimize, !hasUnminimizedWindows, hasMinimizedWindows { return .restore }
        return .passThrough
    }

    /// Dock middle-click action: opens a new window in the clicked app
    /// regardless of whether it is frontmost or already has windows open.
    /// Modifier clicks keep their native behavior.
    static func middleClickAction(hasModifiers: Bool,
                                  newWindowEnabled: Bool) -> DockClickAction {
        guard newWindowEnabled, !hasModifiers else { return .passThrough }
        return .newWindow
    }

    /// Cheap geometric gate that runs before any Accessibility hit-test, in the
    /// event's top-left-origin coordinates. When the Dock reserves screen space
    /// (`visibleFrame` is inset on the bottom, left or right), the click must
    /// land inside that reserved strip — this keeps clicks on windows or panels
    /// hovering just above the Dock out, which matters because the AX item
    /// matching that follows can only trust the Dock's long axis. Without a
    /// reserved strip (auto-hide, or the Dock lives on another display) it
    /// falls back to a generous edge band.
    static func dockStripContains(_ point: CGPoint,
                                  screenFrame: CGRect,
                                  visibleFrame: CGRect,
                                  fallbackMargin: CGFloat = 120) -> Bool {
        // Small negative inset: the pointer clamps to the screen, but event
        // coordinates on the very edge can land fractionally outside.
        guard screenFrame.insetBy(dx: -8, dy: -8).contains(point) else { return false }

        let bottomGap = screenFrame.maxY - visibleFrame.maxY
        let leftGap = visibleFrame.minX - screenFrame.minX
        let rightGap = screenFrame.maxX - visibleFrame.maxX
        let reserved: CGFloat = 8

        if bottomGap > reserved || leftGap > reserved || rightGap > reserved {
            if bottomGap > reserved, point.y >= visibleFrame.maxY - 2 { return true }
            if leftGap > reserved, point.x <= visibleFrame.minX + 2 { return true }
            if rightGap > reserved, point.x >= visibleFrame.maxX - 2 { return true }
            return false
        }

        return point.y >= screenFrame.maxY - fallbackMargin
            || point.x <= screenFrame.minX + fallbackMargin
            || point.x >= screenFrame.maxX - fallbackMargin
    }

    /// A visible Dock strip must contain the point. Windows above it may be
    /// overlays that pass input through, so only Accessibility can settle
    /// whether a covering window actually keeps the pointer from the Dock.
    /// The fallback is lazy and never runs for a hidden or unobstructed Dock.
    static func dockOwnsPoint(_ point: CGPoint,
                              windows: [MouseAppExceptionSupport.Window],
                              dockProcessID: pid_t,
                              dockLayer: Int,
                              ownProcessID: pid_t,
                              accessibilityHitProcessID: () -> pid_t?) -> Bool {
        var isCovered = false
        for window in windows where window.alpha > 0 {
            let isDockStrip = window.processID == dockProcessID && window.layer == dockLayer
            let contains = isDockStrip
                ? window.frame.insetBy(dx: -8, dy: -8).contains(point)
                : window.frame.contains(point)
            guard contains else { continue }
            if window.processID == ownProcessID { continue }
            if isDockStrip {
                return !isCovered || accessibilityHitProcessID() == dockProcessID
            }
            isCovered = true
        }
        return false
    }

    /// Which instance each Dock tile of a bundle stands for.
    ///
    /// Apps that run as several separate processes get a Dock tile each, and
    /// nothing the Dock publishes says which tile is which process. A tile
    /// answers AXRole, AXSubrole, AXTitle, AXURL, AXPosition, AXSize, AXFrame,
    /// AXIsApplicationRunning, AXSelected, AXParent and an empty AXChildren;
    /// for two instances of one bundle every one of those reads the same,
    /// AXSelected included while one of them is frontmost. There is no
    /// AXIdentifier, and AXUIElementGetPid on a tile answers the Dock. The Dock
    /// appends one tile per extra instance in launch order, and a pinned tile
    /// holds the oldest instance ahead of them, so tile order and launch order
    /// start out in parallel.
    ///
    /// Dragging a tile ends that: the Dock keeps every tile bound to its
    /// process wherever it moves. It also keeps a tile's accessibility element
    /// while the tile stays put, and a dragged tile comes back as a new
    /// element. So a pairing holds while its tile and its process are both
    /// still there, and a tile seen for the first time takes the process whose
    /// tile went away. Only what is left after that pairs up by order, oldest
    /// instance first, which on a first look is every tile. Tiles dragged
    /// before that first look pair by that order too, and stay wrong until a
    /// tile or an instance changes; so does a tile dragged while its app ran
    /// as a single process, which needs and keeps no pairing.
    ///
    /// Pairing by order needs the whole picture. A list read only in part
    /// cannot tell a tile it missed from one that went away, and while an
    /// instance launches or quits its tile and its process come and go at
    /// different moments, so running tiles and instances differ in number.
    /// Either way the pairings that still hold are kept and no new ones are
    /// made, since an order taken then would be remembered wrong.
    ///
    /// Ties break on pid so the order is total. Launch dates are coarse and two
    /// instances started by one script can share one, and a total order is what
    /// keeps consecutive clicks landing on the same instance.
    ///
    /// A tile with no instance left to take stays unpaired, and the caller
    /// leaves that click to the Dock, which knows the process itself. Tiles and
    /// instances disagree like that for a moment while one is launching or
    /// quitting, and for a tile kept in the Dock after its instance quit.
    static func pairTiles<Tile: Equatable>(_ tiles: [Tile],
                                           instances: [DockAppInstance],
                                           previous: [DockTilePairing<Tile>],
                                           complete: Bool = true) -> [DockTilePairing<Tile>] {
        var pairings: [DockTilePairing<Tile>] = []
        for pairing in previous
        where instances.contains(where: { $0.pid == pairing.pid && $0.launchTime == pairing.launchTime })
            && tiles.contains(pairing.tile)
            && !pairings.contains(where: { $0.pid == pairing.pid || $0.tile == pairing.tile }) {
            pairings.append(pairing)
        }
        guard canPairByOrder(tileCount: tiles.count, instanceCount: instances.count, complete: complete)
        else { return pairings }
        let freeTiles = tiles.filter { tile in !pairings.contains { $0.tile == tile } }
        let freeInstances = instances
            .filter { instance in !pairings.contains { $0.pid == instance.pid } }
            .sorted { first, second in
                let firstTime = first.launchTime ?? -.infinity
                let secondTime = second.launchTime ?? -.infinity
                if firstTime != secondTime { return firstTime < secondTime }
                return first.pid < second.pid
            }
        for (tile, instance) in zip(freeTiles, freeInstances) {
            pairings.append(DockTilePairing(tile: tile, pid: instance.pid, launchTime: instance.launchTime))
        }
        return pairings
    }

    /// Whether a read of the tiles is whole and settled enough to pair new
    /// tiles by order, and to be remembered.
    static func canPairByOrder(tileCount: Int, instanceCount: Int, complete: Bool) -> Bool {
        complete && tileCount == instanceCount
    }

    /// Whether the one running instance of an app stands behind a tile of it.
    ///
    /// A tile kept in the Dock after its own instance quit reads not running,
    /// while the instance that is left runs on a tile of its own. A tile that
    /// reads not running is passed over only when another tile of the app
    /// reads running: with none, nothing places the instance elsewhere and the
    /// tile keeps it. Finding the other tiles takes a read of the whole Dock
    /// list, so only a tile that reads not running pays for it.
    static func soleInstanceIsBehindTile(tileReadsRunning: Bool,
                                         anotherTileReadsRunning: () -> Bool) -> Bool {
        tileReadsRunning || !anotherTileReadsRunning()
    }

    /// When an instance started, as seconds since the reference date. The
    /// kernel's process start time comes first because every process has one:
    /// Launch Services dates only the apps it opened, so an instance started by
    /// running its executable directly has no launch date and would otherwise
    /// sort as the oldest and take the first tile.
    static func launchTime(processStartMicroseconds: UInt64?, launchDate: Date?) -> TimeInterval? {
        if let processStartMicroseconds {
            return Date(timeIntervalSince1970: Double(processStartMicroseconds) / 1_000_000)
                .timeIntervalSinceReferenceDate
        }
        return launchDate?.timeIntervalSinceReferenceDate
    }
}
