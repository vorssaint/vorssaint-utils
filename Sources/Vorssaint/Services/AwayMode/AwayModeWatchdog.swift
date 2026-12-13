// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// `Vorssaint --away-watchdog <pid> <start>`: a tiny second process with no UI
/// that outlives the app. While Away mode guards the Mac, killing the app
/// (force quit, Activity Monitor, killall, SIGKILL, a crash) would otherwise
/// leave it unlocked and unwatched; the watchdog sees the parent exit and locks.
///
/// No signal can retire it: SIGTERM, SIGINT, SIGHUP and SIGQUIT are ignored.
/// Its stdin is a private pipe from the app. The line `retire` exits without
/// locking; the pipe closing (the app died) locks. It runs before anything else
/// in `main.swift`, so no preference, recovery or AppKit work happens here. No
/// timers and no polling.
enum AwayModeWatchdog {
    private static var buffer = Data()

    static func run(_ target: AwayModeWatchdogSupport.Target) -> Never {
        for number in [SIGTERM, SIGINT, SIGHUP, SIGQUIT] { signal(number, SIG_IGN) }

        let parent = DispatchSource.makeProcessSource(identifier: target.pid, eventMask: .exit, queue: .main)
        parent.setEventHandler { lockAndExit() }
        parent.resume()

        let input = DispatchSource.makeReadSource(fileDescriptor: 0, queue: .main)
        input.setEventHandler {
            var bytes = [UInt8](repeating: 0, count: 256)
            let count = read(0, &bytes, bytes.count)
            if count < 0 { return }
            let chunk: Data? = count == 0 ? nil : Data(bytes[0..<count])
            switch AwayModeWatchdogSupport.consume(&buffer, bytes: chunk) {
            case .retire: exit(0)
            case .endOfInput: lockAndExit()
            case nil: break
            }
        }
        input.resume()

        // Checked after the source is registered, so an exit in between is not missed.
        let state = AwayModeWatchdogSupport.state(
            currentStart: AwayModeWatchdogSupport.startTime(of: target.pid), expected: target.startTime)
        if state != .alive { lockAndExit() }
        dispatchMain()
    }

    private static func lockAndExit() -> Never {
        #if VORSSAINT_DEVELOPMENT
        // Lets a developer check the watchdog without locking their screen.
        if let marker = ProcessInfo.processInfo.environment["VORSSAINT_AWAY_WATCHDOG_MARKER"] {
            try? Data("locked".utf8).write(to: URL(fileURLWithPath: marker))
            exit(0)
        }
        #endif
        ScreenLock.lock()
        // The screen saver fallback starts asynchronously.
        usleep(300_000)
        exit(0)
    }
}
