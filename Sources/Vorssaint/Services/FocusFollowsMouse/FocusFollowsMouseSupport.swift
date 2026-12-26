// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import CoreGraphics
import Foundation

enum FocusFollowsMouseSupport {
    static let defaultDelayMilliseconds = 250
    static let delayRange = 100...3_000

    static func sanitizedDelay(_ milliseconds: Int) -> Int {
        min(max(milliseconds, delayRange.lowerBound), delayRange.upperBound)
    }

    /// Ask only the native mouse target's app. Visual overlays may sit above
    /// it without receiving input. Our interactive panels still stop the scan
    /// before any query: entering our Accessibility tree from a worker can
    /// deadlock against the main thread.
    static func queryWindow<Result>(in windows: [[String: Any]],
                                    at point: CGPoint,
                                    pointerWindowID: CGWindowID,
                                    ownProcessID: pid_t,
                                    clickThroughWindowIDs: Set<CGWindowID>,
                                    query: (pid_t) -> Result?) -> Result? {
        guard pointerWindowID != kCGNullWindowID else { return nil }
        for window in windows {
            guard let bounds = WindowServerSupport.bounds(from: window),
                  bounds.contains(point),
                  (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0
            else { continue }

            guard let processID = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  processID > 0 else { return nil }
            if processID == ownProcessID {
                guard let windowID = (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                      clickThroughWindowIDs.contains(windowID) else { return nil }
                continue
            }
            guard (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value == pointerWindowID
            else { continue }
            // The Dock, the menu bar, a banner and the desktop are not what
            // hover follows, and neither is the app behind them, since the
            // pointer is on them and not on it.
            guard let layer = (window[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  MouseAppExceptionSupport.appWindowLayers.contains(layer)
            else { return nil }
            return query(processID)
        }
        return nil
    }

    static func shouldActivate(targetWindowID: CGWindowID,
                               focusedWindowID: CGWindowID?,
                               focusedWindowBlocksTarget: Bool,
                               focusedWindowSharesRoot: Bool,
                               targetAppIsFrontmost: Bool,
                               focusIsOnDesktop: Bool = false) -> Bool {
        if focusIsOnDesktop {
            return targetAppIsFrontmost && focusedWindowID == nil
                && !focusedWindowBlocksTarget && !focusedWindowSharesRoot
        }
        guard targetAppIsFrontmost else { return true }
        // Games may not expose focus through Accessibility. Reasserting it can
        // release their captured pointer, so require a known different window.
        guard let focusedWindowID else { return false }
        // A sheet or a modal window keeps focus and macOS hands it straight
        // back, so asking for the window it blocks only flickers. A list of
        // suggestions or a popover belongs to the window it hangs from, and
        // moving focus between the two closes it: Chrome's address bar
        // suggestions never take focus and close once the address bar loses
        // it (issue #3231).
        return focusedWindowID != targetWindowID && !focusedWindowBlocksTarget
            && !focusedWindowSharesRoot
    }

    /// Whether the hovered window is one hover may focus at all. A window
    /// that was just closed keeps fading out under the pointer: for about a
    /// tenth of a second the window server still names it as the click
    /// target and its app still returns it from a hit test (measured on
    /// macOS 27.2). Its app drops it from the window list the moment the
    /// close begins, and focusing it then puts the closed window back on
    /// screen (issue #4939). The app's focused window needs no lookup,
    /// because the app names that one itself.
    static func followsWindow(targetWindowID: CGWindowID,
                              focusedWindowID: CGWindowID?,
                              appListsTarget: () -> Bool) -> Bool {
        targetWindowID == focusedWindowID || appListsTarget()
    }

    /// The window at the top of a chain of child windows, or the window
    /// itself when it is attached to nothing. A child window can hang from
    /// another child, as Chrome's suggestions hang from a toolbar overlay
    /// in full screen, so the chain is followed to its end.
    static func rootWindowID(of windowID: CGWindowID,
                             parentWindowID: (CGWindowID) -> CGWindowID?) -> CGWindowID {
        var root = windowID
        var visited: Set<CGWindowID> = [windowID]
        while let parent = parentWindowID(root), parent != kCGNullWindowID,
              visited.insert(parent).inserted {
            root = parent
        }
        return root
    }

    static func focusedWindowIsDesktop(_ result: AXError, role: String?) -> Bool {
        result == .success && role == kAXScrollAreaRole as String
    }

    /// After a focus loss Finder can stop reporting a window. The desktop
    /// group must still be the exact element focused before that loss.
    static func desktopKeepsFocus(_ result: AXError, role: String?, sameGroup: Bool = false) -> Bool {
        sameGroup && (result == .noValue || focusedWindowIsDesktop(result, role: role))
    }

    static func desktopWindow(in windows: [[String: Any]], at point: CGPoint, ownerPID: pid_t) -> CGWindowID? {
        let level = Int(CGWindowLevelForKey(.desktopIconWindow))
        for info in windows {
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == ownerPID,
                  (info[kCGWindowLayer as String] as? Int) == level,
                  (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0,
                  WindowServerSupport.bounds(from: info)?.contains(point) == true,
                  let id = info[kCGWindowNumber as String] as? CGWindowID, id != kCGNullWindowID
            else { continue }
            return id
        }
        return nil
    }

    /// A canceled focus handoff gives focus back to the window it took it
    /// from only while that app is in front and still reports that window.
    /// A read that fails or finds no window is unknown, so it restores nothing.
    static func shouldRestoreFocus(to previousWindowID: CGWindowID,
                                   reportedFocusedWindowID: CGWindowID?,
                                   appIsFrontmost: Bool) -> Bool {
        appIsFrontmost && reportedFocusedWindowID == previousWindowID
    }
}

struct FocusFollowsMouseEvaluation: Equatable {
    let point: CGPoint
    let generation: UInt64
}

struct FocusFollowsMouseState: Equatable {
    private enum EvaluationPhase: Equatable {
        case pending, evaluating, completed, cancelled
    }

    private(set) var point: CGPoint?
    private(set) var movedAt: TimeInterval = 0
    private(set) var generation: UInt64 = 0
    private var phase = EvaluationPhase.pending
    private var windowID: CGWindowID?
    private var lastMovementAt: TimeInterval = 0
    private var movedDuringEvaluation = false

    var hasPendingEvaluation: Bool {
        point != nil && phase == .pending
    }

    /// With a window ID, the delay counts time over that window, so moving
    /// within it keeps a pending lookup or a completed focus. A canceled
    /// attempt can try again after movement. Without an ID, movement always
    /// restarts the delay.
    mutating func recordMovement(to point: CGPoint, at time: TimeInterval, windowID: CGWindowID? = nil) {
        defer {
            self.point = point
            lastMovementAt = time
        }
        if let windowID, windowID == self.windowID, self.point != nil {
            if phase == .evaluating { movedDuringEvaluation = true }
            if phase != .cancelled { return }
        }
        self.windowID = windowID
        movedAt = time
        generation &+= 1
        phase = .pending
        movedDuringEvaluation = false
    }

    mutating func reset() {
        point = nil
        generation &+= 1
        phase = .pending
        movedDuringEvaluation = false
    }

    mutating func nextEvaluation(at time: TimeInterval,
                                 delayMilliseconds: Int) -> FocusFollowsMouseEvaluation? {
        guard let point,
              hasPendingEvaluation,
              time - movedAt >= Double(FocusFollowsMouseSupport.sanitizedDelay(delayMilliseconds)) / 1_000
        else { return nil }
        phase = .evaluating
        movedDuringEvaluation = false
        return FocusFollowsMouseEvaluation(point: point, generation: generation)
    }

    /// A failed lookup or canceled handoff consumes no successful focus. Wait
    /// for movement, or preserve movement that arrived while the attempt ran.
    mutating func finishEvaluation(_ evaluation: FocusFollowsMouseEvaluation, succeeded: Bool) {
        guard isCurrent(evaluation) else { return }
        phase = succeeded ? .completed : .cancelled
        if !succeeded, movedDuringEvaluation {
            movedAt = lastMovementAt
            generation &+= 1
            phase = .pending
        }
        movedDuringEvaluation = false
    }

    func isCurrent(_ evaluation: FocusFollowsMouseEvaluation) -> Bool {
        evaluation.generation == generation && phase == .evaluating
    }
}
