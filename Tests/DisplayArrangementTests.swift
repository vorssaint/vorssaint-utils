// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DisplayArrangementTests {
    static func run(_ suite: TestSuite) {
        let a = DisplayArrangementSupport.identity(vendor: 1, model: 2, serial: 100, name: "LG UltraFine")
        let b = DisplayArrangementSupport.identity(vendor: 1, model: 2, serial: 101, name: "LG UltraFine")
        suite.expect(a != b, "two identical monitors with different serials are different identities")

        let noSerial1 = DisplayArrangementSupport.identity(vendor: 0, model: 0, serial: 0, name: "AirPlay TV")
        let noSerial2 = DisplayArrangementSupport.identity(vendor: 0, model: 0, serial: 0, name: "AirPlay TV")
        suite.expect(noSerial1 == noSerial2, "two no-serial displays with the same name fall back to one identity")

        let newOnes = DisplayArrangementSupport.newlyConnected(previous: [a], current: [a, b])
        suite.expect(newOnes == [b], "newlyConnected is current minus previous")

        let quiet = DisplayArrangementSupport.parseQuietList(DisplayArrangementSupport.encodeQuietList([a.key, b.key]))
        suite.expect(quiet == [a.key, b.key], "quiet list round-trips through encode/parse")
        suite.expect(DisplayArrangementSupport.isQuiet(a, quietList: [a.key]), "a quiet-listed identity is quiet")
        suite.expect(!DisplayArrangementSupport.isQuiet(b, quietList: [a.key]), "an identity not on the list is not quiet")

        let main = DisplayArrangementSupport.ScreenInfo(id: a, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), isMirrored: false)
        let mirror = DisplayArrangementSupport.ScreenInfo(id: b, bounds: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isMirrored: true)
        suite.expect(DisplayArrangementSupport.visibleTiles([main, mirror]) == [main], "a mirrored display has no tile of its own")

        let tiles = DisplayArrangementSupport.layout([main], fitting: CGSize(width: 300, height: 200), padding: 10)
        suite.expect(tiles.count == 1 && tiles[0].frame.width <= 300 && tiles[0].frame.height <= 200,
                     "a single screen's tile fits inside the box")

        let smallScreen = DisplayArrangementSupport.ScreenInfo(id: a, bounds: CGRect(x: 0, y: 0, width: 100, height: 100), isMirrored: false)
        let scaledTiles = DisplayArrangementSupport.layout([smallScreen], fitting: CGSize(width: 300, height: 200), padding: 10)
        suite.expect(scaledTiles.count == 1 && scaledTiles[0].frame.width > 100,
                     "a small screen scales up to fit the available box")

        let unlaidOrigin = DisplayArrangementSupport.unlayout(
            tiles[0].frame.origin, screens: [main], fitting: CGSize(width: 300, height: 200), padding: 10)
        suite.expect(abs(unlaidOrigin.x - main.bounds.origin.x) < 0.001 && abs(unlaidOrigin.y - main.bounds.origin.y) < 0.001,
                     "unlayout inverts layout's scale/translate back to the screen's own origin")

        let secondary = DisplayArrangementSupport.ScreenInfo(id: b, bounds: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isMirrored: false)
        let multiTiles = DisplayArrangementSupport.layout([main, secondary], fitting: CGSize(width: 300, height: 200), padding: 10)
        guard let secondaryTile = multiTiles.first(where: { $0.id == b }) else {
            suite.expect(false, "layout produced a tile for the secondary screen")
            return
        }
        let unlaidSecondary = DisplayArrangementSupport.unlayout(
            secondaryTile.frame.origin, screens: [main, secondary], fitting: CGSize(width: 300, height: 200), padding: 10)
        suite.expect(abs(unlaidSecondary.x - secondary.bounds.origin.x) < 0.001 && abs(unlaidSecondary.y - secondary.bounds.origin.y) < 0.001,
                     "unlayout round-trips a second screen's tile back to its own screen-space origin")

        suite.expect(DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: true, expanded: false, currentModule: nil),
                     "a closed island always accepts the auto-open")
        suite.expect(DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: true, expanded: true, currentModule: .displays),
                     "a second connection while displays is already open folds in")
        suite.expect(!DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: true, expanded: true, currentModule: .mixer),
                     "an island open on something unrelated is not interrupted")
        suite.expect(!DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: false, expanded: false, currentModule: nil),
                     "an island that cannot accept interaction never auto-opens")

        suite.expect(DisplayArrangementSupport.countdownAction(duration: 6, hovering: false, dragging: false) == .schedule(6),
                     "idle with auto-dismiss on schedules the full duration")
        suite.expect(DisplayArrangementSupport.countdownAction(duration: 6, hovering: true, dragging: false) == .cancel,
                     "hovering cancels the countdown")
        suite.expect(DisplayArrangementSupport.countdownAction(duration: 6, hovering: false, dragging: true) == .cancel,
                     "dragging cancels the countdown")
        suite.expect(DisplayArrangementSupport.countdownAction(duration: 0, hovering: false, dragging: false) == nil,
                     "a duration of 0 means auto-dismiss is off")

        // Regression for the AppKit/CoreGraphics coordinate mismatch: the
        // service now feeds `layout`/`unlayout` CoreGraphics-space bounds
        // (origin top-left, y grows down), via `CGDisplayBounds` instead of
        // `NSScreen.frame`. A display physically above the main one has a
        // *smaller* y in that convention, and its tile must land above
        // (smaller y than) the main display's tile on the map too.
        let belowMain = DisplayArrangementSupport.ScreenInfo(
            id: a, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), isMirrored: false)
        let aboveMain = DisplayArrangementSupport.ScreenInfo(
            id: b, bounds: CGRect(x: 0, y: -1080, width: 1920, height: 1080), isMirrored: false)
        let verticalTiles = DisplayArrangementSupport.layout(
            [belowMain, aboveMain], fitting: CGSize(width: 300, height: 200), padding: 10)
        guard let belowTile = verticalTiles.first(where: { $0.id == a }),
              let aboveTile = verticalTiles.first(where: { $0.id == b }) else {
            suite.expect(false, "layout produced tiles for both screens")
            return
        }
        suite.expect(aboveTile.frame.minY < belowTile.frame.minY,
                     "a display physically above the main one draws above it on the map (smaller y), not below")

        // "Main screen" (the one with the menu bar) is whichever display
        // sits at CoreGraphics origin (0, 0) — not a separate flag to track,
        // just read off the live bounds `layout` already has.
        let mainScreen = DisplayArrangementSupport.ScreenInfo(
            id: a, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), isMirrored: false)
        let secondScreen = DisplayArrangementSupport.ScreenInfo(
            id: b, bounds: CGRect(x: 1512, y: 100, width: 1920, height: 1080), isMirrored: false)
        let mainTiles = DisplayArrangementSupport.layout(
            [mainScreen, secondScreen], fitting: CGSize(width: 300, height: 200), padding: 10)
        guard let markedMain = mainTiles.first(where: { $0.id == a }),
              let markedOther = mainTiles.first(where: { $0.id == b }) else {
            suite.expect(false, "layout produced tiles for both screens")
            return
        }
        suite.expect(markedMain.isMain && !markedOther.isMain,
                     "layout marks the tile whose screen origin is (0, 0) as the main screen")

        guard let shifted = DisplayArrangementSupport.originsSettingMain([mainScreen, secondScreen], mainID: b) else {
            suite.expect(false, "originsSettingMain found the requested display")
            return
        }
        suite.expect(shifted[b] == .zero,
                     "making a display main puts its new origin at (0, 0)")
        suite.expect(shifted[a] == CGPoint(x: -1512, y: -100),
                     "every other display shifts by the same amount, keeping their relative arrangement")

        suite.expect(DisplayArrangementSupport.originsSettingMain([mainScreen], mainID: b) == nil,
                     "asking to make an unknown display main finds nothing to shift")

        let nicknames = DisplayArrangementSupport.decodeNicknames(
            DisplayArrangementSupport.encodeNicknames([a.key: "Desk left", b.key: "Desk right"]))
        suite.expect(nicknames[a.key] == "Desk left" && nicknames[b.key] == "Desk right",
                     "nicknames round-trip through encode/decode")
        suite.expect(DisplayArrangementSupport.decodeNicknames(nil).isEmpty,
                     "no stored nicknames decodes to empty")

        let homeOffice = DisplayArrangementSupport.DisplayProfile(
            name: "Home Office", origins: [a.key: .zero, b.key: CGPoint(x: 1512, y: 0)])
        let profiles = DisplayArrangementSupport.decodeProfiles(
            DisplayArrangementSupport.encodeProfiles([homeOffice]))
        suite.expect(profiles == [homeOffice], "profiles round-trip through encode/decode")

        suite.expect(DisplayArrangementSupport.matchingProfile([homeOffice], connected: [a.key, b.key]) == homeOffice,
                     "a profile matches when its displays are exactly the ones connected")
        suite.expect(DisplayArrangementSupport.matchingProfile([homeOffice], connected: [a.key]) == nil,
                     "a profile does not match when one of its displays is missing")
        suite.expect(DisplayArrangementSupport.matchingProfile([homeOffice], connected: [a.key, b.key, "extra"]) == nil,
                     "a profile does not match when an extra display is connected")
    }
}
