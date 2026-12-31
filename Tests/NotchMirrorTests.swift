// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation

/// With the island on every display, each other display shows a copy of
/// what it shows closed. The copies' bodies come from production; displays,
/// windows, Spaces and preferences are controlled boundaries.
enum NotchMirrorContract {
    final class NSScreen: Equatable {
        static var screens: [NSScreen] = []
        static var screensHaveSeparateSpaces = true
        static var withMenuBar: NSScreen? { screens.first }
        let notchDisplayID: CGDirectDisplayID
        let frame: CGRect
        let notched: Bool
        init(_ id: CGDirectDisplayID, _ frame: CGRect, notched: Bool = false) {
            notchDisplayID = id
            self.frame = frame
            self.notched = notched
        }
        static func == (left: NSScreen, right: NSScreen) -> Bool { left === right }
    }
    enum NotchContentTransition { case none, replace }
    class PanelState {
        static let restingLevel = NotchPanel.restingLevel
        var visibilityDidChange: (() -> Void)?
        var orderedBelowWindow: Int?
        var handleScroll: ((NSEvent) -> Bool)?
        var presses = 0
        var opensOnPress = false

        var isVisible = false
        var sharingType = NSWindow.SharingType.readOnly
        var orders = 0
        var orderedBelow = 0
        var windowNumber = 1
        var frame = CGRect.zero
        var level = NSWindow.Level.normal
        var ignoresMouseEvents = false
        // AppKit raises a clicked panel before the control handles its press.
        func sendEvent(_ event: NSEvent) {
            guard event.type == .leftMouseDown else { return }
            presses += 1
            order(.above, relativeTo: 0)
            if opensOnPress { level = NotchPanel.normalLevel }
        }
        func orderBack(_ sender: Any?) { order(.below, relativeTo: 0) }
        func orderFrontRegardless() { isVisible = true; orders += 1 }
        func order(_ place: NSWindow.OrderingMode, relativeTo otherWindow: Int) {
            isVisible = true
            orders += 1
            if place == .below {
                orderedBelow += 1
                orderedBelowWindow = otherWindow
            } else {
                orderedBelowWindow = nil
            }
        }
    }
    final class Host {
        let panel = Panel()
        var presented: [(size: CGSize, geometry: NotchGeometry, animated: Bool, transition: NotchContentTransition)] = []
        let isAnimating = false
        let hidesWhenSettled = false
        func settle() {}
        func setMouseEventsIgnored(_ ignored: Bool) { panel.ignoresMouseEvents = ignored }
        var hides = 0, closes = 0
        var hideAnimations: [Bool] = [], reveals: [Bool] = []
        var outline: (enabled: Bool, color: NSColor)?
        var activationRect = CGRect.zero
        var activate: (() -> Void)?
        var settling = false
        var settled: [() -> Void] = []
        func present(size: CGSize, geometry: NotchGeometry, animated: Bool, transitionContent: NotchContentTransition,
                     revealFromHidden: Bool = false) {
            panel.frame = geometry.frame(for: size)
            presented.append((size, geometry, animated, transitionContent))
            reveals.append(revealFromHidden)
        }
        func hide(animated: Bool) { hides += 1; hideAnimations.append(animated); panel.isVisible = false }
        func close() { closes += 1; panel.isVisible = false }
        func setOutline(enabled: Bool, color: NSColor) { outline = (enabled, color) }
        func setRestingGlass(_ enabled: Bool) {}
        var hover: ((Bool) -> Void)?
        var pointerOver = false
        var pointerInside = false
        func setHoverHandler(_ handler: @escaping (Bool) -> Void) { hover = handler }
        func setPointerOver(_ over: Bool) { pointerOver = over }
        func containsHover(_ point: CGPoint) -> Bool { panel.isVisible && pointerInside }
        func setActivationArea(_ rect: CGRect, title: String, willPress: @escaping () -> Void, activate: @escaping () -> Void) {
            activationRect = rect
            self.activate = activate
        }
        func whenSettled(_ action: @escaping () -> Void) {
            if settling { settled.append(action) } else { action() }
        }
    }
    enum SpaceWindowBridge {
        static var fullscreen: Set<CGDirectDisplayID> = []
        struct Topology {
            func isFullscreen(on id: CGDirectDisplayID, separateSpaces: Bool) -> Bool { SpaceWindowBridge.fullscreen.contains(id) }
        }
        static func topology() -> Topology? { Topology() }
    }
    enum NotchAppFullscreen {
        static var covered: Set<CGDirectDisplayID> = []
        static func coveredDisplays() -> Set<CGDirectDisplayID> { covered }
    }

