// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Run both capture entry points with an isolated preference suite and clock.
enum ScreenshotCountdownTests {
    class ChooserState {
        var countdown: DispatchWorkItem?
        var countdownTools: [ScreenCaptureTool]?
        var countdownRemaining = 0
        var countdownGeneration = 0
        var selection: Bool?
        var selections: [ScreenCaptureTool] = []
        var allowsAudioKeyboardStart = true
        func beginSelection(tools: [ScreenCaptureTool], selected: ScreenCaptureTool,
                            showsCaptureMenu: Bool, dedicatedTextCapture: Bool,
                            allowsAudioKeyboardStart: Bool) {
            self.allowsAudioKeyboardStart = allowsAudioKeyboardStart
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
    enum ScreenshotSelectionController { static var isSessionOnScreen = false }
    final class ScreenRecorderService {
        static let shared = ScreenRecorderService()
        var hasActiveCapture = false
        var audioToggles = 0
        func toggleAudioRecording() { audioToggles += 1 }
        func stopOrCancelActiveCapture() -> Bool { false }
        func prepareForSelection() -> Bool { true }
    }
    final class Permissions {
        static let shared = Permissions()
        var screenRecording = true
        var accessibility = true
        func requestScreenRecording() {}
    }
    final class ColorSamplerService {
        static let shared = ColorSamplerService()
        func pickNative() {}
    }
    enum QuickToolHUD {
        static var ticks: [Int] = []
        static var ends = 0
        static var usePanel = false
        /// The action of the countdown button.
        static var cancel: (() -> Void)?
        static func showCountdown(_ remaining: Int, for tool: ScreenCaptureTool, onCancel: @escaping () -> Void) {
            ticks.append(remaining)
            cancel = onCancel
            if usePanel { LiveHUD.showCountdown(remaining, for: tool, onCancel: onCancel) }
        }
        static func endCountdown(for tool: ScreenCaptureTool) {
            ends += 1
            if usePanel { LiveHUD.endCountdown(for: tool) }
        }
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
        suite.expect(chooser.canStartAudioCapture, "audio can start before a screenshot countdown")
        screenshot.captureScrolling()
        suite.expect(!chooser.canStartAudioCapture, "audio admission closes when a real screenshot countdown starts")
        for _ in 0..<3 { Clock.main.advance() }
        suite.expect(chooser.canStartAudioCapture, "audio admission reopens when the countdown completes")
        screenshot.captureFullScreen()
        suite.expect(!chooser.canStartAudioCapture && chooser.cancelCountdownIfActive()
                     && chooser.canStartAudioCapture,
                     "cancelling an active screenshot countdown immediately reopens audio admission")
        Clock.main.advance()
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
                     "Clicking the countdown cancels the capture and takes the countdown off screen")
        screenshot.captureFullScreen()
        for _ in 0..<3 { Clock.main.advance() }
        QuickToolHUD.cancel?()
        suite.expect(screenshot.captures == 1 && screenshot.countdownEndsAtCapture == [2] && QuickToolHUD.ends == 2,
                     "a countdown that runs out leaves the screen before its capture, and a late cancel does nothing")

        let expiredCancel = QuickToolHUD.cancel
        screenshot.captureFullScreen()
        let oldCancel = QuickToolHUD.cancel
        expiredCancel?()
        suite.expect(chooser.countdown != nil && QuickToolHUD.ends == 2,
                     "a callback from a completed capture cannot cancel the next one")
        screenshot.captureFullScreen()
        screenshot.captureScrolling()
        oldCancel?()
        Clock.main.advance()
        suite.expect(chooser.countdownRemaining == 2 && chooser.countdown != nil
                     && QuickToolHUD.ends == 3 && Clock.main.pending.count == 1,
                     "a cancelled tick and stale click leave a replacement chooser on its own clock")
        _ = chooser.cancelCountdownIfActive()
        Clock.main.advance()
        suite.expect(chooser.countdownTools == nil && Clock.main.pending.isEmpty && screenshot.captures == 1,
                     "service teardown discards pending work and releases the countdown tools")

        let recorder = ScreenRecorderService.shared
        recorder.hasActiveCapture = true
        defer { recorder.hasActiveCapture = false }
        screenshot.captures = 0
        chooser.selections = []
        QuickToolHUD.ticks = []
        QuickToolHUD.ends = 0
        screenshot.captureFullScreen()
        for _ in 0..<3 { Clock.main.advance() }
        chooser.capture(initial: .scrolling, fromShortcut: true)
        for _ in 0..<3 { Clock.main.advance() }
        suite.expect(screenshot.captures == 1 && chooser.selections == [.scrolling] && chooser.countdown == nil
                     && QuickToolHUD.ticks == [3, 2, 1, 3, 2, 1] && QuickToolHUD.ends == 2,
                     "a recording preserves delayed full-screen and direct scrolling captures")
        defaults.set(0, forKey: DefaultsKey.screenshotDelay)
        screenshot.captureFullScreen()
        suite.expect(screenshot.captures == 2 && QuickToolHUD.ends == 2,
                     "a capture with no delay still runs during a recording's countdown")

        recorder.hasActiveCapture = false
        checkPanel(suite)

        let previousSelectionCount = chooser.selections.count
        let previousAudioToggles = recorder.audioToggles
        Permissions.shared.screenRecording = false
        defer {
            Permissions.shared.screenRecording = true
            Permissions.shared.accessibility = true
        }
        defaults.set(0, forKey: DefaultsKey.screenshotDelay)
        chooser.capture(initial: .screenshot)
        suite.expect(chooser.selections.last == .audioRecording && !chooser.allowsAudioKeyboardStart,
                     "the visible menu offers audio without Screen Recording access but Return cannot start it")
        Permissions.shared.screenRecording = true
        Permissions.shared.accessibility = false
        chooser.capture(initial: .recording)
        suite.expect(chooser.selections.last == .audioRecording && !chooser.allowsAudioKeyboardStart,
                     "the visible menu offers audio without Accessibility but Return cannot start it")
        chooser.capture(initial: .audioRecording, fromShortcut: true)
        suite.expect(recorder.audioToggles == previousAudioToggles + 1
                     && chooser.selections.count == previousSelectionCount + 2,
                     "the audio shortcut routes directly to the audio recorder without the chooser")
    }

