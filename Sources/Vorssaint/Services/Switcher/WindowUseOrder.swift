// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Activation is useful evidence even before Accessibility can name a window.
/// Keep it in the same timeline as focus, rather than filing a missed window
/// behind every window seen earlier. Access is serialized by the tracker lock.
struct WindowFocusHistory {
    struct Request: Equatable {
        let pid: pid_t
        // A switch to a host's window may keep the keyboard in its embedded helper.
        let focusPID: pid_t
        let loading: Bool
        let id = UUID()

        init(pid: pid_t, focusPID: pid_t? = nil, loading: Bool = false) {
            self.pid = pid
            self.focusPID = focusPID ?? pid
            self.loading = loading
        }

        func involves(_ pid: pid_t) -> Bool { self.pid == pid || focusPID == pid }
    }

    struct Observation {
        let windowID: CGWindowID
        let previousWindowID: CGWindowID?
        let confirmation: UUID
        let wasObserved: Bool
        /// True when `wasObserved` came from a live Accessibility read. A focus
        /// burst that has to guess from the window server's order records that
        /// guess with the same observed flag, and the guess must not pass for
        /// Accessibility evidence in the next burst.
        let observedByAccessibility: Bool
        fileprivate let switchedAt: TimeInterval?

        fileprivate func includes(_ id: CGWindowID) -> Bool { windowID == id || previousWindowID == id }
    }

    struct FrontAppFocus {
        let windowID: CGWindowID?
        let observedWindows: [CGWindowID]
        let latest: Observation?
        let recentSwitch: (windowID: CGWindowID, previousWindowID: CGWindowID)?
        var navigation: Navigation?
    }

    struct Navigation {
        let cursor: CGWindowID
        let sibling: CGWindowID
        var keyFocus: Observation?

        func contains(_ id: CGWindowID) -> Bool { id == cursor || id == sibling }

        func isIntact(in windows: Set<CGWindowID>) -> Bool {
            windows.contains(cursor) && windows.contains(sibling)
        }
    }

    /// The first focus retry marks the end of the immediate switch handoff.
    static let switchConfirmationInterval: TimeInterval = 0.12

    private enum Use: Equatable {
        case app(Request)
        case startup(pid_t, Set<CGWindowID>, loading: Bool)
        case window(CGWindowID, Request? = nil)
    }

    private var recent: [Use] = []
    // An empty list means the app has windows, but none are visible.
    private var visibleWindows: [pid_t: [CGWindowID]] = [:]
    private(set) var current: Request?
    private(set) var revision = UUID()
    private(set) var lastFocus: Observation?
    private(set) var navigation: Navigation?
    private var pendingRaise: (target: CGWindowID, source: CGWindowID?, wasKey: Bool, navigating: Bool)?
    private var reversalOrigin: (request: Request, focus: Observation)?
    private var promotion: (target: CGWindowID, rank: Int?, baseline: Int?, origin: Request?, activation: WindowActivation?)?
    private struct SpaceHandoff {
        let pid: pid_t
        let target: CGWindowID
        let known: Set<CGWindowID>
        let ownsPromotion: Bool
        typealias Focus = (window: CGWindowID, confirmed: Bool)
        var targetFocus: Focus?
        var sibling: Focus?
        var newFocus: Focus?

        mutating func prune(keeping live: (CGWindowID) -> Bool) {
            func retained(_ focus: Focus?) -> Focus? {
                guard let focus, live(focus.window) else { return nil }
                return focus
            }
            targetFocus = retained(targetFocus)
            sibling = retained(sibling)
            newFocus = retained(newFocus)
        }
    }
    private var spaceHop: SpaceHandoff?
    // Only the watcher's current AX call needs removals. Its reply may name a window for the first time.
    private var destroyedDuringFocusRead: Set<CGWindowID>?
    private(set) var travel: WindowActivation?
    private var interruptedRead = false

