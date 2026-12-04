// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One clock for the features that watch the pasteboard on the same cadence.
///
/// Clipboard history and the URL cleaner each used to keep their own 0.8 s
/// repeating timer, so an idle Mac paid two run-loop wakes per second for what
/// is one question: did the change count move? Firing out of phase, the wakes
/// almost never lined up. This watch keeps a single timer for both; every
/// subscriber ticks on the very interval it would have had privately, so the
/// observed pasteboard — and every decision made from it — is unchanged.
///
/// The watch owns no pasteboard logic: a tick is only the signal to look.
/// Reading the count and any content stays inside the subscriber's serialized
/// lane transaction exactly as before. Only features polling on this exact
/// cadence belong here; a different interval keeps its own clock (auto clear
/// ticks at 1 s and is untouched).
///
/// Main thread only, like the timers it replaces.
final class PasteboardWatch {
    static let shared = PasteboardWatch()

    /// The cadence every subscriber polls on. Clipboard history and the URL
    /// cleaner both ran 0.8 s timers with 0.25 tolerance before sharing.
    static let interval: TimeInterval = 0.8
    private static let tolerance: TimeInterval = 0.25

    private var timer: Timer?
    private var subscribers: [ObjectIdentifier: () -> Void] = [:]

    private init() {}

    /// Subscribes `owner` to pasteboard ticks. The owner identity keys the
    /// subscription, so re-adding the same owner replaces its tick instead of
    /// double-firing. Main thread only.
    func add(_ owner: AnyObject, tick: @escaping () -> Void) {
        subscribers[ObjectIdentifier(owner)] = tick
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            self?.fire()
        }
        timer.tolerance = Self.tolerance
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Ends the owner's subscription. With nobody left the clock stops and the
    /// idle cost of pasteboard watching is zero. Main thread only.
    func remove(_ owner: AnyObject) {
        guard subscribers.removeValue(forKey: ObjectIdentifier(owner)) != nil else { return }
        guard subscribers.isEmpty else { return }
        timer?.invalidate()
        timer = nil
    }

    private func fire() {
        for tick in subscribers.values { tick() }
    }
}
