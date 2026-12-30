// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// Runs the production minimize with the overview and Accessibility doubled.
enum WindowMinimizeOverviewTests {
    enum NotchFrameProbe {
        static var overview: CGRect?
        static func overviewIsVisible(on screen: CGRect) -> Bool { overview == screen }
    }
    struct NSScreen {
        let frame: CGRect
        static let screens = [NSScreen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982)),
                              NSScreen(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080))]
    }
    struct WindowLayoutTarget { let window = 7 }
    class Fixture {
        var writes = 0
        var status = AXError.success
        func AXIsProcessTrusted() -> Bool { true }
        func AXUIElementSetAttributeValue(_ window: Int, _ name: CFString, _ value: CFTypeRef) -> AXError {
            writes += 1
            return status
        }
    }

    static func run(_ suite: TestSuite) {
        defer { NotchFrameProbe.overview = nil }
        let host = Host()
        suite.expect(host.minimize(target: .init()) && host.writes == 1,
                     "minimize sends the window to the Dock on the desktop")
        for screen in NSScreen.screens {
            NotchFrameProbe.overview = screen.frame
            suite.expect(host.minimize(target: .init()) && host.writes == 1,
                         "minimize leaves the window alone, without a failure, while an overview is up")
        }
        NotchFrameProbe.overview = nil
        host.status = .cannotComplete
        suite.expect(!host.minimize(target: .init()) && host.writes == 2,
                     "a refused minimize is still a failure once the overview is gone")
    }
}
