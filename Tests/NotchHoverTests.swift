// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Exercises the production hover handler with a controlled clock and pointer.
/// No input is posted and the user's preferences are never read or changed.
enum NotchHoverTests {
    typealias DispatchQueue = NotchScreenRefreshContract.DispatchQueue
    final class NSEvent {
        typealias EventTypeMask = AppKit.NSEvent.EventTypeMask
        static var mouseLocation = CGPoint.zero
        static var global: [Int: (NSEvent) -> Void] = [:]
        static var local: [Int: (NSEvent) -> NSEvent?] = [:]
        static var nextID = 0
        static func addGlobalMonitorForEvents(matching: EventTypeMask, handler: @escaping (NSEvent) -> Void) -> Any? {
            nextID += 1; global[nextID] = handler; return nextID
        }
        static func addLocalMonitorForEvents(matching: EventTypeMask, handler: @escaping (NSEvent) -> NSEvent?) -> Any? {
            nextID += 1; local[nextID] = handler; return nextID
        }
        static func removeMonitor(_ token: Any) { global[token as! Int] = nil; local[token as! Int] = nil }
    }
    enum UserDefaults {
        static var standard = Preferences()
        struct Preferences {
            var enabled = true, expands = true, hides = false, fullscreenHover = false, closeAfterClick = false
            var delay = NotchSupport.defaultHoverDelay
            var closeDelay = NotchSupport.defaultCloseDelay
            func bool(forKey key: String) -> Bool {
                switch key {
                case DefaultsKey.notchHideUntilHover: return hides
                case DefaultsKey.notchOpenOnHover: return enabled
                case DefaultsKey.notchHoverInFullscreen: return fullscreenHover
                case DefaultsKey.notchCloseOnPointerExit: return closeAfterClick
                default: return expands
                }
            }
            func double(forKey key: String) -> Double { delay }
        }
    }
    enum AssistiveKeyboard {
        static var active = false
        static func ownsCocoaPoint(_ point: CGPoint) -> Bool { active }
    }
    final class NSWorkspace {
        static let shared = NSWorkspace()
        var accessibilityDisplayShouldReduceMotion = false
    }
    final class Host {
        var visible = true
        var rect = CGRect.zero
        /// The floating controls' hover rects on screen, margin included.
        var controls: [CGRect] = []
        var departsContent = true
        func finishDeparture() { departsContent = false }
        var isConcealedForMissionControl = false
        var revealChecks = 0
        func blocksHoverReveal() -> Bool {
            revealChecks += 1
            return isConcealedForMissionControl
        }
        func containsHover(_ point: CGPoint) -> Bool {
            visible && !isConcealedForMissionControl && (CGRect(origin: .zero, size: rect.size)
                .contains(CGPoint(x: point.x - rect.minX, y: rect.maxY - point.y)) || controls.contains { $0.contains(point) })
        }
    }
    enum NotchContentTransition { case none, reveal, dismiss, depart, replace }
    enum NotchMusicService {
        static let shared = Reader()
        final class Reader {
            enum Command { case toggle }
            var playback: NotchPlayback?
            /// Whether the player takes a command now, and whether one is still on its way.
            var performs = true, commandPending = false, accepts = true
            var sent: [NotchPlaybackContext?] = []
            func canPerform(_ command: Command) -> Bool { performs && playback?.commandContext != nil }
            func send(_ command: Command, context: NotchPlaybackContext?) -> Bool { sent.append(context); return accepts }
            func reset() { performs = true; commandPending = false; accepts = true; sent = [] }
        }
    }
    /// The strip's track by title; the real snapshot also holds its cover and geometry.
    struct NotchCompactMusicSnapshot: Equatable {
        let title: String
        var playback: NotchPlayback {
            NotchPlayback(track: RadialNowPlayingSnapshot(title: title, artist: "Artist", album: nil, artworkData: nil,
                                                          appBundleIdentifier: "org.example.player", appPID: 42),
                          isPlaying: false, elapsed: 0, duration: 200, rate: 0, sampledAt: Date(), canSeek: false)
        }
    }
    class State {
        var noticeFitsInPlace = false
        func schedulePointerFollow() {}
        /// Moving to another display has its own contract (NotchNoticeDisplayTests);
        /// this fixture has a single display, so nothing moves.
        func moveForNotice(_ event: NotchEvent) {}
        /// Set when a notice took the island away from a full-screen display.
        var noticeVisitOrigin: CGDirectDisplayID?
        var hiddenInFullscreen = false
        var fullscreenCompact: Bool { hiddenInFullscreen && !expanded && !peeking }
        var showsSystemFeedback = true, routesNotices = true, routesShelf = true, revealsShelfDrag = true
        /// Hidden until hover and set to show activity, as Settings has it.
        var hiddenShowsActivity = false
        var running = true, suspended = false, inside = false, hoverEmphasized = false
        var pinned = false, heldDrag = false, keepsWorkingSurface = false
        var expanded = false, peeking = false, dragPlaceholder = false, openedByHover = false
        var captureControls: Bool?, notice: NotchNotice?
        var noticeExpanded = false
        var noticeWork: DispatchWorkItem?
        var departingNotice: NotchNotice?
        var departureWork: DispatchWorkItem?
        var trackWork: DispatchWorkItem?
        var awaitsTrackNotice = false
        var presentedMusic: NotchCompactMusicSnapshot?
        var heldMusic: NotchCompactMusicSnapshot?
        var musicStripPointer: NotchMusicStripPart?
        var calendarJoinHovered = false
        var musicStripNamed = false
        var musicStripRequest: Bool?
        var musicStripHeldSong: NotchPlaybackContext?
        var musicStripHeldMusic: NotchCompactMusicSnapshot?
        var musicTitleWork: DispatchWorkItem?
        var capsuleMusicTitleShown = false
        static let musicTitleDuration: TimeInterval = 4
        var musicNamingWork: DispatchWorkItem?
        var musicRequestWork: DispatchWorkItem?
        var musicStripFitsInPlace = false
        var openedActivities: [NotchModule] = []
        func openActivity(_ module: NotchModule) { openedActivities.append(module) }
        var compactMusicIsVisible: Bool {
            !fullscreenCompact && !expanded && !peeking && !dragPlaceholder && notice == nil && captureControls == nil
                && compactActivity == .music
        }
        var capsuleMusicRefreshes = 0
        func refreshCapsuleMusic() { capsuleMusicRefreshes += 1 }
        var compactActivity: NotchCompactActivity?
        var compactActivities: [NotchCompactActivity] = []
        var activityPickerMenuOpen = false
        var hoverState = NotchHoverState()
        var hiddenHoverMonitors: [Any] = []
        var hoverExitMonitors: [Any] = []
        var hoverWork: DispatchWorkItem?
        /// Set while a menu bar item occupies the resting island's footprint.
        var statusItemOverlap = false
        var menuItemAtPointer = false
        func restingMenuItemOwnsPoint(_ point: CGPoint) -> Bool { menuItemAtPointer }
        func startStatusItemOverlapMonitoring() {}
        func stopStatusItemOverlapMonitoring() {}
        var statusItemOverlapUpdates = 0
        func updateStatusItemOverlap() { statusItemOverlapUpdates += 1 }
        var shelfDragExitWork: DispatchWorkItem?
        var captureHover: ((Bool) -> Void)?
        func updateCaptureControlsHover(wasInside: Bool) {}
        func updateCaptureControlsClickThrough() {}
        var childWindowFrames: [CGRect] = []
        func pointerOverChildWindow(_ point: CGPoint) -> Bool { childWindowFrames.contains { $0.contains(point) } }
        var windowHost: Host? = Host()
        var geometry = NotchGeometry(screen: CGRect(x: -1920, y: 900, width: 1920, height: 1080),
                                     safeAreaTop: 0, cameraWidth: 0, menuBarHeight: 22, compactSideRoom: 64)
        var compactActivityGeometry: NotchGeometry { geometry.compactMusicGeometry }
        var surfaceSize: CGSize {
            if fullscreenCompact { return geometry.restingSize(showsContent: false) }
            if let notice {
                guard noticeExpanded else { return geometry.noticeSize(wings: notice.wings(in: geometry)) }
                return geometry.notificationPreviewSize(minimumWidth: notice.minimumPreviewWidth,
                                                        contentHeight: notice.previewContentHeight)
            }
            if expanded { return geometry.expanded }
            if peeking { return geometry.peek }
            let resting = compactActivity == nil ? geometry.collapsed : compactActivityGeometry.compactActivitySize
            return hoverEmphasized ? NotchHoverEmphasis.size(from: resting, geometry: geometry) : resting
        }
        var openings = 0, closures = 0, feedbacks = 0
        var requestedModule: NotchModule?
        func open(_ module: NotchModule? = nil, takeFocus: Bool) {
            requestedModule = module
            openings += 1; expanded = true; openedByHover = !takeFocus
            hoverState.open(); hoverWork?.cancel(); hoverWork = nil
            updateBounds()
        }
        func collapse() {
            // The production collapse refuses while a drag holds the island.
            guard !heldDrag else { return }
            closures += 1; expanded = false; peeking = false; openedByHover = false
            hoverState.close(pointerInside: windowHost?.containsHover(NSEvent.mouseLocation) == true)
            hoverWork?.cancel(); hoverWork = nil
            updateBounds()
        }
        func mutatePresentation(transitionContent: NotchContentTransition = .none, _ change: () -> Void) {
            presentationMutations += 1; change(); updateBounds()
        }
        var refreshes = 0, presentationMutations = 0, menuSpaceSyncs = 0
        func refreshPresentation() { refreshes += 1; updateBounds() }
        func mascotNoticeBridgeStart(for incoming: NotchNotice) -> CGFloat? { nil }
        func bridgeMascotIntoNotice(_ shown: NotchNotice, from: CGFloat) {}
        func mascotNoticeBridgeBackStart(from ending: NotchNotice?) -> CGFloat? { nil }
        func bridgeMascotHome(from: CGFloat) {}
        func syncMenuSpaceMonitoring() { menuSpaceSyncs += 1 }
        func provideHapticFeedback() { feedbacks += 1 }
        func updateBounds() {
            var presented = geometry
            if let notice, !noticeExpanded, !geometry.floats, !fullscreenCompact, !expanded, !dragPlaceholder, captureControls == nil {
                presented.surfaceShift = geometry.noticeShift(notice.wings(in: geometry))
            }
            windowHost?.rect = presented.frame(for: surfaceSize)
        }
    }

