// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum SafariTabAudioTests {
    static func run(_ suite: TestSuite) {
        identifierParsing(suite)
        displayNames(suite)
        identities(suite)
        merging(suite)
        scheduling(suite)
        speakers(suite)
        scriptFailures(suite)
        pageScripts(suite)
        scriptReplies(suite)
    }

    private static func speakers(_ suite: TestSuite) {
        func own(single: Bool, indicator: Bool = true, page: Bool? = nil, other: Bool = false) -> Bool {
            SafariTabAudioSupport.hasOwnSpeaker(isSingle: single, hasIndicator: indicator, pagePlaying: page,
                                                otherTabHasSpeaker: other)
        }
        suite.expect(own(single: false) && own(single: false, page: false, other: true),
                     "a tab bar speaker is the tab's own, whatever the page or other tabs say")
        suite.expect(!own(single: false, indicator: false, page: true),
                     "a tab without a tab bar speaker has none")
        suite.expect(own(single: true, page: true, other: true),
                     "a window without a tab bar is heard when its page plays, others playing too")
        suite.expect(!own(single: true, page: false) && !own(single: true, page: false, other: true),
                     "a paused page is silent, whatever the address field shows")
        suite.expect(own(single: true), "with a page that cannot tell and no other tab, the indicator is the tab's")
        suite.expect(!own(single: true, other: true),
                     "with a page that cannot tell, another tab's sound explains the indicator")
        suite.expect(!own(single: true, indicator: false, page: true), "without the indicator there is no speaker")
    }

    private static func identifierParsing(_ suite: TestSuite) {
        let active = SafariTabAudioSupport.tabBarAttributes("TabBarTab?isPinned=false&isNarrow=false&isActive=true")
        suite.expect(active?.isActive == true && active?.isPinned == false, "an active tab is read from its identifier")
        let pinned = SafariTabAudioSupport.tabBarAttributes("TabBarTab?isPinned=true&isNarrow=true&isActive=false")
        suite.expect(pinned?.isActive == false && pinned?.isPinned == true, "an inactive pinned tab is read from its identifier")
        suite.expect(SafariTabAudioSupport.tabBarAttributes("TabBarTab?isPinned=false&isNarrow=false") == nil,
                     "a tab identifier without isActive is not trusted")
        suite.expect(SafariTabAudioSupport.tabBarAttributes("TabBarTab?isActive=maybe") == nil,
                     "an unknown flag value is not read as a state")
        suite.expect(SafariTabAudioSupport.tabBarAttributes("TabBarTab?isActive") == nil
                     && SafariTabAudioSupport.tabBarAttributes("") == nil
                     && SafariTabAudioSupport.tabBarAttributes("TabBar?isSeparate=false") == nil
                     && SafariTabAudioSupport.tabBarAttributes("XTabBarTab?isActive=true") == nil,
                     "malformed and foreign identifiers are rejected")

        suite.expect(SafariTabAudioSupport.webViewProcessID("BrowserView?IsPageLoaded=true&WebViewProcessID=97188") == 97188,
                     "the web content pid is read from the browser view")
        suite.expect(SafariTabAudioSupport.webViewProcessID("BrowserView?WebViewProcessID=4242&IsPageLoaded=false") == 4242,
                     "the pid is found whatever the key order")
        suite.expect(SafariTabAudioSupport.webViewProcessID("BrowserView?IsPageLoaded=true") == nil,
                     "a browser view without WebViewProcessID has no pid")
        suite.expect(SafariTabAudioSupport.webViewProcessID("BrowserView?IsPageLoaded=true&WebViewProcessID=") == nil
                     && SafariTabAudioSupport.webViewProcessID("BrowserView?WebViewProcessID=abc") == nil
                     && SafariTabAudioSupport.webViewProcessID("BrowserView?WebViewProcessID=-3") == nil
                     && SafariTabAudioSupport.webViewProcessID("BrowserView?WebViewProcessID=99999999999") == nil
                     && SafariTabAudioSupport.webViewProcessID("SafariWindow?WebViewProcessID=97188") == nil,
                     "empty, invalid, negative, overflowing or foreign pids are rejected")
    }

    private static func displayNames(_ suite: TestSuite) {
        suite.expect(SafariTabAudioSupport.displayName(title: "", pid: 97188) == "Safari Tab (97188)",
                     "an empty title with a pid is named after the process")
        suite.expect(SafariTabAudioSupport.displayName(title: nil, pid: nil) == "Safari Tab",
                     "no title and no pid gives the plain fallback")
        suite.expect(SafariTabAudioSupport.displayName(title: "  \n", pid: nil) == "Safari Tab",
                     "a blank title counts as none")
        suite.expect(SafariTabAudioSupport.displayName(title: " Concert ", pid: 97188) == "Concert",
                     "a title wins over the pid and is trimmed")
        suite.expect(SafariTabAudioSupport.titlesMatch(accessibility: "Concert", script: "Concert ")
                     && !SafariTabAudioSupport.titlesMatch(accessibility: "Concert", script: "Other")
                     && !SafariTabAudioSupport.titlesMatch(accessibility: "", script: ""),
                     "AppleScript and Accessibility titles must agree, and empty titles prove nothing")
    }

    private static func identities(_ suite: TestSuite) {
        var table = SafariTabIdentityTable<String>()
        let first = table.update(["a", "b"])
        suite.expect(first.count == 2 && first[0] != first[1], "each tab gets its own id")
        let second = table.update(["b", "a", "c"])
        suite.expect(second[0] == first[1] && second[1] == first[0] && !first.contains(second[2]),
                     "tabs keep their id when reordered, and a new tab gets a new one")
        _ = table.update(["b", "c"])
        let reopened = table.update(["a", "b", "c"])
        suite.expect(reopened[0] != first[0] && reopened[1] == first[1] && reopened[2] == second[2],
                     "an element that comes back after leaving a scan never gets its old id back")
        suite.expect(table.update(["x", "x"]).count == 2 && table.count == 1, "a repeated key maps to one id")
        table.removeAll()
        suite.expect(!table.update(["b"]).contains(first[1]), "ids are never reused after a reset")
    }

    private static func tab(_ id: String, title: String = "Tab", audible: Bool = true, volume: Double? = nil,
                            at date: Date = Date(timeIntervalSince1970: 0)) -> SafariAudioTab {
        SafariAudioTab(id: id, title: title, webContentPID: nil, windowIndex: 1, tabIndex: 1,
                       isSingleTabWindow: false, isActive: false, isAudible: audible, isMuted: false,
                       volume: volume, isPaused: nil, mediaTitle: nil, mediaArtist: nil, lastAudibleAt: date)
    }

    private static func merging(_ suite: TestSuite) {
        let start = Date(timeIntervalSince1970: 1_000)
        let later = start.addingTimeInterval(5)
        var playing = tab("t1", volume: 0.4, at: start)
        playing.mediaTitle = "Song"
        let previous = [playing, tab("t2", volume: 0.8, at: start)]
        let scanned = [tab("t1", title: "Renamed", audible: false, at: later), tab("t3", at: later)]
        let merged = SafariTabAudioSupport.merge(previous: previous, scanned: scanned, now: later)

        suite.expect(merged.map(\.id) == ["t1", "t3"], "closed tabs leave and new tabs join in scan order")
        suite.expectClose(merged[0].volume ?? -1, 0.4, "a tab keeps its volume across scans that cannot read it")
        suite.expect(merged[0].mediaTitle == "Song" && merged[0].title == "Renamed",
                     "media info is kept while the tab title follows the scan")
        suite.expect(merged[0].lastAudibleAt == start, "a silent tab keeps the time it was last heard")
        suite.expect(merged[1].volume == nil && merged[1].lastAudibleAt == later, "a new tab starts with no saved state")

        let readVolume = SafariTabAudioSupport.merge(previous: previous, scanned: [tab("t1", volume: 0.1, at: later)],
                                                     now: later)
        suite.expectClose(readVolume[0].volume ?? -1, 0.1, "a volume read from the page replaces the kept one")
        suite.expect(readVolume[0].lastAudibleAt == later, "an audible tab is stamped with the scan time")

        // The scanner forgets an element that left; the same element coming
        // back is a new tab with a new id, so the merge cannot hand it the
        // closed tab's volume.
        var table = SafariTabIdentityTable<Int>()
        let opened = table.update([1, 2])
        let before = [tab(opened[0], volume: 0.2), tab(opened[1], volume: 0.9)]
        _ = table.update([2])
        let reused = table.update([1, 2])
        let after = SafariTabAudioSupport.merge(previous: before, scanned: [tab(reused[0]), tab(reused[1])], now: later)
        suite.expect(after[0].id != opened[0] && after[0].volume == nil,
                     "a closed tab's id and volume never come back on another tab")
        suite.expectClose(after[1].volume ?? -1, 0.9, "the tab that stayed keeps its volume")
    }

    private static func scheduling(_ suite: TestSuite) {
        let interval = SafariTabAudioSupport.scanInterval
        suite.expect(interval(false, true, true, true, true) == nil, "nothing is scanned while the setting is off")
        suite.expect(interval(true, false, true, true, true) == nil, "nothing is scanned while Safari is closed")
        suite.expect(interval(true, true, true, false, true) == 1, "a visible list refreshes every second")
        suite.expect(interval(true, true, true, true, false) == 5, "a hidden list refreshes every five seconds")
        suite.expect(interval(true, true, true, false, false) == 1, "a hidden view with no tab listed yet still scans every second")
        suite.expect(interval(true, true, false, false, true) == nil, "a silent Safari is not scanned")
        suite.expect(interval(true, true, false, true, true) == 5, "muted tabs keep a slow scan while Safari is silent")

        let now = Date(timeIntervalSince1970: 10_000)
        suite.expect(SafariTabAudioSupport.isListed(hasSoundButton: true, audioRunning: true, mutedHere: false,
                                                    pausedHereAt: nil, now: now),
                     "a tab with a speaker is listed while Safari plays")
        suite.expect(!SafariTabAudioSupport.isListed(hasSoundButton: true, audioRunning: false, mutedHere: false,
                                                     pausedHereAt: nil, now: now),
                     "a speaker alone is not enough once Safari is silent")
        suite.expect(SafariTabAudioSupport.isListed(hasSoundButton: false, audioRunning: false, mutedHere: false,
                                                    pausedHereAt: nil, listedAt: now.addingTimeInterval(-9), now: now),
                     "a tab whose speaker just disappeared stays listed for a moment")
        suite.expect(!SafariTabAudioSupport.isListed(hasSoundButton: false, audioRunning: false, mutedHere: false,
                                                     pausedHereAt: nil, listedAt: now.addingTimeInterval(-11), now: now),
                     "a tab without a speaker leaves once the grace is over")
        suite.expect(SafariTabAudioSupport.isListed(hasSoundButton: false, audioRunning: false, mutedHere: true,
                                                    pausedHereAt: nil, now: now),
                     "a tab muted from here stays listed")
        suite.expect(SafariTabAudioSupport.isListed(hasSoundButton: false, audioRunning: false, mutedHere: false,
                                                    pausedHereAt: now.addingTimeInterval(-60), now: now)
                     && !SafariTabAudioSupport.isListed(hasSoundButton: false, audioRunning: false, mutedHere: false,
                                                        pausedHereAt: now.addingTimeInterval(-3_600), now: now),
                     "a tab paused from here stays listed for a while, then leaves")
    }

    private static func scriptFailures(_ suite: TestSuite) {
        suite.expect(SafariTabAudioSupport.scriptFailure(errorNumber: -1743) == .automationDenied,
                     "-1743 is a refused Automation permission")
        suite.expect(SafariTabAudioSupport.scriptFailure(errorNumber: -1744) == .automationUndetermined,
                     "-1744 is an Automation permission not asked yet")
        suite.expect(SafariTabAudioSupport.scriptFailure(errorNumber: -1712) == .transient
                     && SafariTabAudioSupport.scriptFailure(errorNumber: -600) == .transient
                     && SafariTabAudioSupport.scriptFailure(errorNumber: -1728) == .transient,
                     "timeouts, a quit Safari and a moved tab are not mistaken for a setting")
        suite.expect(SafariTabAudioSupport.scriptFailure(errorNumber: 8) == .javaScriptDisabled,
                     "any other refusal means page scripts from Apple Events are off")
    }

    private static func pageScripts(_ suite: TestSuite) {
        let format = SafariTabAudioSupport.javaScriptNumber
        suite.expect(format(0.5) == "0.5000" && format(1) == "1.0000" && format(0) == "0.0000",
                     "volumes are written as plain decimals")
        suite.expect(format(1.7) == "1.0000" && format(-0.2) == "0.0000", "volumes are clamped to 0...1")
        suite.expect(format(.nan) == "1.0000" && format(.infinity) == "1.0000" && format(-.infinity) == "0.0000",
                     "non-finite volumes never reach a page")

        // A comma-decimal locale must not change the script.
        let previousLocale = setlocale(LC_NUMERIC, nil).map { String(cString: $0) }
        setlocale(LC_NUMERIC, "fr_FR.UTF-8")
        let underFrench = format(0.25)
        let script = SafariTabAudioSupport.setVolumeScript(0.25)
        if let previousLocale { setlocale(LC_NUMERIC, previousLocale) }
        suite.expect(underFrench == "0.2500" && !underFrench.contains(","), "a French locale never gives a decimal comma")
        suite.expect(script.contains("var v=0.2500;"), "the volume script carries the formatted number")

        let scripts = [SafariTabAudioSupport.readStateScript, SafariTabAudioSupport.setVolumeScript(0.3),
                       SafariTabAudioSupport.setMutedScript(true), SafariTabAudioSupport.setMutedScript(false),
                       SafariTabAudioSupport.togglePlayPauseScript]
        suite.expect(scripts.allSatisfy { $0.hasPrefix("(function(){try{") && $0.hasSuffix("}catch(x){return JSON.stringify({ok:false});}})()") },
                     "every page script catches everything and answers in JSON")
        suite.expect(scripts.allSatisfy { $0.contains("video,audio") }, "every script covers video and audio elements")
        suite.expect(SafariTabAudioSupport.setVolumeScript(0.3).contains("window.__vorssaintTabVolume=v")
                     && SafariTabAudioSupport.setVolumeScript(0.3).contains("addEventListener('play'"),
                     "the chosen volume is remembered for media that starts later")
        suite.expect(SafariTabAudioSupport.readStateScript.contains("mediaSession"), "the read script reports Media Session info")
    }

    private static func scriptReplies(_ suite: TestSuite) {
        let state = SafariTabAudioSupport.pageState(fromJSON:
            #"{"ok":true,"count":2,"volume":0.35,"muted":false,"playing":true,"title":" Song ","artist":null}"#)
        suite.expect(state?.mediaCount == 2 && state?.muted == false && state?.playing == true
                     && state?.mediaTitle == "Song" && state?.mediaArtist == nil,
                     "a page state reply is read and its text trimmed")
        suite.expectClose(state?.volume ?? -1, 0.35, "the page volume is read")
        let silent = SafariTabAudioSupport.pageState(fromJSON:
            #"{"ok":true,"count":0,"volume":null,"muted":false,"playing":false,"title":"","artist":""}"#)
        suite.expect(silent?.mediaCount == 0 && silent?.volume == nil && silent?.mediaTitle == nil,
                     "a page without media reports no volume and no title")
        suite.expect(SafariTabAudioSupport.pageState(fromJSON: #"{"ok":false}"#) == nil
                     && SafariTabAudioSupport.pageState(fromJSON: "missing value") == nil
                     && SafariTabAudioSupport.pageState(fromJSON: #"{"ok":true,"count":-1}"#) == nil,
                     "failed or malformed replies are ignored")
        let wild = SafariTabAudioSupport.pageState(fromJSON: #"{"ok":true,"count":1,"volume":7}"#)
        suite.expect(wild != nil && wild?.volume == nil, "an out-of-range page volume is dropped")
        suite.expect(SafariTabAudioSupport.actionSucceeded(#"{"ok":true,"count":1}"#)
                     && !SafariTabAudioSupport.actionSucceeded(#"{"ok":false}"#), "action replies report success")
        suite.expect(SafariTabAudioSupport.playingAfterToggle(#"{"ok":true,"playing":false}"#) == false
                     && SafariTabAudioSupport.playingAfterToggle(#"{"ok":false}"#) == nil,
                     "a toggle reply says what it left playing")
    }
}
