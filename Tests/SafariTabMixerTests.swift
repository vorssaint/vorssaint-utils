// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum SafariTabMixerTests {
    private static func tab(_ id: String, volume: Double? = 0.5, muted: Bool = false) -> SafariAudioTab {
        SafariAudioTab(id: id, title: id, webContentPID: 10, windowIndex: 1, tabIndex: 1,
                       isSingleTabWindow: false, isActive: false, isAudible: true, isMuted: muted,
                       volume: volume, isPaused: nil, mediaTitle: nil, mediaArtist: nil,
                       lastAudibleAt: Date(timeIntervalSince1970: 0))
    }

    static func run(_ suite: TestSuite) {
        let tabs = [tab("a"), tab("b", muted: true)]

        suite.expect(SafariTabMixerSupport.plan(enabled: false, tabs: tabs, issue: nil).isEmpty,
                     "the setting off leaves Safari's row alone")
        suite.expect(SafariTabMixerSupport.plan(enabled: false, tabs: tabs, issue: .accessibilityDenied).isEmpty,
                     "the setting off shows no hint either")
        suite.expect(SafariTabMixerSupport.plan(enabled: true, tabs: [], issue: nil).isEmpty,
                     "no tab and no problem adds nothing")

        let plain = SafariTabMixerSupport.plan(enabled: true, tabs: tabs, issue: nil)
        suite.expect(plain.tabs.map(\.id) == ["a", "b"] && plain.hint == nil && plain.itemCount == 2,
                     "tabs keep the service order")

        let noAccess = SafariTabMixerSupport.plan(enabled: true, tabs: tabs, issue: .accessibilityDenied)
        suite.expect(noAccess.tabs.isEmpty && noAccess.hint == .accessibility && noAccess.itemCount == 1,
                     "without Accessibility one hint replaces the tabs")

        let noAutomation = SafariTabMixerSupport.plan(enabled: true, tabs: tabs, issue: .automationDenied)
        suite.expect(noAutomation.tabs.count == 2 && noAutomation.hint == .automation && noAutomation.itemCount == 3,
                     "a denied Automation keeps the tabs and adds its hint")

        let noScript = SafariTabMixerSupport.plan(enabled: true, tabs: tabs, issue: .javaScriptDisabled)
        suite.expect(noScript.tabs.count == 2 && noScript.hint == nil,
                     "scripting off still lists the tabs")
        suite.expect(SafariTabMixerSupport.plan(enabled: true, tabs: tabs, issue: .automationUndetermined).hint == nil,
                     "an undecided Automation prompt shows no hint")

        suite.expect(SafariTabMixerSupport.Hint.accessibility.settingsPane == .accessibility,
                     "the Accessibility hint opens the Accessibility pane")
        suite.expect(SafariTabMixerSupport.Hint.automation.settingsPane == .automation,
                     "the Automation hint opens the Automation pane")

        suite.expect(SafariTabMixerSupport.isSafariRow(bundleIdentifier: "com.apple.Safari", ownerPid: 1, safariPID: nil),
                     "Safari is recognised by its bundle identifier")
        suite.expect(SafariTabMixerSupport.isSafariRow(bundleIdentifier: nil, ownerPid: 7, safariPID: 7),
                     "Safari is recognised by its process")
        suite.expect(!SafariTabMixerSupport.isSafariRow(bundleIdentifier: "com.apple.Music", ownerPid: 7, safariPID: 8)
                     && !SafariTabMixerSupport.isSafariRow(bundleIdentifier: nil, ownerPid: 7, safariPID: nil),
                     "other apps are not Safari")

        suite.expect(SafariTabMixerSupport.sliderValue(for: tab("x", volume: nil)) == 1
                     && !SafariTabMixerSupport.canSetVolume(tab("x", volume: nil)),
                     "an unscriptable tab shows a full slider that is disabled")
        suite.expect(SafariTabMixerSupport.sliderValue(for: tab("x", volume: 0.25)) == 0.25
                     && SafariTabMixerSupport.canSetVolume(tab("x", volume: 0.25)),
                     "a scripted tab shows its own volume")
        suite.expect(SafariTabMixerSupport.sliderValue(for: tab("x", volume: 3)) == 1,
                     "a volume above range is clamped")

        let rows = ["Music", "Safari", "Mail"]
        suite.expect(SafariTabMixerSupport.insertionIndex(in: rows, isSafari: { $0 == "Safari" }) == 2
                     && SafariTabMixerSupport.insertionIndex(in: ["Music"], isSafari: { $0 == "Safari" }) == nil,
                     "tabs go right below Safari's row, and nowhere without it")
    }
}