    static func run(_ suite: TestSuite) {
        func expect(_ condition: Bool, _ message: String) {
            suite.expect(condition, message)
        }
        let volume = NotchNotice(event: .volume, title: "Volume", detail: "50%", symbol: "speaker.wave.2.fill", level: 0.5)
        func fixture(physical: Bool = false) -> Service {
            DispatchQueue.main = NotchScreenRefreshContract.Scheduler()
            UserDefaults.standard = UserDefaults.Preferences()
            // Each case starts with no observers left by a pointer an earlier case never moved.
            NSEvent.global = [:]
            NSEvent.local = [:]
            AssistiveKeyboard.active = false
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
            let service = Service()
            if physical {
                service.geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956),
                                                 safeAreaTop: 32, cameraWidth: 180, compactSideRoom: 64)
            }
            service.updateBounds()
            NSEvent.mouseLocation = CGPoint(x: service.geometry.screen.midX, y: service.geometry.screen.maxY)
            return service
        }
        func leave(_ service: Service) {
            NSEvent.mouseLocation = CGPoint(x: service.geometry.screen.minX, y: service.geometry.screen.minY)
            service.hover(false)
        }
        for physical in [false, true] {
            for reduced in [false, true] {
                let picker = fixture(physical: physical)
                picker.compactActivity = .agents
                picker.compactActivities = [.agents, .music]
                NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = reduced
                picker.hover(true)
                suite.expect(picker.showsCompactActivityPicker && picker.hoverWork == nil,
                             "hover exposes named choices without an automatic opening deadline, including Reduce Motion")
                DispatchQueue.main.advance(2)
                suite.expect(picker.openings == 0, "the activity chooser stays available while the person decides")
                picker.activityPickerMenuOpen = true
                leave(picker)
                suite.expect(picker.showsCompactActivityPicker, "moving into the combination menu keeps its picker visible")
                picker.activityPickerMenuOpen = false
                leave(picker)
                suite.expect(!picker.showsCompactActivityPicker, "leaving hides the activity chooser")
                picker.expanded = true
                picker.inside = true
                suite.expect(!picker.showsCompactActivityPicker, "the chooser does not cover an open page")
                picker.expanded = false
                picker.captureControls = true
                suite.expect(!picker.showsCompactActivityPicker, "capture controls retain priority")
                picker.captureControls = nil
                picker.notice = volume
                suite.expect(!picker.showsCompactActivityPicker, "system notices retain priority")
                picker.notice = nil
                picker.hiddenInFullscreen = true
                suite.expect(!picker.showsCompactActivityPicker, "full-screen content hiding retains priority")
            }
        }
        for physical in [false, true] {
            let clickOnly = fixture(physical: physical)
            UserDefaults.standard.enabled = false
            let resting = clickOnly.surfaceSize
            clickOnly.hover(true)
            let emphasized = clickOnly.surfaceSize
            suite.expect(emphasized.height == resting.height + 5 && emphasized.width >= resting.width
                         && emphasized.width <= resting.width + 20 && clickOnly.hoverWork == nil,
                         "click-only islands pulse within available menu space without scheduling an opening")
            leave(clickOnly)
            suite.expect(clickOnly.surfaceSize == resting,
                         "leaving restores the resting island size")
        }
        let hiddenPulse = fixture()
        UserDefaults.standard.hides = true
        hiddenPulse.windowHost?.visible = false
        let hiddenResting = hiddenPulse.surfaceSize
        hiddenPulse.hover(true)
        suite.expect(hiddenPulse.surfaceSize == hiddenResting,
                     "an invisible island does not pulse before its hover reveal")
        let reducedMotion = fixture()
        UserDefaults.standard.enabled = false
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = true
        let reducedResting = reducedMotion.surfaceSize
        reducedMotion.hover(true)
        suite.expect(reducedMotion.surfaceSize == reducedResting,
                     "Reduce Motion leaves the resting island still on hover")
        for physical in [false, true] {
            for opensOnHover in [false, true] {
                let compactPulse = fixture(physical: physical)
                UserDefaults.standard.enabled = opensOnHover
                compactPulse.compactActivity = .music
                compactPulse.updateBounds()
                let compactResting = compactPulse.surfaceSize
                compactPulse.hover(true)
                suite.expect(compactPulse.surfaceSize.height == compactResting.height + (opensOnHover ? 0 : 5)
                             && compactPulse.hoverEmphasized == !opensOnHover,
                             "a compact activity waits at rest for a hover opening and pulses for a click opening")
                leave(compactPulse)
                suite.expect(compactPulse.surfaceSize == compactResting,
                             "the compact activity returns to its original size on exit")
            }
        }
        for physical in [false, true] {
            for hides in [false, true] {
                for expands in [false, true] {
                    let hiddenFullscreen = fixture(physical: physical)
                    UserDefaults.standard.hides = hides
                    UserDefaults.standard.expands = expands
                    hiddenFullscreen.hiddenInFullscreen = true
                    hiddenFullscreen.windowHost?.visible = physical
                    hiddenFullscreen.syncHiddenHoverMonitoring()
                    hiddenFullscreen.hover(true)
                    DispatchQueue.main.advance(0.26)
                    suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty
                                 && hiddenFullscreen.hoverWork == nil && !hiddenFullscreen.peeking
                                 && hiddenFullscreen.openings == 0,
                                 "fullscreen hiding blocks hover unless separately enabled, on every display and opening mode")
                    hiddenFullscreen.hiddenInFullscreen = false
                    hiddenFullscreen.windowHost?.visible = !hides
                    hiddenFullscreen.syncHiddenHoverMonitoring()
                    hiddenFullscreen.hover(true)
                    DispatchQueue.main.advance(0.26)
                    suite.expect(expands ? hiddenFullscreen.openings == 1 : hiddenFullscreen.peeking,
                                 "leaving fullscreen restores the selected hover mode without changing its preferences")
                }
            }
            let cancelledFullscreen = fixture(physical: physical)
            UserDefaults.standard.fullscreenHover = true
            cancelledFullscreen.hiddenInFullscreen = true
            cancelledFullscreen.windowHost?.visible = physical
            cancelledFullscreen.syncHiddenHoverMonitoring()
            cancelledFullscreen.hover(true)
            suite.expect(cancelledFullscreen.hoverWork != nil,
                         "fullscreen hover waits for its configured deadline")
            UserDefaults.standard.fullscreenHover = false
            cancelledFullscreen.syncHiddenHoverMonitoring()
            DispatchQueue.main.advance(0.26)
            suite.expect(cancelledFullscreen.openings == 0 && !cancelledFullscreen.peeking
                         && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "turning off fullscreen hover stops observers and prevents a pending reveal")

            let fullscreenOnly = fixture(physical: physical)
            UserDefaults.standard.enabled = false
            UserDefaults.standard.fullscreenHover = true
            fullscreenOnly.hiddenInFullscreen = true
            fullscreenOnly.windowHost?.visible = physical
            fullscreenOnly.syncHiddenHoverMonitoring()
            fullscreenOnly.hover(true)
            DispatchQueue.main.advance(0.26)
            suite.expect(fullscreenOnly.openings == 1 && fullscreenOnly.openedByHover,
                         "fullscreen-only hover opens independently of click-to-open outside fullscreen")
            leave(fullscreenOnly)
            DispatchQueue.main.advance(UserDefaults.standard.closeDelay + 0.01)
            suite.expect(!fullscreenOnly.expanded,
                         "a fullscreen-only hover opening closes when the pointer leaves")
            fullscreenOnly.hiddenInFullscreen = false
            fullscreenOnly.windowHost?.visible = true
            fullscreenOnly.syncHiddenHoverMonitoring()
            NSEvent.mouseLocation = CGPoint(x: fullscreenOnly.geometry.screen.midX, y: fullscreenOnly.geometry.screen.maxY)
            fullscreenOnly.hover(true)
            DispatchQueue.main.advance(0.26)
            suite.expect(fullscreenOnly.openings == 1 && !fullscreenOnly.peeking
                         && !UserDefaults.standard.enabled && !UserDefaults.standard.hides,
                         "fullscreen-only hover leaves click-to-open and visibility unchanged on the desktop")
        }
        let fullscreen = fixture(physical: true)
        UserDefaults.standard.fullscreenHover = true
        fullscreen.hiddenInFullscreen = true
        fullscreen.compactActivity = .music
        UserDefaults.standard.hides = true
        UserDefaults.standard.expands = false
        fullscreen.updateBounds()
        let blackSize = fullscreen.surfaceSize
        fullscreen.hover(true)
        suite.expect(blackSize == fullscreen.geometry.restingSize(showsContent: false)
                     && !fullscreen.hoverEmphasized && fullscreen.hoverWork != nil,
                     "fullscreen keeps the cutout black but schedules configured hover access even with cached music")
        DispatchQueue.main.advance(0.26)
        suite.expect(fullscreen.peeking && fullscreen.openings == 0,
                     "hover preview remains available from the black fullscreen cutout")
        // A simulated cutout kept out of full screen has no window to enter, so
        // the hover set to open it follows the pointer over its place instead.
        for expands in [true, false] {
            let simulatedFullscreen = fixture()
            UserDefaults.standard.fullscreenHover = true
            UserDefaults.standard.expands = expands
            simulatedFullscreen.hiddenInFullscreen = true
            simulatedFullscreen.windowHost?.visible = false
            simulatedFullscreen.syncHiddenHoverMonitoring()
            simulatedFullscreen.syncHiddenHoverMonitoring()
            suite.expect(NSEvent.global.count == 1 && NSEvent.local.count == 1,
                         "a simulated cutout hidden in full screen keeps one pair of movement observers")
            // The strip's far end, beyond the bare cutout full screen keeps.
            let strip = simulatedFullscreen.geometry.collapsed
            NSEvent.mouseLocation = CGPoint(x: simulatedFullscreen.geometry.screen.midX + strip.width / 2 - 2,
                                            y: simulatedFullscreen.geometry.screen.maxY)
            for handler in Array(NSEvent.global.values) { handler(NSEvent()) }
            DispatchQueue.main.advance(0.20)
            suite.expect(simulatedFullscreen.openings == 0 && !simulatedFullscreen.peeking,
                         "a simulated cutout hidden in full screen honors the hover delay")
            DispatchQueue.main.advance(0.06)
            suite.expect(expands ? simulatedFullscreen.openings == 1 && simulatedFullscreen.openedByHover
                                 : simulatedFullscreen.peeking && simulatedFullscreen.openings == 0,
                         "hovering a simulated cutout hidden in full screen opens it as hover is set to")
        }
        let clickFullscreen = fixture()
        UserDefaults.standard.enabled = false
        clickFullscreen.hiddenInFullscreen = true
        clickFullscreen.windowHost?.visible = false
        clickFullscreen.syncHiddenHoverMonitoring()
        clickFullscreen.hover(true)
        DispatchQueue.main.advance(0.26)
        suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty && clickFullscreen.hoverWork == nil
                     && !clickFullscreen.peeking && clickFullscreen.openings == 0,
                     "a simulated cutout hidden in full screen waits for a shortcut when it opens on click")
        let leavingFullscreen = fixture()
        UserDefaults.standard.fullscreenHover = true
        leavingFullscreen.hiddenInFullscreen = true
        leavingFullscreen.windowHost?.visible = false
        leavingFullscreen.syncHiddenHoverMonitoring()
        leavingFullscreen.hiddenInFullscreen = false
        leavingFullscreen.windowHost?.visible = true
        leavingFullscreen.syncHiddenHoverMonitoring()
        suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                     "leaving full screen hands hover back to the island's own window")
        // A timed capture still attached to the closed island keeps its
        // dismissal while the pointer moves elsewhere, and hears only the
        // pointer reaching the hidden island's place or leaving it.
        let heldFullscreen = fixture()
        UserDefaults.standard.fullscreenHover = true
        var heldPreviewHovered: [Bool] = []
        heldFullscreen.captureHover = { heldPreviewHovered.append($0) }
        heldFullscreen.hiddenInFullscreen = true
        heldFullscreen.windowHost?.visible = false
        heldFullscreen.syncHiddenHoverMonitoring()
        let heldAway = CGPoint(x: heldFullscreen.geometry.screen.minX, y: heldFullscreen.geometry.screen.minY)
        let heldTop = CGPoint(x: heldFullscreen.geometry.screen.midX, y: heldFullscreen.geometry.screen.maxY)
        for point in [heldAway, CGPoint(x: heldAway.x + 40, y: heldAway.y + 40)] {
            NSEvent.mouseLocation = point
            for handler in Array(NSEvent.global.values) { handler(NSEvent()) }
        }
        suite.expect(heldPreviewHovered.isEmpty,
                     "moves followed over a simulated cutout hidden in full screen leave a held capture's dismissal alone")
        for point in [heldTop, CGPoint(x: heldTop.x + 4, y: heldTop.y)] {
            NSEvent.mouseLocation = point
            for handler in Array(NSEvent.global.values) { handler(NSEvent()) }
        }
        suite.expect(heldPreviewHovered == [true] && heldFullscreen.hoverWork != nil,
                     "the pointer reaching a simulated cutout hidden in full screen pauses its held capture once")
        NSEvent.mouseLocation = heldAway
        for handler in Array(NSEvent.global.values) { handler(NSEvent()) }
        suite.expect(heldPreviewHovered == [true, false],
                     "the pointer leaving a simulated cutout hidden in full screen lets its held capture dismiss again")
        for physical in [false, true] {
            let service = fixture(physical: physical)
            let resting = service.surfaceSize
            service.hover(true)
            let initial = service.hoverWork
            suite.expect(!service.hoverEmphasized && service.surfaceSize == resting && initial != nil,
                         "hover opening keeps either display's island at rest instead of previewing before expansion")
            DispatchQueue.main.advance(0.20)
            suite.expect(service.openings == 0 && service.surfaceSize == resting,
                         "the island stays at rest throughout the configured hover opening delay")
            service.hover(false) // A tracking exit while the pointer is still inside.
            suite.expect(service.hoverWork === initial, "duplicate tracking events preserve the original opening deadline")
            DispatchQueue.main.advance(0.06)
            suite.expect(service.openings == 1 && service.openedByHover && service.hoverWork == nil,
                   "a deliberate hover opens after the default 250 ms on both physical and simulated cutouts")
            leave(service)
            let closing = service.hoverWork
            DispatchQueue.main.advance(0.10)
            service.hover(false)
            suite.expect(service.hoverWork === closing, "overlapping exit events do not postpone closing")
            DispatchQueue.main.advance(0.09)
            suite.expect(service.closures == 1 && service.hoverWork == nil,
                   "leaving either display's expanded island closes it within 190 ms")
            // The exit reported inside started following the pointer; the next
            // move after the island closed hands hover back to window tracking.
            for handler in Array(NSEvent.global.values) { handler(NSEvent()) }
            suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                   "the first move after the hover-opened island closed releases the pointer observers")
        }
        // A dialog keeps hover from opening the closed island, not a menu bar
        // item under it from taking its place when the pointer reaches it.
        let underDialog = fixture(physical: true)
        underDialog.keepsWorkingSurface = true
        underDialog.hover(true)
        suite.expect(underDialog.inside && underDialog.statusItemOverlapUpdates == 1 && underDialog.hoverWork == nil,
                     "under a dialog the pointer reaching the closed island still checks the item beneath it")
        leave(underDialog)
        suite.expect(underDialog.statusItemOverlapUpdates == 1, "leaving it checks nothing more")
        let shelfDrag = fixture(physical: true)
        shelfDrag.heldDrag = true
        shelfDrag.hover(true)
        suite.expect(shelfDrag.inside && shelfDrag.statusItemOverlapUpdates == 0,
                     "a drag held from the shelf keeps the island in place under it")
        for physical in [false, true] {
            let blocked = fixture(physical: physical)
            blocked.statusItemOverlap = true
            blocked.hover(true)
            DispatchQueue.main.advance(0.30)
            suite.expect(blocked.openings == 0 && blocked.hoverWork == nil,
                         "a menu bar item in the island's footprint keeps a hover from opening over it")
            leave(blocked)

            let arriving = fixture(physical: physical)
            arriving.hover(true)
            suite.expect(arriving.hoverWork != nil, "the clear island arms a hover deadline")
            arriving.menuItemAtPointer = true
            DispatchQueue.main.advance(0.30)
            suite.expect(arriving.openings == 0 && !arriving.peeking,
                         "a status item revealed during the hover delay owns the pointer before the island opens")
            leave(arriving)
        }
        for physical in [false, true] {
            for local in [false, true] {
                let hidden = fixture(physical: physical)
                UserDefaults.standard.hides = true
                hidden.windowHost?.visible = false
                hidden.notice = volume // A notice already present when the preference changes.
                hidden.syncHiddenHoverMonitoring()
                for _ in 0..<100 { hidden.syncHiddenHoverMonitoring() }
                suite.expect(NSEvent.global.count == 1 && NSEvent.local.count == 1,
                       "hidden mode keeps one pair of native movement observers")
                func move(to point: CGPoint) {
                    NSEvent.mouseLocation = point
                    let event = NSEvent()
                    if local {
                        for handler in Array(NSEvent.local.values) {
                            suite.expect(handler(event) === event, "hidden hover never consumes the original local event")
                        }
                    } else { for handler in Array(NSEvent.global.values) { handler(event) } }
                }
                let top = CGPoint(x: hidden.geometry.screen.midX, y: hidden.geometry.screen.maxY)
                move(to: top)
                DispatchQueue.main.advance(0.20)
                suite.expect(hidden.openings == 0, "a hidden island honors the saved activation delay")
                move(to: CGPoint(x: hidden.geometry.screen.minX, y: hidden.geometry.screen.minY))
                DispatchQueue.main.advance(0.20)
                suite.expect(hidden.openings == 0, "leaving the invisible region cancels pending activation")
                move(to: top)
                DispatchQueue.main.advance(0.26)
                suite.expect(hidden.openings == 1 && hidden.openedByHover,
                       "local and global movement reveal either display without a visible window or menu measurement")
                hidden.windowHost?.visible = true
                hidden.syncHiddenHoverMonitoring()
                suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                       "revealing hands hover back to native window tracking")
                leave(hidden)
                DispatchQueue.main.advance(0.20)
                suite.expect(hidden.closures == 1 && hidden.hiddenUntilHover,
                       "leaving returns the revealed island to its hidden state")
                hidden.syncHiddenHoverMonitoring()
                hidden.running = false
                hidden.syncHiddenHoverMonitoring()
                suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                       "stopping releases both hidden hover observers")
            }
        }
        for expands in [false, true] {
            let hidden = fixture()
            UserDefaults.standard.hides = true
            UserDefaults.standard.expands = expands
            hidden.windowHost?.visible = false
            hidden.windowHost?.isConcealedForMissionControl = true
            hidden.hover(true)
            suite.expect(!hidden.inside && hidden.hoverWork == nil,
                         "Mission Control cannot start a hidden island's hover deadline")
            hidden.windowHost?.isConcealedForMissionControl = false
            hidden.hover(true)
            suite.expect(hidden.inside && hidden.hoverWork != nil,
                         "leaving Mission Control allows a fresh hidden hover deadline")
            hidden.windowHost?.isConcealedForMissionControl = true
            DispatchQueue.main.advance(0.26)
            suite.expect(hidden.openings == 0 && !hidden.peeking && hidden.windowHost?.revealChecks == 1,
                         "Mission Control starting during the hover delay blocks expansion and preview")

            let visible = fixture()
            UserDefaults.standard.expands = expands
            visible.hover(true)
            suite.expect(visible.inside && visible.hoverWork != nil,
                         "a visible island has a pending hover deadline before Mission Control")
            visible.windowHost?.isConcealedForMissionControl = true
            DispatchQueue.main.advance(0.26)
            suite.expect(visible.openings == 0 && !visible.peeking && visible.windowHost?.revealChecks == 1,
                         "Mission Control blocks a pending visible hover without a mouse-exit event")
            visible.windowHost?.isConcealedForMissionControl = false
            visible.missionControlDidRestore()
            suite.expect(visible.hoverWork != nil,
                         "restoring Mission Control restarts a hover deadline when the pointer stayed over the island")
            DispatchQueue.main.advance(0.26)
            suite.expect(expands ? visible.openings == 1 : visible.peeking,
                         "the restored hover opens the island after its normal delay")
        }
        let capturePreview = fixture()
        capturePreview.expanded = true
        capturePreview.updateBounds()
        var previewHovered: Bool?
        capturePreview.captureHover = { previewHovered = $0 }
        capturePreview.windowHost?.isConcealedForMissionControl = true
        capturePreview.windowHost?.isConcealedForMissionControl = false
        capturePreview.missionControlDidRestore()
        suite.expect(previewHovered == true,
                     "restoring with the pointer over a capture preview keeps its auto-dismiss paused")

        let departed = fixture()
        departed.hover(true)
        DispatchQueue.main.advance(0.26)
        suite.expect(departed.expanded && departed.openedByHover,
                     "the island is open from hover before Mission Control")
        departed.windowHost?.isConcealedForMissionControl = true
        NSEvent.mouseLocation = CGPoint(x: departed.geometry.screen.minX, y: departed.geometry.screen.minY)
        departed.windowHost?.isConcealedForMissionControl = false
        departed.missionControlDidRestore()
        suite.expect(!departed.inside && departed.hoverWork != nil,
                     "restoration notices that the pointer left while Mission Control owned input")
        DispatchQueue.main.advance(0.19)
        suite.expect(departed.closures == 1,
                     "the hover-open island closes after its normal pointer exit delay")

        // AppKit's last exit can come while the pointer is still in the margin
        // around the floating controls. Leaving from there over transparent
        // pixels or out of the window reports nothing more to the island.
        func openWithPointerInMargin() -> Service {
            let service = fixture()
            service.hover(true)
            DispatchQueue.main.advance(0.26)
            let island = service.windowHost!.rect
            service.windowHost?.controls = [CGRect(x: island.midX - 38, y: island.minY - 72, width: 76, height: 88)]
            NSEvent.mouseLocation = CGPoint(x: island.midX, y: island.minY - 60)
            service.hover(false)
            return service
        }
        func follow(to point: CGPoint, local: Bool = false) {
            NSEvent.mouseLocation = point
            let event = NSEvent()
            if local {
                for handler in Array(NSEvent.local.values) {
                    suite.expect(handler(event) === event, "following the pointer never consumes its local event")
                }
            } else { for handler in Array(NSEvent.global.values) { handler(event) } }
        }
        let margin = openWithPointerInMargin()
        let island = margin.windowHost!.rect
        suite.expect(margin.expanded && margin.inside && margin.hoverWork == nil
                     && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                     "an exit reported in the controls' margin keeps the island open and follows the pointer")
        follow(to: CGPoint(x: island.midX + 20, y: island.minY - 30), local: true)
        DispatchQueue.main.advance(0.5)
        suite.expect(margin.expanded && margin.closures == 0, "slow travel through the margin keeps the island open")
        follow(to: CGPoint(x: island.midX, y: island.minY - 400))
        DispatchQueue.main.advance(0.10)
        follow(to: CGPoint(x: island.midX - 20, y: island.minY - 50))
        DispatchQueue.main.advance(0.20)
        suite.expect(margin.expanded && margin.closures == 0,
                     "slipping back into the margin unreported cancels the pending close")
        follow(to: CGPoint(x: island.midX, y: island.minY - 400))
        DispatchQueue.main.advance(0.19)
        suite.expect(margin.closures == 1, "leaving from the margin with no further report still closes the island")
        follow(to: CGPoint(x: island.midX, y: island.minY - 420))
        suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty, "the closed island stops following the pointer")

        let reported = openWithPointerInMargin()
        reported.hover(true)
        suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty && reported.expanded,
                     "an entry AppKit reports hands hover back to its tracking")
        let stopped = openWithPointerInMargin()
        stopped.running = false
        follow(to: CGPoint(x: island.midX, y: island.minY - 400))
        suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty && stopped.closures == 0,
                     "stopping the island releases the pointer observers")
        // Pinning, a drag from the shelf, or a menu or dialog keeps the island
        // and ends the watch. A menu that closes with the pointer still in the
        // margin starts it again.
        for protect: (Service) -> Void in [{ $0.pinned = true }, { $0.heldDrag = true }, { $0.keepsWorkingSurface = true }] {
            let held = openWithPointerInMargin()
            protect(held)
            follow(to: CGPoint(x: island.midX, y: island.minY - 400))
            DispatchQueue.main.advance(1)
            suite.expect(held.expanded && held.closures == 0 && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "pinning, a shelf drag, a menu or a dialog keeps the island and stops following the pointer")
        }
        let menu = openWithPointerInMargin()
        menu.keepsWorkingSurface = true
        follow(to: CGPoint(x: island.midX + 20, y: island.minY - 30))
        menu.keepsWorkingSurface = false
        menu.hover(false)
        suite.expect(NSEvent.global.count == 1 && NSEvent.local.count == 1,
                     "a menu that closes with the pointer in the margin follows the pointer again")
        follow(to: CGPoint(x: island.midX, y: island.minY - 400))
        DispatchQueue.main.advance(0.19)
        follow(to: CGPoint(x: island.midX, y: island.minY - 420))
        suite.expect(menu.closures == 1 && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                     "leaving after the menu closes the island and releases the pointer observers")
        let clickOpened = fixture()
        clickOpened.open(takeFocus: true)
        clickOpened.windowHost?.controls = [CGRect(x: island.midX - 38, y: island.minY - 72, width: 76, height: 88)]
        NSEvent.mouseLocation = CGPoint(x: island.midX, y: island.minY - 60)
        clickOpened.hover(false)
        suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                     "an island opened by a click, which leaving does not close, never follows the pointer")
        // Passing quickly over the closed island to a display above: the last
        // exit arrives while the pointer still touches the island's top edge.
        do {
            let passed = fixture()
            UserDefaults.standard.enabled = false
            let top = passed.windowHost!.rect
            NSEvent.mouseLocation = CGPoint(x: top.midX, y: top.maxY - 1)
            passed.hover(true)
            passed.hover(false)
            suite.expect(passed.hoverEmphasized && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                         "an exit reported at the top edge keeps the emphasis and follows the pointer")
            follow(to: CGPoint(x: top.midX, y: top.maxY + 300))
            suite.expect(!passed.hoverEmphasized && !passed.inside,
                         "the first move on the display above clears the closed island's hover emphasis")
            suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "the closed island stops following the pointer once the emphasis is gone")
            // Fast enough, AppKit reports no exit at all after the entry.
            let silent = fixture()
            UserDefaults.standard.enabled = false
            NSEvent.mouseLocation = CGPoint(x: top.midX, y: top.maxY - 1)
            silent.hover(true)
            suite.expect(silent.hoverEmphasized && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                         "the closed island follows the pointer while its hover emphasis shows")
            follow(to: CGPoint(x: top.midX + 10, y: top.maxY - 2))
            suite.expect(silent.hoverEmphasized, "moving over the island keeps its hover emphasis")
            follow(to: CGPoint(x: top.midX, y: top.maxY + 300))
            suite.expect(!silent.hoverEmphasized && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "an unreported exit to the display above still clears the emphasis and its observers")
            // A notice that holds back a preview leaves the island emphasized
            // under a resting pointer, so following goes on past the deadline.
            let interrupted = fixture()
            UserDefaults.standard.expands = false
            NSEvent.mouseLocation = CGPoint(x: top.midX, y: top.maxY - 1)
            interrupted.hover(true)
            interrupted.notice = volume
            DispatchQueue.main.advance(1)
            interrupted.notice = nil
            suite.expect(!interrupted.peeking && interrupted.hoverWork == nil && interrupted.hoverEmphasized
                         && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                         "a preview a notice held back keeps following the emphasized island")
            follow(to: CGPoint(x: top.midX, y: top.maxY + 300))
            suite.expect(!interrupted.hoverEmphasized && !interrupted.inside
                         && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "an unreported exit after the notice still clears the emphasis and its observers")
            // A second activity that starts during a hover opening shows the
            // picker instead, which still needs the pointer followed out.
            let joined = fixture()
            joined.compactActivity = .agents
            joined.compactActivities = [.agents]
            NSEvent.mouseLocation = CGPoint(x: top.midX, y: top.maxY - 1)
            joined.hover(true)
            joined.compactActivities = [.agents, .music]
            DispatchQueue.main.advance(1)
            suite.expect(joined.openings == 0 && joined.showsCompactActivityPicker
                         && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                         "a picker that appears during a hover opening keeps following the pointer")
            follow(to: CGPoint(x: top.midX, y: top.maxY + 300))
            suite.expect(!joined.showsCompactActivityPicker && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "an unreported exit to the display above still hides that picker and releases its observers")
        }
        // A full opening has no hover emphasis, but still needs an uninterrupted
        // stay. Leaving without a tracking exit must discard the old deadline.
        for physical in [false, true] {
            for reduced in [false, true] {
                for local in [false, true] {
                    let returning = fixture(physical: physical)
                    UserDefaults.standard.delay = 0.6
                    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = reduced
                    let top = returning.windowHost!.rect
                    let entry = CGPoint(x: top.midX, y: top.maxY - 1)
                    let resting = returning.surfaceSize
                    NSEvent.mouseLocation = entry
                    returning.hover(true)
                    let first = returning.hoverWork
                    suite.expect(!returning.hoverEmphasized && returning.surfaceSize == resting
                                 && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                                 "hover opening follows the pointer without emphasizing the island, including Reduce Motion")
                    DispatchQueue.main.advance(0.4)
                    follow(to: CGPoint(x: top.midX, y: top.maxY + 300), local: local)
                    suite.expect(!returning.inside && first?.isCancelled == true && returning.hoverWork == nil,
                                 "a move to the display above cancels the opening even without an AppKit tracking exit")
                    suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                                 "leaving a pending hover opening releases both pointer observers")
                    DispatchQueue.main.advance(0.05)
                    NSEvent.mouseLocation = entry
                    returning.hover(true)
                    suite.expect(returning.hoverWork != nil && returning.hoverWork !== first,
                                 "returning after an unreported exit starts a fresh hover deadline")
                    DispatchQueue.main.advance(0.16)
                    suite.expect(returning.openings == 0 && returning.surfaceSize == resting,
                                 "the original opening deadline cannot open an island the pointer left and reentered")
                    DispatchQueue.main.advance(0.43)
                    suite.expect(returning.openings == 0,
                                 "reentry waits for the full configured delay")
                    DispatchQueue.main.advance(0.02)
                    suite.expect(returning.openings == 1 && returning.openedByHover
                                 && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                                 "the fresh hover opens once and releases the pending opening's pointer observers")
                    returning.collapse()
                    returning.hover(true)
                    suite.expect(returning.hoverState.suppressed && returning.hoverWork == nil
                                 && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                                 "an explicit close under the pointer follows its departure without reopening")
                    follow(to: CGPoint(x: top.midX, y: top.maxY + 300), local: local)
                    suite.expect(!returning.hoverState.suppressed && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                                 "an unreported departure rearms hover after an explicit close and releases its observers")
                    NSEvent.mouseLocation = entry
                    returning.hover(true)
                    DispatchQueue.main.advance(0.59)
                    suite.expect(returning.openings == 1, "reopening after an explicit close waits for the full hover delay")
                    DispatchQueue.main.advance(0.02)
                    suite.expect(returning.openings == 2 && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                                 "the first return after an explicit close opens normally even without a tracking exit")
                }
            }
        }
        // A timed capture still attached to the closed island would hear each
        // followed move as the pointer leaving and restart its dismissal.
        do {
            let attached = fixture()
            UserDefaults.standard.enabled = false
            var previewHovered: Bool?
            attached.captureHover = { previewHovered = $0 }
            let top = attached.windowHost!.rect
            NSEvent.mouseLocation = CGPoint(x: top.midX, y: top.maxY - 1)
            attached.hover(true)
            suite.expect(attached.hoverEmphasized && previewHovered == true
                            && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "the closed island holding a capture keeps it paused and does not follow the pointer")
        }
        // Hidden until hover, the island follows every move on screen to see
        // the pointer arrive. A timed capture still attached to it would hear
        // each one as an entry and never dismiss while the island stays hidden.
        for local in [false, true] {
            let hidden = fixture()
            UserDefaults.standard.hides = true
            hidden.windowHost?.visible = false
            var heard: [Bool] = []
            hidden.captureHover = { heard.append($0) }
            hidden.syncHiddenHoverMonitoring()
            let top = CGPoint(x: hidden.geometry.screen.midX, y: hidden.geometry.screen.maxY)
            let away = CGPoint(x: hidden.geometry.screen.midX, y: hidden.geometry.screen.midY)
            follow(to: away, local: local)
            follow(to: CGPoint(x: away.x + 40, y: away.y - 40), local: local)
            suite.expect(heard.isEmpty, "moves away from the hidden island never tell its timed capture the pointer entered")
            follow(to: top, local: local)
            follow(to: CGPoint(x: top.x + 4, y: top.y), local: local)
            suite.expect(heard == [true], "the pointer reaching the hidden island's place pauses its timed capture once")
            follow(to: away, local: local)
            suite.expect(heard == [true, false],
                         "the pointer leaving the hidden island's place lets its timed capture dismiss again")
        }
        // Closed under the pointer, the island hides with its capture paused,
        // and the pointer moving on from its place lets the capture go.
        do {
            let closed = fixture()
            UserDefaults.standard.hides = true
            var heard: [Bool] = []
            closed.captureHover = { heard.append($0) }
            closed.open(takeFocus: true)
            closed.hover(true)
            closed.collapse()
            closed.windowHost?.visible = false
            closed.syncHiddenHoverMonitoring()
            follow(to: CGPoint(x: closed.geometry.screen.midX, y: closed.geometry.screen.midY))
            suite.expect(heard == [true, false],
                         "a capture paused over the open island resumes once it hides and the pointer moves away")
        }
        // Set to show activity, a hidden island beside a simulated cutout
        // draws one only with room from the menus. With none it stays out of
        // sight, so it keeps following the pointer to open where it waits.
        for silhouette in [NotchSilhouette.notch, .capsule] {
            for room in [64, nil] as [CGFloat?] {
                let waiting = fixture()
                UserDefaults.standard.hides = true
                waiting.hiddenShowsActivity = true
                waiting.geometry = NotchGeometry(screen: waiting.geometry.screen, safeAreaTop: 0, cameraWidth: 0,
                                                 menuBarHeight: 22, compactSideRoom: room, silhouette: silhouette)
                waiting.compactActivity = .timer
                waiting.compactActivities = [.timer]
                waiting.windowHost?.visible = room != nil
                waiting.updateBounds()
                waiting.syncHiddenHoverMonitoring()
                guard room == nil else {
                    suite.expect(!waiting.hiddenUntilHover && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                                 "with room beside a simulated cutout, a hidden island set to show activity shows it")
                    continue
                }
                suite.expect(waiting.hiddenUntilHover && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                             "with no room beside a simulated cutout, a hidden island set to show activity waits out of sight")
                let place = waiting.geometry.frame(for: waiting.geometry.collapsed)
                follow(to: CGPoint(x: place.midX, y: place.minY - 200))
                follow(to: CGPoint(x: place.midX, y: place.maxY - 1))
                DispatchQueue.main.advance(0.26)
                suite.expect(waiting.openings == 1 && waiting.openedByHover,
                             "with no room beside a simulated cutout, a hidden island set to show activity still opens under the pointer")
            }
        }
        // Opening or peeking on hover ends the closed island's follow at once,
        // so the next move cannot tell a page or preview the pointer left.
        for expands in [true, false] {
            let opening = fixture()
            UserDefaults.standard.expands = expands
            let top = opening.windowHost!.rect
            NSEvent.mouseLocation = CGPoint(x: top.midX, y: top.maxY - 1)
            opening.hover(true)
            suite.expect(opening.hoverEmphasized == !expands && NSEvent.global.count == 1 && NSEvent.local.count == 1,
                         "both hover modes follow the pointer before revealing content, while only the preview emphasizes it")
            DispatchQueue.main.advance(0.26)
            suite.expect((expands ? opening.openings == 1 : opening.peeking)
                            && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "opening or peeking on hover drops the closed island's pointer observers")
        }
        for disable: (Service) -> Void in [
            { $0.suspended = true }, { $0.windowHost = nil },
            { _ in UserDefaults.standard.hides = false }, { _ in UserDefaults.standard.enabled = false }
        ] {
            let hidden = fixture()
            UserDefaults.standard.hides = true
            hidden.syncHiddenHoverMonitoring()
            disable(hidden)
            hidden.syncHiddenHoverMonitoring()
            suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                   "suspension, missing display and preference changes release hidden hover observers")
        }
        let passing = fixture()
        passing.hover(true)
        DispatchQueue.main.advance(0.20)
        leave(passing)
        DispatchQueue.main.advance(1)
        suite.expect(passing.openings == 0, "leaving before the opening deadline cancels expansion")

        let reentering = fixture()
        reentering.hover(true)
        DispatchQueue.main.advance(0.20)
        leave(reentering)
        DispatchQueue.main.advance(0.02)
        NSEvent.mouseLocation = CGPoint(x: reentering.geometry.screen.midX, y: reentering.geometry.screen.maxY)
        reentering.hover(true)
        DispatchQueue.main.advance(0.20)
        suite.expect(reentering.openings == 0, "separate short passes cannot accumulate time toward opening")
        DispatchQueue.main.advance(0.06)
        suite.expect(reentering.openings == 1, "reentering requires a fresh uninterrupted activation delay")

        for delay in [0.10, 0.25, 0.65, 1.0] {
            for expands in [false, true] {
                let custom = fixture()
                UserDefaults.standard.delay = delay
                UserDefaults.standard.expands = expands
                custom.hover(true)
                DispatchQueue.main.advance(delay - 0.01)
                suite.expect(custom.openings == 0 && !custom.peeking, "hover waits for the full configured delay in both opening modes")
                DispatchQueue.main.advance(0.02)
                suite.expect(expands ? custom.openings == 1 : custom.peeking,
                       "both expansion and preview honor the selected activation time")
            }
        }

        let adjusted = fixture()
        adjusted.hover(true)
        leave(adjusted)
        UserDefaults.standard.delay = 0.65
        NSEvent.mouseLocation = CGPoint(x: adjusted.geometry.screen.midX, y: adjusted.geometry.screen.maxY)
        adjusted.hover(true)
        DispatchQueue.main.advance(0.30)
        suite.expect(adjusted.openings == 0, "a changed activation time applies on the next entry without restarting")
        DispatchQueue.main.advance(0.36)
        suite.expect(adjusted.openings == 1, "the updated activation time completes normally")

        for physical in [false, true] {
            for hides in [false, true] {
                for delay in [0.10, 0.18, 0.65, 1.5, 2.0] {
                    let custom = fixture(physical: physical)
                    UserDefaults.standard.hides = hides
                    UserDefaults.standard.closeDelay = delay
                    custom.hover(true)
                    DispatchQueue.main.advance(0.26)
                    leave(custom)
                    let closing = custom.hoverWork
                    DispatchQueue.main.advance(delay - 0.01)
                    suite.expect(custom.closures == 0, "a hover-opened island waits for the selected closing time")
                    custom.hover(false)
                    suite.expect(custom.hoverWork === closing, "duplicate exits preserve a custom closing deadline")
                    DispatchQueue.main.advance(0.02)
                    suite.expect(custom.closures == 1 && custom.hoverWork == nil,
                                 "the selected closing time applies to visible and hidden islands on either display")
                }
            }
        }

        // Direct openings reuse the same deadline, cancellation and protected surfaces.
        for physical in [false, true] {
            for enabled in [false, true] {
                for delay in [0.10, 0.65, 2.0] {
                    let clicked = fixture(physical: physical)
                    UserDefaults.standard.enabled = false
                    UserDefaults.standard.closeAfterClick = enabled
                    UserDefaults.standard.closeDelay = delay
                    clicked.open(takeFocus: true)
                    clicked.hover(true)
                    leave(clicked)
                    let closing = clicked.hoverWork
                    DispatchQueue.main.advance(delay - 0.01)
                    suite.expect(clicked.closures == 0, "click-opened islands wait for the selected closing time")
                    clicked.hover(false)
                    suite.expect(clicked.hoverWork === closing, "duplicate exits do not postpone closing after a click")
                    DispatchQueue.main.advance(0.02)
                    suite.expect(clicked.closures == (enabled ? 1 : 0),
                                 "click-only openings close on departure only when the option is enabled")
                }
            }
        }
        let keyboardOpened = fixture()
        UserDefaults.standard.enabled = false
        UserDefaults.standard.closeAfterClick = true
        NSEvent.mouseLocation = .zero
        keyboardOpened.open(takeFocus: true)
        keyboardOpened.hover(false)
        keyboardOpened.fileDragChanged(false, internalDrag: true)
        DispatchQueue.main.advance(1)
        suite.expect(keyboardOpened.closures == 0,
                     "opening with the pointer already elsewhere waits for a real entry and exit")

        for enabled in [false, true] {
            for droppedInside in [false, true] {
                let service = fixture()
                UserDefaults.standard.enabled = false
                UserDefaults.standard.closeAfterClick = enabled
                UserDefaults.standard.closeDelay = 0.65
                service.open(.files, takeFocus: true)
                service.hover(true)
                service.fileDragChanged(true, internalDrag: true)
                leave(service)
                service.shelfDragMoved(to: NSEvent.mouseLocation)
                DispatchQueue.main.advance(0.1)
                if droppedInside {
                    NSEvent.mouseLocation = CGPoint(x: service.geometry.screen.midX, y: service.geometry.screen.maxY)
                }
                service.fileDragChanged(false, internalDrag: true)
                DispatchQueue.main.advance(0.64)
                suite.expect(service.expanded, "a fast drop waits for the closing time after release")
                DispatchQueue.main.advance(0.02)
                suite.expect(service.closures == (enabled && !droppedInside ? 1 : 0),
                             "only a drop outside with click-mode closing enabled dismisses the island")
            }
        }

        let fullscreenDrag = fixture()
        fullscreenDrag.hiddenInFullscreen = true
        fullscreenDrag.fileDragChanged(true)
        suite.expect(fullscreenDrag.dragPlaceholder && fullscreenDrag.presentationMutations == 1,
                     "a file drag still presents its drop destination while the island hides in full screen")

        let dragReveal = fixture()
        dragReveal.peeking = true
        dragReveal.fileDragChanged(true)
        suite.expect(dragReveal.dragPlaceholder && !dragReveal.peeking && dragReveal.presentationMutations == 1,
                     "first drag event activates the drop placeholder once")
        dragReveal.fileDragChanged(true)
        dragReveal.fileDragChanged(true)
        suite.expect(dragReveal.dragPlaceholder && dragReveal.presentationMutations == 1,
                     "repeated drag moves do not re-mutate presentation while the placeholder is already shown")
        dragReveal.fileDragChanged(false)
        suite.expect(!dragReveal.dragPlaceholder && dragReveal.presentationMutations == 2,
                     "ending the drag clears the drop placeholder once")
        dragReveal.fileDragChanged(false)
        suite.expect(!dragReveal.dragPlaceholder && dragReveal.presentationMutations == 2,
                     "duplicate drag-end updates do not re-mutate presentation")

        for local in [false, true] {
            let clicked = fixture()
            UserDefaults.standard.enabled = false
            UserDefaults.standard.closeAfterClick = true
            clicked.open(takeFocus: true)
            clicked.hover(true)
            let island = clicked.windowHost!.rect
            clicked.windowHost?.controls = [CGRect(x: island.midX - 38, y: island.minY - 72, width: 76, height: 88)]
            NSEvent.mouseLocation = CGPoint(x: island.midX, y: island.minY - 60)
            clicked.hover(false)
            suite.expect(clicked.inside && clicked.hoverWork == nil && !NSEvent.global.isEmpty && !NSEvent.local.isEmpty,
                         "click-opened islands follow a departure reported in the floating controls' margin")
            follow(to: CGPoint(x: island.midX, y: island.minY - 400), local: local)
            DispatchQueue.main.advance(0.19)
            suite.expect(clicked.closures == 1, "leaving the margin closes a click-opened island without another tracking exit")
        }

        let clickedReturn = fixture()
        UserDefaults.standard.enabled = false
        UserDefaults.standard.closeAfterClick = true
        UserDefaults.standard.closeDelay = 0.65
        clickedReturn.open(takeFocus: true)
        clickedReturn.hover(true)
        leave(clickedReturn)
        DispatchQueue.main.advance(0.3)
        NSEvent.mouseLocation = CGPoint(x: clickedReturn.geometry.screen.midX, y: clickedReturn.geometry.screen.maxY)
        clickedReturn.hover(true)
        DispatchQueue.main.advance(1)
        suite.expect(clickedReturn.closures == 0 && clickedReturn.openings == 1,
                     "returning before the deadline keeps the click-opened island open")

        for protect: (Service) -> Void in [
            { $0.pinned = true }, { $0.heldDrag = true }, { $0.keepsWorkingSurface = true },
            { $0.captureControls = true }, { $0.running = false }, { $0.suspended = true },
            { _ in UserDefaults.standard.closeAfterClick = false },
            { _ in AssistiveKeyboard.active = true }
        ] {
            let clicked = fixture()
            UserDefaults.standard.enabled = false
            UserDefaults.standard.closeAfterClick = true
            clicked.open(takeFocus: true)
            clicked.hover(true)
            leave(clicked)
            protect(clicked)
            DispatchQueue.main.advance(1)
            suite.expect(clicked.closures == 0, "click closing rechecks protections and the preference at its deadline")
        }

        let switchedMode = fixture()
        UserDefaults.standard.enabled = false
        UserDefaults.standard.closeAfterClick = true
        switchedMode.open(takeFocus: true)
        switchedMode.hover(true)
        leave(switchedMode)
        suite.expect(switchedMode.hoverWork != nil, "leaving in click mode schedules a close")
        UserDefaults.standard.enabled = true
        DispatchQueue.main.advance(1)
        suite.expect(switchedMode.hoverWork == nil && switchedMode.closures == 0,
                     "switching to hover mode lets a pending click close finish without collapsing")

        func enterAgain() {
            NSEvent.mouseLocation = CGPoint(x: switchedMode.geometry.screen.midX, y: switchedMode.geometry.screen.maxY)
            switchedMode.hover(true)
        }

        enterAgain()
        leave(switchedMode)
        suite.expect(switchedMode.hoverWork == nil, "a direct opening in hover mode does not schedule a click close")

        UserDefaults.standard.enabled = false
        enterAgain()
        leave(switchedMode)
        DispatchQueue.main.advance(1)
        suite.expect(switchedMode.closures == 1, "returning to click mode restores the saved close preference")

        let changedClosing = fixture()
        changedClosing.hover(true)
        DispatchQueue.main.advance(0.26)
        UserDefaults.standard.closeDelay = 1.5
        leave(changedClosing)
        DispatchQueue.main.advance(1.0)
        suite.expect(changedClosing.closures == 0, "a changed closing time applies on the next exit without restarting")
        NSEvent.mouseLocation = CGPoint(x: changedClosing.geometry.screen.midX, y: changedClosing.geometry.screen.maxY)
        changedClosing.hover(true)
        DispatchQueue.main.advance(1.0)
        suite.expect(changedClosing.closures == 0 && changedClosing.openings == 1,
                     "returning during a custom closing delay cancels the close without reopening")

        for protect: (Service) -> Void in [
            { $0.running = false }, { $0.pinned = true }, { $0.keepsWorkingSurface = true }
        ] {
            let protected = fixture()
            UserDefaults.standard.closeDelay = 1.5
            protected.hover(true)
            DispatchQueue.main.advance(0.26)
            leave(protected)
            protect(protected)
            DispatchQueue.main.advance(1.51)
            suite.expect(protected.closures == 0 && protected.hoverWork == nil,
                         "a custom closing deadline rechecks whether the island may collapse")
        }

        let active = fixture()
        active.compactActivity = .music
        active.hover(true)
        DispatchQueue.main.advance(0.26)
        expect(active.openings == 1 && active.requestedModule == nil,
               "hover opens without naming a page, so the island's own reopening rule decides")

        let returning = fixture()
        returning.hover(true)
        DispatchQueue.main.advance(0.26)
        leave(returning)
        DispatchQueue.main.advance(0.10)
        NSEvent.mouseLocation = CGPoint(x: returning.geometry.screen.midX, y: returning.geometry.screen.maxY)
        returning.hover(true)
        DispatchQueue.main.advance(1)
        suite.expect(returning.openings == 1 && returning.closures == 0,
               "returning before the closing deadline cancels closing without reopening")

        let preview = fixture()
        UserDefaults.standard.expands = false
        UserDefaults.standard.closeDelay = 2.0
        preview.hover(true)
        DispatchQueue.main.advance(0.26)
        suite.expect(preview.peeking && preview.openings == 0 && preview.feedbacks == 1 && preview.hoverWork == nil,
               "preview-only mode responds promptly without expanding the panel")
        leave(preview)
        DispatchQueue.main.advance(0.13)
        suite.expect(preview.closures == 1, "a preview keeps its own closing delay when an expansion delay was saved")

        for protect: (Service) -> Void in [
            { $0.pinned = true }, { $0.heldDrag = true }, { $0.keepsWorkingSurface = true },
            { $0.captureControls = true }, { $0.hoverState.close(pointerInside: true) },
            { $0.notice = volume }, { $0.dragPlaceholder = true }, { $0.suspended = true }, { $0.running = false },
            { _ in UserDefaults.standard.enabled = false }
        ] {
            let protected = fixture()
            protected.hover(true)
            protect(protected)
            DispatchQueue.main.advance(1)
            suite.expect(protected.openings == 0 && protected.hoverWork == nil,
                   "a pending hover rechecks eligibility before opening")
            follow(to: CGPoint(x: protected.geometry.screen.minX, y: protected.geometry.screen.minY))
            suite.expect(NSEvent.global.isEmpty && NSEvent.local.isEmpty,
                         "an aborted hover opening releases its pointer observers once the pointer moves away")
        }
        for protect: (Service) -> Void in [
            { $0.pinned = true }, { $0.heldDrag = true }, { $0.keepsWorkingSurface = true },
            { $0.captureControls = true }, { $0.suspended = true }, { $0.running = false }
        ] {
            let protected = fixture()
            protected.open(nil, takeFocus: false)
            leave(protected)
            protect(protected)
            DispatchQueue.main.advance(1)
            suite.expect(protected.closures == 0 && protected.hoverWork == nil,
                   "a pending departure cannot interrupt pinning, dragging, capture, a menu or suspension")
        }
        let clicked = fixture()
        clicked.open(nil, takeFocus: true)
        leave(clicked)
        DispatchQueue.main.advance(1)
        suite.expect(clicked.closures == 0, "a panel opened by click stays open when the pointer leaves")

        let keyboard = fixture()
        keyboard.open(nil, takeFocus: false)
        leave(keyboard)
        AssistiveKeyboard.active = true
        DispatchQueue.main.advance(1)
        expect(keyboard.closures == 0, "moving to the Accessibility Keyboard preserves the working panel")

        let popover = fixture()
        popover.open(nil, takeFocus: false)
        popover.childWindowFrames = [CGRect(x: popover.geometry.screen.minX, y: popover.geometry.screen.minY,
                                            width: 240, height: 200)]
        leave(popover)
        DispatchQueue.main.advance(1)
        expect(popover.closures == 0 && popover.inside,
               "moving into a popover hanging from the island keeps a hover-opened panel")
        notificationContracts(fixture: fixture, leave: leave, expect: expect)
        trackNoticeContracts(fixture: fixture, expect: expect)
        musicStripContracts(fixture: fixture, leave: leave, expect: expect)
        musicStripClickContracts(fixture: fixture, leave: leave, expect: expect)
        musicStripCapsuleSizingContracts(fixture: fixture, leave: leave, expect: expect)
        shelfDragContracts(fixture: fixture, expect: expect)
    }

    /// A shelf tile dragged out of the open island closes it once the tile
    /// stays out for the close delay, so what the island covers, such as a
    /// browser's tabs, can take the drop.
    private static func shelfDragContracts(fixture: (Bool) -> Service, expect: (Bool, String) -> Void) {
        func dragging(physical: Bool = false) -> (Service, inside: CGPoint, outside: CGPoint) {
            let service = fixture(physical)
            service.open(.files, takeFocus: true)
            service.heldDrag = true
            let island = service.geometry.frame(for: service.surfaceSize)
            // Just below the open island, where a browser's tabs sit.
            return (service, CGPoint(x: island.midX, y: island.midY), CGPoint(x: island.midX, y: island.minY - 20))
        }
        func move(_ service: Service, to point: CGPoint) {
            NSEvent.mouseLocation = point
            service.shelfDragMoved(to: point)
        }
        for physical in [false, true] {
            let (service, inside, outside) = dragging(physical: physical)
            move(service, to: inside)
            DispatchQueue.main.advance(1)
            expect(service.expanded && service.closures == 0 && service.shelfDragExitWork == nil,
                   "a tile dragged within the island keeps it open")
            move(service, to: outside)
            let exit = service.shelfDragExitWork
            DispatchQueue.main.advance(0.1)
            move(service, to: outside)
            expect(exit != nil && service.shelfDragExitWork === exit && service.expanded,
                   "further moves outside keep the first deadline")
            move(service, to: inside)
            DispatchQueue.main.advance(1)
            expect(service.expanded && service.closures == 0 && service.heldDrag,
                   "a tile brought back before the close delay keeps the island open")
            move(service, to: outside)
            DispatchQueue.main.advance(0.1)
            move(service, to: inside)
            DispatchQueue.main.advance(0.05)
            move(service, to: outside)
            DispatchQueue.main.advance(0.1)
            expect(service.expanded, "leaving again starts the close delay over")
            move(service, to: inside)
            DispatchQueue.main.advance(1)
            move(service, to: outside)
            DispatchQueue.main.advance(0.17)
            expect(service.expanded, "the island waits for the close delay before stepping aside")
            DispatchQueue.main.advance(0.02)
            expect(!service.expanded && service.closures == 1 && !service.heldDrag
                   && service.shelfDragExitWork == nil,
                   "a tile that stays out closes the island on either display and lets the drag go on without it")
            move(service, to: outside)
            expect(service.shelfDragExitWork == nil, "a closed island has nothing left to close")
        }

        let slow = dragging()
        UserDefaults.standard.closeDelay = 0.6
        move(slow.0, to: slow.outside)
        DispatchQueue.main.advance(0.5)
        expect(slow.0.expanded, "a longer close delay keeps the island a little longer")
        DispatchQueue.main.advance(0.11)
        expect(!slow.0.expanded, "the island steps aside after the chosen close delay")

        // Pinning, a menu or dialog, or a popover under the pointer keeps the
        // island, as an ending drag does.
        let protections: [(Service, CGPoint) -> Void] = [
            { service, _ in service.pinned = true },
            { service, _ in service.keepsWorkingSurface = true },
            { service, outside in service.childWindowFrames = [CGRect(x: outside.x - 50, y: outside.y - 50,
                                                                     width: 100, height: 100)] },
            { service, _ in service.heldDrag = false },
        ]
        for protect in protections {
            let held = dragging()
            protect(held.0, held.outside)
            move(held.0, to: held.outside)
            DispatchQueue.main.advance(1)
            expect(held.0.expanded && held.0.closures == 0,
                   "pinning, a menu or dialog, a popover or a finished drag keeps the island open")
        }
        let ended = dragging()
        move(ended.0, to: ended.outside)
        ended.0.heldDrag = false
        DispatchQueue.main.advance(1)
        expect(ended.0.expanded && ended.0.closures == 0, "a drag that ends before the delay leaves the island alone")
    }

    /// The production capsule sizing branch must measure the same song the
    /// view shows through a nameless reading, without lending that hold to copies.
    private static func musicStripCapsuleSizingContracts(fixture: (Bool) -> Service, leave: (Service) -> Void,
                                                         expect: (Bool, String) -> Void) {
        let music = NotchMusicService.shared
        defer { music.playback = nil; music.reset() }
        let service = fixture(false)
        UserDefaults.standard.enabled = false
        service.geometry = NotchGeometry(screen: service.geometry.screen, safeAreaTop: 0, cameraWidth: 0,
                                          menuBarHeight: 24, compactSideRoom: 500, silhouette: .capsule)
        service.compactActivity = .music
        service.updateBounds()
        let title = "A considerably longer song title whose name must keep its width"
        let context = NotchPlaybackContext(pid: 42, revision: UUID())
        func reading(_ title: String?, pid: Int32 = 42, context: NotchPlaybackContext?, playing: Bool = false) -> NotchPlayback {
            NotchPlayback(track: RadialNowPlayingSnapshot(title: title, artist: title == nil ? nil : "Artist", album: nil,
                                                          artworkData: nil, appBundleIdentifier: "org.example.player", appPID: pid),
                          isPlaying: playing, elapsed: 0, duration: 200, rate: playing ? 1 : 0, sampledAt: Date(),
                          canSeek: false, commandContext: context, canSendCommandsDirectly: true)
        }
        func size(_ title: String?, geometry: NotchGeometry? = nil) -> CGSize {
            NotchCapsuleLayout.musicSurface(title: title, geometry: geometry ?? service.geometry)
        }
        func holdSong() {
            music.playback = reading(title, context: context, playing: true)
            service.presentedMusic = NotchCompactMusicSnapshot(title: title)
            service.hoverMusicStrip(.bars, entered: true)
            service.activateMusicStrip()
        }
        music.playback = reading(title, context: context, playing: true)
        service.hover(true)
        service.hoverMusicStrip(.cover, entered: true)
        DispatchQueue.main.advance(NotchMusicStripLayout.namingDelay + 0.01)
        let before = service.capsuleStripSize(for: .music, companion: nil)
        expect(service.musicStripNamesSong && before == size(title),
               "a named capsule measures its live song before a pause")
        holdSong()
        music.playback = reading(title, context: context)
        service.endMusicStripSong(music.playback)
        expect(service.musicStripHeldSong == context && service.musicStripStandIn(for: music.playback) == nil
               && service.capsuleStripSize(for: .music, companion: nil) == before,
               "the paused song's named reading needs no stand-in and keeps the capsule's width")

        music.playback = reading(nil, context: nil)
        service.endMusicStripSong(music.playback)
        let shown = service.musicStripStandIn(for: music.playback)
        expect(shown?.playback.track.title == title
               && service.capsuleStripSize(for: .music, companion: nil) == size(shown?.playback.track.title)
               && service.capsuleStripSize(for: .music, companion: nil) == before,
               "a nameless reading keeps the held title's width, so the capsule's ends stay under the pointer")

        let copy = NotchGeometry(screen: service.geometry.screen, safeAreaTop: 0, cameraWidth: 0,
                                 menuBarHeight: 20, compactSideRoom: 200, silhouette: .capsule)
        let fallback = FeatureStrings.radialMenu(L10n.shared.language).mediaNowPlaying
        expect(service.capsuleStripSize(for: .music, companion: nil, geometry: copy) == size(nil, geometry: copy),
               "another display's capsule ignores the pointer's request to name the song")
        service.capsuleMusicTitleShown = true
        expect(service.capsuleStripSize(for: .music, companion: nil, geometry: copy) == size(fallback, geometry: copy),
               "a copy naming a new reading uses its own geometry and live title, never the pointer's held song")
        service.heldMusic = NotchCompactMusicSnapshot(title: "Previous song")
        expect(service.capsuleStripSize(for: .music, companion: nil) == size("Previous song")
               && service.capsuleStripSize(for: .music, companion: nil, geometry: copy) == size("Previous song", geometry: copy),
               "a song held for its notice takes precedence on both the island and its copies")
        service.heldMusic = nil
        service.capsuleMusicTitleShown = false

        music.playback = reading("Next", context: NotchPlaybackContext(pid: 42, revision: UUID()))
        service.endMusicStripSong(music.playback)
        expect(service.musicStripHeldSong == nil && service.musicStripStandIn(for: music.playback) == nil
               && service.capsuleStripSize(for: .music, companion: nil) == size("Next"),
               "the next named song replaces the hold and supplies the capsule's width")
        holdSong()
        music.playback = reading(nil, pid: 43, context: nil)
        service.endMusicStripSong(music.playback)
        expect(service.musicStripHeldSong == nil && service.musicStripStandIn(for: music.playback) == nil
               && service.capsuleStripSize(for: .music, companion: nil) == size(fallback),
               "another player's nameless reading never borrows the previous player's title or width")
        holdSong()
        music.playback = reading(nil, context: nil)
        service.endMusicStripSong(music.playback)
        leave(service)
        expect(service.musicStripHeldSong == nil && service.musicStripStandIn(for: music.playback) == nil
               && !service.musicStripNamesSong && service.capsuleStripSize(for: .music, companion: nil) == size(nil),
               "leaving the island releases the held song and the width requested by hover")
    }

    /// A click on the bars while they show the button plays or pauses the
    /// song in place. Anywhere else, or for a player that cannot take the
    /// command, the strip opens the island as before.
    private static func musicStripClickContracts(fixture: (Bool) -> Service, leave: (Service) -> Void,
                                                 expect: (Bool, String) -> Void) {
        let context = NotchPlaybackContext(pid: 42, revision: UUID())
        func song(playing: Bool = true, direct: Bool = true) -> NotchPlayback {
            NotchPlayback(track: RadialNowPlayingSnapshot(title: "Song", artist: "Artist", album: nil, artworkData: nil,
                                                          appBundleIdentifier: "org.example.player", appPID: 42),
                          isPlaying: playing, elapsed: 0, duration: 200, rate: playing ? 1 : 0, sampledAt: Date(),
                          canSeek: false, commandContext: context, canSendCommandsDirectly: direct)
        }
        let music = NotchMusicService.shared
        defer { music.playback = nil; music.reset() }
        func strip(_ playback: NotchPlayback = song()) -> Service {
            let service = fixture(true)
            UserDefaults.standard.enabled = false
            service.compactActivity = .music
            service.updateBounds()
            music.reset()
            music.playback = playback
            service.hover(true)
            return service
        }
        let cover = strip()
        cover.hoverMusicStrip(.cover, entered: true)
        cover.activateMusicStrip()
        expect(cover.openedActivities == [.music] && music.sent.isEmpty && !cover.musicStripShowsControl,
               "a click on the cover still opens the island on the song")

        let bars = strip()
        bars.hoverMusicStrip(.bars, entered: true)
        expect(bars.musicStripShowsControl, "resting on the bars shows the button for a player that takes commands")
        bars.activateMusicStrip()
        expect(bars.openedActivities.isEmpty && music.sent == [context] && bars.musicStripRequest == false
               && bars.musicStripHeldSong == context,
               "a click on the button pauses in place, shows the paused word at once, and keeps the song while the pointer stays")
        bars.activateMusicStrip()
        expect(music.sent == [context, context] && bars.musicStripRequest == true && bars.musicStripHeldSong == context,
               "a second click before the player answers asks for the state after the first, and the song stays meanwhile")
        DispatchQueue.main.advance(1.6)
        expect(bars.musicStripRequest == nil, "a player that never answers gets its own word back after a moment")
        bars.activateMusicStrip()
        let syncsBeforeLeaving = bars.menuSpaceSyncs
        leave(bars)
        expect(bars.musicStripHeldSong == nil && bars.musicStripPointer == nil && !bars.musicStripShowsControl,
               "leaving the island lets a song paused from the button go, as any paused song does")
        expect(bars.menuSpaceSyncs > syncsBeforeLeaving, "and the menus' room follows the strip that goes with it")

        // A player can drop the song's name for a moment and give it back as a new recording.
        func reading(_ title: String?, pid: Int32 = 42, context: NotchPlaybackContext?) -> NotchPlayback {
            NotchPlayback(track: RadialNowPlayingSnapshot(title: title, artist: title == nil ? nil : "Artist", album: nil,
                                                          artworkData: nil, appBundleIdentifier: "org.example.player",
                                                          appPID: pid),
                          isPlaying: false, elapsed: 0, duration: 200, rate: 0, sampledAt: Date(), canSeek: false,
                          commandContext: context)
        }
        let blanking = strip()
        blanking.presentedMusic = NotchCompactMusicSnapshot(title: "Song")
        blanking.hoverMusicStrip(.bars, entered: true)
        blanking.activateMusicStrip()
        let refreshesBefore = blanking.refreshes
        expect(blanking.musicStripStandIn(for: music.playback) == nil, "a reading with its name needs no stand-in")
        music.playback = reading(nil, context: nil)
        blanking.endMusicStripSong(music.playback)
        expect(blanking.musicStripHeldSong == context && blanking.refreshes == refreshesBefore,
               "a reading from the held song's player without its name keeps the song held")
        expect(blanking.musicStripStandIn(for: music.playback) == NotchCompactMusicSnapshot(title: "Song"),
               "and the strip keeps showing the held song whole meanwhile")
        expect(blanking.musicStripStandIn(for: reading(nil, pid: 43, context: nil)) == nil,
               "another player's reading without a name gets no stand-in")
        music.playback = song()
        expect(!NotchPlayback.sameRecording(reading(nil, context: nil), reading(nil, pid: 43, context: nil))
               && NotchPlayback.sameRecording(reading(nil, context: nil), reading(nil, context: nil))
               && !NotchPlayback.sameRecording(song(), reading(nil, context: nil)),
               "readings without a name are told apart by their player, so another player's reaches the hold")
        let returned = NotchPlaybackContext(pid: 42, revision: UUID())
        blanking.endMusicStripSong(reading("Song", context: returned))
        expect(blanking.musicStripHeldSong == returned, "the same song back as a new recording keeps its hold")
        blanking.endMusicStripSong(reading("Other", context: NotchPlaybackContext(pid: 42, revision: UUID())))
        expect(blanking.musicStripHeldSong == nil && blanking.refreshes == refreshesBefore + 1,
               "another song from the same player ends the hold")
        let replaced = strip()
        replaced.hoverMusicStrip(.bars, entered: true)
        replaced.activateMusicStrip()
        replaced.endMusicStripSong(reading(nil, pid: 43, context: nil))
        expect(replaced.musicStripHeldSong == nil, "another player's reading without a name ends it too")

        let slow = strip(song(direct: false))
        slow.hoverMusicStrip(.bars, entered: true)
        slow.activateMusicStrip()
        expect(music.sent == [context] && slow.musicStripRequest == nil && slow.musicStripHeldSong == context,
               "a player reached another way pauses too, but waits for its own word")
        music.performs = false
        music.commandPending = true
        expect(slow.musicStripShowsControl, "a command still on its way keeps the button")
        music.accepts = false
        slow.activateMusicStrip()
        expect(slow.openedActivities.isEmpty, "and a click meanwhile never opens the island instead")
        expect(slow.toggleMusicStripSong(), "VoiceOver's play or pause waits for it too, rather than opening the page")

        // Between songs the player takes no command, though it still looks able to.
        let gap = strip()
        music.accepts = false
        gap.hoverMusicStrip(.bars, entered: true)
        expect(gap.musicStripShowsControl && !gap.toggleMusicStripSong() && gap.musicStripHeldSong == nil
               && gap.musicStripRequest == nil,
               "a command the player refuses holds no song and asks for nothing, so VoiceOver opens the page instead")
        gap.activateMusicStrip()
        expect(gap.openedActivities.isEmpty && gap.musicStripHeldSong == nil, "and a click on the button stays a no-op")

        let refused = strip()
        music.performs = false
        refused.hoverMusicStrip(.bars, entered: true)
        refused.activateMusicStrip()
        expect(!refused.musicStripShowsControl && refused.openedActivities == [.music] && music.sent.isEmpty,
               "a player that cannot take the command keeps its bars, and a click opens its page")

        let skipping = strip()
        skipping.heldMusic = NotchCompactMusicSnapshot(title: "Old")
        skipping.hoverMusicStrip(.bars, entered: true)
        expect(!skipping.musicStripShowsControl && !skipping.toggleMusicStripSong() && music.sent.isEmpty,
               "the song a skip left on the strip has no button, so a click never reaches the next song")

        let stillBars = strip()
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = true
        stillBars.hover(true)
        stillBars.hoverMusicStrip(.bars, entered: true)
        let followedBefore = !NSEvent.global.isEmpty
        stillBars.activateMusicStrip()
        expect(!followedBefore && stillBars.musicStripHeldSong == context && !NSEvent.global.isEmpty,
               "with Reduce Motion, a song paused from the button keeps the pointer followed until it leaves")
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false

        let away = strip()
        away.inside = false
        expect(away.toggleMusicStripSong() && away.musicStripHeldSong == nil && music.sent == [context],
               "playing or pausing with no pointer on the island, as VoiceOver does, lets a paused song go")

        let empty = strip()
        music.playback = nil
        expect(!empty.toggleMusicStripSong() && music.sent.isEmpty, "nothing playing leaves nothing to toggle")
    }

    /// The closed music strip names its song for a pointer resting on its
    /// cover and keeps it named while the pointer stays on the island. It
    /// answers the pointer only where hovering never opens the island.
    private static func musicStripContracts(fixture: (Bool) -> Service, leave: (Service) -> Void,
                                            expect: (Bool, String) -> Void) {
        func strip(_ physical: Bool, capsule: Bool = false) -> Service {
            let service = fixture(physical)
            if capsule {
                service.geometry = NotchGeometry(screen: service.geometry.screen, safeAreaTop: 0, cameraWidth: 0,
                                                 menuBarHeight: 22, compactSideRoom: 64, silhouette: .capsule)
            }
            UserDefaults.standard.enabled = false
            service.compactActivity = .music
            service.updateBounds()
            return service
        }
        for (physical, capsule) in [(false, false), (true, false), (false, true)] {
            let named = strip(physical, capsule: capsule)
            named.hover(true)
            expect(named.musicStripAnswers(.cover) && named.musicStripAnswers(.bars),
                   "the music strip of an island opened by a click answers the pointer")
            named.hoverMusicStrip(.cover, entered: true)
            let refreshes = named.refreshes
            DispatchQueue.main.advance(NotchMusicStripLayout.namingDelay - 0.01)
            expect(!named.musicStripNamed && named.refreshes == refreshes,
                   "a pass over the cover on the way elsewhere leaves the song unnamed")
            DispatchQueue.main.advance(0.02)
            expect(named.musicStripNamed && named.musicStripFitsInPlace && named.musicNamingWork == nil
                   && (capsule ? named.capsuleMusicRefreshes == 1 : named.refreshes == refreshes + 1),
                   "resting on the cover names the song, fitting the strip in place")
            named.hoverMusicStrip(.bars, entered: true)
            named.hoverMusicStrip(.cover, entered: false)
            expect(named.musicStripNamed && named.musicStripPointer == .bars,
                   "the song stays named while the pointer moves on to the bars, whatever order the reports take")
            named.hoverMusicStrip(.bars, entered: false)
            expect(named.musicStripPointer == nil && named.musicStripNamed,
                   "leaving the bars for the camera keeps the name and drops the button")
            let beforeLeaving = named.refreshes
            leave(named)
            expect(!named.musicStripNamed && named.musicStripPointer == nil && named.refreshes == beforeLeaving + 1,
                   "leaving the island takes the name back in the same refresh as the emphasis")
        }

        // Without the emphasis, only the name going back calls for a refresh.
        let still = strip(true)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = true
        still.hover(true)
        still.hoverMusicStrip(.cover, entered: true)
        DispatchQueue.main.advance(NotchMusicStripLayout.namingDelay + 0.01)
        let namedRefreshes = still.refreshes
        leave(still)
        expect(!still.hoverEmphasized && !still.musicStripNamed && still.refreshes == namedRefreshes + 1,
               "with Reduce Motion, leaving still fits the strip back to its cover and bars")
        // A pass up through the top edge, or a name narrowing past a still
        // pointer, can leave AppKit's exit unreported.
        let unreported = strip(true)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = true
        unreported.hover(true)
        unreported.hoverMusicStrip(.cover, entered: true)
        DispatchQueue.main.advance(NotchMusicStripLayout.namingDelay + 0.01)
        expect(unreported.musicStripNamed && !NSEvent.global.isEmpty && !NSEvent.local.isEmpty,
               "with Reduce Motion, the pointer is still followed while the strip names its song")
        NSEvent.mouseLocation = CGPoint(x: unreported.geometry.screen.minX, y: unreported.geometry.screen.minY)
        NSEvent.global.values.forEach { $0(NSEvent()) }
        expect(!unreported.inside && !unreported.musicStripNamed && NSEvent.global.isEmpty && NSEvent.local.isEmpty,
               "so the next move off the island takes the name back, and following ends with it")
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false

        let passing = strip(true)
        passing.hover(true)
        passing.hoverMusicStrip(.cover, entered: true)
        DispatchQueue.main.advance(0.1)
        passing.hoverMusicStrip(.cover, entered: false)
        DispatchQueue.main.advance(1)
        expect(!passing.musicStripNamed && passing.musicNamingWork == nil,
               "leaving the cover before the moment passes keeps the song unnamed")
        passing.hoverMusicStrip(.cover, entered: true)
        leave(passing)
        DispatchQueue.main.advance(1)
        expect(!passing.musicStripNamed && passing.musicNamingWork == nil && passing.musicStripPointer == nil,
               "leaving the island from the cover keeps the song unnamed")

        // SwiftUI can report the cover before the window reports the pointer.
        let early = strip(true)
        early.inside = false
        early.hoverMusicStrip(.cover, entered: true)
        early.hover(true)
        expect(early.musicStripPointer == .cover && early.musicNamingWork != nil,
               "the window reporting the pointer after the cover keeps the cover's report")
        DispatchQueue.main.advance(NotchMusicStripLayout.namingDelay + 0.01)
        expect(early.musicStripNamed, "and the song is named after the same moment")

        let stale = strip(true)
        stale.musicStripNamed = true
        stale.hover(true)
        expect(!stale.musicStripNamed, "coming back onto the island starts from the cover and bars")

        let unknown = strip(true)
        unknown.hover(true)
        unknown.hoverMusicStrip(.cover, entered: true)
        unknown.windowHost?.rect = .zero
        NSEvent.mouseLocation = CGPoint(x: unknown.geometry.screen.minX, y: unknown.geometry.screen.minY)
        unknown.inside = false
        DispatchQueue.main.advance(1)
        expect(!unknown.musicStripNamed, "a pointer no longer on the island never gets the song named")

        for (opens, expands, hides) in [(true, true, false), (true, true, true)] {
            let opening = strip(true)
            UserDefaults.standard.enabled = opens
            UserDefaults.standard.expands = expands
            UserDefaults.standard.hides = hides
            opening.hoverMusicStrip(.cover, entered: true)
            opening.hoverMusicStrip(.bars, entered: true)
            expect(!opening.musicStripAnswers(.cover) && !opening.musicStripAnswers(.bars)
                   && opening.musicStripPointer == nil && opening.musicNamingWork == nil,
                   "an island that opens or appears on hover leaves its strip to that opening")
        }
        let preview = strip(true)
        UserDefaults.standard.enabled = true
        UserDefaults.standard.expands = false
        expect(preview.musicStripAnswers(.cover) && preview.musicStripAnswers(.bars),
               "an island that only previews on hover keeps its strip's answers")
        for block: (Service) -> Void in [{ $0.expanded = true }, { $0.peeking = true }, { $0.dragPlaceholder = true },
                                         { $0.captureControls = true }, { $0.compactActivity = .timer },
                                         { $0.hiddenInFullscreen = true },
                                         { $0.notice = NotchNotice(event: .volume, title: "Volume", detail: "50%",
                                                                   symbol: "speaker.wave.2.fill", level: 0.5) }] {
            let other = strip(true)
            block(other)
            expect(!other.musicStripAnswers(.cover) && !other.musicStripAnswers(.bars),
                   "anything else on the island takes the strip's place for the pointer")
        }
        for opens in [false, true] {
            let picking = strip(true)
            UserDefaults.standard.enabled = opens
            picking.compactActivities = [.music, .timer]
            picking.hover(true)
            picking.hoverMusicStrip(.cover, entered: true)
            DispatchQueue.main.advance(1)
            expect(picking.showsCompactActivityPicker && !picking.musicStripNamed && picking.musicStripPointer == nil,
                   "the strip at the top of the activity picker has no room to name the song")
            picking.hoverMusicStrip(.bars, entered: true)
            expect(picking.musicStripPointer == .bars && picking.musicStripAnswers(.bars),
                   "but its bars still become the button, even where hover would otherwise open the island")
        }

        // Where the menus leave a capsule no wings, a preview opens on hover.
        let crowded = strip(false, capsule: true)
        UserDefaults.standard.enabled = true
        UserDefaults.standard.expands = false
        expect(crowded.musicStripAnswers(.cover) && crowded.musicStripAnswers(.bars),
               "precondition: a capsule with wings keeps its strip's answers while previews open on hover")
        crowded.geometry.compactSideRoom = 30
        crowded.updateBounds()
        expect(crowded.compactActivityGeometry.compactActivityWingWidth == 0
               && !crowded.musicStripAnswers(.cover) && !crowded.musicStripAnswers(.bars),
               "a capsule without wings leaves its strip to the preview that opens over it")

        // A capsule names a new song for a moment. Only a rest on its cover
        // keeps it named after that, as at any other time.
        let starting = strip(false, capsule: true)
        starting.hover(true)
        starting.nameCapsuleSong()
        expect(starting.capsuleMusicTitleShown && starting.musicTitleWork != nil, "precondition: a new song is named")
        DispatchQueue.main.advance(4.01)
        expect(!starting.capsuleMusicTitleShown && !starting.musicStripNamed && starting.musicTitleWork == nil,
               "a pointer elsewhere on the capsule lets the name go after its moment")
        let resting = strip(false, capsule: true)
        resting.hover(true)
        resting.nameCapsuleSong()
        resting.hoverMusicStrip(.cover, entered: true)
        DispatchQueue.main.advance(4.01)
        expect(!resting.capsuleMusicTitleShown && resting.musicStripNamesSong,
               "a pointer resting on the cover keeps the song named when its moment ends")
        leave(resting)
        expect(!resting.musicStripNamed, "leaving takes the name back")
        let unattended = strip(false, capsule: true)
        unattended.nameCapsuleSong()
        DispatchQueue.main.advance(4.01)
        expect(!unattended.capsuleMusicTitleShown && !unattended.musicStripNamed,
               "with no pointer on it, the capsule lets the name go after its moment")

        // The song a skip held goes back to the live one, which a named strip fits.
        let releasing = strip(true)
        releasing.hover(true)
        releasing.hoverMusicStrip(.cover, entered: true)
        DispatchQueue.main.advance(NotchMusicStripLayout.namingDelay + 0.01)
        releasing.heldMusic = NotchCompactMusicSnapshot(title: "Old")
        releasing.musicStripFitsInPlace = false
        let beforeRelease = releasing.refreshes
        releasing.releaseTrackHold()
        expect(releasing.heldMusic == nil && releasing.musicStripFitsInPlace && releasing.refreshes == beforeRelease + 1,
               "a strip naming the song a skip held fits the live song's name in place")
        let unnamed = strip(true)
        unnamed.heldMusic = NotchCompactMusicSnapshot(title: "Old")
        let beforePlain = unnamed.refreshes
        unnamed.releaseTrackHold()
        expect(unnamed.heldMusic == nil && unnamed.refreshes == beforePlain && !unnamed.musicStripFitsInPlace,
               "an unnamed strip takes the live song with no refresh of its own")
    }

    /// A new song's notice waits for playback to settle, and the compact
    /// strip keeps the song it showed until the notice covers it.
    private static func trackNoticeContracts(fixture: (Bool) -> Service, expect: (Bool, String) -> Void) {
        func song(_ title: String, playing: Bool = true) -> NotchPlayback {
            NotchPlayback(track: RadialNowPlayingSnapshot(title: title, artist: "Artist", album: nil, artworkData: nil,
                                                          appBundleIdentifier: "org.example.player", appPID: 42),
                          isPlaying: playing, elapsed: 0, duration: 200, rate: 1, sampledAt: Date(), canSeek: false)
        }
        defer { NotchMusicService.shared.playback = nil }
        let skipped = fixture(false)
        skipped.presentedMusic = NotchCompactMusicSnapshot(title: "Old")
        NotchMusicService.shared.playback = song("New")
        skipped.scheduleTrackNotice()
        expect(skipped.heldMusic?.title == "Old" && skipped.notice == nil,
               "a new song leaves the strip on the song it showed while the notice waits")
        DispatchQueue.main.advance(0.3)
        skipped.presentedMusic = NotchCompactMusicSnapshot(title: "New")
        NotchMusicService.shared.playback = song("Newer")
        skipped.scheduleTrackNotice()
        DispatchQueue.main.advance(0.49)
        expect(skipped.heldMusic?.title == "Old" && skipped.notice == nil,
               "skipping again restarts the wait and keeps the song still on screen")
        DispatchQueue.main.advance(0.02)
        expect(skipped.notice?.event == .track && skipped.notice?.title == "Newer" && skipped.heldMusic == nil,
               "the notice shows where playback settled and releases the strip behind it")
        for block: (Service) -> Void in [{ $0.expanded = true },
                                         { _ in NotchMusicService.shared.playback = song("New", playing: false) }] {
            let blocked = fixture(false)
            blocked.presentedMusic = NotchCompactMusicSnapshot(title: "Old")
            NotchMusicService.shared.playback = song("New")
            blocked.scheduleTrackNotice()
            block(blocked)
            DispatchQueue.main.advance(0.5)
            expect(blocked.notice == nil && blocked.heldMusic == nil,
                   "a notice that cannot show releases the strip to the current song")
        }
        let hidden = fixture(false)
        NotchMusicService.shared.playback = song("New")
        hidden.scheduleTrackNotice()
        expect(hidden.heldMusic == nil, "nothing is held when the strip was not on screen")

        // A long gap takes the strip away before the next song plays.
        let arriving = fixture(false)
        NotchMusicService.shared.playback = song("New")
        arriving.scheduleTrackNotice()
        expect(arriving.awaitsTrackNotice && arriving.heldMusic == nil,
               "a new song with no strip song to keep waits for its notice too")
        DispatchQueue.main.advance(0.5)
        expect(arriving.notice?.title == "New" && !arriving.awaitsTrackNotice && arriving.menuSpaceSyncs == 1,
               "the notice shows the song first, and the closed island may show it after, with its menu room read again")
        let unnoticed = fixture(false)
        NotchMusicService.shared.playback = song("New")
        unnoticed.scheduleTrackNotice()
        unnoticed.expanded = true
        let refreshes = unnoticed.refreshes
        DispatchQueue.main.advance(0.5)
        expect(unnoticed.notice == nil && !unnoticed.awaitsTrackNotice && unnoticed.refreshes > refreshes,
               "a song whose notice cannot show is released to the island at once")
        let kept = fixture(false)
        kept.presentedMusic = NotchCompactMusicSnapshot(title: "Old")
        NotchMusicService.shared.playback = song("New")
        kept.scheduleTrackNotice()
        expect(!kept.awaitsTrackNotice && kept.heldMusic?.title == "Old",
               "a song on the strip is kept in place instead")
        let ending = fixture(false)
        ending.holdEndingTrack()
        expect(ending.heldMusic == nil, "nothing is held for a song that was not on the strip")
        ending.presentedMusic = NotchCompactMusicSnapshot(title: "Old")
        ending.holdEndingTrack()
        ending.presentedMusic = NotchCompactMusicSnapshot(title: "Other")
        ending.holdEndingTrack()
        expect(ending.heldMusic?.title == "Old", "a song that ends leaves the strip as the song it showed")
    }

    /// A mirrored banner arrives with its own dismissal pending, as `show`
    /// leaves it when the pointer is elsewhere.
    private static func notificationContracts(fixture: (Bool) -> Service, leave: (Service) -> Void,
                                              expect: (Bool, String) -> Void) {
        let volume = NotchNotice(event: .volume, title: "Volume", detail: "50%", symbol: "speaker.wave.2.fill", level: 0.5)
        func banner(_ body: String = "Hello", title: String = "Alex") -> NotchNotice {
            NotchNotice(event: .systemNotification, title: title, detail: body, symbol: "bell.fill",
                        notification: NotchNotificationContent(app: "Chat", title: title, subtitle: "", body: body),
                        notificationID: UUID())
        }
        func arrive(_ service: Service, _ notice: NotchNotice = banner()) {
            service.notice = notice
            service.scheduleNoticeDismissal(after: notice.event.duration)
            service.updateBounds()
        }
        for physical in [false, true] {
            let service = fixture(physical)
            arrive(service)
            service.hover(true)
            expect(service.hoverWork != nil && service.notice != nil,
                   "a banner under the pointer waits for a deliberate hover")
            DispatchQueue.main.advance(0.20)
            expect(!service.noticeExpanded && service.openings == 0, "the preview honors the activation delay")
            DispatchQueue.main.advance(0.06)
            expect(service.noticeExpanded && service.openings == 0 && service.feedbacks == 1 && service.hoverWork == nil,
                   "a deliberate hover opens the whole message in place rather than the island's page")
            expect(service.surfaceSize.width == service.geometry.notificationPreviewWidth
                   && service.surfaceSize.height > service.geometry.notice.height,
                   "the held preview grows into a card sized for its message")
            DispatchQueue.main.advance(5)
            expect(service.noticeExpanded && service.notice != nil, "an opened preview stays as long as the pointer does")
            service.hover(true) // A tracking re-entry after the resize.
            expect(service.hoverWork == nil && service.noticeWork == nil, "re-entry over an open preview schedules nothing")
            leave(service)
            DispatchQueue.main.advance(0.10)
            expect(service.notice != nil, "leaving gives the same short grace an expanded island gets")
            DispatchQueue.main.advance(0.09)
            expect(service.notice == nil && !service.noticeExpanded && service.closures == 0,
                   "leaving an opened preview closes it without touching the island's page")
        }

        let pass = fixture(false)
        arrive(pass)
        pass.hover(true)
        DispatchQueue.main.advance(0.10)
        leave(pass)
        DispatchQueue.main.advance(0.20)
        expect(!pass.noticeExpanded && pass.notice != nil && pass.noticeWork != nil,
               "a quick pass neither opens the preview nor drops the banner")
        DispatchQueue.main.advance(2.9)
        expect(pass.notice != nil, "after a pass the banner gets its full time again")
        DispatchQueue.main.advance(0.2)
        expect(pass.notice == nil, "the restarted banner still ends on its own")

        let clickOnly = fixture(false)
        UserDefaults.standard.enabled = false
        arrive(clickOnly)
        clickOnly.hover(true)
        DispatchQueue.main.advance(2)
        expect(clickOnly.noticeWork != nil && clickOnly.notice != nil && !clickOnly.noticeExpanded && clickOnly.hoverWork == nil,
               "without opening on hover a banner keeps its timer under the pointer instead of holding")
        DispatchQueue.main.advance(0.9)
        expect(clickOnly.notice != nil, "the banner stays for its full display time under the pointer")
        DispatchQueue.main.advance(0.2)
        expect(clickOnly.notice == nil, "and then expires without waiting for the pointer to leave")

        let clickOnlyArrival = fixture(false)
        UserDefaults.standard.enabled = false
        clickOnlyArrival.hover(true)
        expect(clickOnlyArrival.inside && clickOnlyArrival.openings == 0 && !clickOnlyArrival.noticeExpanded,
               "precondition: the pointer rests on a click-only island")
        expect(clickOnlyArrival.show(banner("Arriving under the pointer")),
               "a banner arrives while the pointer is already over the island")
        expect(clickOnlyArrival.noticeWork != nil && !clickOnlyArrival.noticeExpanded && clickOnlyArrival.hoverWork == nil,
               "without opening on hover an arriving banner still gets its timer under the pointer")
        DispatchQueue.main.advance(2.9)
        expect(clickOnlyArrival.notice != nil, "the arriving banner keeps its full display time")
        DispatchQueue.main.advance(0.2)
        expect(clickOnlyArrival.notice == nil, "then expires under the pointer that never left")

        let suppressedArrival = fixture(false)
        suppressedArrival.hover(true)
        // A page closed under the pointer suppresses hover until the pointer leaves.
        suppressedArrival.hoverState.close(pointerInside: true)
        expect(suppressedArrival.show(banner("After the page closed")),
               "a banner arrives after the page closed under the pointer")
        expect(suppressedArrival.noticeWork != nil && suppressedArrival.hoverWork == nil,
               "the arrival still gets its timer while the pointer suppresses hover")
        suppressedArrival.hover(true) // Another tracking entry for the same presence.
        expect(suppressedArrival.noticeWork != nil,
               "a repeated tracking entry leaves the scheduled dismissal alone")
        DispatchQueue.main.advance(2.9)
        expect(suppressedArrival.notice != nil, "the banner keeps its display time after the repeated entry")
        DispatchQueue.main.advance(0.2)
        expect(suppressedArrival.notice == nil,
               "then expires under the suppressed pointer that never left")

        for cancelDuringDelay in [false, true] {
            let pending = fixture(true)
            arrive(pending)
            pending.hover(true)
            DispatchQueue.main.advance(0.1)
            if cancelDuringDelay {
                pending.keepsWorkingSurface = true
                pending.hover(true)
            } else {
                UserDefaults.standard.enabled = false
                pending.syncNoticeWithPreferences()
            }
            DispatchQueue.main.advance(0.2)
            expect(!pending.noticeExpanded && pending.noticeWork != nil,
                   "losing hover eligibility keeps the compact banner on a timer")
            DispatchQueue.main.advance(3)
            expect(pending.notice == nil, "a declined or cancelled hover cannot leave a banner stuck")
        }

        let stale = fixture(true)
        arrive(stale)
        stale.hover(true)
        DispatchQueue.main.advance(0.1)
        // The new arrival sees the pointer outside before the next tracking event.
        NSEvent.mouseLocation = CGPoint(x: stale.geometry.screen.minX, y: stale.geometry.screen.minY)
        let replacement = banner("New message")
        expect(stale.show(replacement), "a new timed notification replaces the pending hover")
        stale.hover(false)
        DispatchQueue.main.advance(2.95)
        expect(stale.notice?.notificationID == replacement.notificationID && !stale.noticeExpanded,
               "the old hover never opens or dismisses the replacement")
        DispatchQueue.main.advance(0.1)
        expect(stale.notice == nil, "the replacement expires on its own original deadline")

        let preview = fixture(false)
        UserDefaults.standard.expands = false
        arrive(preview)
        preview.hover(true)
        DispatchQueue.main.advance(0.26)
        expect(preview.noticeExpanded && !preview.peeking,
               "hover-preview mode opens the message itself instead of the page strip")

        let suppressed = fixture(false)
        arrive(suppressed)
        suppressed.hoverState.close(pointerInside: true)
        suppressed.hover(true)
        DispatchQueue.main.advance(1)
        expect(!suppressed.noticeExpanded && suppressed.notice != nil && suppressed.noticeWork != nil,
               "a hover suppressed by a click leaves the banner to its own dismissal and does not open it")
        DispatchQueue.main.advance(1.9)
        expect(suppressed.notice != nil, "the suppressed banner keeps its display time")
        DispatchQueue.main.advance(0.2)
        expect(suppressed.notice == nil, "then expires even though the pointer stayed")

        let behind = fixture(false)
        behind.open(nil, takeFocus: true)
        arrive(behind)
        behind.hover(true)
        expect(behind.noticeWork != nil && !behind.noticeExpanded,
               "a banner hidden behind the open island keeps its own timer")

        for protect: (Service) -> Void in [{ $0.keepsWorkingSurface = true }, { _ in AssistiveKeyboard.active = true }] {
            let held = fixture(false)
            arrive(held)
            held.hover(true)
            DispatchQueue.main.advance(0.26)
            expect(held.noticeExpanded, "precondition: the preview is open")
            protect(held)
            leave(held)
            DispatchQueue.main.advance(0.2)
            expect(held.notice == nil && held.closures == 0,
                   "a dialog, menu or the Accessibility Keyboard keeps the island, never a banner the pointer left")
            AssistiveKeyboard.active = false
        }

        let hidden = fixture(false)
        UserDefaults.standard.hides = true
        hidden.windowHost?.visible = false
        arrive(hidden)
        hidden.hover(true)
        DispatchQueue.main.advance(0.26)
        expect(hidden.noticeWork != nil && !hidden.noticeExpanded && hidden.openings == 1,
               "hidden mode reveals the island as usual instead of holding a banner it cannot show")
        // Set to show activity, the hidden island shows the banner, so the
        // pointer holds it and opens it in place as on a visible island.
        let shown = fixture(false)
        UserDefaults.standard.hides = true
        shown.hiddenShowsActivity = true
        arrive(shown)
        shown.hover(true)
        DispatchQueue.main.advance(0.26)
        expect(shown.noticeExpanded && shown.openings == 0 && !shown.hiddenUntilHover,
               "a hidden island set to show activity holds a banner under the pointer and opens it in place")
        shown.notice = nil
        expect(shown.hiddenUntilHover, "with the banner gone, the island waits out of sight again")

        // Notification replacement and preference changes run the production handlers.
        let exitRace = fixture(false)
        arrive(exitRace)
        exitRace.hover(true)
        DispatchQueue.main.advance(0.26)
        leave(exitRace)
        DispatchQueue.main.advance(0.05)
        let fresh = banner("Fresh message after exit")
        expect(exitRace.show(fresh), "a new notification is accepted after exit")
        DispatchQueue.main.advance(0.14)
        expect(exitRace.notice?.notificationID == fresh.notificationID,
               "new notification must survive the previous preview exit deadline")
        expect(!exitRace.noticeExpanded && exitRace.noticeWork != nil,
               "a new message outside the pointer starts as a timed banner")
        DispatchQueue.main.advance(2.9)
        expect(exitRace.notice == nil, "the replacement closes after its own full display time")

        let whileInside = fixture(false)
        arrive(whileInside)
        whileInside.hover(true)
        DispatchQueue.main.advance(0.26)
        let freshInside = banner("Fresh message while inside")
        expect(whileInside.show(freshInside), "a new notification is accepted inside")
        DispatchQueue.main.advance(5)
        expect(whileInside.notice?.notificationID == freshInside.notificationID && whileInside.noticeExpanded,
               "replacing a held notification inside keeps the new message readable")
        UserDefaults.standard.enabled = false
        whileInside.syncNoticeWithPreferences()
        let stillHeld = banner("Replacement after disabling hover")
        expect(whileInside.show(stillHeld), "a replacement can update the already open preview")
        DispatchQueue.main.advance(3.1)
        expect(whileInside.notice?.notificationID == stillHeld.notificationID && whileInside.noticeExpanded,
               "disabling future hover openings preserves a message already being read")
        leave(whileInside)
        DispatchQueue.main.advance(0.2)
        expect(whileInside.notice == nil, "leaving the replacement closes its preview")

        let preferenceChange = fixture(false)
        arrive(preferenceChange)
        preferenceChange.hover(true)
        DispatchQueue.main.advance(0.26)
        UserDefaults.standard.hides = true
        preferenceChange.syncNoticeWithPreferences()
        preferenceChange.windowHost?.visible = false
        leave(preferenceChange)
        DispatchQueue.main.advance(10)
        expect(preferenceChange.notice == nil || preferenceChange.noticeWork != nil,
               "enabling hidden mode must release the held notification after pointer exit")
        UserDefaults.standard.hides = false
        preferenceChange.updateBounds()
        expect(!preferenceChange.noticeExpanded,
               "returning from hidden mode must not resurrect a preview with the pointer elsewhere")

        for expandedPreview in [false, true] {
            let disabled = fixture(false)
            arrive(disabled)
            disabled.hover(true)
            if expandedPreview { DispatchQueue.main.advance(0.26) }
            disabled.routesNotices = false
            disabled.syncNoticeWithPreferences()
            DispatchQueue.main.advance(5)
            expect(disabled.notice == nil && disabled.hoverWork == nil && !disabled.noticeExpanded,
                   "disabling notification routing clears both a pending and an open preview")
        }
        let unchanged = fixture(false)
        arrive(unchanged)
        unchanged.hover(true)
        DispatchQueue.main.advance(0.26)
        unchanged.syncNoticeWithPreferences()
        expect(unchanged.noticeExpanded && unchanged.notice != nil,
               "an unrelated preference sync preserves a readable notification")

        let closingPeek = fixture(false)
        closingPeek.peeking = true
        arrive(closingPeek, volume)
        leave(closingPeek)
        closingPeek.routesNotices = false
        closingPeek.syncNoticeWithPreferences()
        DispatchQueue.main.advance(0.2)
        expect(closingPeek.closures == 1 && !closingPeek.peeking,
               "disabling feedback preserves the island's already scheduled pointer-exit close")

        let replaced = fixture(false)
        arrive(replaced)
        replaced.hover(true)
        DispatchQueue.main.advance(0.26)
        expect(replaced.noticeExpanded, "precondition: the preview is open")
        replaced.notice = volume
        replaced.noticeExpanded = false
        replaced.scheduleNoticeDismissal(after: volume.event.duration)
        leave(replaced)
        DispatchQueue.main.advance(0.2)
        expect(replaced.notice != nil && replaced.noticeWork != nil,
               "leaving after a different notice took over never touches that notice")

        let overPeek = fixture(false)
        UserDefaults.standard.expands = false
        overPeek.hover(true)
        DispatchQueue.main.advance(0.26)
        expect(overPeek.peeking, "precondition: the peek strip is open")
        expect(overPeek.show(banner("While peeking")), "a message is accepted over the peek strip")
        DispatchQueue.main.advance(0.26)
        expect(overPeek.noticeExpanded && !overPeek.peeking, "a message arriving over the peek strip opens as a preview in its place")
        leave(overPeek)
        DispatchQueue.main.advance(0.2)
        expect(overPeek.notice == nil && !overPeek.peeking && overPeek.closures == 0
               && overPeek.surfaceSize == overPeek.geometry.collapsed,
               "closing that preview returns the island to rest without a stale peek strip")

        let pendingOpen = fixture(false)
        pendingOpen.hover(true)
        DispatchQueue.main.advance(0.10)
        expect(pendingOpen.show(banner("Before the island opens")), "a message is accepted while an opening is pending")
        DispatchQueue.main.advance(0.20)
        expect(pendingOpen.openings == 0 && !pendingOpen.noticeExpanded, "the pending opening yields to the banner and the preview waits its own delay")
        DispatchQueue.main.advance(0.06)
        expect(pendingOpen.openings == 0 && pendingOpen.noticeExpanded, "the banner then opens as a preview instead of the island")

        let interrupted = fixture(false)
        arrive(interrupted)
        interrupted.hover(true)
        DispatchQueue.main.advance(0.26)
        expect(interrupted.show(volume) && interrupted.notice?.event == .volume && !interrupted.noticeExpanded,
               "volume feedback takes the place of an open preview as a plain notice")
        DispatchQueue.main.advance(1.7)
        expect(interrupted.notice == nil && interrupted.hoverWork == nil, "that feedback ends on its own and leaves nothing pending")
        leave(interrupted)
        DispatchQueue.main.advance(0.2)
        expect(interrupted.closures == 0 && interrupted.notice == nil, "leaving afterwards has nothing left to close")

        // A new reading of the same level only fits its width; another notice
        // takes its place the usual way.
        let reading = fixture(false)
        let full = NotchNotice(event: .volume, title: "Volume", detail: "100%", symbol: "speaker.wave.3.fill", level: 1)
        let bright = NotchNotice(event: .brightness, title: "Brightness", detail: "100%", symbol: "sun.max.fill", level: 1)
        expect(reading.show(volume) && !reading.noticeFitsInPlace, "a level shown on its own arrives the usual way")
        expect(reading.show(full) && reading.noticeFitsInPlace, "a new reading of the same level eases to its width in place")
        expect(reading.show(bright) && !reading.noticeFitsInPlace, "another kind of notice replaces it the usual way")

        // A burst keeps the banner's width, so the island does not resize
        // with each message and a banner held near its end stays in reach.
        let wide = banner(String(repeating: "A long message in a busy chat ", count: 8))
        let burst = fixture(false)
        leave(burst)
        expect(burst.show(wide) && burst.show(banner("ok")), "precondition: a burst replaces the banner")
        expect(burst.surfaceSize == burst.geometry.noticeSize(wings: wide.wings(in: burst.geometry)),
               "a message replacing a banner still on screen keeps its width")
        DispatchQueue.main.advance(3.1)
        let alone = banner("ok")
        expect(burst.notice == nil && burst.show(alone) && alone.preferredWingWidth < wide.preferredWingWidth
               && burst.surfaceSize == burst.geometry.noticeSize(wings: alone.wings(in: burst.geometry)),
               "the next message on its own takes only the width it needs")
        for original in [wide, banner("ok", title: String(repeating: "Long sender ", count: 8))] {
            let held = fixture(true)
            leave(held)
            expect(held.show(original), "precondition: an asymmetric banner is shown")
            let frame = held.windowHost!.rect
            let wings = original.wings(in: held.geometry)
            let x = wings.leading > wings.trailing ? frame.minX + 4 : frame.maxX - 4
            NSEvent.mouseLocation = CGPoint(x: x, y: frame.midY)
            expect(held.windowHost?.containsHover(NSEvent.mouseLocation) == true
                   && !held.geometry.contains(NSEvent.mouseLocation, in: held.surfaceSize),
                   "the tip of the wider wing is outside a centered hit area")
            DispatchQueue.main.advance(2.9)
            held.hover(true)
            DispatchQueue.main.advance(0.16)
            expect(held.notice?.notificationID == original.notificationID && !held.noticeExpanded,
                   "entering near expiry still gives the pointer its activation delay")
            let fresh = banner("ok")
            expect(held.show(fresh) && held.windowHost?.containsHover(NSEvent.mouseLocation) == true,
                   "a replacement keeps the wider wing under the pointer")
            DispatchQueue.main.advance(0.26)
            expect(held.noticeExpanded && held.notice?.notificationID == fresh.notificationID && held.noticeWork == nil,
                   "the replacement opens at either shifted edge and stays readable")
            expect(held.windowHost?.containsHover(NSEvent.mouseLocation) == true,
                   "the centered preview covers the pointer that opened it")
            held.hover(false) // AppKit re-evaluates tracking as the panel resizes.
            DispatchQueue.main.advance(3.1)
            expect(held.noticeExpanded && held.notice?.notificationID == fresh.notificationID,
                   "the stationary pointer keeps its preview past the exit and dismissal deadlines")
            let next = banner("Next")
            expect(held.show(next) && held.noticeExpanded && held.windowHost?.containsHover(NSEvent.mouseLocation) == true,
                   "shorter replacement content keeps the previously opened edge in the card")
            let card = held.windowHost!.rect
            for step in 1...5 {
                let t = CGFloat(step) / 5
                NSEvent.mouseLocation = CGPoint(x: x + (card.midX - x) * t, y: frame.midY + (card.midY - frame.midY) * t)
                held.hover(true)
                DispatchQueue.main.advance(0.3)
                expect(held.noticeExpanded, "the whole path from the triggering edge into the card holds the preview")
            }
            leave(held)
            DispatchQueue.main.advance(0.3)
            expect(held.notice == nil, "leaving the widened card still dismisses it")
        }
        // A notice moved the island off a full-screen display. A key pressed
        // there afterwards keeps macOS's indicator and leaves the notice alone.
        do {
            let visiting = fixture(false)
            visiting.noticeVisitOrigin = 1
            let volume = NotchNotice(event: .volume, title: "Volume", detail: "50%", symbol: "speaker.wave.2.fill",
                                     level: 0.5)
            let copied = NotchNotice(event: .clipboard, title: "Copied", detail: "text", symbol: "doc.on.clipboard")
            expect(visiting.show(copied) && visiting.notice?.event == .clipboard,
                   "a notice shows on the display the island visits")
            let keys = [volume,
                        NotchNotice(event: .brightness, title: "Brightness", detail: "", symbol: "sun.max", level: 0.5),
                        NotchNotice(event: .keyboardLight, title: "", detail: "", symbol: "light.max", level: 0.5),
                        NotchNotice(event: .microphone, title: "", detail: "", symbol: "mic.slash.fill"),
                        NotchNotice(event: .inputSource, title: "ABC", detail: "ABC", symbol: "keyboard")]
            expect(keys.allSatisfy { !visiting.show($0) } && visiting.notice?.event == .clipboard,
                   "a key pressed after the notice moved neither replaces it nor shows on the other display")
            visiting.noticeVisitOrigin = nil
            expect(visiting.show(volume) && visiting.notice?.event == .volume,
                   "once the visit ends, key feedback shows on the island again")
        }
    }
}
