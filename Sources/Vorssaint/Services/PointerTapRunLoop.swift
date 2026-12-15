// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The run loop that serves the event taps standing in the path of ordinary
/// clicks and wheel events.
///
/// An active tap holds each event it asked for until its callback returns, so a
/// tap served by the main run loop makes every click in every app wait for
/// whatever this app happens to be drawing, reading or asking Accessibility at
/// that moment. Under a full-screen game that shows up as clicks arriving late
/// and, when the wait crosses the system's limit, as events the window server
/// drops on its way to disabling the tap.
///
/// This thread does nothing else: no UI, no timers, no Accessibility. A tap
/// served here answers as soon as the event arrives, whatever the rest of the
/// app is doing.
enum PointerTapRunLoop {
    /// Serves `source` on the pointer thread. The tap callback runs there, so
    /// everything it touches has to be safe away from the main thread.
    static func add(_ source: CFRunLoopSource) {
        CFRunLoopAddSource(runLoop, source, .commonModes)
    }

    /// Gives the source and its port back on the thread that owns them, once
    /// the callback that may be running there has returned.
    ///
    /// Never waits for that thread or a callback still in flight. The port is
    /// only invalidated after the tap has been switched off, so nothing arrives
    /// once the block has run.
    static func remove(_ source: CFRunLoopSource, invalidating port: CFMachPort?) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
            if let port {
                CFMachPortInvalidate(port)
                ActiveEventTapGuard.shared.unregisterActiveTap(port)
            }
        }
        CFRunLoopWakeUp(runLoop)
    }

    /// Flushes any pending removals if the pointer thread has already started,
    /// without spawning the thread when no pointer tap was ever served.
    static func settleIfStarted(timeout: TimeInterval = 0.5) {
        guard let loop = runLoopLock.withLock({ startedRunLoop }),
              CFRunLoopGetCurrent() !== loop else { return }
        let done = DispatchSemaphore(value: 0)
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { done.signal() }
        CFRunLoopWakeUp(loop)
        _ = done.wait(timeout: .now() + max(0, timeout))
    }

    private static let runLoopLock = NSLock()
    private static var startedRunLoop: CFRunLoop?

    /// Built on first use: a feature that never runs never starts the thread.
    private static var runLoop: CFRunLoop {
        if let existing = runLoopLock.withLock({ startedRunLoop }) {
            return existing
        }
        return runLoopLock.withLock {
            if let existing = startedRunLoop { return existing }
            var started: CFRunLoop?
            let ready = DispatchSemaphore(value: 0)
            let thread = Thread {
                started = CFRunLoopGetCurrent()
                // A run loop with no source of its own returns immediately; this
                // port is never signalled and exists only to keep it alive.
                RunLoop.current.add(NSMachPort(), forMode: .common)
                ready.signal()
                while true {
                    CFRunLoopRunInMode(.defaultMode, .greatestFiniteMagnitude, false)
                }
            }
            thread.name = "Vorssaint Pointer Input"
            thread.qualityOfService = .userInteractive
            thread.start()
            // The wait orders the write above against the read below.
            ready.wait()
            let loop = started!
            startedRunLoop = loop
            return loop
        }
    }
}