    mutating func beginSpaceHop(to target: CGWindowID, pid: pid_t, known: Set<CGWindowID>,
                                activation: WindowActivation) {
        // All hops own observation. Only a selection that actually promoted a
        // window can undo that promotion, even if another caller chose the same ID.
        travel = activation
        interruptedRead = false
        let promoted = promotion?.activation === activation && promotion?.target == target
        spaceHop = SpaceHandoff(pid: pid, target: target, known: known, ownsPromotion: promoted,
                               sibling: promoted ? lastFocus?.previousWindowID.map { ($0, false) } : nil)
    }

    /// Input can precede the final visibility sample. Remember a discarded
    /// read even if its reply returns before the main thread finishes travel.
    mutating func interruptTravel() -> Bool {
        guard let travel else { return false }
        if destroyedDuringFocusRead != nil {
            interruptedRead = true
            destroyedDuringFocusRead = nil
        }
        travel.stopWrites()
        return true
    }

    mutating func finishTravel() -> Bool {
        let refresh = interruptedRead || destroyedDuringFocusRead != nil
        destroyedDuringFocusRead = nil
        interruptedRead = false
        travel = nil
        return refresh
    }

    func frontAppFocus(for pid: pid_t, appPID: pid_t? = nil,
                       now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> FrontAppFocus {
        let observed = recent.compactMap { use -> CGWindowID? in
            if case .window(let id, _) = use { return id }
            return nil
        }
        guard let current, current.focusPID == pid || current.pid == (appPID ?? pid), let lastFocus else {
            return FrontAppFocus(windowID: nil, observedWindows: observed, latest: nil, recentSwitch: nil)
        }
        // Reconciliation can omit a newly focused window. Keep its observation for
        // invalidating older reads, but only offer a focus hint that is still present.
        let present = recent.first == .window(lastFocus.windowID, current)
        let recentSwitch: (CGWindowID, CGWindowID)?
        if present, let switchedAt = lastFocus.switchedAt,
           now >= switchedAt, now < switchedAt + Self.switchConfirmationInterval,
           let previous = lastFocus.previousWindowID {
            recentSwitch = (lastFocus.windowID, previous)
        } else {
            recentSwitch = nil
        }
        return FrontAppFocus(windowID: present ? lastFocus.windowID : nil, observedWindows: observed,
                             latest: lastFocus, recentSwitch: recentSwitch, navigation: navigation)
    }

    mutating func settlePromotion(outcome: WindowActivation.Outcome, frontmostPID: pid_t?,
                                  history: inout [CGWindowID]) {
        guard let hop = spaceHop else { return }
        spaceHop = nil
        if outcome != .committed, hop.ownsPromotion {
            restorePromotion()
            if history.contains(hop.target) { history = restoringPromotion(in: history) }
            lastFocus = nil
            revision = UUID()
        }
        guard let current, current.involves(hop.pid) else { return }
        // A new window is a real visit on either side of the transition.
        // A known sibling is only a fallback when travel failed in this app.
        let fallback = outcome != .committed && frontmostPID.map(current.involves) != false
        let sibling = fallback ? hop.sibling : nil
        guard let visit = hop.newFocus ?? (outcome == .committed ? hop.targetFocus : sibling) else { return }
        focus(visit.window, for: current, observedByAccessibility: visit.confirmed)
        history = WindowUseOrder.promoting(visit.window, in: history)
    }

    mutating func activate(_ pid: pid_t, recording: Bool = true, initial: Bool = false) -> Request? {
        if !recording, let current { invalidate(current.pid, keepingActivation: true) }
        invalidate(pid, reactivated: recording)
        // The handoff can briefly activate Vorssaint before the destination.
        if recording, spaceHop?.pid != pid { spaceHop = nil }
        // The initial front app predates tracking. Its siblings already have
        // WindowServer positions, unlike late arrivals after a new activation.
        current = recording ? Request(pid: pid, loading: !initial && spaceHop == nil && visibleWindows[pid] == nil) : nil
        navigation = nil
        pendingRaise = nil
        lastFocus = nil
        if let current {
            if let spaceHop, spaceHop.ownsPromotion {
                promote(.window(spaceHop.target, current))
            } else {
                promote(.app(current))
            }
        }
        return current
    }

    @discardableResult
    mutating func beginFocusRead(for request: Request) -> Bool {
        guard current == request, destroyedDuringFocusRead == nil else { return false }
        destroyedDuringFocusRead = []
        return true
    }

    mutating func finishFocusRead(_ window: CGWindowID?, for request: Request) -> Bool {
        defer { destroyedDuringFocusRead = nil }
        guard let window, destroyedDuringFocusRead?.contains(window) == false else { return false }
        return focus(window, for: request)
    }

    @discardableResult
    mutating func focus(_ window: CGWindowID, for request: Request, observedByAccessibility: Bool = true) -> Bool {
        if current == request {
            // Activation can focus an existing window on the departing desktop
            // before the selected window's Space arrives. That is not a visit.
            // AX can name the target before its Space arrives. Only the
            // travel outcome can commit that provisional visit.
            if let hop = spaceHop, hop.pid == request.pid {
                if window != hop.target, !hop.known.contains(window) {
                    spaceHop?.newFocus = (window, observedByAccessibility)
                    _ = interruptTravel()
                    return false
                }
                if hop.newFocus != nil { return false }
                if window == hop.target, !hop.ownsPromotion {
                    spaceHop?.targetFocus = (window, observedByAccessibility)
                    return false
                }
                if window != hop.target {
                    if observedByAccessibility {
                        spaceHop?.sibling = (window, true)
                    }
                    return false
                }
            }
            // WindowServer can echo either window before AX establishes the pair.
            if !observedByAccessibility, let pair = raisePair, pair.contains(window),
               lastFocus?.observedByAccessibility == true || (pendingRaise != nil && window == pair.sibling) {
                return false
            }
            // A raised dialog can leave its parent as the AX key window. Undo
            // its provisional promotion, keeping the pair only for navigation.
            if leavesNavigation(window) {
                endNavigation()
            } else if observedByAccessibility, pendingRaise == nil,
                      let key = navigation?.keyFocus, key.windowID != window {
                // The app moved keyboard focus after our raise had already settled.
                navigation = nil
            } else if let lastFocus, observedByAccessibility, restoreRaise(before: window) {
                if pendingRaise?.navigating == true, lastFocus.windowID != window {
                    navigation = Navigation(cursor: lastFocus.windowID, sibling: window)
                }
                self.lastFocus = nil
            }
            // WindowServer can echo the raise before AX reports the key window.
            if observedByAccessibility || lastFocus?.windowID != window { pendingRaise = nil }
            recent.removeAll { use in
                if case .app(let pending) = use { return pending.pid == request.pid }
                return false
            }
            promote(.window(window, request))
            let sameWindow = lastFocus?.windowID == window
            let previous = sameWindow ? lastFocus?.previousWindowID : lastFocus?.windowID
            lastFocus = Observation(windowID: window, previousWindowID: previous,
                                    confirmation: revision, wasObserved: true,
                                    observedByAccessibility: observedByAccessibility,
                                    switchedAt: sameWindow ? lastFocus?.switchedAt : nil)
            if observedByAccessibility { navigation?.keyFocus = lastFocus }
            return true
        }
        // Keep the activation identity after its first answer, so an in-flight
        // focus change can still land at that activation's latest window.
        guard let anchor = recent.firstIndex(where: { use in
            switch use {
            case .app(let pending): return pending == request
            case .startup: return false
            case .window(_, let pending): return pending == request
            }
        }) else { return false }
        // Never move a window behind a newer confirmed use. Otherwise insert
        // it at the anchor and discard its older occurrence, retaining the
        // previous window's place when this is an intra-app focus change.
        recent.insert(.window(window, request), at: anchor)
        var seen = Set<CGWindowID>()
        recent = recent.filter { use in
            switch use {
            case .app(let pending): return pending != request
            case .startup: return true
            case .window(let id, _): return seen.insert(id).inserted
            }
        }
        if recent.count > WindowUseOrder.limit { recent.removeLast() }
        revision = UUID()
        return true
    }

    mutating func switched(to window: CGWindowID?, pid: pid_t, previous: CGWindowID?, focusPID: pid_t? = nil,
                           sourceRequest: Request? = nil, now: TimeInterval = ProcessInfo.processInfo.systemUptime,
                           windowHistory: [CGWindowID] = [], visible: Bool = true,
                           activation: WindowActivation? = nil) {
        spaceHop = nil
        // Cross-app source windows belong in global history, outside the target app's focus pair.
        let sameApp = focusPID != nil || current?.involves(pid) == true
        // Keep the first provisional promotion's ranks across rapid reversals.
        // Returning to the already-key parent has no promotion to undo.
        let reversing = visible && pendingRaise?.navigating == true && pendingRaise?.wasKey == false && lastFocus?.windowID == previous
            && lastFocus?.previousWindowID == window
        reversalOrigin = nil
        if reversing, let current, let lastFocus { reversalOrigin = (current, lastFocus) }
        if sameApp, let window, let previous,
           reversing || (navigation?.sibling == window && navigation?.cursor == previous) {
            navigation = Navigation(cursor: window, sibling: previous, keyFocus: navigation?.keyFocus)
        } else {
            navigation = nil
        }
        // Invalidate an AX read already in flight before the explicit switch.
        let origin = current
        if let current { invalidate(current.pid, keepingActivation: previous == nil) }
        invalidate(pid)
        if let focusPID, focusPID != pid { invalidate(focusPID) }
        let request = Request(pid: pid, focusPID: focusPID)
        current = request
        if let previous, navigation == nil { promote(.window(previous, sourceRequest)) }
        if let window {
            let source = sameApp && previous != window ? previous : nil
            if navigation == nil || !reversing {
                let wasKey = lastFocus?.observedByAccessibility == true && lastFocus?.windowID == window
                // The global history promotes the source after this call. Save
                // the same post-source position as the focus history above.
                var baseline = windowHistory.firstIndex(of: window)
                if let rank = baseline, navigation == nil, let previous, previous != window,
                   !windowHistory[..<rank].contains(previous) { baseline = rank + 1 }
                promotion = (window, index(of: window), baseline, origin, activation)
                pendingRaise = visible ? (window, source, wasKey, true) : nil
            }
            promote(.window(window, request))
            lastFocus = Observation(windowID: window, previousWindowID: source,
                                    confirmation: revision, wasObserved: false, observedByAccessibility: false,
                                    switchedAt: now)
        } else {
            promote(.app(request))
            pendingRaise = nil
            lastFocus = nil
        }
    }

    func leavesNavigation(_ window: CGWindowID) -> Bool {
        navigation?.contains(window) == false
    }

    mutating func cancelUnwrittenSwitch(history: inout [CGWindowID]) {
        if let navigation, navigation.keyFocus == nil, let origin = reversalOrigin,
           lastFocus?.wasObserved == false, navigation.sibling == origin.focus.windowID,
           history.contains(navigation.sibling), index(of: navigation.sibling) != nil {
            destroyedDuringFocusRead = nil
            current = origin.request
            lastFocus = origin.focus
            promote(.window(navigation.sibling, origin.request))
            history = WindowUseOrder.promoting(navigation.sibling, in: history)
            return
        }
        guard navigation == nil, let lastFocus, !lastFocus.wasObserved,
              promotion?.target == lastFocus.windowID else { return }
        destroyedDuringFocusRead = nil
        restorePromotion()
        if history.contains(lastFocus.windowID) { history = restoringPromotion(in: history) }
        // The original app never lost focus, so no activation will rebind its observer.
        current = promotion?.origin
        self.lastFocus = nil
        revision = UUID()
    }

    /// User input or focus outside the pair ends the switch gesture.
    mutating func endNavigation(keepConfirmation: Bool = false) {
        reversalOrigin = nil
        if let key = navigation?.keyFocus, let current, restoreRaise(before: key.windowID) {
            promote(.window(key.windowID, current))
            lastFocus = key
        }
        spaceHop = nil
        if keepConfirmation, navigation == nil, pendingRaise != nil {
            pendingRaise?.navigating = false
            return
        }
        navigation = nil
        pendingRaise = nil
    }

    func needsConfirmation(_ request: Request) -> Bool {
        current == request && pendingRaise != nil
    }

    private func isRaisedSibling(of window: CGWindowID) -> Bool {
        guard let lastFocus, let pendingRaise, pendingRaise.target != window else { return false }
        return lastFocus.previousWindowID == nil || lastFocus.includes(window)
    }

    private mutating func restoreRaise(before window: CGWindowID) -> Bool {
        isRaisedSibling(of: window) && restorePromotion()
    }

    @discardableResult
    private mutating func restorePromotion() -> Bool {
        guard let promotion, let position = index(of: promotion.target) else { return false }
        recent.remove(at: position)
        if let rank = promotion.rank { recent.insert(.window(promotion.target), at: min(rank, recent.count)) }
        return true
    }

    // Before the first AX confirmation there is no established navigation pair.
    var raisePair: Navigation? {
        if let navigation { return navigation }
        guard let pendingRaise, let source = pendingRaise.source else { return nil }
        return Navigation(cursor: pendingRaise.target, sibling: source)
    }

    private mutating func cancelRemovedPair() {
        if navigation?.keyFocus == nil, let source = pendingRaise?.source, restoreRaise(before: source) {
            lastFocus = nil
        }
        endNavigation()
    }

    func restoringNavigation(in history: [CGWindowID], removing: Bool = false) -> [CGWindowID] {
        guard let key = navigation?.keyFocus?.windowID ?? (removing ? pendingRaise?.source : nil) else { return history }
        return restoringRaise(before: key, in: history)
    }

    func restoringRaise(before window: CGWindowID, in history: [CGWindowID]) -> [CGWindowID] {
        // A third window can take focus before the dialog's confirmation arrives.
        let key = leavesNavigation(window) ? navigation?.keyFocus?.windowID : nil
        guard isRaisedSibling(of: key ?? window) else { return history }
        return restoringPromotion(in: history)
    }

    private func restoringPromotion(in history: [CGWindowID]) -> [CGWindowID] {
        guard let promotion else { return history }
        let target = promotion.target
        var result = history.filter { $0 != target }
        if let rank = promotion.baseline { result.insert(target, at: min(rank, result.count)) }
        return result
    }

    // Saved ranks exclude the provisionally promoted target. Only removals
    // before its original position move the insertion point.
    mutating func adjustBaseline(in history: [CGWindowID], removing: (CGWindowID) -> Bool) {
        guard pendingRaise != nil || spaceHop != nil,
              let target = promotion?.target, let rank = promotion?.baseline else { return }
        let preceding = history.lazy.filter { $0 != target }.prefix(rank)
        promotion?.baseline = rank - preceding.filter(removing).count
    }

    private mutating func pruneWindows(keeping live: (CGWindowID) -> Bool) {
        spaceHop?.prune(keeping: live)
        func retained(_ use: Use) -> Use? {
            switch use {
            case .window(let id, _): return live(id) ? use : nil
            case .startup(let pid, let ids, let loading):
                let remaining = ids.filter(live)
                return remaining.isEmpty && !loading ? nil : .startup(pid, remaining, loading: loading)
            // Only an actual termination removes activation evidence.
            case .app: return use
            }
        }
        if pendingRaise != nil || spaceHop != nil, let target = promotion?.target, let rank = promotion?.rank {
            let preceding = recent.lazy.filter { use in
                if case .window(let id, _) = use { return id != target }
                return true
            }.prefix(rank)
            promotion?.rank = preceding.reduce(0) { $0 + (retained($1) == nil ? 0 : 1) }
        }
        recent = recent.compactMap(retained)
    }

    private func representative(for pid: pid_t) -> CGWindowID? {
        guard let visible = visibleWindows[pid], visible.count == 1 else { return nil }
        return visible.first
    }

    /// Bind late arrivals to the activation, not to a later focus of one sibling.
    mutating func inventory(_ entries: [WindowUseOrder.Entry], filterPID: pid_t? = nil, revision capturedRevision: UUID) {
        guard revision == capturedRevision else { return }
        let apps = Dictionary(grouping: entries.filter { $0.windowID != nil }, by: \.pid)
        let visible = apps.mapValues { $0.filter(\.visible).compactMap(\.windowID) }
        if let filterPID { visibleWindows[filterPID] = visible[filterPID] } else { visibleWindows = visible }
        // AX can replace the activation with a focused window before the first scan.
        // Only the oldest window of that activation anchors its siblings.
        var bound = Set<pid_t>()
        for index in recent.indices.reversed() {
            let request: Request
            switch recent[index] {
            case .startup(let pid, let ids, true):
                // Restoration can span several scans after the request retires.
                if bound.insert(pid).inserted, let windows = apps[pid], filterPID == nil || filterPID == pid {
                    recent[index] = .startup(pid, ids.union(windows.compactMap(\.windowID)), loading: true)
                }
                continue
            case .app(let pending), .window(_, let pending?): request = pending
            default: continue
            }
            guard request.loading, bound.insert(request.pid).inserted,
                  let windows = apps[request.pid], filterPID == nil || filterPID == request.pid else { continue }
            let ids = Set(windows.compactMap(\.windowID))
            recent.insert(.startup(request.pid, ids, loading: true), at: index + 1)
        }
        recent = Array(recent.prefix(WindowUseOrder.limit))
    }

    mutating func reconcile(windows: Set<CGWindowID>, revision capturedRevision: UUID) {
        // A WindowServer query must not erase focus recorded while it ran.
        guard revision == capturedRevision else { return }
        if raisePair?.isIntact(in: windows) == false { cancelRemovedPair() }
        pruneWindows(keeping: windows.contains)
    }

    /// Unlike omission from a scan, destruction also retires the last observation of this ID.
    mutating func destroyed(_ windowID: CGWindowID, wasRanked: Bool = false) {
        if spaceHop?.target == windowID { _ = interruptTravel() }
        destroyedDuringFocusRead?.insert(windowID)
        if raisePair?.contains(windowID) == true { cancelRemovedPair() }
        if pendingRaise?.target == windowID { pendingRaise = nil }
        if let pid = visibleWindows.first(where: { $0.value.contains(windowID) })?.key {
            visibleWindows[pid]?.removeAll { $0 == windowID }
            revision = UUID()
        }
        let observed = index(of: windowID) != nil
        pruneWindows { $0 != windowID }
        guard wasRanked || observed || lastFocus?.includes(windowID) == true else { return }
        revision = UUID()
        if lastFocus?.windowID == windowID {
            lastFocus = nil
        } else if let focus = lastFocus, focus.previousWindowID == windowID {
            lastFocus = Observation(windowID: focus.windowID, previousWindowID: nil,
                                    confirmation: revision, wasObserved: focus.wasObserved,
                                    observedByAccessibility: focus.observedByAccessibility, switchedAt: nil)
        }
    }

    private func index(of windowID: CGWindowID) -> Int? {
        recent.firstIndex { use in
            if case .window(let id, _) = use { return id == windowID }
            return false
        }
    }

    mutating func terminated(_ pid: pid_t) {
        if promotion?.origin?.involves(pid) == true { promotion?.origin = nil }
        invalidate(pid)
        visibleWindows.removeValue(forKey: pid)
        recent.removeAll { if case .startup(pid, _, _) = $0 { return true }; return false }
        if current?.involves(pid) == true { current = nil }
        revision = UUID()
    }

    /// Resolve an unresolved activation to that app's best available entry.
    /// This does not promote its other windows or replace confirmed focus.
    func order(_ entries: [WindowUseOrder.Entry], baseline: [Int]) -> [Int] {
        var result: [Int] = []
        var seen = Set<Int>()
        for use in recent {
            if case .startup(let pid, let ids, _) = use {
                for index in baseline where entries[index].pid == pid {
                    if let id = entries[index].windowID, ids.contains(id), seen.insert(index).inserted {
                        result.append(index)
                    }
                }
                continue
            }
            let index = baseline.first { index in
                switch use {
                case .window(let id, _): return entries[index].windowID == id
                case .app(let request):
                    guard entries[index].pid == request.pid else { return false }
                    guard let id = representative(for: request.pid) else { return true }
                    return entries[index].windowID == id
                case .startup: return false
                }
            }
            if let index, seen.insert(index).inserted { result.append(index) }
        }
        result += baseline.filter { seen.insert($0).inserted }
        return result
    }

    private mutating func preserveStartupRank(for pid: pid_t) {
        // A second activation can precede the first scan. Preserve the
        // original sibling rank even if the same window is promoted again.
        if !recent.contains(where: { if case .startup(pid, _, true) = $0 { return true }; return false }),
           let index = recent.lastIndex(where: { use in
               switch use {
               case .app(let request), .window(_, let request?): return request.pid == pid && request.loading
               default: return false
               }
           }) {
            recent.insert(.startup(pid, [], loading: true), at: index + 1)
        }
    }

    /// Superseded requests lose their anchors, but confirmed history remains.
    private mutating func invalidate(_ pid: pid_t, keepingActivation: Bool = false, reactivated: Bool = false) {
        let inventoried = visibleWindows[pid] != nil
        if !inventoried { preserveStartupRank(for: pid) }
        recent = recent.compactMap { use in
            switch use {
            case .startup(pid, let ids, true) where reactivated && inventoried:
                return ids.isEmpty ? nil : .startup(pid, ids, loading: false)
            case .startup: return use
            case .app(let request):
                guard request.involves(pid) else { return use }
                guard keepingActivation else { return nil }
                return .app(Request(pid: request.pid, focusPID: request.focusPID, loading: request.loading))
            case .window(let id, let request):
                return request?.involves(pid) == true ? .window(id) : use
            }
        }
    }

    private mutating func promote(_ use: Use) {
        revision = UUID()
        recent.removeAll { existing in
            if case .window(let id, _) = use,
               case .window(let existingID, _) = existing { return id == existingID }
            return existing == use
        }
        recent.insert(use, at: 0)
        if recent.count > WindowUseOrder.limit { recent.removeLast() }
    }
}

/// The rules that turn "what the user used, and when" into the order the
/// switcher shows. Kept free of AppKit so the ordering can be tested on its
/// own: getting this wrong is invisible in a build and obvious in daily use.
enum WindowUseOrder {
    /// How many windows are remembered. Well past any realistic session, and
    /// small enough that the lookups stay trivial.
    static let limit = 256