    class State {
        var showsOnAllDisplays = true, running = true, suspended = false
        var visitsPointerDisplay = false
        var visitingDisplayID: CGDirectDisplayID?
        var homeDisplayID: CGDirectDisplayID? = 1
        var homeSideRoom: CGFloat?
        var homeMenuSpaceGeneration = 0
        var windowHost: Host? = Host()
        var mirrorHeldForArrival: CGDirectDisplayID?
        var displayID: CGDirectDisplayID? = 1
        var mirrors: [CGDirectDisplayID: NotchMirror] = [:]
        var hostedStatusFrames: [CGDirectDisplayID: [CGRect]] = [:]
        var fullscreenDisplays: Set<CGDirectDisplayID> = []
        var fullscreenSpaceDisplays: Set<CGDirectDisplayID> = []
        var mirrorsHiddenByApp: Set<CGDirectDisplayID> = []
        var compactActivity: NotchCompactActivity?
        var compactCompanion: NotchCompactActivity?
        var idleContent = NotchIdleContent.none
        var mascotVisible = false
        func mascotShows(on geometry: NotchGeometry) -> Bool {
            mascotVisible && (geometry.floats || geometry.restingWingWidth > 0)
        }
        var expanded = false, peeking = false, canFollowPointer = true
        var hidesUntilHover = false, hiddenShowsActivity = false, coversMenus = true, showsInCaptures = true
        var outlineEnabled = false, hidesInFullscreen = false
        let openTitle = "Open"
        var opened = 0, collapses = 0, countdownOpenings = 0
        var moves: [CGDirectDisplayID] = []
        var made: [Host] = []

        /// A built-in display with a camera housing, or an external one with a capsule.
        func baseGeometry(for screen: NSScreen) -> NotchGeometry {
            NotchGeometry(screen: screen.frame, safeAreaTop: screen.notched ? 32 : 0,
                          cameraWidth: screen.notched ? 185 : 0, menuBarHeight: screen.notched ? 32 : 24,
                          silhouette: .capsule)
        }
        /// Each activity's capsule a fixed width wider than the bare one, so sizes are traceable.
        func capsuleStripSize(for activity: NotchCompactActivity, companion: NotchCompactActivity?,
                              geometry: NotchGeometry?) -> CGSize {
            let geometry = geometry!
            return CGSize(width: geometry.restingSize(showsContent: false).width + 40, height: geometry.stripHeight)
        }
        func compactGeometry(for activity: NotchCompactActivity?, companion: NotchCompactActivity?,
                             base: NotchGeometry?) -> NotchGeometry {
            base!.compactTimerGeometry(showsDownloads: false, wing: 60)
        }
        func makeMirror(geometry: NotchGeometry, size: CGSize) -> NotchMirror {
            let host = Host()
            made.append(host)
            return NotchMirror(host: host, model: NotchMirrorModel(geometry: geometry, size: size))
        }
        func collapse() { collapses += 1; expanded = false; peeking = false }
        func open() { opened += 1; expanded = true }
        func openCountdownEvent() { countdownOpenings += 1; expanded = true }
        func move(to screen: NSScreen) { displayID = screen.notchDisplayID; moves.append(screen.notchDisplayID) }
    }

