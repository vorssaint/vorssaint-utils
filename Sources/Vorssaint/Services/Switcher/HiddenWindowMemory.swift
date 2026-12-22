// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The Accessibility elements of windows on Spaces the user is not looking
/// at, kept from the moment they were found.
///
/// An app leaves those windows out of its list, so each has to be searched
/// for by element id. Ids grow for as long as the app runs, and in a browser
/// that has been open for days the search outlasts any budget a click can
/// wait for (Chrome on macOS 26.6: element 27032, after 0.64 s). Searching
/// while the preview opens and keeping the answer leaves nothing to search
/// for when the window is chosen.
///
/// Safe to use from any thread. An element can go stale when its app rebuilds
/// the window, so whoever takes one verifies it and forgets it if it is not
/// the window anymore.
final class HiddenWindowMemory<Element> {
    private struct Entry {
        let pid: pid_t
        let element: Element
    }

    private let lock = NSLock()
    private var entries: [CGWindowID: Entry] = [:]
    private var misses: [CGWindowID: TimeInterval] = [:]
    private var searching: Set<pid_t> = []

    /// Seconds before a window no search could find is searched for again.
    static var retryInterval: TimeInterval { 30 }

    func element(for windowID: CGWindowID, pid: pid_t) -> Element? {
        lock.withLock {
            guard let entry = entries[windowID], entry.pid == pid else { return nil }
            return entry.element
        }
    }

    func forget(_ windowID: CGWindowID) {
        lock.withLock { entries[windowID] = nil }
    }

    /// The windows among `hidden` worth a search now, claiming the app until
    /// `finishSearch`. Empty while another search of the app runs, and for
    /// windows already known or just missed. Everything kept for a window
    /// that is no longer among the app's `current` ones is dropped.
    func beginSearch(hidden: Set<CGWindowID>, current: Set<CGWindowID>, pid: pid_t,
                     now: TimeInterval) -> Set<CGWindowID> {
        lock.withLock {
            entries = entries.filter { $0.value.pid != pid || current.contains($0.key) }
            misses = misses.filter { now - $0.value < Self.retryInterval }
            guard !searching.contains(pid) else { return [] }
            let wanted = hidden.filter { entries[$0]?.pid != pid && misses[$0] == nil }
            if !wanted.isEmpty { searching.insert(pid) }
            return wanted
        }
    }

    func finishSearch(for wanted: Set<CGWindowID>, found: [CGWindowID: Element], pid: pid_t, now: TimeInterval) {
        lock.withLock {
            searching.remove(pid)
            for windowID in wanted {
                if let element = found[windowID] {
                    entries[windowID] = Entry(pid: pid, element: element)
                } else {
                    misses[windowID] = now
                }
            }
        }
    }
}