    /// One entry to place. `windowID` is nil for an app entry with no window,
    /// which can never appear in the window history and is placed by its app.
    struct Entry: Equatable {
        let windowID: CGWindowID?
        let pid: pid_t
        let visible: Bool

        init(windowID: CGWindowID?, pid: pid_t, visible: Bool = true) {
            self.windowID = windowID
            self.pid = pid
            self.visible = visible
        }
    }

    /// Positions for `entries`, most recently used first.
    ///
    /// A window the user actually focused is placed by that history alone, so
    /// the entry right after the current one is always the window used before
    /// it, whichever app owns it. Windows never seen focused cannot be ranked
    /// that way, so they follow, most recently used app first and then in the
    /// window server's front-to-back order — which is where an untouched
    /// window's own recency lives.
    static func order(_ entries: [Entry],
                      windowHistory: [CGWindowID],
                      appHistory: [pid_t],
                      frontToBack: [CGWindowID]) -> [Int] {
        let windowRank = rankMap(windowHistory)
        let appRank = rankMap(appHistory)
        let depthRank = rankMap(frontToBack)

        return entries.indices.sorted { lhs, rhs in
            key(entries[lhs], at: lhs, windowRank, appRank, depthRank)
                < key(entries[rhs], at: rhs, windowRank, appRank, depthRank)
        }
    }

