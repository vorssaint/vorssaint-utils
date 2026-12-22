// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One utility thread with a run loop for IOBluetooth work. Device queries and
/// connection changes block, and its notification registrations need a stable
/// run loop, so they never run on the main thread.
///
/// Starts lazily and asynchronously. Work is queued and drained on the run
/// loop; a nested framework run loop cannot start another drain while a native
/// call is still on the stack.
final class BluetoothRunLoop {
    static let shared = BluetoothRunLoop()
    typealias Work = () -> Void

    private let lock = NSLock()
    private var runLoop: CFRunLoop?
    private var pending: [Work] = []
    private var started = false
    private var draining = false

    func perform(_ work: @escaping Work) {
        let action = lock.withLock { () -> (launch: Bool, runLoop: CFRunLoop?) in
            pending.append(work)
            if let runLoop, !draining {
                draining = true
                return (false, runLoop)
            }
            guard !started else { return (false, nil) }
            started = true
            return (true, nil)
        }
        if let runLoop = action.runLoop { scheduleDrain(on: runLoop) }
        if action.launch {
            let thread = Thread { self.run() }
            thread.name = "Vorssaint Bluetooth Worker"
            thread.qualityOfService = .utility
            thread.start()
        }
    }

    // Keep the drain reserved until the active native call returns.
    private func scheduleDrain(on runLoop: CFRunLoop) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { self.drain() }
        CFRunLoopWakeUp(runLoop)
    }

    private func drain() {
        while let work = lock.withLock({ () -> Work? in
            guard !pending.isEmpty else { draining = false; return nil }
            return pending.removeFirst()
        }) {
            autoreleasepool(invoking: work)
        }
    }

    private func run() {
        let runLoop = CFRunLoopGetCurrent()!
        // No polling: the port only keeps the run loop alive between events.
        RunLoop.current.add(NSMachPort(), forMode: .common)
        lock.withLock {
            self.runLoop = runLoop
            draining = true
        }
        scheduleDrain(on: runLoop)
        while true {
            autoreleasepool {
                _ = CFRunLoopRunInMode(.defaultMode, .greatestFiniteMagnitude, true)
            }
        }
    }
}
