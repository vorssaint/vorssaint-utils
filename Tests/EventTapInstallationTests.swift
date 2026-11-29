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
                    source: { _ in nil }),
                handler: { _, event in Unmanaged.passUnretained(event) },
                rearm: { true }
            )
            suite.expect(!unserved.install(),
                         "a tap whose run-loop source cannot be created is not installed")
            suite.expect(!unserved.isInstalled,
                         "an unserved tap is never reported as part of the event chain")
            suite.expect(!CFMachPortIsValid(unservedPort),
                         "the port no run loop can serve is handed back")
            unserved.stop()
            suite.expect(!unserved.isInstalled,
                         "tearing down an installation that never happened stays safe")

            let served = EventTap(
                mask: 0,
                creation: EventTap.Creation(
                    port: { _, _, _, _, _, _ in servedPort },
                    source: { CFMachPortCreateRunLoopSource(kCFAllocatorDefault, $0, 0) }),
                handler: { _, event in Unmanaged.passUnretained(event) },
                rearm: { true }
            )
            suite.expect(served.install() && served.isInstalled,
                         "a port with a run-loop source is installed")
            served.stop()
            suite.expect(!served.isInstalled && !CFMachPortIsValid(servedPort),
                         "stopping a served tap hands its port back")
        }
    }

    private static func makePort() -> CFMachPort? {
        CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, nil)
    }
}