    /// `entries` rearranged by `order`, for callers that just want the list.
    static func ordered(_ entries: [Entry],
                        windowHistory: [CGWindowID],
                        appHistory: [pid_t],
                        frontToBack: [CGWindowID]) -> [Entry] {
        order(entries, windowHistory: windowHistory, appHistory: appHistory, frontToBack: frontToBack)
            .map { entries[$0] }
    }

    private static func key(_ entry: Entry,
                            at index: Int,
                            _ windowRank: [CGWindowID: Int],
                            _ appRank: [pid_t: Int],
                            _ depthRank: [CGWindowID: Int]) -> SortKey {
        if let windowID = entry.windowID, let rank = windowRank[windowID] {
            return SortKey(tier: 0, primary: rank, secondary: 0, original: index)
        }
        let depth = entry.windowID.flatMap { depthRank[$0] } ?? Int.max
        return SortKey(tier: 1,
                       primary: appRank[entry.pid] ?? Int.max,
                       secondary: depth,
                       original: index)
    }

    private struct SortKey: Comparable {
        let tier: Int
        let primary: Int
        let secondary: Int
        let original: Int

        static func < (lhs: SortKey, rhs: SortKey) -> Bool {
            if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
            if lhs.primary != rhs.primary { return lhs.primary < rhs.primary }
            if lhs.secondary != rhs.secondary { return lhs.secondary < rhs.secondary }
            return lhs.original < rhs.original
        }
    }

