// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Run both capture entry points with an isolated preference suite and clock.
enum ScreenshotCountdownTests {
    class ChooserState {
        var countdown: DispatchWorkItem?
        var countdownTools: [ScreenCaptureTool]?
        var countdownRemaining = 0
        var selection: Bool?
        var selections: [ScreenCaptureTool] = []
        func beginSelection(tools: [ScreenCaptureTool], selected: ScreenCaptureTool, showsCaptureMenu: Bool) {
            selections.append(selected)
        }
    }
    class ScreenshotState {
        var directCaptureTask: Bool?
        var hasActiveCapture: Bool { directCaptureTask != nil }
        var captures = 0
        var countdownEndsAtCapture: [Int] = []
        func beginFullScreenCapture() {
            captures += 1
            countdownEndsAtCapture.append(QuickToolHUD.ends)
        }
        func finishScrollingCaptureIfActive() -> Bool { false }
    }
    enum ScreenshotSelectionController { static let isSessionOnScreen = false }
    final class ScreenRecorderService {
        static let shared = ScreenRecorderService()
        var countdownIsPending = false
        var hasActiveCapture: Bool { countdownIsPending }
        func stopOrCancelActiveCapture() -> Bool { false }
        func prepareForSelection() -> Bool { true }
    }
    final class Permissions {
        static let shared = Permissions()
        let screenRecording = true
        func requestScreenRecording() {}
    }
    final class ColorSamplerService {
        static let shared = ColorSamplerService()
        func pickNative() {}
    }
    enum QuickToolHUD {
        static var ticks: [Int] = []
        static var ends = 0
        /// What Escape or a click on the countdown circle runs.
        static var cancel: (() -> Void)?
        static func showCountdown(_ remaining: Int, onCancel: @escaping () -> Void) {
            ticks.append(remaining)
            cancel = onCancel
        }
        static func endCountdown() { ends += 1 }
    }
    final class Clock {
        static let main = Clock()
        var pending: [DispatchWorkItem] = []
        func asyncAfter(deadline: DispatchTime, execute work: DispatchWorkItem) { pending.append(work) }
        func advance() {
            let due = pending
            pending.removeAll()
            for work in due { work.perform() }
        }
    }

    static let suiteName = "com.vorssaint.tests.scrolling-countdown." + UUID().uuidString
    static let defaults = UserDefaults(suiteName: suiteName)!

    static func run(_ suite: TestSuite) {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let chooser = ScreenCaptureService.shared, screenshot = ScreenshotService.shared
        defaults.set(3, forKey: DefaultsKey.screenshotDelay)
        defaults.set(false, forKey: DefaultsKey.screenshotScrollingShowCaptureMenuOnShortcut)
        chooser.selections = []
        screenshot.captures = 0
        QuickToolHUD.ticks = []
        screenshot.captureFullScreen()
        screenshot.captureScrolling()
        Clock.main.advance()
        chooser.capture(initial: .scrolling, fromShortcut: true)
        screenshot.captureFullScreen()
        Clock.main.advance()
        suite.expect(QuickToolHUD.ticks == [3, 3] && chooser.countdown == nil
                     && chooser.selections.isEmpty && screenshot.captures == 0,
                     "full-screen and scrolling actions cancel each other's countdown in either order")
        screenshot.captureScrolling()
        for _ in 0..<3 { Clock.main.advance() }
        screenshot.captureFullScreen()
        for _ in 0..<3 { Clock.main.advance() }
        suite.expect(chooser.selections == [.scrolling] && screenshot.captures == 1
                     && chooser.countdown == nil && Clock.main.pending.isEmpty,
                     "each completed countdown runs exactly the requested capture and releases the next one")

        screenshot.captures = 0
        screenshot.countdownEndsAtCapture = []
        QuickToolHUD.ends = 0
        screenshot.captureFullScreen()
        QuickToolHUD.cancel?()
        for _ in 0..<3 { Clock.main.advance() }
        suite.expect(screenshot.captures == 0 && chooser.countdown == nil && Clock.main.pending.isEmpty
                     && QuickToolHUD.ends == 1,
                     "Escape or a click on the countdown cancels the capture and takes the countdown off screen")
        screenshot.captureFullScreen()
        for _ in 0..<3 { Clock.main.advance() }
        QuickToolHUD.cancel?()
        suite.expect(screenshot.captures == 1 && screenshot.countdownEndsAtCapture == [2] && QuickToolHUD.ends == 2,
                     "a countdown that runs out leaves the screen before its capture, and a late cancel does nothing")

        let recorder = ScreenRecorderService.shared
        recorder.countdownIsPending = true
        defer { recorder.countdownIsPending = false }
        screenshot.captures = 0
        chooser.selections = []
        QuickToolHUD.ticks = []
        QuickToolHUD.ends = 0
        screenshot.captureFullScreen()
        chooser.capture(initial: .scrolling, fromShortcut: true)
        for _ in 0..<3 { Clock.main.advance() }
        suite.expect(screenshot.captures == 0 && chooser.selections.isEmpty && chooser.countdown == nil
                     && QuickToolHUD.ticks.isEmpty && QuickToolHUD.ends == 0,
                     "a delayed capture neither starts over a recording's countdown nor touches its panel")
        defaults.set(0, forKey: DefaultsKey.screenshotDelay)
        screenshot.captureFullScreen()
        suite.expect(screenshot.captures == 1 && QuickToolHUD.ticks.isEmpty,
                     "a capture with no delay still runs during a recording's countdown")
    }
}
