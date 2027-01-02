// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Collects the focus announcements one activation produces.
///
/// Clicking an application's Dock tile raises every one of its windows, and the
/// window server announces `windowFocused` for each, so a single click can name
/// a whole app's windows. Only the window that really kept focus may be
/// promoted; the rest have to stay where they were (issue #4457).
///
/// What the use history already knows about the application's focus decides
/// first. The window server's front-to-back order answers the rest: which of
/// the announced windows is still above the others once the burst settles.
/// Kept free of AppKit so the decision can be tested without a session.
struct SwitcherFocusBurst {
    /// The focused window the use history holds for the application: an
    /// Accessibility read or the switcher's own switch. A window an earlier
    /// burst only inferred from the window server's order is not evidence and
    /// is never passed here.
    struct Known: Equatable {
        let windowID: CGWindowID
        /// Identifies the observation, so one recorded after the burst began
        /// can be told from one that was already there.
        let observation: UUID
    }

    /// The application whose windows this burst belongs to, if any.
    private(set) var pid: pid_t?
    private var candidates: [CGWindowID] = []
    /// The focus observation on record when the first window was announced.
    private var baseline: UUID?

    var isEmpty: Bool { candidates.isEmpty }

    /// Adds a window announced for `pid`. A different application starts a new
    /// burst, because one activation only ever names one application's windows.
    /// `observation` is the history's latest focus observation for `pid`; it is
    /// only read for the announcement that starts a burst.
    mutating func add(_ windowID: CGWindowID, pid: pid_t, observation: @autoclosure () -> UUID? = nil) {
        if self.pid != pid {
            self.pid = pid
            candidates = []
        }
        if candidates.isEmpty { baseline = observation() }
        guard !candidates.contains(windowID) else { return }
        candidates.append(windowID)
    }

    /// Drops an announced window that no longer exists. A focused window can
    /// close during the settle interval; resolving it after the destruction
    /// handler has already removed it would put a destroyed ID back into the
    /// use history.
    mutating func discard(_ windowID: CGWindowID) {
        candidates.removeAll { $0 == windowID }
    }

    /// The window the burst left in focus, or nil when none of the announced
    /// windows took it. Empties the burst.
    ///
    /// - A known focus among the candidates wins. A window can be raised above
    ///   the key window without taking keyboard focus, so this outranks the
    ///   window server's order.
    /// - A known focus recorded after the burst began is newer than every
    ///   announcement in it. When it names another window, the candidates were
    ///   only raised, or were announced before the switcher moved on, and
    ///   recording one would put it ahead of the window really in use.
    /// - An older known focus still rules out the candidates on screen behind
    ///   it: they were raised without passing it. A candidate in front of it,
    ///   or one that is not on screen, may have taken focus since.
    /// - Of what remains, the candidate closest to the front wins, or the
    ///   first one announced when none of them is listed.
    ///
    /// `frontToBack` is only asked when the order can change the answer, so an
    /// ordinary focus change costs no window server query.
    mutating func resolve(known: Known? = nil, frontToBack: () -> [CGWindowID]) -> CGWindowID? {
        var eligible = candidates
        let baseline = self.baseline
        reset()
        guard !eligible.isEmpty else { return nil }
        if let known {
            if eligible.contains(known.windowID) { return known.windowID }
            if known.observation != baseline { return nil }
        } else if eligible.count < 2 {
            return eligible.first
        }
        let order = frontToBack()
        if let known, let position = order.firstIndex(of: known.windowID) {
            eligible.removeAll { order[position...].contains($0) }
        }
        return order.first { eligible.contains($0) } ?? eligible.first
    }

    /// Drops the burst without recording anything.
    mutating func reset() {
        pid = nil
        candidates = []
        baseline = nil
    }
}

extension WindowFocusHistory.FrontAppFocus {
    /// What a focus burst may trust ahead of the window server's order. A
    /// window recorded as observed without Accessibility is an earlier burst's
    /// inference from that same order, and must not win the next burst as if
    /// it had been confirmed.
    var knownToFocusBurst: SwitcherFocusBurst.Known? {
        guard let latest, !latest.wasObserved || latest.observedByAccessibility else { return nil }
        return SwitcherFocusBurst.Known(windowID: latest.windowID, observation: latest.confirmation)
    }
}