    private static func rankMap<T: Hashable>(_ list: [T]) -> [T: Int] {
        var map: [T: Int] = [:]
        map.reserveCapacity(list.count)
        for (index, value) in list.enumerated() where map[value] == nil {
            map[value] = index
        }
        return map
    }

    /// Moves a window to the front of the history. `previous` becomes second,
    /// which is what makes a quick repeat of the shortcut toggle straight back
    /// to where the user came from.
    static func promoting(_ windowID: CGWindowID,
                          previous: CGWindowID? = nil,
                          in history: [CGWindowID],
                          limit: Int = limit) -> [CGWindowID] {
        var result = history
        result.removeAll { $0 == windowID }
        result.insert(windowID, at: 0)
        if let previous, previous != windowID {
            result.removeAll { $0 == previous }
            result.insert(previous, at: 1)
        }
        return capped(result, limit: limit)
    }

    /// The history after the switcher committed to `target`.
    ///
    /// An entry standing for an app with no window of its own still moves the
    /// window the user came from to the front: with nothing to switch to on
    /// the other side, that window is now the most recently used one there is,
    /// and a quick repeat of the shortcut has to find it there.
    static func promoting(target: CGWindowID?,
                          previous: CGWindowID?,
                          in history: [CGWindowID],
                          limit: Int = limit) -> [CGWindowID] {
        guard let target else {
            guard let previous else { return history }
            return promoting(previous, in: history, limit: limit)
        }
        return promoting(target, previous: previous, in: history, limit: limit)
    }

