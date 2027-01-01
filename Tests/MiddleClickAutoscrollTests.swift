// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Middle-click autoscroll (issue #4222): who gets a press, what it scrolls,
/// how fast, and that no app ever receives half a click.
enum MiddleClickAutoscrollTests {
    private typealias Support = MiddleClickAutoscrollSupport
    private typealias Session = MiddleClickAutoscrollSupport.Session

    static func run(_ suite: TestSuite) {
        catalog(suite)
        ownership(suite)
        surfaces(suite)
        speed(suite)
        clicks(suite)
        holds(suite)
        clickStarts(suite)
        endings(suite)
        strings(suite)
    }

    private static func catalog(_ suite: TestSuite) {
        let feature = AppFeature.middleClickAutoscroll
        suite.expect(feature.enabledKeys == [DefaultsKey.middleClickAutoscrollEnabled]
                && feature.permissions == [.accessibility]
                && AppFeature.availabilityDefaults[feature.availabilityKey] as? Bool == false
                && feature.settingsDestination.sectionAnchor == .middleClickAutoscroll,
                     "autoscroll is an opt-in Accessibility feature with its own Mouse card")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.middleClickAutoscrollEnabled] as? Bool == false
                && Defaults.registeredDefaults[DefaultsKey.middleClickAutoscrollClickStarts] as? Bool == false
                && Defaults.registeredDefaults[DefaultsKey.panelControlMiddleClickAutoscroll] as? Bool == true,
                     "autoscroll ships off and starts only with a held button, with its panel switch visible once installed")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [
            DefaultsKey.middleClickAutoscrollEnabled, DefaultsKey.middleClickAutoscrollExceptions,
            DefaultsKey.middleClickAutoscrollClickStarts, DefaultsKey.panelControlMiddleClickAutoscroll,
        ]), "backup and restore include every autoscroll setting")
        suite.expect(MouseExceptionScope.middleClickAutoscroll.feature == feature
                && MouseExceptionScope.middleClickAutoscroll.defaultsKey
                    == DefaultsKey.middleClickAutoscrollExceptions,
                     "autoscroll keeps its own apps-to-leave-alone list")
    }

    private static func ownership(_ suite: TestSuite) {
        let name = "com.vorssaint.tests.middle-click-autoscroll.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else {
            return suite.expect(false, "autoscroll ownership defaults can be created")
        }
        defer { defaults.removePersistentDomain(forName: name) }
        suite.expect(!Support.buttonIsTaken(defaults: defaults), "a free middle button belongs to autoscroll")

        defaults.set(true, forKey: AppFeature.mouseButtonShortcuts.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.mouseSpacesGestureEnabled)
        defaults.set(2, forKey: DefaultsKey.mouseSpacesGestureButton)
        suite.expect(Support.buttonIsTaken(defaults: defaults),
                     "a Spaces drag bound to the middle button keeps it")
        defaults.set(3, forKey: DefaultsKey.mouseSpacesGestureButton)
        suite.expect(!Support.buttonIsTaken(defaults: defaults),
                     "a Spaces drag on another button leaves the middle one free")

        suite.expect(Support.isPlainPress([]) && Support.isPlainPress(.maskAlphaShift),
                     "Caps Lock does not change a middle click")
        for flag: CGEventFlags in [.maskCommand, .maskControl, .maskAlternate, .maskShift] {
            suite.expect(!Support.isPlainPress(flag), "a middle click with a modifier stays the app's")
        }
    }

    private static func surfaces(_ suite: TestSuite) {
        func surface(_ roles: String...) -> Support.Surface {
            Support.surface(path: roles.map { Support.Element(role: $0) })
        }
        suite.expect(surface("AXStaticText", "AXGroup", "AXWebArea", "AXScrollArea") == .content,
                     "text on a web page scrolls")
        suite.expect(surface("AXImage", "AXLink", "AXGroup", "AXWebArea") == .control
                        && surface("AXButton", "AXWebArea") == .control,
                     "a link or a button on a page scrolls for a drag and keeps its click")
        suite.expect(Support.surface(path: [
            Support.Element(role: "AXRow"), Support.Element(role: "AXOutline"),
            Support.Element(role: "AXScrollArea", hasScrollBar: true), Support.Element(role: "AXTabGroup"),
        ]) == .content, "a list inside a tab group is plain content")
        suite.expect(Support.surface(path: [
            Support.Element(role: "AXGroup", subrole: "AXSortButton"),
            Support.Element(role: "AXScrollArea", hasScrollBar: true),
        ]) == .control, "a column header keeps its click")
        suite.expect(surface("AXRadioButton", "AXTabGroup", "AXWindow") == .unknown,
                     "a browser tab is not part of anything that scrolls")
        suite.expect(surface("AXGroup", "AXScrollArea", "AXWindow") == .unknown,
                     "a scroll area with no scroll bar has nothing to scroll")
        suite.expect(surface() == .unknown, "an app that answers nothing keeps its press")
        suite.expect(Support.surface(path: [
            Support.Element(role: "AXGroup", subrole: "iOSContentGroup"),
            Support.Element(role: "AXWindow", subrole: "AXStandardWindow"), Support.Element(role: "AXApplication"),
        ]) == .control, "an iPad app scrolls for a drag and keeps its click")

        func verdict(_ samples: Support.Surface..., clickStarts: Bool) -> Support.Surface? {
            Support.verdict(samples, clickStarts: clickStarts)
        }
        suite.expect(verdict(.content, clickStarts: false) == .content, "a drag needs one answer")
        suite.expect(verdict(.content, .content, clickStarts: true) == nil
                        && verdict(.content, .content, .content, clickStarts: true) == .content,
                     "a click needs answers that agree")
        suite.expect(verdict(.content, .control, clickStarts: true) == .control,
                     "a link seen once keeps its click")
        suite.expect(verdict(.unknown, clickStarts: false) == nil
                        && verdict(.unknown, .unknown, .content, clickStarts: false) == .content,
                     "a browser still building its page is asked again")
        suite.expect(verdict(.unknown, .unknown, .unknown, .unknown, .unknown, clickStarts: false) == .unknown,
                     "the asking ends")
        suite.expect(verdict(.unknown, .content, .unknown, .content, .unknown, clickStarts: true) == .control,
                     "answers that never settle leave the click to the app")
    }

    private static func speed(_ suite: TestSuite) {
        suite.expect(Support.speed(0) == 0 && Support.speed(Support.deadZone) == 0
                && Support.speed(-Support.deadZone) == 0, "the dead zone does not scroll")
        suite.expect(Support.speed(Support.deadZone + 1) > 0 && Support.speed(Support.deadZone + 1) < 10,
                     "leaving the dead zone starts slowly instead of jumping")
        let speeds = stride(from: CGFloat(10), through: 2000, by: 10).map(Support.speed)
        suite.expect(zip(speeds, speeds.dropFirst()).allSatisfy { $0 <= $1 }
                && speeds.last == Support.maximumSpeed, "speed grows with distance up to a limit")
        suite.expect(Support.speed(-120) == -Support.speed(120), "both directions scroll alike")

        let below = Support.wheelDistance(offset: CGVector(dx: 0, dy: 100), elapsed: 0.01)
        suite.expect(below.vertical < 0 && below.horizontal == 0,
                     "a pointer below the anchor scrolls down and nowhere else")
        let left = Support.wheelDistance(offset: CGVector(dx: -100, dy: 5), elapsed: 0.01)
        suite.expect(left.horizontal > 0 && left.vertical == 0, "a pointer left of the anchor scrolls left only")
        let diagonal = Support.wheelDistance(offset: CGVector(dx: 100, dy: -50), elapsed: 0.01)
        suite.expect(diagonal.horizontal < 0 && diagonal.vertical > 0, "both axes scroll together")
        let stalled = Support.wheelDistance(offset: CGVector(dx: 0, dy: 100), elapsed: 5)
        suite.expectClose(stalled.vertical, -Support.speed(100) * SmoothScrollSupport.maximumFrameInterval,
                          "a stalled frame does not jump by the time it missed")
    }

    private static func clicks(_ suite: TestSuite) {
        var session = Session()
        suite.expect(session.press(clickStarts: false) == .init(swallow: true, action: .inspect), "a press is held while it is looked at")
        suite.expect(session.release() == .init(swallow: true, action: .replayClick),
                     "a quick click goes back whole without waiting for an answer")
        suite.expect(session.resolve(.content) == nil && !session.isScrolling,
                     "an answer after the click starts nothing")

        session = Session()
        _ = session.press(clickStarts: false)
        suite.expect(session.resolve(.content) == nil && !session.isScrolling,
                     "holding still does not scroll, even where content does")
        suite.expect(session.drag(leftDeadZone: false) == .hold && !session.isScrolling,
                     "a trembling hand does not scroll")
        suite.expect(session.release() == .init(swallow: true, action: .replayClick) && !session.isScrolling,
                     "releasing in place is a click, and nothing scrolls without the button")

        session = Session()
        _ = session.press(clickStarts: false)
        suite.expect(session.resolve(.unknown) == .replayPress,
                     "where nothing scrolls the app gets the press while it is still down")
        session.replayedPressArrived()
        suite.expect(session.drag(leftDeadZone: true) == .pass && session.release() == .pass,
                     "after its press the app sees the rest of the gesture")

        session = Session()
        _ = session.press(clickStarts: false)
        _ = session.resolve(.unknown)
        suite.expect(session.release() == .init(swallow: true, action: .replayRelease),
                     "a release that overtakes the returned press is sent again behind it")

        session = Session()
        suite.expect(session.release() == .pass && session.drag(leftDeadZone: true) == .pass,
                     "events of a press autoscroll never took pass through")
    }

    private static func scrolling() -> Session {
        var session = Session()
        _ = session.press(clickStarts: false)
        _ = session.resolve(.content)
        _ = session.drag(leftDeadZone: true)
        return session
    }

    private static func holds(_ suite: TestSuite) {
        var session = Session()
        _ = session.press(clickStarts: false)
        _ = session.resolve(.content)
        suite.expect(session.drag(leftDeadZone: true) == .init(swallow: true, action: .start) && session.isScrolling,
                     "moving away with the button held starts scrolling")
        suite.expect(session.drag(leftDeadZone: false) == .hold && session.isScrolling,
                     "coming back to the anchor pauses without ending")
        suite.expect(session.release() == .init(swallow: true, action: .stop) && !session.isScrolling,
                     "releasing the button ends it and the app sees no click")

        session = Session()
        _ = session.press(clickStarts: false)
        suite.expect(session.drag(leftDeadZone: true) == .hold && !session.isScrolling,
                     "a move before the answer waits for it")
        suite.expect(session.resolve(.content) == .start && session.isScrolling,
                     "the answer then starts scrolling at once")
        suite.expect(session.resolve(.unknown) == nil && session.isScrolling,
                     "the timeout behind an answer changes nothing")
    }

    private static func clicked() -> Session {
        var session = Session()
        _ = session.press(clickStarts: true)
        _ = session.release()
        return session
    }

    private static func clickStarts(_ suite: TestSuite) {
        var session = Session()
        _ = session.press(clickStarts: true)
        suite.expect(session.release() == .hold && session.isInspecting, "a click waits for the answer")
        suite.expect(session.resolve(.content) == .start && session.isLatched,
                     "a click on plain content starts scrolling with no button held")
        suite.expect(session.drag(leftDeadZone: true) == .pass && session.isLatched,
                     "it goes on until something ends it")

        session = Session()
        _ = session.press(clickStarts: true)
        _ = session.resolve(.content)
        suite.expect(session.release() == .init(swallow: true, action: .start) && session.isLatched,
                     "a slow click starts it on the release")

        session = Session()
        _ = session.press(clickStarts: true)
        _ = session.resolve(.content)
        suite.expect(session.drag(leftDeadZone: true).action == .start
                        && session.release().action == .stop && !session.isScrolling,
                     "a drag still ends with the release")

        for surface in [Support.Surface.control, .unknown] {
            session = clicked()
            suite.expect(session.resolve(surface) == .replayClick && !session.isScrolling,
                         "a click on a link or on something unclear goes back whole")
        }
        session = Session()
        _ = session.press(clickStarts: true)
        _ = session.resolve(.control)
        suite.expect(session.release() == .init(swallow: true, action: .replayClick),
                     "a slow click on a link goes back whole")

        session = clicked()
        suite.expect(session.isClicked && session.cancel() == .replayClick && !session.isInspecting,
                     "a click still waiting is returned, not lost")

        for input in [Session.Input.button(0), .button(2), .escape] {
            session = clicked()
            _ = session.resolve(.content)
            suite.expect(session.end(by: input) == .init(swallow: true, action: .stop) && !session.isScrolling
                            && session.release(of: input) == .hold && session.owedReleases.isEmpty,
                         "the next click or Esc ends it and stays out of the app")
        }
        session = clicked()
        _ = session.resolve(.content)
        suite.expect(session.cancel() == .stop && session.owedReleases.isEmpty,
                     "switching apps ends it and owes no release")
    }

    private static func endings(_ suite: TestSuite) {
        for input in [Session.Input.button(0), .button(1), .button(3), .escape] {
            var session = scrolling()
            suite.expect(session.end(by: input) == .init(swallow: true, action: .stop) && !session.isScrolling,
                         "any other button or Esc ends autoscroll without reaching the app")
            suite.expect(session.drag(leftDeadZone: true) == .hold,
                         "the wheel still held does not drag in the app")
            suite.expect(session.release(of: input) == .hold && session.release() == .hold
                            && session.owedReleases.isEmpty, "neither release reaches the app")
            suite.expect(session.end(by: input) == .pass && session.release(of: input) == .pass,
                         "the next press belongs to the app again")
        }

        var session = scrolling()
        _ = session.end(by: .escape)
        suite.expect(session.end(by: .escape) == .hold, "Esc held down does not repeat into the app")

        session = scrolling()
        suite.expect(session.cancel() == .stop && session.cancel() == nil && session.release() == .hold,
                     "switching apps ends it once and the release stays here")

        session = Session()
        _ = session.press(clickStarts: false)
        suite.expect(session.cancel() == .replayPress, "a press still held back is returned, not lost")

        session = scrolling()
        suite.expect(session.press(clickStarts: false).action == .inspect && !session.isScrolling,
                     "a press after a release that never came starts over")
    }

    private static func strings(_ suite: TestSuite) {
        for (language, _) in LocalizationTests.languages {
            let text = FeatureStrings.middleClickAutoscroll(language)
            LocalizationTests.check(text, against: MiddleClickAutoscrollStrings.enUS,
                                    name: "middleClickAutoscroll.\(language.rawValue)", suite: suite)
            suite.expect(text.buttonTaken(language)
                            .contains(FeatureStrings.mouseButtons(language).spacesEnableLabel),
                         "the conflict note names the feature holding the button in \(language.rawValue)")
        }
    }
}