    private static func adjacentPressOrdering(_ suite: TestSuite) {
        let panel = Panel()
        panel.setPresentationLevel(Panel.restingLevel)
        panel.orderFrontRegardless()
        guard let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [],
                                             timestamp: 1, windowNumber: 0, context: nil,
                                             eventNumber: 1, clickCount: 1, pressure: 1) else {
            suite.expect(false, "the adjacent click fixture creates a mouse press")
            return
        }
        panel.sendEvent(click)
        suite.expect(panel.presses == 1 && panel.orderedBelowWindow == 0,
                     "a click beside a status item leaves the resting panel behind it after AppKit raises the panel")
        panel.opensOnPress = true
        panel.sendEvent(click)
        suite.expect(panel.presses == 2 && panel.orderedBelowWindow == nil && panel.level == NotchPanel.normalLevel,
                     "when the same click opens the island, the open panel keeps its raised position")
    }

    static func run(_ suite: TestSuite) {
        adjacentPressOrdering(suite)
        defer {
            NSScreen.screens = []
            NSScreen.screensHaveSeparateSpaces = true
            SpaceWindowBridge.fullscreen = []
            NotchAppFullscreen.covered = []
        }
        let builtIn = NSScreen(1, CGRect(x: 0, y: 0, width: 1470, height: 956), notched: true)
        let external = NSScreen(2, CGRect(x: 1470, y: -86, width: 1920, height: 1080))
        NSScreen.screens = [builtIn, external]
        NSScreen.screensHaveSeparateSpaces = false

        let service = Service()
        service.syncMirrors()
        let capsule = service.mirrors[2]
        suite.expect(service.mirrors.count == 1 && service.mirrors[1] == nil && capsule?.model.shown == true
                     && capsule?.host.presented.count == 1 && capsule?.host.presented.first?.animated == false
                     && capsule?.host.panel.isVisible == true && capsule?.model.activity == nil,
                     "every display but the island's own shows a copy, at once")
        let external2 = service.baseGeometry(for: external)
        suite.expect(capsule?.model.geometry.floats == true && capsule?.model.geometry.screen == external.frame
                     && capsule?.model.size == external2.restingSize(showsContent: false)
                     && capsule?.host.activationRect == CGRect(origin: .zero, size: capsule?.model.size ?? .zero),
                     "a copy draws its own display's island, a capsule at rest there, and all of it takes a click")
        service.syncMirrors()
        suite.expect(capsule?.host.presented.count == 1 && service.made.count == 1,
                     "an island that changes nothing a copy shows leaves the copy as it is")

        NSScreen.screensHaveSeparateSpaces = true
        let hosted = Service()
        hosted.coversMenus = true
        hosted.syncMirrors()
        let copy = hosted.mirrors[2]!
        let target = copy.host.panel.frame
        suite.expect(copy.host.panel.level == NotchPanel.restingLevel && !copy.host.panel.ignoresMouseEvents,
                     "a resting mirror leaves native status items above it and keeps accepting uncovered clicks")
        hosted.hostedStatusFrames = [2: [target]]
        hosted.syncMirrors()
        suite.expect(!copy.model.shown && !copy.host.panel.isVisible,
                     "a hosted status item under a simulated mirror takes the original click")
        hosted.hostedStatusFrames = [1: [target]]
        hosted.syncMirrors()
        suite.expect(copy.model.shown && copy.host.panel.isVisible && !copy.host.panel.ignoresMouseEvents,
                     "moving the reported item to another display restores the same mirror")
        hosted.compactActivity = .timer
        hosted.syncMirrors()
        suite.expect(copy.host.panel.level == NotchPanel.normalLevel && !copy.host.panel.ignoresMouseEvents,
                     "an activity regains its interactive panel level on the mirrored display")
        NSScreen.screensHaveSeparateSpaces = false

        service.expanded = true
        capsule?.host.hover?(true)
        suite.expect(capsule?.host.pointerOver == true && service.windowHost?.pointerOver == false
                     && service.opened == 0 && service.collapses == 0 && service.moves.isEmpty,
                     "hovering a copy darkens only its glass while the island stays open on the other display")
        capsule?.host.hover?(false)
        suite.expect(capsule?.host.pointerOver == false, "leaving a copy restores its resting glass")
        service.expanded = false

        service.outlineEnabled = true
        service.compactActivity = .timer
        service.syncMirrors()
        suite.expect(capsule?.host.presented.count == 2 && capsule?.host.presented.last?.transition == .replace
                     && capsule?.host.presented.last?.animated == true
                     && capsule?.model.size.width == external2.restingSize(showsContent: false).width + 40
                     && capsule?.host.outline?.enabled == true && capsule?.host.outline?.color == .systemOrange,
                     "a timer starting reshapes each copy as the island does, in the timer's outline")

        let trading = Service()
        trading.syncMirrors()
        let kept = trading.mirrors[2]
        trading.windowHost?.panel.isVisible = true
        trading.mirrorHeldForArrival = 2
        trading.displayID = 2
        trading.syncMirrors()
        let underneath = trading.mirrors[1]
        suite.expect(kept?.model.shown == true && kept?.host.hides == 0
                     && underneath?.model.shown == true && underneath?.host.panel.orderedBelow == 1
                     && underneath?.host.panel.orderedBelowWindow == 0,
                     "while the island moves, the copy it is joining stays up and the one it leaves sits underneath")
        trading.mirrorHeldForArrival = nil
        trading.syncMirrors()
        suite.expect(kept?.model.shown == false && kept?.host.hides == 1 && underneath?.model.shown == true,
                     "the copy steps aside once the island has arrived on its display")
        let activeTrade = Service()
        activeTrade.compactActivity = .timer
        activeTrade.syncMirrors()
        activeTrade.windowHost?.panel.isVisible = true
        activeTrade.windowHost?.panel.windowNumber = 47
        activeTrade.mirrorHeldForArrival = 2
        activeTrade.displayID = 2
        activeTrade.syncMirrors()
        suite.expect(activeTrade.mirrors[1]?.host.panel.orderedBelow == 1
                     && activeTrade.mirrors[1]?.host.panel.orderedBelowWindow == 47,
                     "a copy showing activity trades below the live panel, without dropping behind the status bar")
        arrivalVisibilityContracts(suite)

        // The island follows the pointer to the external display.
        service.displayID = 2
        service.syncMirrors()
        let notch = service.mirrors[1]
        var builtInBase = service.baseGeometry(for: builtIn)
        builtInBase.compactSideRoom = NotchMenuBarLayout.sideRoom(screen: builtInBase.screen, cameraWidth: builtInBase.cameraWidth,
                                                                  barHeight: builtInBase.menuBarHeight, occupied: [])
        let strip = service.compactGeometry(for: .timer, companion: nil, base: builtInBase)
        suite.expect(capsule?.model.shown == false && capsule?.host.hides == 1 && capsule?.host.panel.isVisible == false
                     && notch?.model.shown == true && notch?.model.geometry.isNotched == true
                     && notch?.model.strip == strip && notch?.model.size == strip.compactActivitySize
                     && notch?.host.presented.last?.animated == false,
                     "the copy steps aside where the island arrives and one appears where it left, drawn for the camera")
        suite.expect(notch?.model.geometry.compactSideRoom == builtInBase.compactSideRoom,
                     "an island that may cover menus gives its copy the room of an empty bar")

        notch?.host.hover?(true)
        service.hidesUntilHover = true
        service.syncMirrors()
        notch?.host.hover?(true)
        suite.expect(notch?.host.pointerOver == false, "hiding a copy drops its hover and ignores a late entry")
        notch?.host.pointerInside = true
        suite.expect(notch?.model.shown == false && notch?.host.hides == 1,
                     "an island hidden until the pointer reaches it hides its copies too")
        service.hidesUntilHover = false
        service.syncMirrors()
        suite.expect(notch?.model.shown == true && notch?.host.pointerOver == true,
                     "a returning copy reflects a stationary pointer already over it")
        notch?.host.pointerInside = false
        notch?.host.hover?(false)

        service.hidesInFullscreen = true
        SpaceWindowBridge.fullscreen = [1]
        service.updateFullscreenDisplays()
        service.syncMirrors()
        suite.expect(service.fullscreenDisplays == [1] && notch?.model.shown == false && notch?.host.hides == 2,
                     "a copy leaves a display in full screen when the island hides there")
        service.hidesInFullscreen = false
        service.updateFullscreenDisplays()
        suite.expect(service.fullscreenDisplays.isEmpty, "only the choice to hide in full screen reads Spaces")
        service.syncMirrors()
        suite.expect(notch?.model.shown == true && notch?.host.presented.last?.animated == false
                     && notch?.host.hideAnimations.last == false && notch?.host.reveals.last == false,
                     "a full-screen Space hides and shows the copy at once")

        // An app's own full screen eases the copy away and back.
        service.hidesInFullscreen = true
        SpaceWindowBridge.fullscreen = []
        NotchAppFullscreen.covered = [1]
        service.updateFullscreenDisplays()
        service.syncMirrors()
        suite.expect(service.fullscreenDisplays == [1] && service.fullscreenSpaceDisplays.isEmpty
                     && notch?.model.shown == false && notch?.host.hideAnimations.last == true,
                     "an app's own full screen hides the copy with the usual animation")
        NotchAppFullscreen.covered = []
        service.updateFullscreenDisplays()
        service.syncMirrors()
        suite.expect(notch?.model.shown == true && notch?.host.presented.last?.animated == true
                     && notch?.host.reveals.last == true && service.mirrorsHiddenByApp.isEmpty,
                     "leaving an app's own full screen reveals the copy with the usual animation")
        NotchAppFullscreen.covered = [1]
        service.updateFullscreenDisplays()
        service.syncMirrors()
        SpaceWindowBridge.fullscreen = [1]
        NotchAppFullscreen.covered = []
        service.updateFullscreenDisplays()
        service.syncMirrors()
        suite.expect(notch?.model.shown == false && !service.mirrorsHiddenByApp.contains(1),
                     "a Space taking over an app's full screen leaves the copy hidden")
        SpaceWindowBridge.fullscreen = []
        service.updateFullscreenDisplays()
        service.syncMirrors()
        suite.expect(notch?.model.shown == true && notch?.host.presented.last?.animated == false
                     && notch?.host.reveals.last == false,
                     "full screen last held by a Space ends at once")
        SpaceWindowBridge.fullscreen = [1]
        service.updateFullscreenDisplays()
        service.syncMirrors()
        let hidesBySpace = notch?.host.hides
        SpaceWindowBridge.fullscreen = []
        NotchAppFullscreen.covered = [1]
        service.updateFullscreenDisplays()
        service.syncMirrors()
        suite.expect(notch?.model.shown == false && notch?.host.hides == hidesBySpace
                     && service.mirrorsHiddenByApp == [1],
                     "an app taking over a Space's full screen updates the hidden copy's reason without hiding it again")
        NotchAppFullscreen.covered = []
        service.updateFullscreenDisplays()
        service.syncMirrors()
        suite.expect(notch?.model.shown == true && notch?.host.presented.last?.animated == true
                     && notch?.host.reveals.last == true && service.mirrorsHiddenByApp.isEmpty,
                     "full screen last held by an app reveals the copy with motion even when a Space hid it first")
        service.hidesInFullscreen = false
        service.updateFullscreenDisplays()

        // Set to show activity, a hidden island's copies draw the activity it
        // shows, and go with it once nothing runs.
        service.hidesUntilHover = true
        service.syncMirrors()
        service.hiddenShowsActivity = true
        service.syncMirrors()
        suite.expect(notch?.model.shown == true && notch?.model.activity == .timer && notch?.host.panel.isVisible == true,
                     "copies of a hidden island set to show activity draw the activity it shows")
        service.compactActivity = nil
        service.syncMirrors()
        suite.expect(notch?.model.shown == false, "the copies of a hidden island go once its activity ends")
        service.compactActivity = .timer
        service.hiddenShowsActivity = false
        service.hidesUntilHover = false
        service.syncMirrors()

        // Displays with their own menu bars and menus the island must not cover.
        NSScreen.screensHaveSeparateSpaces = true
        service.coversMenus = false
        service.displayID = 1
        service.syncMirrors()
        suite.expect(service.mirrors[2]?.model.shown == false,
                     "a capsule never covers menus it cannot measure on another display")
        service.displayID = 2
        service.syncMirrors()
        suite.expect(service.mirrors[1]?.model.shown == true && service.mirrors[1]?.model.geometry.compactSideRoom == nil,
                     "a copy on a camera keeps the camera covered without wings")
        service.coversMenus = true
        NSScreen.screensHaveSeparateSpaces = false

        // The companion rests in each copy too, beside that display's camera.
        service.displayID = 2
        service.compactActivity = nil
        service.mascotVisible = true
        service.syncMirrors()
        suite.expect(service.mirrors[1]?.model.size == service.mirrors[1]?.model.geometry.collapsed
                     && (service.mirrors[1]?.model.size.width ?? 0) > builtInBase.cameraWidth,
                     "a copy beside a camera opens its wings for the resting companion")
        service.mascotVisible = false
        service.syncMirrors()

        // A click on a copy brings the island there, open, closing it where it was.
        service.displayID = 2
        service.expanded = true
        service.syncMirrors()
        service.mirrors[1]?.host.activate?()
        suite.expect(service.collapses == 1 && service.moves == [1] && service.displayID == 1 && service.opened == 1,
                     "clicking a copy closes the island, moves it to that display and opens it there")
        let opened = service.opened
        service.canFollowPointer = false
        service.mirrors[2]?.host.activate?()
        service.canFollowPointer = true
        suite.expect(service.opened == opened, "a notice or a drag keeps the island where it is")
        service.compactActivity = .calendar
        service.mirrors[2]?.host.activate?()
        service.compactActivity = nil
        suite.expect(service.countdownOpenings == 1 && service.opened == opened,
                     "clicking a copy of an event countdown opens on its event")

        // Unplugging a display closes its copy; leaving the choice closes them all.
        service.displayID = 1
        service.syncMirrors()
        let unplugged = service.mirrors[2]?.host
        NSScreen.screens = [builtIn]
        service.syncMirrors()
        suite.expect(service.mirrors[2] == nil && unplugged?.closes == 1, "a display that goes away takes its copy along")
        NSScreen.screens = [builtIn, external]
        service.syncMirrors()
        let hosts = service.mirrors.values.map(\.host)
        service.showsOnAllDisplays = false
        service.syncMirrors()
        suite.expect(service.mirrors.isEmpty && !hosts.isEmpty && hosts.allSatisfy { $0.closes == 1 },
                     "choosing one display closes every copy")
        service.showsOnAllDisplays = true
        service.showsInCaptures = false
        service.syncMirrors()
        suite.expect(!service.mirrors.isEmpty && service.mirrors.values.allSatisfy { $0.host.panel.sharingType == .none },
                     "copies stay out of screenshots with the island")
        service.running = false
        service.syncMirrors()
        suite.expect(service.mirrors.isEmpty, "a stopped island leaves no copies")

        let model = NotchMirrorModel(geometry: external2, size: CGSize(width: 100, height: 24))
        suite.expect(!model.update(geometry: external2, strip: external2, size: CGSize(width: 100, height: 24), activity: nil)
                     && model.update(geometry: external2, strip: external2, size: CGSize(width: 120, height: 24), activity: nil)
                     && model.update(geometry: external2, strip: external2, size: CGSize(width: 120, height: 24), activity: .music)
                     && model.activity == .music,
                     "a copy is only redrawn when what it shows changes")
        visitContracts(suite)
    }

    /// Opening at the pointer, the island visits another display only while
    /// it is open, and the display it rests on shows its copy meanwhile.
    private static func visitContracts(_ suite: TestSuite) {
        let builtIn = NSScreen(1, CGRect(x: 0, y: 0, width: 1470, height: 956), notched: true)
        let external = NSScreen(2, CGRect(x: 1470, y: -86, width: 1920, height: 1080))
        let third = NSScreen(3, CGRect(x: -1920, y: 0, width: 1920, height: 1080))
        NSScreen.screens = [builtIn, external, third]
        NSScreen.screensHaveSeparateSpaces = false
        let service = Service()
        service.showsOnAllDisplays = false
        service.visitsPointerDisplay = true
        service.syncMirrors()
        suite.expect(!service.mirrors.values.contains { $0.model.shown },
                     "an island resting on its own display leaves the other displays empty")

        // Opening on the external display: the copy goes up before the island leaves.
        service.homeSideRoom = 120
        service.visitingDisplayID = 2
        service.syncMirrors()
        let home = service.mirrors[1]
        suite.expect(home?.model.shown == true && home?.host.panel.isVisible == true
                     && home?.model.geometry.isNotched == true && home?.model.geometry.compactSideRoom == 120
                     && service.mirrors[2]?.model.shown != true && service.mirrors[3]?.model.shown != true,
                     "the display the island rests on shows its closed copy, with the room it had, and no other display does")
        service.displayID = 2
        service.syncMirrors()
        suite.expect(home?.model.shown == true && home?.host.presented.count == 1
                     && service.mirrors[2]?.model.shown != true && service.mirrors[3]?.model.shown != true,
                     "the visited display gets no copy, and the copy at home stays as it was")

        // Another app's menus at home, measured during the visit, reshape the copy.
        service.homeMenuSpaceGeneration = 2
        service.applyHomeMenuSpace(300, generation: 1)
        suite.expect(home?.model.geometry.compactSideRoom == 120 && home?.host.presented.count == 1,
                     "a measurement overtaken by a newer one leaves the copy alone")
        service.applyHomeMenuSpace(nil, generation: 2)
        suite.expect(home?.model.shown == true && home?.model.geometry.compactSideRoom == nil
                     && home?.host.presented.count == 2,
                     "menus that leave no room at home take the copy's wings, leaving the camera covered")
        service.applyHomeMenuSpace(120, generation: 2)
        suite.expect(home?.model.geometry.compactSideRoom == 120, "room coming back at home restores the copy's wings")

        // A click on the copy brings the island home and opens it there at once.
        service.expanded = true
        home?.host.activate?()
        suite.expect(service.collapses == 1 && service.opened == 1 && service.moves.isEmpty,
                     "clicking the copy closes the visiting island and opens it where it rests")

        // Closed, the island goes home out of sight; the copy waits for it.
        service.visitingDisplayID = nil
        service.mirrorHeldForArrival = 1
        service.displayID = 1
        service.syncMirrors()
        suite.expect(home?.model.shown == true && home?.host.hides == 0,
                     "the copy stays until the returning island is drawn over it")
        service.mirrorHeldForArrival = nil
        service.syncMirrors()
        suite.expect(home?.model.shown == false && home?.host.hides == 1
                     && !service.mirrors.values.contains { $0.model.shown },
                     "the copy steps aside once the island is back, leaving no island on the visited display")

        let hosts = service.mirrors.values.map(\.host)
        service.visitsPointerDisplay = false
        service.syncMirrors()
        suite.expect(service.mirrors.isEmpty && hosts.allSatisfy { $0.closes == 1 },
                     "leaving the choice closes the copy kept for visits")
    }

    /// A pending arrival may retain an eligible copy, but cannot overrule the
    /// same visibility policy that ordinarily removes that display's island.
    private static func arrivalVisibilityContracts(_ suite: TestSuite) {
        let separateSpaces = NSScreen.screensHaveSeparateSpaces
        defer {
            NSScreen.screensHaveSeparateSpaces = separateSpaces
            SpaceWindowBridge.fullscreen = []
            NotchAppFullscreen.covered = []
        }
        func arriving(activity: NotchCompactActivity? = nil) -> Service {
            let service = Service()
            service.compactActivity = activity
            service.syncMirrors()
            service.displayID = 2
            service.mirrorHeldForArrival = 2
            return service
        }

        let allowed = arriving()
        let allowedCopy = allowed.mirrors[2]!
        allowed.syncMirrors()
        suite.expect(allowedCopy.model.shown && allowedCopy.host.panel.isVisible
                     && allowedCopy.host.presented.count == 1 && allowedCopy.host.hides == 0,
                     "holding an eligible arrival leaves its already drawn copy untouched")

        for appFullscreen in [false, true] {
            let fullscreen = arriving()
            let copy = fullscreen.mirrors[2]!
            fullscreen.hidesInFullscreen = true
            if appFullscreen { NotchAppFullscreen.covered = [2] }
            else { SpaceWindowBridge.fullscreen = [2] }
            fullscreen.updateFullscreenDisplays()
            fullscreen.syncMirrors()
            suite.expect(fullscreen.fullscreenDisplays.contains(2) && !copy.model.shown
                         && !copy.host.panel.isVisible && copy.host.hides == 1,
                         "a held arrival still hides for \(appFullscreen ? "an application's" : "a Space's") full screen")
            SpaceWindowBridge.fullscreen = []
            NotchAppFullscreen.covered = []
        }

        let hidden = arriving()
        let hiddenCopy = hidden.mirrors[2]!
        hidden.hidesUntilHover = true
        hidden.syncMirrors()
        suite.expect(!hiddenCopy.model.shown && !hiddenCopy.host.panel.isVisible && hiddenCopy.host.hides == 1,
                     "hide-until-hover removes a held copy when it has no activity to keep visible")

        let active = arriving(activity: .music)
        let activeCopy = active.mirrors[2]!
        active.hidesUntilHover = true
        active.hiddenShowsActivity = true
        active.syncMirrors()
        suite.expect(activeCopy.model.shown && activeCopy.host.panel.isVisible && activeCopy.host.hides == 0,
                     "hide-until-hover still permits a held copy of an activity configured to remain visible")
        active.compactActivity = nil
        active.syncMirrors()
        suite.expect(!activeCopy.model.shown && activeCopy.host.hides == 1,
                     "an activity ending removes its held copy even before the live island arrives")

        let noRoom = arriving()
        let coveredMenus = noRoom.mirrors[2]!
        NSScreen.screensHaveSeparateSpaces = true
        noRoom.coversMenus = false
        noRoom.syncMirrors()
        suite.expect(!coveredMenus.model.shown && !coveredMenus.host.panel.isVisible && coveredMenus.host.hides == 1,
                     "a held capsule gives way when its display gains menus the island cannot cover")

        let camera = Service()
        camera.displayID = 2
        camera.coversMenus = false
        camera.syncMirrors()
        let cameraCopy = camera.mirrors[1]!
        camera.displayID = 1
        camera.mirrorHeldForArrival = 1
        camera.syncMirrors()
        suite.expect(cameraCopy.model.shown && cameraCopy.model.geometry.compactSideRoom == nil
                     && cameraCopy.host.hides == 0,
                     "a held physical camera remains covered even when the menus leave no room for wings")
    }
}