    /// Same move-to-front, for the list of applications.
    static func promoting(_ pid: pid_t, in history: [pid_t], limit: Int = limit) -> [pid_t] {
        var result = history
        result.removeAll { $0 == pid }
        result.insert(pid, at: 0)
        return capped(result, limit: limit)
    }

    /// Drops windows that no longer exist and files any window that was never
    /// focused while the history was being kept.
    ///
    /// Front-to-back order supplies both the very first history — a session
    /// that starts with nothing remembered is still ordered sensibly, instead
    /// of by the arbitrary order the window server hands out — and the place
    /// for windows that appeared without ever taking focus, which are by
    /// definition older than everything already known.
    static func reconciled(_ history: [CGWindowID],
                           existing: Set<CGWindowID>,
                           frontToBack: [CGWindowID],
                           limit: Int = limit) -> [CGWindowID] {
        var result = history.filter { existing.contains($0) }
        var known = Set(result)
        for windowID in frontToBack where existing.contains(windowID) && !known.contains(windowID) {
            result.append(windowID)
            known.insert(windowID)
        }
        return capped(result, limit: limit)
    }

    /// Drops applications that are no longer running, and files the ones never
    /// seen in front by how deep their windows sit — the same reasoning as for
    /// windows, so a session that starts with nothing remembered is still
    /// ordered by something real.
    static func reconciled(_ history: [pid_t],
                           running: Set<pid_t>,
                           frontToBack: [pid_t] = [],
                           limit: Int = limit) -> [pid_t] {
        var result = history.filter { running.contains($0) }
        var known = Set(result)
        for pid in frontToBack where running.contains(pid) && !known.contains(pid) {
            result.append(pid)
            known.insert(pid)
        }
        return capped(result, limit: limit)
    }

    private static func capped<T>(_ list: [T], limit: Int) -> [T] {
        guard list.count > limit else { return list }
        return Array(list.prefix(limit))
    }
}
