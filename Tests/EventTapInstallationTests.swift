// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// What installation owes the window server when it cannot be completed: a
/// port no run loop can serve is handed back instead of staying enabled, and a
/// port that is served is installed and returned on stop.
enum EventTapInstallationTests {
    static func run(_ suite: TestSuite) {
        suite.run("event tap installation") {
            guard let unservedPort = makePort(), let servedPort = makePort() else {
                suite.expect(false, "the test could not create a Mach port for the tap")
                return
            }

            let unserved = EventTap(
                mask: 0,
                creation: EventTap.Creation(
                    port: { _, _, _, _, _, _ in unservedPort },
                    source: { _ in nil }, setEnabled: { _, _ in }),
                handler: { _, event in Unmanaged.passUnretained(event) },
                rearm: { true }
            )
            suite.expect(!unserved.install(),
                         "a tap whose run-loop source cannot be created is not installed")
            suite.expect(!unserved.isInstalled,
                         "an unserved tap is never reported as part of the event chain")
            // The port goes back on the thread that serves these taps.
            MainHandledTap.settle()
            suite.expect(!CFMachPortIsValid(unservedPort),
                         "the port no run loop can serve is handed back")
            unserved.stop()
            suite.expect(!unserved.isInstalled,
                         "tearing down an installation that never happened stays safe")

            let served = EventTap(
                mask: 0,
                creation: EventTap.Creation(
                    port: { _, _, _, _, _, _ in servedPort },
                    source: { CFMachPortCreateRunLoopSource(kCFAllocatorDefault, $0, 0) },
                    setEnabled: { _, _ in }),
                handler: { _, event in Unmanaged.passUnretained(event) },
                rearm: { true }
            )
            suite.expect(served.install() && served.isInstalled,
                         "a port with a run-loop source is installed")
            served.stop()
            suite.expect(!served.isInstalled, "a stopped tap is out of the event chain at once")
            MainHandledTap.settle()
            suite.expect(!CFMachPortIsValid(servedPort),
                         "stopping a served tap hands its port back")
        }
    }

    /// Exercise the production install and teardown with a private port. It never
    /// enters the window server's event chain, regardless of the runner's grants.
    static func localCreation(available: @escaping () -> Bool = { true }) -> EventTap.Creation {
        EventTap.Creation(
            port: { _, _, _, _, _, _ in available() ? makePort() : nil },
            source: { CFMachPortCreateRunLoopSource(kCFAllocatorDefault, $0, 0) },
            setEnabled: { _, _ in })
    }

    static func checkOwnerRecovery(_ suite: TestSuite, owner: String,
                                   current: () -> EventTap?, running: () -> Bool,
                                   sync: () -> Void, refused: (EventTap) -> Void,
                                   failNextInstall: () -> Void) {
        sync()
        guard let first = current(), first.isInstalled && running() else {
            suite.expect(false, "\(owner) must install the initial fixture tap")
            return
        }
        // The owner syncs after the lifetime ends, before the delayed refusal arrives.
        first.stop()
        sync()
        guard let replacement = current(), replacement !== first, replacement.isInstalled && running() else {
            suite.expect(false, "\(owner) must install a fresh tap when a sync arrives before teardown")
            return
        }
        refused(first)
        suite.expect(current() === replacement && replacement.isInstalled && running(),
                     "\(owner) leaves the installed replacement alone on a late refusal")

        replacement.stop()
        refused(replacement)
        guard let next = current(), next !== replacement, next.isInstalled && running() else {
            suite.expect(false, "\(owner) must reinstall after releasing its current refused tap")
            return
        }

        failNextInstall()
        next.stop()
        refused(next)
        suite.expect(current() == nil && !running(),
                     "\(owner) stays stopped when a replacement port cannot be created")
    }

    private static func makePort() -> CFMachPort? {
        CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, nil)
    }
}
