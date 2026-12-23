// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum NotchGestureTests {
    static func run(_ suite: TestSuite) {
        nativeInteractionContracts(suite)
        suite.expect(NotchGestureSupport.allowsVertical(expanded: true, inHeader: false,
                                                       musicSurface: true, control: false, scroll: false),
               "the music surface can close the expanded island without aiming at its header")
        suite.expect(!NotchGestureSupport.allowsVertical(expanded: true, inHeader: false,
                                                        musicSurface: true, control: false, scroll: true)
               && !NotchGestureSupport.allowsVertical(expanded: true, inHeader: false,
                                                     musicSurface: true, control: true, scroll: false)
               && !NotchGestureSupport.allowsVertical(expanded: true, inHeader: false,
                                                     musicSurface: false, control: false, scroll: false),
               "lyrics, queues, controls and other modules retain their own vertical input")
        suite.expect(NotchGestureSupport.allowsVertical(expanded: false, inHeader: false,
                                                       musicSurface: false, control: false, scroll: false)
               && NotchGestureSupport.allowsVertical(expanded: true, inHeader: true,
                                                    musicSurface: false, control: false, scroll: false),
               "the resting island and expanded header keep their vertical gestures")
        suite.expect(NotchGestureSupport.allowsMusicSwipeOnNotice(event: .track, expanded: false, peeking: false,
                                                                 dragPlaceholder: false, fullscreenCompact: false)
               && !NotchGestureSupport.allowsMusicSwipeOnNotice(event: .volume, expanded: false, peeking: false,
                                                                dragPlaceholder: false, fullscreenCompact: false)
               && !NotchGestureSupport.allowsMusicSwipeOnNotice(event: nil, expanded: false, peeking: false,
                                                                dragPlaceholder: false, fullscreenCompact: false)
               && !NotchGestureSupport.allowsMusicSwipeOnNotice(event: .track, expanded: true, peeking: false,
                                                                dragPlaceholder: false, fullscreenCompact: false)
               && !NotchGestureSupport.allowsMusicSwipeOnNotice(event: .track, expanded: false, peeking: true,
                                                                dragPlaceholder: false, fullscreenCompact: false)
               && !NotchGestureSupport.allowsMusicSwipeOnNotice(event: .track, expanded: false, peeking: false,
                                                                dragPlaceholder: true, fullscreenCompact: false)
               && !NotchGestureSupport.allowsMusicSwipeOnNotice(event: .track, expanded: false, peeking: false,
                                                                dragPlaceholder: false, fullscreenCompact: true),
               "collapsed track-change notices accept horizontal music swipes while other notices and overlays do not")
        suite.expect(NotchSupport.compactActivity(timer: true, downloads: true, music: true) == .timer
               && NotchSupport.compactActivity(timer: false, downloads: true, music: true) == .downloads
               && NotchSupport.compactActivity(timer: false, downloads: false, agents: true,
                                               calendar: true, music: true) == .agents
               && NotchSupport.compactActivity(timer: false, downloads: false,
                                               calendar: true, music: true) == .calendar
               && NotchSupport.compactActivity(timer: false, downloads: false, music: true) == .music
               && NotchSupport.compactActivity(timer: false, downloads: false, music: false) == nil,
               "rendering and gestures use the same compact activity priority")
        suite.expect(!NotchSupport.gestureIsOverHeader(expanded: false, peeking: false, fromTop: 20, safeTop: 14)
               && NotchSupport.gestureIsOverHeader(expanded: true, peeking: false, fromTop: 20, safeTop: 14)
               && NotchSupport.gestureIsOverHeader(expanded: false, peeking: true, fromTop: 20, safeTop: 14),
               "a notchless compact strip has no invisible header blocking its lower half")
        var gesture = NotchGestureSupport()
        var time = 1.0
        func feed(_ x: Double = 0, _ y: Double = 0, began: Bool = false,
                  ended: Bool = false, momentum: Bool = false, precise: Bool = true, phased: Bool = true,
                  vertical: Bool = true, horizontal: Bool = true, panels: Bool = false,
                  expanded: Bool = false) -> NotchGestureSupport.Action? {
            time += 0.01
            return gesture.handle(x: x, y: y, timestamp: time, began: began, ended: ended,
                                  momentum: momentum, precise: precise, hasPhase: phased, allowVertical: vertical,
                                  allowHorizontal: horizontal, panels: panels, expanded: expanded)
        }
        suite.expect(feed(0, 5, began: true) == nil && feed(0, 10) == nil && feed(0, 10) == .open,
               "small vertical movement accumulates into one intentional opening")
        suite.expect(feed(0, -100, expanded: true) == nil,
               "the remainder of an opening gesture cannot immediately close the notch")
        suite.expect(feed(0, 0, ended: true) == nil && feed(0, -80, momentum: true, expanded: true) == nil,
               "momentum after a swipe that already acted never changes presentation")
        suite.expect(feed(0, -30, began: true, expanded: true) == .close,
               "a separate upward gesture closes an expanded panel")
        suite.expect(feed(-10, 0, began: true) == nil && feed(-15, 0) == nil && feed(-20, 0) == .nextTrack,
               "a left swipe changes one track after its threshold")
        for _ in 0..<100 { suite.expect(feed(-50, 0) == nil, "one physical swipe never skips multiple tracks") }
        suite.expect(feed(45, 0, began: true) == .previousTrack, "a right swipe selects the previous track")
        suite.expect(feed(40, 40, began: true) == nil, "diagonal motion is not guessed as a track or panel gesture")
        suite.expect(feed(1, 0, began: true, expanded: true) == nil
               && feed(0, -24, expanded: true) == .close,
               "small horizontal touchdown noise cannot lock out a vertical closing swipe")
        suite.expect(feed(0, 1, began: true) == nil && feed(-40, 0) == .nextTrack,
               "small vertical touchdown noise cannot lock out a track swipe")
        suite.expect(feed(0, 0.1, began: true) == nil, "a slow swipe begins below direction slop")
        for _ in 0..<7 { suite.expect(feed(0, 0.5) == nil, "subpoint travel accumulates without firing") }
        suite.expect(feed(0, 21) == .open, "slow travel contributes to the action threshold")
        suite.expect(feed(0, 15, began: true) == nil && feed(0, 1) == .open,
               "a short downward swipe opens the island")
        suite.expect(feed(0, 6, began: true) == nil && feed(0, 4) == nil && feed(0, 0, ended: true) == nil
               && feed(0, 8, momentum: true, phased: false) == .open,
               "the momentum of a quick flick finishes the opening it began")
        suite.expect(feed(0, 30, momentum: true, phased: false) == nil
               && feed(0, 0, momentum: true, phased: false) == nil,
               "a flick opens the island once")
        suite.expect(feed(0, -6, began: true, expanded: true) == nil && feed(0, 0, ended: true, expanded: true) == nil
               && feed(0, -12, momentum: true, phased: false, expanded: true) == .close,
               "the momentum of a quick upward flick closes the island")
        suite.expect(feed(0, 2, began: true) == nil && feed(0, 0, ended: true) == nil
               && feed(0, 40, momentum: true, phased: false) == nil,
               "momentum cannot open the island for a touch that never chose a direction")
        suite.expect(feed(-15, 0, began: true) == nil && feed(0, 0, ended: true) == nil
               && feed(-80, 0, momentum: true, phased: false) == nil,
               "momentum never finishes a track change")
        suite.expect(feed(0, 6, began: true) == nil && feed(0, 0, ended: true) == nil
               && feed(0, 40) == nil && feed(0, 40, momentum: true, phased: false) == nil,
               "a lifted flick cannot resume from a later changed event")
        // Trackpads and Magic Mouse can send one phaseless event between the
        // lift and the momentum (see ScrollWheelSupport.isMouseWheel).
        suite.expect(feed(0, 6, began: true) == nil && feed(0, 4) == nil && feed(0, 0, ended: true) == nil
               && feed(0, 0, phased: false) == nil && feed(0, 8, momentum: true, phased: false) == .open,
               "a phaseless transition between the lift and the momentum keeps the flick")
        suite.expect(feed(0, -6, began: true, expanded: true) == nil
               && feed(0, 0, ended: true, expanded: true) == nil
               && feed(0, -2, phased: false, expanded: true) == nil
               && feed(0, -12, momentum: true, phased: false, expanded: true) == .close,
               "a phaseless transition carrying travel keeps an upward flick")
        suite.expect(feed(0, 5, began: true) == nil && feed(-30, 1) == nil && feed(0, 0, ended: true) == nil
               && feed(-120, 12, momentum: true, phased: false) == nil,
               "the vertical part of a sideways momentum never opens the island")
        suite.expect(feed(0, 6, began: true) == nil && feed(0, 0, ended: true) == nil,
               "late momentum fixture lifts a swipe below the threshold")
        time += 10
        suite.expect(feed(0, 20, momentum: true, phased: false) == nil,
               "momentum arriving long after the lift cannot finish an old swipe")
        suite.expect(feed(0, 6, began: true) == nil && feed(0, 0, ended: true) == nil, "paced momentum fixture")
        time += 0.29
        let pacedFirst = feed(0, 4, momentum: true, phased: false)
        time += 0.29
        suite.expect(pacedFirst == nil && feed(0, 8, momentum: true, phased: false) == .open,
               "momentum a third of a second apart still finishes the flick")
        suite.expect(feed(0, 6, began: true) == nil && feed(0, 0, ended: true) == nil, "paused momentum fixture")
        time += 0.39
        suite.expect(feed(0, 20, momentum: true, phased: false) == nil,
               "momentum that pauses for longer stops the flick")
        suite.expect(feed(0, 6, began: true) == nil && feed(0, 0, ended: true) == nil, "late transition fixture")
        time += 0.5
        suite.expect(feed(0, 0, phased: false) == nil && feed(0, 20, momentum: true, phased: false) == nil,
               "a phaseless event well after the lift ends the flick")
        suite.expect(feed(0, 6, began: true) == nil && feed(0, 0, ended: true) == nil
               && feed(0, 12, precise: false, phased: false) == nil,
               "a wheel tick after a lifted swipe starts its own sequence instead of finishing the flick")
        suite.expect(feed(0, 5, began: true) == nil && feed(-80, 0) == nil,
               "an established vertical gesture cannot become a track skip")
        suite.expect(feed(-20, 0, began: true) == nil && feed(-19, 0) == nil && feed(-1, 0) == .nextTrack,
               "direction selection counts each delta once toward the track threshold")
        suite.expect(feed(-50, 0, began: true, horizontal: false) == nil,
               "lists, sliders and the navigation row can keep horizontal scrolling")
        suite.expect(feed(0, -50, began: true, vertical: false, expanded: true) == nil,
               "scrolling a content list never collapses the notch")
        suite.expect(feed(-50, 0, began: true, precise: false, phased: false) == nil,
               "an ordinary wheel tilt is not treated as a trackpad swipe")
        suite.expect(feed(0, 24, began: true, precise: false, phased: false) == .open,
               "a discrete wheel step can open the notch")
        time += 0.4
        suite.expect(feed(0, -24, precise: false, phased: false, expanded: true) == .close,
               "wheel sequences expire from their timestamps without a background timer")
        suite.expect(feed(-45, 0, began: true) == .nextTrack, "a phased gesture can begin after a wheel sequence")
        time += 5
        suite.expect(feed(-100, 0) == nil,
               "holding fingers still does not unlock a second track change in the same phased gesture")
        suite.expect(feed(-15, 0, began: true) == nil, "a new phased gesture starts with its own distance")
        time += 5
        suite.expect(feed(-30, 0) == .nextTrack,
               "a paused phased gesture retains its distance until its actual end")

        suite.expect(feed(0, 0, began: true, vertical: false, horizontal: false, expanded: true) == nil,
               "a gesture that begins over a list or slider is recorded as ineligible")
        suite.expect(feed(-80, 0, expanded: true) == nil && feed(0, -80, expanded: true) == nil,
               "moving from a list or slider onto music or the header cannot steal that phased scroll")
        time += 5
        suite.expect(feed(-80, 0, expanded: true) == nil,
               "a pause cannot make an ineligible phased origin eligible")
        suite.expect(feed(0, 0, ended: true) == nil && feed(-80, 0) == nil,
               "an ended or cancelled phased sequence cannot resume from an orphan changed event")
        suite.expect(feed(-80, 0, began: true) == .nextTrack,
               "lifting fingers and starting again on music creates a new eligible gesture")
        suite.expect(feed(0, 0, began: true, horizontal: false, expanded: true) == nil
               && feed(-80, 0, expanded: true) == nil,
               "a header origin does not acquire horizontal navigation after entering the player")
        suite.expect(feed(-15, 0, began: true, vertical: false, expanded: true) == nil
               && feed(0, -80, expanded: true) == nil,
               "a horizontal player origin does not acquire collapse behavior after entering the header")
        suite.expect(feed(-30, 0, vertical: false, horizontal: false, expanded: true) == .nextTrack,
               "an eligible phased scroll remains attached to its original surface as the pointer moves")

        suite.expect(feed(-50, 0, began: true, panels: true, expanded: true) == .nextPanel
               && feed(45, 0, began: true, panels: true, expanded: true) == .previousPanel,
               "a sideways swipe over a page steps to its neighbour, as Spaces do")
        for _ in 0..<100 { suite.expect(feed(-50, 0, panels: true, expanded: true) == nil,
                                        "one physical swipe never passes more than one page") }
        suite.expect(feed(0, 0, began: true, panels: true, expanded: true) == nil
               && feed(-80, 0, expanded: true) == .nextPanel,
               "a swipe that begins over the top row keeps changing pages as it crosses the player")
        suite.expect(feed(0, 0, began: true, expanded: true) == nil
               && feed(-80, 0, panels: true, expanded: true) == .nextTrack,
               "a swipe that begins over the player keeps changing tracks as it reaches the top row")
        suite.expect(feed(-15, 0, began: true, panels: true, expanded: true) == nil
               && feed(0, 0, ended: true) == nil
               && feed(-80, 0, momentum: true, phased: false) == nil,
               "momentum never finishes a page change the fingers did not")

        suite.expect(feed(-15, 0, began: true) == nil, "interruption fixture begins below the threshold")
        gesture = NotchGestureSupport()
        suite.expect(feed(-80, 0) == nil,
               "discarding a sequence for exit, modifiers, capture, or suspension rejects its continued events")
        suite.expect(feed(-80, 0, began: true) == .nextTrack,
               "a fresh physical gesture works after an interruption")
        suite.expect(feed(-15, 0, began: true) == nil, "clock-regression fixture begins below the threshold")
        time -= 1
        suite.expect(feed(-80, 0) == nil, "an out-of-order event discards a phased gesture")
        time += 1
        suite.expect(feed(-80, 0) == nil, "ordered changed events cannot revive a discarded phased gesture")
        suite.expect(feed(-15, 0, began: true) == nil && feed(-80, 0, momentum: true, phased: false) == nil
               && feed(-80, 0, momentum: true, phased: false) == nil && feed(-80, 0) == nil,
               "momentum never finishes a partial navigation or leaves a resumable phased sequence")
        suite.expect(feed(0, 24, precise: false, phased: false) == .open,
               "a real wheel event after momentum can start an independent sequence")
        time += 0.4
        suite.expect(feed(0, -24, precise: true, phased: false, expanded: true) == .close,
               "high-resolution devices without phases still use timestamp-based wheel expiration")
        suite.expect(feed(0, 0, began: true, expanded: false) == nil
               && feed(0, -30, expanded: true) == nil,
               "an external presentation change cannot reverse the vertical action chosen by its origin")
        suite.expect(feed(.nan, 0, began: true) == nil && feed(.infinity, 0) == nil,
               "malformed deltas never produce a gesture")
        suite.expect(feed(-80, 0) == nil, "invalid timing or movement cannot restart a phased gesture midway")
        suite.expect(NotchGestureSupport.movement(3, precise: true, inverted: true) == 3
               && NotchGestureSupport.movement(-3, precise: true, inverted: false) == 3
               && NotchGestureSupport.movement(-1, precise: false, inverted: false) == 24,
               "gesture direction is consistent across natural scrolling and wheel devices")

        let domain = "com.vorssaint.tests.notch-gestures"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for (key, value) in AppFeature.availabilityDefaults { defaults.set(value, forKey: key) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        suite.expect(NotchGestureSupport.isEnabled(in: defaults), "gestures start enabled with the island")
        defaults.set(false, forKey: DefaultsKey.notchGesturesEnabled)
        suite.expect(!NotchGestureSupport.isEnabled(in: defaults), "gestures retain an independent opt-out")
        defaults.set(true, forKey: DefaultsKey.notchGesturesEnabled)
        defaults.set(false, forKey: AppFeature.notchGestures.availabilityKey)
        suite.expect(!NotchGestureSupport.isEnabled(in: defaults), "removing gestures from the hub clears their handler")
        defaults.set(true, forKey: AppFeature.notchGestures.availabilityKey)
        defaults.set(false, forKey: DefaultsKey.notchEnabled)
        suite.expect(!NotchGestureSupport.isEnabled(in: defaults), "gestures cannot keep the master notch alive")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [DefaultsKey.notchGesturesEnabled,
                                                                 AppFeature.notchGestures.availabilityKey]),
               "gesture preferences travel in backup")
        suite.expect(AppFeature.notchGestures.permissions.isEmpty, "window-local gestures need no global input permission")
    }

    private static func nativeInteractionContracts(_ suite: TestSuite) {
        // Native hit testing only; no windows are shown and no input is sent.
        let surface = NSView(frame: CGRect(x: 0, y: 0, width: 180, height: 32))
        let activation = NotchActivationButton(frame: surface.bounds)
        activation.isTransparent = true
        surface.addSubview(activation)
        let target = surface.hitTest(CGPoint(x: 90, y: 16))
        let interaction = NotchGestureSupport.nativeInteraction(at: target)
        suite.expect(target === activation && !interaction.control && !interaction.scroll,
               "the transparent resting button remains clickable without blocking gestures")
        // With Keyboard navigation on, a click or Tab would focus a plain button,
        // and its focus ring would outline the camera the island hides behind.
        let window = NSWindow(contentRect: surface.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = surface
        suite.expect(!activation.acceptsFirstResponder && !activation.canBecomeKeyView,
               "the transparent resting button never takes keyboard focus")
        var gesture = NotchGestureSupport()
        suite.expect(gesture.handle(x: 0, y: 40, timestamp: 1, began: true, ended: false,
                              momentum: false, precise: true, hasPhase: true,
                              allowVertical: !interaction.control, allowHorizontal: false, expanded: false) == .open,
               "a gesture beginning on the native resting button can open the notch")

        for control in [NSButton(), NSSlider(), NSTextField(), NSTextView()] as [NSView] {
            let child = NSView()
            control.addSubview(child)
            suite.expect(NotchGestureSupport.nativeInteraction(at: child).control,
                   "real controls and their descendants retain their own input")
        }
        let scroll = NSScrollView()
        let content = NSView()
        scroll.documentView = content
        suite.expect(NotchGestureSupport.nativeInteraction(at: content).scroll,
               "scrolling content stays recognized through its native ancestors")
        let empty = NotchGestureSupport.nativeInteraction(at: nil)
        suite.expect(!empty.control && !empty.scroll, "an absent hit target creates no imaginary control")
    }
}