    static var screen = CGRect(x: -20000, y: -20000, width: 1200, height: 900)

    static func click(_ point: NSPoint, in panel: NSPanel) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: panel.windowNumber, context: nil,
                                           eventNumber: 1, clickCount: 1, pressure: 1)!
            if !panel.ignoresMouseEvents { panel.sendEvent(event) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        }
    }

    private static func checkPanel(_ suite: TestSuite) {
        _ = NSApplication.shared
        let chooser = ScreenCaptureService.shared
        let screenshot = ScreenshotService.shared
        defaults.set(3, forKey: DefaultsKey.screenshotDelay)
        let original = screen
        QuickToolHUD.usePanel = true
        defer {
            _ = chooser.cancelCountdownIfActive()
            LiveHUD.endCountdown(for: .screenshot)
            QuickToolHUD.usePanel = false
            screen = original
            Clock.main.advance()
        }

        let captures = screenshot.captures
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.06)) }
        for point in [NSPoint(x: 41, y: 41), NSPoint(x: 2, y: 2)] {
            screenshot.captureFullScreen()
            guard let panel = LiveHUD.countdowns[.screenshot]?.panel else {
                suite.expect(false, "a delayed screenshot creates a countdown panel")
                return
            }
            settle()
            suite.expect(panel.isVisible && !panel.canBecomeKey && !panel.isKeyWindow
                         && panel.styleMask.contains(.nonactivatingPanel)
                         && LiveHUD.currentCountdownWindowNumbers == [panel.windowNumber],
                         "the countdown has its own excludable panel and cannot take keyboard focus")
            for code: UInt16 in [53, 36, 0] {
                let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, characters: "",
                                             charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
                suite.expect(!panel.performKeyEquivalent(with: event) && panel.isVisible,
                             "the countdown leaves Escape, Return and typing alone")
            }
            Clock.main.advance()
            screen.origin.x -= 1600
            Clock.main.advance()
            settle()
            suite.expect(LiveHUD.countdowns[.screenshot]?.panel === panel && LiveHUD.countdowns[.screenshot]?.value == 1
                         && panel.frame.midX == screen.midX && panel.frame.size == CGSize(width: 82, height: 82)
                         && !panel.ignoresMouseEvents,
                         "one button follows the pointer display without an invisible margin")
            // No pointer update or mouseMoved precedes this first click.
            click(point, in: panel)
            Clock.main.advance()
            suite.expect(!panel.isVisible && panel.contentView == nil && LiveHUD.countdowns.isEmpty
                         && screenshot.captures == captures && chooser.countdown == nil,
                         "first click at the center or visible corner cancels and retires the panel")
        }

        screenshot.captureFullScreen()
        let expiring = LiveHUD.countdowns[.screenshot]?.panel
        for _ in 0..<3 { Clock.main.advance() }
        suite.expect(expiring?.isVisible == false && expiring?.contentView == nil
                     && LiveHUD.currentCountdownWindowNumbers.isEmpty
                     && screenshot.captures == captures + 1 && Clock.main.pending.isEmpty,
                     "expiry also discards the panel and captures once")
    }
}
