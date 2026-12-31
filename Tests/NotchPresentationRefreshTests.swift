// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import Combine

/// The production refresh runs against a window double, without showing UI or
/// starting the island's hardware consumers. Mode changes model AppStorage:
/// they alter computed geometry without publishing a service property.
enum NotchPresentationRefreshContract {
    typealias DispatchQueue = NotchScreenRefreshContract.DispatchQueue
    final class NSEvent {
        let type: EventTypeMask
        init(_ type: EventTypeMask) { self.type = type }
        static var mouseLocation = CGPoint.zero
        static var pressedMouseButtons = 0
        static var monitorRemovals = 0
        static func removeMonitor(_ token: Any) {
            monitorRemovals += 1
            monitors.removeAll { $0 === token as AnyObject }
        }
        struct EventTypeMask: OptionSet {
            let rawValue: Int
            static let mouseMoved = EventTypeMask(rawValue: 1), leftMouseDragged = EventTypeMask(rawValue: 2)
            static let leftMouseUp = EventTypeMask(rawValue: 4), rightMouseUp = EventTypeMask(rawValue: 8)
            static let otherMouseUp = EventTypeMask(rawValue: 16)
        }
        final class Monitor {
            let mask: EventTypeMask
            let local: Bool
            let hear: (NSEvent) -> NSEvent?
            init(_ mask: EventTypeMask, local: Bool, _ hear: @escaping (NSEvent) -> NSEvent?) {
                self.mask = mask
                self.local = local
                self.hear = hear
            }
        }
        static var monitors: [Monitor] = []
        static func addGlobalMonitorForEvents(matching mask: EventTypeMask, handler: @escaping (NSEvent) -> Void) -> Any? {
            let monitor = Monitor(mask, local: false) { handler($0); return $0 }
            monitors.append(monitor)
            return monitor
        }
        static func addLocalMonitorForEvents(matching mask: EventTypeMask, handler: @escaping (NSEvent) -> NSEvent?) -> Any? {
            let monitor = Monitor(mask, local: true, handler)
            monitors.append(monitor)
            return monitor
        }
        /// Only the matching monitor hears the event. A local event must pass through unchanged.
        @discardableResult
        static func send(_ type: EventTypeMask, at point: CGPoint, local: Bool) -> Bool {
            mouseLocation = point
            let event = NSEvent(type)
            let monitor = monitors.first { $0.local == local && $0.mask.contains(type) }
            return monitor?.hear(event) === event
        }
        static func move(to point: CGPoint) { send(.mouseMoved, at: point, local: false) }
    }
    enum NSWorkspace {
        static var shared = Accessibility()
        struct Accessibility { var accessibilityDisplayShouldReduceMotion = false }
    }
    enum NotchPanel { static let normalLevel = 1, fullscreenLevel = 0, restingLevel = 3 }
    enum NotificationCenter {
        enum Name { case notchMascotRestYields }
        static var `default` = Center()
        struct Center {
            var restYields = 0
            mutating func post(name: Name, object: Any?) { restYields += 1 }
        }
    }
    final class CaptureOptions: ObservableObject {
        enum Tool { case screenshot, text }
        @Published var selectedTool: Tool = .screenshot
        var hasFocusedControl = false
        var onSelectionProgressChange: ((Bool) -> Void)?
        var onCaptureControlsSurfaceChange: ((CGRect, CGFloat) -> Void)?
    }
    enum UserDefaults {
        static var standard = Preferences()
        struct Preferences {
            var hides = false
            var outline = false
            var coversMenus = true
            func bool(forKey key: String) -> Bool {
                switch key {
                case DefaultsKey.notchHideUntilHover: return hides
                case DefaultsKey.notchOutlineEnabled: return outline
                default: return true
                }
            }
        }
    }
    enum NotchContentTransition { case none, reveal, dismiss, depart, replace }
    private static let volume = NotchNotice(event: .volume, title: "Volume", detail: "50%", symbol: "speaker", level: 0.5)
    struct NotchPlayback { let track: Int }
    struct NotchArtworkTint { let value: Int }
    final class NotchMusicService {
        static let shared = NotchMusicService()
        var playback: NotchPlayback?
        var artwork: NSImage?
        var artworkTint: NotchArtworkTint?
    }
    struct NotchCompactMusicSnapshot {
        let playback: NotchPlayback
        let artwork: NSImage?
        let tint: NotchArtworkTint?
        var namedWing: CGFloat?
        var namesSong = false
        var track: Int { playback.track }
        init(track: Int) { playback = NotchPlayback(track: track); artwork = nil; tint = nil }
        init(playback: NotchPlayback, artwork: NSImage?, tint: NotchArtworkTint?, geometry: NotchGeometry,
             namedWing: CGFloat? = nil, namesSong: Bool = false) {
            self.playback = playback; self.artwork = artwork; self.tint = tint; self.namedWing = namedWing
            self.namesSong = namesSong
        }
    }
    struct NotchQuickAccessConfiguration {
        let buttons: [Int] = []
        static func current() -> Self { Self() }
    }
    enum FeatureStrings {
        static func notch(_ language: Int) -> (collapse: String, open: String) { ("Close", "Open") }
    }
    enum L10n {
        static let shared = SelfValue()
        struct SelfValue { let language = 0 }
    }
    final class Panel {
        var isVisible = true
        var alphaValue: CGFloat = 1
        var ignoresMouseEvents = false, acceptsKeyFocus = true, acceptsMouseMovedEvents = false
        var attachedSheet: Bool?
        var frame = CGRect.zero
        var level = 1, keyRequests = 0
        func setPresentationLevel(_ level: Int) { self.level = level }
        func makeKey() { keyRequests += 1 }
        func resignKey() {}
        func orderOut(_ sender: Any?) { isVisible = false }
        func orderFrontRegardless() { isVisible = true }
    }
    final class Host {
        let panel = Panel()
        var departsContent = false
        func finishDeparture() { departsContent = false }
        var concealedForMissionControl = false
        var isConcealedForMissionControl: Bool { concealedForMissionControl }
        var missionControlDidRestore: (() -> Void)?
        var missionControlAlpha: CGFloat = 1
        var missionControlMouseEvents = false
        var desktopReadings = 0
        var mouseEventsBeforeHide: Bool?
        var hidesWhenSettled = false
        var restoringFromMissionControl = false
        var fadeCompletion: (() -> Void)?
        func fadeMissionControl(to alpha: CGFloat, completion: (() -> Void)? = nil) {
            panel.alphaValue = alpha
            fadeCompletion = completion
        }
        func syncMissionControlMonitoring() {}
        var hideAnimations: [Bool] = []
        func hide(animated: Bool, transitionContent: NotchContentTransition = .none) {
            hideAnimations.append(animated)
            panel.orderOut(nil)
        }
        var targetSize: CGSize = .zero
        // In flight, the window spans the bounds it started from as well.
        var frame: CGRect = .zero { didSet { panel.frame = animatingFrame.map { $0.union(frame) } ?? frame } }
        var isAnimating: Bool { animatingFrame != nil }
        func restsAtCamera(_ camera: CGRect) -> Bool {
            !isAnimating && !hidesWhenSettled && frame == camera && panel.frame == camera
        }
        var settledActions: [() -> Void] = []
        func settle() {
            animatingFrame = nil; panel.frame = frame
            let actions = settledActions; settledActions.removeAll(); actions.forEach { $0() }
        }
        func whenSettled(_ action: @escaping () -> Void) {
            if isAnimating { settledActions.append(action) } else { action() }
        }
        var animatingFrame: CGRect?
        var activationRect = CGRect.zero
        var willPress: (() -> Void)?
        var activate: (() -> Void)?
        func containsHover(_ point: CGPoint) -> Bool { !concealedForMissionControl && frame.contains(point) }
        func contains(_ point: CGPoint) -> Bool { !concealedForMissionControl && (animatingFrame ?? frame).contains(point) }
        var onPresent: ((CGSize) -> Void)?
        var usesGlass = false
        var revealFromHidden = false
        var steady = false
        var outlineEnabled = false
        var outlineColor = NSColor.white
        var transitions: [NotchContentTransition] = []
        func setOutline(enabled: Bool, color: NSColor) {
            outlineEnabled = enabled
            outlineColor = color
        }
        func setRestingGlass(_ enabled: Bool) {}
        func setPointerOver(_ over: Bool) {}
        func present(size: CGSize, geometry: NotchGeometry, animated: Bool,
                     transitionContent: NotchContentTransition, quickAccess: NotchQuickAccessConfiguration?,
                     revealFromHidden: Bool, usesGlass: Bool, steady: Bool) {
            transitions.append(transitionContent)
            self.steady = steady
            departsContent = transitionContent == .depart && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            self.usesGlass = usesGlass
            self.revealFromHidden = revealFromHidden
            onPresent?(size)
            targetSize = size
            frame = geometry.frame(for: size)
        }
        func setActivationArea(_ rect: CGRect, title: String, willPress: @escaping () -> Void, activate: @escaping () -> Void) {
            activationRect = rect
            self.willPress = willPress
            self.activate = activate
        }
    }
    class State: ObservableObject {
        var noticeFitsInPlace = false
        var activitySelection = NotchActivitySelection()
        var compactActivities: [NotchCompactActivity] = []
        func compactCompanions(of primary: NotchCompactActivity) -> [NotchCompactActivity] { [] }
        var showsCompactActivityPicker = false
        var hiddenInFullscreen = false
        var revealingFromAppFullscreen = false
        /// Hidden until hover and set to show activity, as Settings has it.
        var hiddenShowsActivity = false
        var fullscreenCompact: Bool { hiddenInFullscreen && !expanded && !peeking }
        let objectWillChange = ObservableObjectPublisher()
        var running = true, suspended = false
        var mode = NotchTimerMode.timer
        var session = NotchTimerSession()
        var selected = NotchModule.timer
        var captureID: UUID?
        var captureActions: Bool?
        var captureContent: Bool?
        var captureContentHeight: CGFloat?
        var captureFallback: (() -> Void)?
        var captureClose: (() -> Void)?
        var captureDismiss: (() -> Void)?
        var captureHover: ((Bool) -> Void)?
        var captureClosesOnCollapse = false
        var routesCaptures = true
        var openedPages: [(module: NotchModule, takeFocus: Bool)] = []
        func open(_ module: NotchModule, pinned: Bool, takeFocus: Bool, feedback: Bool) {
            openedPages.append((module, takeFocus))
        }
        var pinned = false
        var showingSections = false
        var showingAppPanel = false
        var showingCommandBar = false
        var commandBarClosings = 0
        func commandBarDidClose() { commandBarClosings += 1 }
        func flushMascotReaction() {}
        func syncMascotKeepAwake() {}
        func syncMascotAgents() {}
        var mascotRestsInView = false
        var mascotRestedInView = false
        var mascotInBar = false, mascotHasRoom = true
        var mascotLingers = false
        var mascotBridging = false
        var mascotBridgeTargetShows = true
        var bridgeEnds: [Bool] = []
        func endMascotBridgeNow(fading: Bool = false) {
            bridgeEnds.append(fading)
            mascotBridging = false
        }
        var selectedMetric: Bool?
        var expanded = true
        var peeking = false, dragPlaceholder = false, compactActivityIsVisible = false
        var compactActivityOverride: NotchCompactActivity?
        var compactActivity: NotchCompactActivity? {
            get { compactActivityOverride ?? (compactActivityIsVisible ? .timer : nil) }
            set { compactActivityOverride = newValue }
        }
        var compactMusicIsVisible: Bool { compactActivityIsVisible && compactActivity == .music }
        var presentedMusic: NotchCompactMusicSnapshot?
        var heldMusic: NotchCompactMusicSnapshot?
        var departingMusic: NotchCompactMusicSnapshot?
        var musicDepartureWork: DispatchWorkItem?
        var noticeExpanded = false
        var notice: NotchNotice?, departingNotice: NotchNotice?
        var noticeWork: DispatchWorkItem?, departureWork: DispatchWorkItem?
        func mascotNoticeBridgeBackStart(from ending: NotchNotice?) -> CGFloat? { nil }
        func bridgeMascotHome(from offset: CGFloat) {}
        var captureControls: CaptureOptions?
        var captureControlsCollapsed = false, captureSelectionInProgress = false
        var inside = false, trackingMenu = false
        var captureControlsWork: DispatchWorkItem?
        var captureControlsSubscription: AnyCancellable?
        var captureControlsCancel: (() -> Void)?
        var captureControlsMonitors: [Any] = []
        func installCaptureControlsClickThrough() {
            if captureControlsMonitors.isEmpty { captureControlsMonitors = [1] }
        }
        func removeEventMonitors() {}
        func syncVisibleConsumers() {}
        var hoverWork: DispatchWorkItem?
        var hoverState = NotchHoverState()
        var windowHost: Host? = Host()
        var panel: Panel? { windowHost?.panel }
        var geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                     safeAreaTop: 32, cameraWidth: 210)
        var expandedPageTop = NotchPageTop.row
        var modules = NotchModule.allCases
        var homeControls: [NotchControlItem] = []
        var expandedGeometry: NotchGeometry { geometry }
        var compactActivityGeometry: NotchGeometry { geometry.compactTimerGeometry(showsDownloads: false) }
        var showsIdleContent = true
        var surfaceSize: CGSize {
            if fullscreenCompact { return geometry.restingSize(showsContent: false) }
            if captureControls != nil { return captureControlsCollapsed ? geometry.collapsed : geometry.peek }
            if !expanded, compactActivityIsVisible { return compactActivityGeometry.compactActivitySize }
            if !expanded { return geometry.restingSize(showsContent: showsIdleContent) }
            return expandedGeometry.expandedSize(module: selected, capturePreviewHeight: captureContent == nil ? nil : captureContentHeight,
                                         timerHasSession: session.hasSession,
                                         timerMode: session.hasSession ? session.mode : mode)
        }
        var surfaceShift: CGFloat = 0
        var musicStripFitsInPlace = false
        var musicStripShowsControl = false
        var calendarJoinHovered = false
        var calendarStripJoinsOnActivate = false
        var namedMusicWings: NotchNoticeWings?
        var musicStripNamesSong = false
        var musicStripStandIn: NotchCompactMusicSnapshot?
        func musicStripSnapshot(for reading: NotchCompactMusicSnapshot) -> NotchCompactMusicSnapshot {
            musicStripStandIn ?? reading
        }
        var musicStripPointer: NotchMusicStripPart?
        var musicNamingWork: DispatchWorkItem?
        var menuSpaceSyncs = 0
        func syncMenuSpaceMonitoring() { menuSpaceSyncs += 1 }
        func syncHostedStatusMonitoring() {}
        var menuSpaceRoom: CGFloat?
        var statusItemOverlap = false
        var displayID: CGDirectDisplayID? = 1
        var hostedStatusFrames: [CGDirectDisplayID: [CGRect]] = [:]
        var statusItemOverlapHold: CGRect?
        var statusItemOverlapScreen: CGRect?
        var statusItemOverlapTimer: Timer?
        var checkedStatusItemFrame: CGRect?
        var cgStatusItems: [CGRect] = []
        var statusItemPointerMonitors: [Any] = []
        var awaitingStatusItemMove = false
        var displayHasMenuBar = true
        var hoverOpeningEnabled = true
        var watchesHiddenHover = false
        var menuSpaceReadings = 0
        func readMenuSpace() { menuSpaceReadings += 1 }
        /// Each report of the pointer reaching or leaving the island.
        var hovers: [Bool] = []
        /// The strip's pointer state, which the strip ends on its own, as
        /// leaving the island does: a name, a held song, a part under the pointer.
        var musicStripHover = false, musicStripHoverEnds = 0
        func endMusicStripHover(leaving: Bool) -> Bool {
            musicStripHoverEnds += 1
            defer { musicStripHover = false }
            return musicStripHover
        }
        var musicStripToggles = 0
        @discardableResult func toggleMusicStripSong() -> Bool { musicStripToggles += 1; return true }
        func syncHiddenHoverMonitoring() {}
        func schedulePointerFollow() {}
        func syncMirrors() {}
        var mirrorHeldForArrival: CGDirectDisplayID?
        func finishMusicDeparture() {
            musicDepartureWork?.cancel(); musicDepartureWork = nil
            departingMusic = nil
            windowHost?.finishDeparture()
        }
        func removeHiddenHoverMonitors() {}
        func toggle() { expanded.toggle() }
        var countdownOpenings = 0
        func openCountdownEvent() { countdownOpenings += 1; expanded = true }
        var meetingJoins = 0
        func joinCountdownMeeting() { meetingJoins += 1 }
        func collapse() { expanded = false }
        var edgeClicksEnabled = false
        /// As in the island, a panel that passes its clicks on takes none at the edge.
        func syncScreenEdgeClicks() { edgeClicksEnabled = panel?.ignoresMouseEvents == false }
        func removeScreenEdgeClickMonitors() { edgeClicksEnabled = false }
    }

    private static func restingCameraChecks(_ suite: TestSuite) {
        let service = Service()
        let host = service.windowHost!
        service.expanded = false
        service.showsIdleContent = false
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let bare = NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 179,
                                 physicalCameraX: 645.5, menuBarHeight: 33, compactSideRoom: 64)
        service.geometry = bare
        service.refreshPresentation(animated: false)
        let cameraLevel: Int
        if #available(macOS 27, *) { cameraLevel = NotchPanel.normalLevel }
        else { cameraLevel = NotchPanel.restingLevel }
        suite.expect(host.panel.frame == bare.physicalCamera && host.panel.level == cameraLevel && !host.panel.ignoresMouseEvents,
                     "a camera-sized island receives hover above a hosted bar, keeping the old order on earlier systems")
        service.hoverOpeningEnabled = false
        service.syncRestingMousePolicy()
        suite.expect(host.panel.level == cameraLevel, "refreshing click-through alone never reorders the panel")
        service.refreshPresentation(animated: false)
        suite.expect(service.panel?.level == NotchPanel.restingLevel,
                     "click-only mode leaves the resting panel behind status items")
        service.hoverOpeningEnabled = true
        service.displayHasMenuBar = false
        service.refreshPresentation(animated: false)
        suite.expect(host.panel.level == NotchPanel.restingLevel,
                     "a display without a menu bar keeps the original resting order")
        service.displayHasMenuBar = true
        service.showsIdleContent = true
        service.refreshPresentation(animated: false)
        let wings = host.frame
        suite.expect(wings.width > 179 && service.panel?.level == NotchPanel.restingLevel,
                     "a wing leaves even an unmeasured status item above the island")
        service.expanded = true
        service.refreshPresentation(animated: false)
        host.animatingFrame = host.frame
        var closingLevel: Int?
        host.onPresent = { [weak host] _ in closingLevel = host?.panel.level }
        service.expanded = false
        service.showsIdleContent = false
        service.refreshPresentation()
        host.onPresent = nil
        suite.expect(closingLevel == NotchPanel.restingLevel && host.panel.level == NotchPanel.restingLevel
                     && host.panel.frame.width > wings.width && host.isAnimating,
                     "the open panel drops behind the bar before the closing animation reserves its bounds")
        host.settle()
        suite.expect(service.panel?.level == cameraLevel,
                     "finishing the close restores camera hover without waiting for another refresh")
        let external = NotchGeometry(screen: CGRect(x: 1470, y: -100, width: 1920, height: 1080),
                                     safeAreaTop: 0, cameraWidth: 0, compactSideRoom: 0)
        func moveToExternalDisplay() {
            service.displayID = 2
            service.geometry = external
            var arrivalLevel: Int?
            host.onPresent = { [weak host] _ in arrivalLevel = host?.panel.level }
            service.refreshPresentation(animated: false)
            host.onPresent = nil
            host.settle()
            suite.expect(arrivalLevel == NotchPanel.restingLevel && host.panel.level == NotchPanel.restingLevel,
                         "a simulated cutout is behind the bar before arrival and after any pending close")
        }
        moveToExternalDisplay()
        service.displayID = 1
        for adjusted in [
            NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 179, physicalCameraX: 648),
            NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 179, menuBarHeight: 33, hideMenuBarGap: true),
            NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 179, outline: true),
            NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 179, cameraFit: NotchCameraFit(width: 4, height: 2))
        ] {
            service.geometry = adjusted
            service.refreshPresentation(animated: false)
            suite.expect(adjusted.physicalCamera?.contains(host.frame) == false && host.panel.level == NotchPanel.restingLevel,
                         "manual fit, outline, offset and the strip below the camera leave status items in front")
        }
        service.geometry = bare
        host.animatingFrame = wings
        service.refreshPresentation()
        moveToExternalDisplay()
        service.displayID = 1
        service.geometry = bare
        host.animatingFrame = wings
        service.refreshPresentation()
        service.hoverOpeningEnabled = false
        host.settle()
        suite.expect(host.panel.level == NotchPanel.restingLevel,
                     "a pending close cannot raise the panel after hover was disabled")
    }

    /// Issues #4796 and #4803: a status item under the resting island kept it
    /// away, and its hover refused, for as long as the item stayed. The island
    /// steps aside only while the pointer is on that item.
    private static func statusItemYieldChecks(_ suite: TestSuite) {
        defer {
            NSEvent.mouseLocation = .zero
            NSEvent.pressedMouseButtons = 0
            NSEvent.monitors.removeAll()
        }
        NSEvent.monitors.removeAll()
        NSEvent.mouseLocation = .zero
        // What a new reading of the host's slots does.
        func slots(_ frames: [CGRect], on service: Service) {
            service.hostedStatusFrames = frames.isEmpty ? [:] : [1: frames]
            service.updateStatusItemOverlap()
            service.syncRestingMousePolicy()
        }
        let notched = Service()
        notched.geometry.compactSideRoom = 64
        notched.menuSpaceRoom = 64
        notched.expanded = false
        notched.refreshPresentation(animated: false)
        let whole = notched.geometry.frame(for: notched.surfaceSize)
        let bare = notched.geometry.cameraWidth
        // Half under the right wing, half beside the island.
        let item = CGRect(x: whole.maxX - 30, y: whole.minY, width: 50, height: whole.height)
        let onItem = CGPoint(x: whole.maxX - 10, y: whole.midY)
        let onCamera = CGPoint(x: whole.midX, y: whole.midY)
        let onWing = CGPoint(x: whole.maxX - 40, y: whole.midY)
        slots([item], on: notched)
        suite.expect(whole.width > bare && !notched.statusItemOverlap && notched.geometry.compactSideRoom == 64
                     && notched.windowHost?.frame == whole && notched.panel?.ignoresMouseEvents == false
                     && NSEvent.monitors.isEmpty,
                     "an item under a wing leaves the island whole, and no move is followed, while the pointer is elsewhere")
        NSEvent.mouseLocation = onCamera
        notched.hover(true)
        suite.expect(notched.inside && !notched.statusItemOverlap && notched.windowHost?.frame == whole
                     && !NSEvent.monitors.isEmpty,
                     "the pointer on the island clear of the item keeps the wings, and its moves are followed from there")
        NSEvent.send(.leftMouseUp, at: onItem, local: true)
        suite.expect(!notched.statusItemOverlap && notched.hovers == [true],
                     "a release alone cannot start yielding to an item or trigger a hover")
        NSEvent.move(to: onItem)
        suite.expect(notched.statusItemOverlap && notched.geometry.compactSideRoom == nil
                     && notched.windowHost?.frame.width == bare && notched.statusItemOverlapHold == whole,
                     "the pointer reaching the covered item moves the wings aside at once")
        NSEvent.move(to: CGPoint(x: item.maxX - 2, y: item.midY))
        NSEvent.move(to: CGPoint(x: item.minX - 3, y: item.midY))
        suite.expect(notched.statusItemOverlap && notched.windowHost?.frame.width == bare,
                     "the wings stay aside across the item and on its edge")
        NSEvent.pressedMouseButtons = 1
        NSEvent.move(to: CGPoint(x: whole.midX, y: whole.minY - 200))
        suite.expect(notched.statusItemOverlap && notched.windowHost?.frame.width == bare,
                     "a press held from the item keeps the wings aside while its menu is tracked or it is dragged")
        NSEvent.pressedMouseButtons = 0
        var heard = notched.hovers.count
        var readings = notched.menuSpaceReadings
        NSEvent.move(to: onWing)
        suite.expect(!notched.statusItemOverlap && notched.geometry.compactSideRoom == 64
                     && notched.windowHost?.frame == whole && notched.statusItemOverlapHold == nil
                     && notched.panel?.ignoresMouseEvents == false && notched.menuSpaceReadings == readings + 1,
                     "the wings return once the pointer leaves the item, though the item stays")
        suite.expect(notched.inside && Array(notched.hovers[heard...]) == [true] && !NSEvent.monitors.isEmpty,
                     "the island that returns under the pointer hears it arrive, so hover opens it again")
        NSEvent.move(to: onItem)
        heard = notched.hovers.count
        NSEvent.move(to: CGPoint(x: item.maxX + 40, y: item.midY))
        suite.expect(!notched.statusItemOverlap && notched.windowHost?.frame == whole && !notched.inside
                     && Array(notched.hovers[heard...]) == [false] && NSEvent.monitors.isEmpty,
                     "leaving the item away from the island returns it, tells it the pointer left and stops following moves")
        NSEvent.mouseLocation = onItem
        notched.hover(true)
        heard = notched.hovers.count
        readings = notched.menuSpaceReadings
        NSEvent.send(.leftMouseUp, at: onItem, local: true)
        NSEvent.send(.rightMouseUp, at: CGPoint(x: item.minX - 3, y: item.midY), local: false)
        suite.expect(notched.statusItemOverlap && notched.hovers.count == heard && notched.menuSpaceReadings == readings,
                     "releasing on the item or just beside it keeps the wings aside without a new measurement")
        // The entry that yielded to the item can still have an opening due.
        let clock = NotchScreenRefreshContract.Scheduler()
        var openings = 0
        let pending = DispatchWorkItem { openings += 1 }
        notched.hoverWork = pending
        clock.asyncAfter(deadline: .init(seconds: 0.25), execute: pending)
        NSEvent.pressedMouseButtons = 4
        NSEvent.send(.leftMouseUp, at: onWing, local: false)
        suite.expect(notched.statusItemOverlap && !pending.isCancelled,
                     "a release with another button down does not finish the drag")
        NSEvent.pressedMouseButtons = 0
        NSEvent.send(.otherMouseUp, at: onWing, local: true)
        clock.advance(0.3)
        suite.expect(!notched.statusItemOverlap && notched.windowHost?.frame == whole && notched.hovers.count == heard,
                     "the wing returns under a release without turning it into a hover opening")
        suite.expect(openings == 0 && notched.hoverWork == nil,
                     "the entry's pending opening cannot fire over the wing that returned on release")
        let nearby = CGPoint(x: onWing.x, y: onWing.y - 3)
        NSEvent.pressedMouseButtons = 1
        NSEvent.send(.leftMouseDragged, at: nearby, local: false)
        NSEvent.pressedMouseButtons = 0
        NSEvent.send(.leftMouseUp, at: nearby, local: false)
        suite.expect(notched.hovers.count == heard,
                     "another drag within the returning wing and its release do not begin a hover")
        NSEvent.move(to: onWing)
        NSEvent.move(to: nearby)
        suite.expect(Array(notched.hovers[heard...]) == [true],
                     "the first unpressed move within the returned wing starts one fresh hover without an exit")
        let deliberate = DispatchWorkItem { openings += 1 }
        notched.hoverWork = deliberate
        clock.asyncAfter(deadline: .init(seconds: 0.55), execute: deliberate)
        NSEvent.send(.leftMouseUp, at: onWing, local: false)
        clock.advance(0.3)
        suite.expect(openings == 1, "a release without a yield leaves a deliberate hover alone")
        notched.hoverWork = nil
        NSEvent.move(to: onItem)
        notched.hover(false)
        heard = notched.hovers.count
        NSEvent.send(.rightMouseUp, at: onWing, local: false)
        suite.expect(!notched.inside && notched.hovers.count == heard && NSEvent.monitors.count == 2,
                     "after a tracking exit the returned wing waits for a move without opening")
        NSEvent.send(.mouseMoved, at: nearby, local: true)
        NSEvent.move(to: .zero)
        suite.expect(Array(notched.hovers[heard...]) == [true, false] && NSEvent.monitors.isEmpty,
                     "moving inside the wing after a tracking exit resumes hover and leaving ends it")
        // On a display stacked above this one, over the item's column.
        NSEvent.mouseLocation = CGPoint(x: onItem.x, y: notched.geometry.screen.maxY + 10)
        slots([item.offsetBy(dx: 2, dy: 0)], on: notched)
        suite.expect(!notched.statusItemOverlap && notched.windowHost?.frame == whole && NSEvent.monitors.isEmpty,
                     "a pointer on the display above leaves the island whole, whatever lies under it")
        // A slot read while the pointer already rests on the item, as a drag
        // across the bar: no arrival is reported, and the reading decides.
        NSEvent.mouseLocation = onItem
        slots([item.offsetBy(dx: 1, dy: 0)], on: notched)
        suite.expect(notched.statusItemOverlap && notched.windowHost?.frame.width == bare && !NSEvent.monitors.isEmpty,
                     "a reading that finds the pointer on a covered item moves the wings aside without an arrival")
        readings = notched.menuSpaceReadings
        slots([], on: notched)
        suite.expect(!notched.statusItemOverlap && notched.windowHost?.frame == whole && NSEvent.monitors.isEmpty
                     && notched.menuSpaceReadings == readings + 1,
                     "the wings return as well when the item goes from under a pointer that stays")
        slots([item], on: notched)
        suite.expect(notched.statusItemOverlap, "an item arriving under the pointer takes the wings again")
        notched.expanded = true
        notched.updateStatusItemOverlap()
        suite.expect(!notched.statusItemOverlap && notched.statusItemOverlapHold == nil
                     && notched.geometry.compactSideRoom == 64 && NSEvent.monitors.isEmpty,
                     "opening the island ends the yield, its room and the following of moves")
        notched.expanded = false
        notched.refreshPresentation(animated: false)
        NSEvent.mouseLocation = onItem
        notched.hover(true)
        suite.expect(notched.statusItemOverlap && !NSEvent.monitors.isEmpty, "a closed island yields again")
        notched.suspended = true
        notched.stopStatusItemOverlapMonitoring()
        suite.expect(!notched.statusItemOverlap && NSEvent.monitors.isEmpty,
                     "a suspended island follows no moves and keeps no yield to clear later")
        NSEvent.mouseLocation = .zero

        // A simulated island has no cutout to leave behind: aside, it is out of view.
        let simulated = Service()
        simulated.geometry = NotchGeometry(screen: simulated.geometry.screen, safeAreaTop: 0, cameraWidth: 0,
                                           compactSideRoom: 64)
        simulated.menuSpaceRoom = 64
        simulated.expanded = false
        var presents = 0
        simulated.windowHost?.onPresent = { _ in presents += 1 }
        simulated.refreshPresentation(animated: false)
        let pill = simulated.geometry.frame(for: simulated.surfaceSize)
        // A full menu bar: slots all the way under the island and past it.
        let full = stride(from: pill.minX - 60, to: pill.maxX + 60, by: 30).map {
            CGRect(x: $0, y: pill.minY, width: 30, height: pill.height)
        }
        slots(full, on: simulated)
        suite.expect(!simulated.geometry.isNotched && pill.width > 0 && presents == 1
                     && simulated.windowHost?.hideAnimations.isEmpty == true
                     && !simulated.statusItemOverlap && simulated.panel?.ignoresMouseEvents == false
                     && NSEvent.monitors.isEmpty,
                     "a simulated island over a full menu bar stays in view with its hover and clicks (issue #4796)")
        NSEvent.mouseLocation = CGPoint(x: pill.midX, y: pill.midY)
        simulated.hover(true)
        suite.expect(simulated.statusItemOverlap && simulated.panel?.isVisible == false
                     && simulated.windowHost?.hideAnimations.count == 1 && !NSEvent.monitors.isEmpty,
                     "it leaves the view for the item the pointer reaches, and keeps following the pointer")
        NSEvent.move(to: CGPoint(x: pill.minX + 4, y: pill.midY))
        NSEvent.move(to: CGPoint(x: pill.maxX + 2, y: pill.midY))
        suite.expect(simulated.statusItemOverlap && simulated.windowHost?.hideAnimations.count == 1 && presents == 1,
                     "it stays out of view along the items it covered, without blinking between them")
        NSEvent.move(to: CGPoint(x: pill.midX, y: pill.minY - 40))
        suite.expect(!simulated.statusItemOverlap && presents == 2 && simulated.windowHost?.frame == pill
                     && simulated.geometry.compactSideRoom == 64 && !simulated.inside && NSEvent.monitors.isEmpty,
                     "it returns to view once the pointer leaves the menu bar, and follows no more moves")

        // The host's slots stay put. No new measurement or move follows the release.
        let buttons: [(Int, NSEvent.EventTypeMask)] = [(1, .leftMouseUp), (2, .rightMouseUp), (4, .otherMouseUp)]
        for local in [false, true] {
            for (button, release) in buttons {
                let away = CGPoint(x: pill.midX, y: local ? simulated.geometry.screen.maxY + 1 : pill.minY - 40)
                NSEvent.mouseLocation = CGPoint(x: pill.midX, y: pill.midY)
                simulated.hover(true)
                let before = presents
                let arrivals = simulated.hovers.filter { $0 }.count
                NSEvent.pressedMouseButtons = button | 1
                NSEvent.send(.leftMouseDragged, at: away, local: local)
                if local { simulated.hover(false) }
                if button != 1 {
                    NSEvent.pressedMouseButtons = button
                    NSEvent.send(.leftMouseUp, at: away, local: local)
                }
                suite.expect(simulated.statusItemOverlap && simulated.panel?.isVisible == false
                             && NSEvent.monitors.count == 2 && presents == before,
                             "holding any button keeps the island aside with one pair of monitors")
                NSEvent.pressedMouseButtons = 0
                let delivered = NSEvent.send(release, at: away, local: local)
                suite.expect(delivered && !simulated.statusItemOverlap && simulated.statusItemOverlapHold == nil
                             && simulated.statusItemOverlapScreen == nil && simulated.panel?.isVisible == true
                             && simulated.panel?.ignoresMouseEvents == false && presents == before + 1
                             && !simulated.inside && simulated.hovers.filter { $0 }.count == arrivals
                             && NSEvent.monitors.isEmpty,
                             "button \(button) up (local: \(local)) passes through and restores the island without a move")
            }
        }
    }

    /// The music strip naming its song eases to its width in place and keeps
    /// the camera's button over the camera. A capsule's bars play or pause.
    private static func musicStripChecks(_ suite: TestSuite) {
        let strip = Service()
        strip.expanded = false
        strip.compactActivityIsVisible = true
        strip.compactActivity = .music
        strip.refreshPresentation(animated: false)
        let centred = strip.windowHost!.activationRect
        strip.musicStripFitsInPlace = true
        strip.surfaceShift = -60
        strip.refreshPresentation()
        suite.expect(strip.windowHost?.steady == true && !strip.musicStripFitsInPlace,
                     "naming the song eases the strip to its width once, without a swing")
        suite.expect(strip.windowHost!.activationRect == centred.offsetBy(dx: 60, dy: 0)
                     && strip.windowHost!.activationRect.width == strip.geometry.cameraWidth,
                     "the camera's button stays over the camera while the strip reaches further left")
        strip.refreshPresentation()
        suite.expect(strip.windowHost?.steady == false, "later refreshes take the island's usual motion again")
        strip.compactActivity = .timer
        strip.musicStripFitsInPlace = true
        strip.refreshPresentation()
        suite.expect(strip.windowHost?.steady == false && !strip.musicStripFitsInPlace,
                     "a request left over when the strip is gone never steadies another activity")

        let capsule = Service()
        capsule.expanded = false
        capsule.geometry = NotchGeometry(screen: capsule.geometry.screen, safeAreaTop: 0, cameraWidth: 0,
                                         compactSideRoom: 64, silhouette: .capsule)
        capsule.compactActivityIsVisible = true
        capsule.compactActivity = .music
        capsule.musicStripShowsControl = true
        capsule.refreshPresentation(animated: false)
        capsule.windowHost?.activate?()
        suite.expect(capsule.musicStripToggles == 1 && !capsule.expanded,
                     "a click on a capsule's bars while they show the button plays or pauses in place")
        capsule.musicStripShowsControl = false
        capsule.windowHost?.activate?()
        suite.expect(capsule.musicStripToggles == 1 && capsule.expanded,
                     "anywhere else the capsule opens the island as before")
        let hanging = Service()
        hanging.expanded = false
        hanging.compactActivityIsVisible = true
        hanging.compactActivity = .music
        hanging.musicStripShowsControl = true
        hanging.refreshPresentation(animated: false)
        hanging.windowHost?.activate?()
        suite.expect(hanging.musicStripToggles == 0 && hanging.expanded,
                     "the camera's own button beside a hanging strip always opens the island")

        // A press that only plays or pauses leaves hover free to answer the
        // pointer that stays, as a notification arriving under it.
        let pressing = Service()
        pressing.expanded = false
        pressing.geometry = capsule.geometry
        pressing.compactActivityIsVisible = true
        pressing.compactActivity = .music
        pressing.musicStripShowsControl = true
        pressing.refreshPresentation(animated: false)
        pressing.windowHost?.willPress?()
        suite.expect(!pressing.hoverState.suppressed, "pressing a capsule's button leaves hover as it was")
        pressing.musicStripShowsControl = false
        pressing.windowHost?.willPress?()
        suite.expect(pressing.hoverState.suppressed, "a press that opens the island still holds hover back")

        // A capsule's Join icon sits under the same activation overlay: a rest
        // on it joins the meeting instead of opening Calendar.
        let joining = Service()
        joining.expanded = false
        joining.geometry = capsule.geometry
        joining.compactActivityIsVisible = true
        joining.compactActivity = .calendar
        joining.calendarStripJoinsOnActivate = true
        joining.refreshPresentation(animated: false)
        joining.windowHost?.activate?()
        suite.expect(joining.meetingJoins == 1 && joining.countdownOpenings == 0 && !joining.expanded,
                     "a click on a capsule's Join icon opens the meeting in place")
        joining.calendarStripJoinsOnActivate = false
        joining.windowHost?.activate?()
        suite.expect(joining.meetingJoins == 1 && joining.countdownOpenings == 1 && joining.expanded,
                     "anywhere else the calendar capsule opens the event as before")
        joining.expanded = false
        joining.calendarStripJoinsOnActivate = true
        joining.refreshPresentation(animated: false)
        joining.windowHost?.willPress?()
        suite.expect(!joining.hoverState.suppressed, "pressing Join leaves hover as it was")

        // Whatever takes the strip's place ends the part under the pointer, and
        // with the pointer off the island, the strip's name and held song.
        for hide: (Service) -> Void in [{ $0.expanded = true; $0.compactActivityIsVisible = false },
                                        { $0.notice = volume; $0.compactActivityIsVisible = false },
                                        { $0.compactActivity = .timer }] {
            for stays in [false, true] {
                let hidden = Service()
                hidden.expanded = false
                hidden.compactActivityIsVisible = true
                hidden.compactActivity = .music
                hidden.musicStripHover = true
                hidden.musicStripPointer = .bars
                hidden.refreshPresentation(animated: false)
                suite.expect(hidden.musicStripHover && hidden.musicStripHoverEnds == 0 && hidden.musicStripPointer == .bars,
                             "a strip on show keeps what it shows for the pointer through a refresh")
                let frame = hidden.windowHost?.frame ?? .zero
                NSEvent.mouseLocation = CGPoint(x: frame.midX, y: frame.midY)
                hidden.inside = stays
                hide(hidden)
                hidden.refreshPresentation(animated: false)
                suite.expect(hidden.musicStripPointer == nil, "the part under the pointer goes with the strip")
                suite.expect(stays ? hidden.musicStripHover && hidden.musicStripHoverEnds == 0
                                   : !hidden.musicStripHover && hidden.musicStripHoverEnds == 1 && hidden.menuSpaceSyncs == 1,
                             stays ? "a notice or an opening under a still pointer keeps the strip's name and held song"
                                   : "with the pointer gone, they end, and the menus' room follows the strip")
                NSEvent.mouseLocation = .zero
            }
        }

        // A strip leaves with the name it showed, which fades with it.
        let leaving = Service()
        leaving.expanded = false
        leaving.compactActivityIsVisible = true
        leaving.compactActivity = .music
        leaving.namedMusicWings = NotchNoticeWings(leading: 140, trailing: 38)
        leaving.musicStripNamesSong = true
        leaving.rememberPresentedMusic(playback: NotchPlayback(track: 1), artwork: nil, tint: nil)
        leaving.namedMusicWings = nil
        leaving.musicStripNamesSong = false
        leaving.compactActivity = nil
        leaving.compactActivityIsVisible = false
        suite.expect(leaving.compactMusicTransition(.none, animated: true) == .depart
                     && leaving.departingMusic?.namedWing == 140 && leaving.departingMusic?.namesSong == true,
                     "a strip naming its song departs named, as the island shrinks from its named shape")
        leaving.compactActivity = .music
        leaving.compactActivityIsVisible = true
        leaving.rememberPresentedMusic(playback: NotchPlayback(track: 2), artwork: nil, tint: nil)
        suite.expect(leaving.presentedMusic?.namedWing == nil && leaving.presentedMusic?.namesSong == false,
                     "an unnamed strip departs unnamed")
        leaving.musicStripStandIn = NotchCompactMusicSnapshot(track: 7)
        leaving.musicStripNamesSong = true
        leaving.rememberPresentedMusic(playback: NotchPlayback(track: 3), artwork: nil, tint: nil)
        suite.expect(leaving.presentedMusic?.track == 7 && leaving.presentedMusic?.namesSong == true,
                     "a held song standing in for a reading without a name leaves as the strip showed it, named")
    }

    /// Level readings below the page: off until chosen, and while one shows
    /// there the island grows by its row and the page keeps its height.
    private static func levelBelowChecks(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.notch-level-below"
        let defaults = Foundation.UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchLevelBelow] as? Bool == false
                     && !NotchSupport.levelReadingBelow(in: defaults),
                     "level readings keep the top row until the user moves them below")
        defaults.set(true, forKey: DefaultsKey.notchLevelBelow)
        suite.expect(NotchSupport.levelReadingBelow(in: defaults), "the switch moves level readings below the page")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchLevelBelow),
                     "the level placement travels in backup")
        let row = NotchLayout.levelBelowRowHeight
        suite.expect(row == 28 + NotchLayout.spacing, "the row below holds the reading's capsule and the gap above it")
        func grows(shown: Bool = true, event: NotchEvent? = .volume, level: Bool = true,
                   page: CGFloat = 300, limit: CGFloat = 600) -> CGFloat {
            NotchLayout.levelRowHeight(shown: shown, event: event, hasLevel: level, pageHeight: page, limit: limit)
        }
        suite.expect(grows() == row && grows(event: .brightness) == row && grows(event: .keyboardLight) == row,
                     "a volume, brightness or keyboard light reading below grows the island by its row")
        suite.expect(grows(shown: false) == 0, "without a reading below, the island keeps its size")
        suite.expect(grows(event: nil) == 0 && grows(level: false) == 0 && grows(event: .accessory) == 0,
                     "a reading that ended or a notice of another kind leaves no row")
        suite.expect(grows(page: 600 - row) == row && grows(page: 600 - row + 1) == 0,
                     "the row fits up to the limit and never pushes the island past it")
        suite.expect(NotchLayout.levelRowFits(pageHeight: 560, limit: 600) && !NotchLayout.levelRowFits(pageHeight: 561, limit: 600),
                     "where the row does not fit, the reading keeps the top row")
        // Percentage visibility toggles default on, stay independent for volume
        // and brightness, and travel in settings backup.
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchVolumeShowPercent] as? Bool == true
                     && Defaults.registeredDefaults[DefaultsKey.notchBrightnessShowPercent] as? Bool == true
                     && NotchSupport.showsLevelPercent(for: .volume, in: defaults)
                     && NotchSupport.showsLevelPercent(for: .brightness, in: defaults)
                     && NotchSupport.showsLevelPercent(for: .keyboardLight, in: defaults),
                     "level readings show percentages by default")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchVolumeShowPercent)
                     && SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchBrightnessShowPercent),
                     "percentage visibility toggles travel in backup")
        defaults.set(false, forKey: DefaultsKey.notchVolumeShowPercent)
        suite.expect(!NotchSupport.showsLevelPercent(for: .volume, in: defaults)
                     && NotchSupport.showsLevelPercent(for: .brightness, in: defaults)
                     && NotchSupport.showsLevelPercent(for: .keyboardLight, in: defaults),
                     "hiding volume percentage leaves brightness and keyboard light unchanged")
        defaults.set(true, forKey: DefaultsKey.notchVolumeShowPercent)
        defaults.set(false, forKey: DefaultsKey.notchBrightnessShowPercent)
        suite.expect(NotchSupport.showsLevelPercent(for: .volume, in: defaults)
                     && !NotchSupport.showsLevelPercent(for: .brightness, in: defaults),
                     "hiding brightness percentage leaves volume unchanged")
        let withPercent = NotchNotice(event: .volume, title: "Volume", detail: "50%",
                                      symbol: "speaker.wave.2.fill", level: 0.5, showsPercent: true)
        let withoutPercent = NotchNotice(event: .volume, title: "Volume", detail: "50%",
                                         symbol: "speaker.wave.2.fill", level: 0.5, showsPercent: false)
        suite.expect(withoutPercent.preferredWings == NotchNoticeWings(leading: NotchNotice.levelIconOnlyWing,
                                                                       trailing: NotchNotice.levelIconOnlyWing)
                     && withoutPercent.preferredWings.leading < withPercent.preferredWings.leading,
                     "hiding the percentage narrows level wings symmetrically while keeping room for the meter")
        // Closed-island bottom level row follows notchLevelBelow on hanging
        // displays and leaves floating capsules on their single centered row.
        defaults.set(false, forKey: DefaultsKey.notchLevelBelow)
        suite.expect(!NotchSupport.showsClosedLevelBelow(event: .volume, hasLevel: true, floats: false, in: defaults),
                     "closed island keeps level readings beside the camera when levelBelow is off")
        defaults.set(true, forKey: DefaultsKey.notchLevelBelow)
        suite.expect(NotchSupport.showsClosedLevelBelow(event: .volume, hasLevel: true, floats: false, in: defaults)
                     && NotchSupport.showsClosedLevelBelow(event: .brightness, hasLevel: true, floats: false, in: defaults)
                     && NotchSupport.showsClosedLevelBelow(event: .keyboardLight, hasLevel: true, floats: false, in: defaults)
                     && !NotchSupport.showsClosedLevelBelow(event: .volume, hasLevel: true, floats: true, in: defaults)
                     && !NotchSupport.showsClosedLevelBelow(event: .volume, hasLevel: false, floats: false, in: defaults)
                     && !NotchSupport.showsClosedLevelBelow(event: .accessory, hasLevel: true, floats: false, in: defaults),
                     "closed bottom row applies only to volume, brightness and keyboard light levels on non-floating islands")
        let notched = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                    safeAreaTop: 32, cameraWidth: 180)
        let belowFull = notched.closedLevelBelowSize(showsPercent: true)
        let belowBar = notched.closedLevelBelowSize(showsPercent: false)
        suite.expect(belowFull.height == notched.stripHeight + NotchLayout.closedLevelRowHeight
                     && belowBar.height == belowFull.height
                     && belowFull.width >= NotchLayout.closedLevelRowWidth(showsPercent: true)
                         + NotchLayout.shoulder(height: belowFull.height) * 2 + 24
                     && belowBar.width >= notched.cameraWidth + 32
                     && belowBar.width <= belowFull.width,
                     "closed bottom row grows vertically below the camera and keeps symmetric room inside its shoulders")
        // The service is a singleton driven by live key events, so its
        // wiring is checked in the source.
        let service = ((try? String(contentsOfFile: "Sources/Vorssaint/Services/Notch/NotchService.swift",
                                    encoding: .utf8)) ?? "").filter { !$0.isWhitespace }
        suite.expect(service.contains("varexpandedSize:CGSize{expandedSize(for:pageExpandedSize)}")
                     && service.contains("varcontentSize:CGSize{expandedGeometry.contentSize(for:pageExpandedSize)}")
                     && service.contains("pageHeight:page.height,limit:levelRowLimit)"),
                     "the service reuses the measured page for the extra row and keeps the content at its own size")
        suite.expect(service.contains("returngeometry.layout==.custom?min(limit,geometry.customHeight):limit"),
                     "a custom height bounds the row as it bounds the page")
        suite.expect(service.contains("musicDetailVisible=falselevelRowVisible=false"),
                     "stopping the island forgets the row")
        let view = ((try? String(contentsOfFile: "Sources/Vorssaint/UI/Notch/NotchView.swift",
                                 encoding: .utf8)) ?? "").filter { !$0.isWhitespace }
        suite.expect(view.contains("letreadsBelow=feedback!=nil&&levelBelow&&!service.choosingFileDropDestination&&service.levelRowFits(pageHeight:pageSize.height)")
                     && view.contains("lettopFeedback=readsBelow?nil:feedback")
                     && view.contains("letbottomFeedback=readsBelow?feedback:nil")
                     && view.contains("bandRow(items,band:band,wraps:wraps,feedback:topFeedback)"),
                     "a visible reading goes into one row and its fit uses the already measured page")
        suite.expect(view.contains(".onChange(of:bottomFeedback!=nil,initial:true){_,showsinservice.setLevelRowVisible(shows)}"),
                     "the island grows exactly while the reading shows below")
    }

    static func run(_ suite: TestSuite) {
        restingCameraChecks(suite)
        statusItemYieldChecks(suite)
        compactMusicDepartureChecks(suite)
        mascotYieldChecks(suite)
        levelBelowChecks(suite)
        UserDefaults.standard.hides = false
        UserDefaults.standard.outline = false
        defer {
            UserDefaults.standard.hides = false
            UserDefaults.standard.outline = false
        }
        for reduceMotion in [false, true] {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = reduceMotion
            let service = Service()
            service.expanded = false
            service.notice = volume
            service.refreshPresentation()
            service.dismissNotice()
            if !reduceMotion {
                suite.expect(service.stripNotice == volume && service.windowHost?.activationRect == .zero,
                             "the outgoing notice button keeps clicks until its fade finishes")
                DispatchQueue.main.advance(NotchMotion.departureHidden)
            }
            suite.expect(service.stripNotice == nil && service.windowHost?.activationRect.isEmpty == false,
                         "the normal activation button returns when the outgoing notice leaves")
            service.windowHost?.activate?()
            suite.expect(service.expanded, "the restored native button opens the island")
        }
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
        let outlined = Service()
        outlined.expanded = false
        UserDefaults.standard.outline = true
        outlined.refreshPresentation(animated: false)
        suite.expect(outlined.windowHost?.outlineEnabled == true && outlined.windowHost?.outlineColor == .white,
                     "the optional outline reaches the resting island")
        outlined.compactActivityIsVisible = true
        outlined.refreshPresentation(animated: false)
        suite.expect(outlined.windowHost?.outlineColor == .systemOrange,
                     "the compact timer tints the optional outline orange")
        UserDefaults.standard.outline = false
        outlined.refreshPresentation(animated: false)
        suite.expect(outlined.windowHost?.outlineEnabled == false,
                     "turning the outline off updates the existing island")
        let toolbar = Service()
        toolbar.geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                          safeAreaTop: 32, cameraWidth: 210, layout: .spacious)
        suite.expect(toolbar.expandedGeometry.headerCameraGap == 210,
                     "a standard wide page puts its top row beside the camera")
        toolbar.selected = .captures
        toolbar.captureActions = true
        toolbar.captureContent = true
        toolbar.captureContentHeight = 150
        toolbar.refreshPresentation(animated: false)
        suite.expect(toolbar.expandedGeometry.headerCameraGap == 0
                     && toolbar.expandedGeometry.headerTopInset == 42
                     && toolbar.windowHost?.activationRect.height == 42,
                     "a capture toolbar keeps a full row below the camera without losing actions to the cutout")
        toolbar.showingSections = true
        suite.expect(toolbar.expandedGeometry.headerCameraGap == 210,
                     "leaving capture editing puts the top row back beside the camera")
        let page = Service()
        suite.expect(page.expandedGeometry.headerCameraGap == 210 && page.expandedGeometry.headerTopInset == 0
                     && page.expandedGeometry.pageTopInset == 36 + NotchLayout.spacing,
                     "a page's row wraps the camera wherever each side keeps its wing, and the page starts below it")
        page.expandedPageTop = .wrapsCamera
        suite.expect(page.expandedGeometry.headerCameraGap == 210 && page.expandedGeometry.pageTopInset == 0,
                     "a page that wraps the camera starts at the top of the row")
        captureControlsChecks(suite)
        let picker = Service()
        picker.expanded = false
        picker.compactActivityIsVisible = true
        picker.showsCompactActivityPicker = true
        picker.compactActivities = [.timer, .music]
        picker.activitySelection.select(.music, available: picker.compactActivities)
        picker.refreshPresentation(animated: false)
        suite.expect(picker.windowHost!.activationRect.maxY
                     <= picker.compactActivityGeometry.compactActivitySize.height,
                     "the native open button never covers the activity choices below the strip")
        // A song changing leaves the timer alone on the island for a moment.
        picker.compactActivities = [.timer]
        picker.refreshPresentation(animated: false)
        suite.expect(picker.activitySelection.preferred == .music
                     && picker.activitySelection.current(available: picker.compactActivities) == .timer,
                     "production refresh keeps a chosen activity through a gap and shows what remains")
        picker.compactActivities = [.timer, .music]
        picker.refreshPresentation(animated: false)
        suite.expect(picker.activitySelection.current(available: picker.compactActivities) == .music,
                     "the chosen activity comes back instead of the timer")
        picker.compactActivities = []
        picker.refreshPresentation(animated: false)
        suite.expect(picker.activitySelection.preferred == nil,
                     "production refresh forgets the choice once nothing is left to show")
        let fullscreen = Service()
        fullscreen.pinned = true
        fullscreen.expanded = false
        fullscreen.compactActivityIsVisible = true
        fullscreen.hiddenInFullscreen = true
        fullscreen.refreshPresentation()
        suite.expect(fullscreen.panel?.isVisible == true && !fullscreen.acceptsSystemFeedback
                     && fullscreen.acceptsUserInteraction && fullscreen.panel?.level == NotchPanel.normalLevel
                     && fullscreen.edgeClicksEnabled && fullscreen.windowHost?.targetSize == fullscreen.geometry.restingSize(showsContent: false)
                     && fullscreen.windowHost?.activationRect.size == fullscreen.geometry.restingSize(showsContent: false),
                     "fullscreen keeps a black, clickable cutout without automatic feedback or activity wings")
        fullscreen.windowHost?.activate?()
        fullscreen.refreshPresentation()
        suite.expect(fullscreen.expanded && fullscreen.panel?.isVisible == true
                     && fullscreen.acceptsUserInteraction && !fullscreen.acceptsSystemFeedback
                     && fullscreen.windowHost?.targetSize == fullscreen.surfaceSize,
                     "clicking the fullscreen cutout opens the island")
        fullscreen.collapse()
        fullscreen.refreshPresentation()
        suite.expect(fullscreen.panel?.isVisible == true && fullscreen.windowHost?.targetSize == fullscreen.geometry.restingSize(showsContent: false),
                     "closing in fullscreen returns to the clickable black cutout")
        fullscreen.hiddenInFullscreen = false
        fullscreen.refreshPresentation()
        suite.expect(fullscreen.panel?.isVisible == true && fullscreen.acceptsSystemFeedback,
                     "leaving fullscreen restores ordinary content and feedback routing")
        let relocatingCapture = Service()
        relocatingCapture.captureControls = CaptureOptions()
        relocatingCapture.captureSelectionInProgress = true
        relocatingCapture.mirrorHeldForArrival = 2
        relocatingCapture.panel?.isVisible = false
        relocatingCapture.refreshPresentation(animated: false)
        suite.expect(relocatingCapture.windowHost?.hideAnimations == [false]
                     && relocatingCapture.panel?.isVisible == false && !relocatingCapture.edgeClicksEnabled,
                     "selection during a relocation hides through the host, so a pending arrival cannot reveal controls")
        let countdown = Service()
        countdown.expanded = false
        countdown.compactActivityIsVisible = true
        countdown.compactActivity = .calendar
        countdown.refreshPresentation(animated: false)
        countdown.windowHost?.activate?()
        suite.expect(countdown.countdownOpenings == 1 && countdown.expanded,
                     "clicking the camera beside an event countdown opens on its event")
        countdown.collapse()
        countdown.compactActivity = .timer
        countdown.refreshPresentation(animated: false)
        countdown.windowHost?.activate?()
        suite.expect(countdown.countdownOpenings == 1 && countdown.expanded,
                     "the camera beside another activity opens the island as before")
        countdown.compactActivity = .calendar
        countdown.refreshPresentation(animated: false)
        countdown.windowHost?.activate?()
        suite.expect(countdown.countdownOpenings == 1 && !countdown.expanded,
                     "the open island's close button still closes it while an event counts down")
        musicStripChecks(suite)
        let fullscreenSimulated = Service()
        fullscreenSimulated.expanded = false
        fullscreenSimulated.geometry = NotchGeometry(screen: fullscreenSimulated.geometry.screen, safeAreaTop: 0, cameraWidth: 0,
                                                     compactSideRoom: 64)
        fullscreenSimulated.hiddenInFullscreen = true
        UserDefaults.standard.coversMenus = false
        fullscreenSimulated.refreshPresentation(animated: false)
        suite.expect(fullscreenSimulated.restingMenuSpaceFrame == nil && fullscreenSimulated.panel?.isVisible == false
                     && !fullscreenSimulated.edgeClicksEnabled && fullscreenSimulated.acceptsUserInteraction,
                     "a simulated cutout with no camera to cover stays out of full-screen content")
        fullscreenSimulated.peeking = true
        fullscreenSimulated.refreshPresentation(animated: false)
        suite.expect(fullscreenSimulated.restingMenuSpaceFrame == nil
                     && fullscreenSimulated.panel?.level == NotchPanel.fullscreenLevel,
                     "a simulated preview in fullscreen still yields to the menu bar")
        fullscreenSimulated.peeking = false
        fullscreenSimulated.expanded = true
        fullscreenSimulated.refreshPresentation(animated: false)
        suite.expect(fullscreenSimulated.restingMenuSpaceFrame == nil && fullscreenSimulated.panel?.isVisible == true
                     && fullscreenSimulated.panel?.level == NotchPanel.fullscreenLevel,
                     "a simulated island opened by a shortcut yields to the menu bar in fullscreen")
        fullscreenSimulated.collapse()
        fullscreenSimulated.refreshPresentation(animated: false)
        suite.expect(fullscreenSimulated.panel?.isVisible == false,
                     "closing a simulated island in fullscreen hides it again")
        fullscreenSimulated.expanded = true
        fullscreenSimulated.hiddenInFullscreen = false
        fullscreenSimulated.refreshPresentation(animated: false)
        suite.expect(fullscreenSimulated.panel?.level == NotchPanel.normalLevel,
                     "leaving fullscreen restores the usual panel level")
        UserDefaults.standard.coversMenus = true
        fullscreenSimulated.hiddenInFullscreen = true
        fullscreenSimulated.refreshPresentation(animated: false)
        suite.expect(fullscreenSimulated.panel?.level == NotchPanel.normalLevel,
                     "the explicit cover-menus preference keeps the usual panel level")
        let resting = Service()
        resting.geometry.compactSideRoom = 64
        resting.expanded = false
        resting.refreshPresentation(animated: false)
        suite.expect(resting.panel?.level == NotchPanel.restingLevel && resting.panel?.ignoresMouseEvents == false,
                     "a persistent resting panel accepts native clicks in uncovered space at the status level")
        let coveredFrame = resting.geometry.frame(for: resting.surfaceSize)
        resting.hostedStatusFrames = [2: [coveredFrame]]
        resting.refreshPresentation(animated: false)
        suite.expect(resting.panel?.ignoresMouseEvents == false,
                     "a hosted status item on the mirrored display does not consume clicks on the primary panel")
        resting.hostedStatusFrames = [1: [coveredFrame]]
        resting.refreshPresentation(animated: false)
        suite.expect(resting.panel?.isVisible == true && resting.panel?.ignoresMouseEvents == false,
                     "a hosted status item under the resting island leaves it its hover and clicks while the pointer "
                     + "is elsewhere, so a full menu bar cannot switch the island off (issue #4803)")
        resting.statusItemOverlap = true
        resting.refreshPresentation(animated: false)
        suite.expect(resting.panel?.isVisible == true && resting.panel?.ignoresMouseEvents == true,
                     "a physical cutout that stays visible gives the hosted status item under the pointer its original mouse gestures")
        resting.statusItemOverlap = false
        resting.expanded = true
        resting.refreshPresentation(animated: false)
        suite.expect(resting.panel?.level == NotchPanel.normalLevel && resting.panel?.ignoresMouseEvents == false,
                     "the expanded panel regains normal interaction over a hosted status item")
        // Closing, the window still spans the open island across the items
        // beside the camera. The motion runs on; the items take their clicks.
        let openFrame = resting.windowHost?.frame ?? .zero
        resting.hostedStatusFrames = [1: [CGRect(x: openFrame.maxX - 20, y: openFrame.maxY - 10, width: 16, height: 10)]]
        resting.windowHost?.animatingFrame = openFrame
        resting.expanded = false
        resting.refreshPresentation(animated: true)
        suite.expect(resting.windowHost?.isAnimating == true && resting.panel?.ignoresMouseEvents == true,
                     "closing over a hosted status item keeps its animation and passes the item its clicks")
        suite.expect(!resting.edgeClicksEnabled,
                     "the closing window that passes its clicks on takes none at the screen edge")
        resting.windowHost?.settle()
        suite.expect(resting.windowHost?.isAnimating == false && resting.panel?.ignoresMouseEvents == false,
                     "the settled resting island decides again and takes clicks clear of the item")
        suite.expect(resting.edgeClicksEnabled,
                     "the settled resting island takes clicks at the screen edge again")
        // An outlined island reaches two points past the camera on each side. A slot
        // starting at the camera's edge met that margin and switched the whole panel's
        // mouse off, though a bare cutout has nowhere to withdraw to.
        let outlinedCutout = Service()
        outlinedCutout.geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32,
                                          cameraWidth: 185, physicalCameraX: 663.5, menuBarHeight: 33, outline: true)
        outlinedCutout.expanded = false
        let cameraEdgeSlot = CGRect(x: 848.5, y: 949, width: 38, height: 33)
        outlinedCutout.hostedStatusFrames = [1: [cameraEdgeSlot, CGRect(x: 779.5, y: 949, width: 201, height: 33)]]
        outlinedCutout.refreshPresentation(animated: false)
        suite.expect(outlinedCutout.panel?.isVisible == true && outlinedCutout.panel?.frame.width == 189
                     && outlinedCutout.panel?.ignoresMouseEvents == false,
                     "an outlined cutout keeps its clicks beside hosted slots that only meet its own margin")
        outlinedCutout.geometry.compactSideRoom = 64
        outlinedCutout.refreshPresentation(animated: false)
        suite.expect(outlinedCutout.panel?.frame.width == 277 && outlinedCutout.panel?.ignoresMouseEvents == false,
                     "the same slots under a wing of the outlined island leave it its clicks while the pointer is elsewhere")
        outlinedCutout.statusItemOverlap = true
        outlinedCutout.refreshPresentation(animated: false)
        suite.expect(outlinedCutout.panel?.frame.width == 277 && outlinedCutout.panel?.ignoresMouseEvents == true,
                     "the same slots under a wing take their native clicks back from the pointer that reaches them")

        let missionControl = Service()
        missionControl.windowHost?.concealedForMissionControl = true
        suite.expect(!missionControl.acceptsSystemFeedback && !missionControl.acceptsUserInteraction
                     && !missionControl.showsSystemFeedback,
                     "a concealed island leaves system feedback available to its other presenters")
        missionControl.windowHost?.concealedForMissionControl = false
        suite.expect(missionControl.acceptsSystemFeedback && missionControl.showsSystemFeedback,
                     "leaving Mission Control restores island feedback routing")

        let material = Service()
        material.expanded = false
        material.geometry = NotchGeometry(screen: material.geometry.screen, safeAreaTop: 38,
                                          cameraWidth: 210, compactSideRoom: 0)
        material.refreshPresentation(animated: false)
        suite.expect(!material.usesGlassSurface && material.windowHost?.usesGlass == false,
                     "compact presentation remains opaque regardless of camera or footer height")
        material.peeking = true
        material.refreshPresentation(animated: false)
        suite.expect(material.windowHost?.usesGlass == true, "peek requests the glass backdrop")
        material.peeking = false
        material.expanded = true
        material.refreshPresentation(animated: false)
        suite.expect(material.windowHost?.usesGlass == true, "expanded content requests the glass backdrop")
        material.showingCommandBar = true
        material.refreshPresentation(animated: false)
        suite.expect(!material.usesGlassSurface && material.windowHost?.usesGlass == false,
                     "the Command Bar keeps the open island black, as its drop is")
        material.showingCommandBar = false
        material.expanded = false
        material.noticeExpanded = true
        material.refreshPresentation(animated: false)
        suite.expect(material.windowHost?.usesGlass == true, "expanded notification requests the glass backdrop")

        let closing = Service()
        closing.refreshPresentation(animated: false)
        let open = closing.windowHost?.frame ?? .zero
        for (point, stillOver) in [(CGPoint(x: open.midX, y: open.minY + 4), false), (CGPoint(x: open.midX, y: open.maxY - 1), true)] {
            closing.expanded = true
            closing.refreshPresentation(animated: false)
            NSEvent.mouseLocation = point
            closing.hoverState.close(pointerInside: closing.windowHost?.containsHover(point) == true)
            closing.expanded = false
            closing.refreshPresentation()
            suite.expect(closing.hoverState.suppressed == stillOver, stillOver
                ? "a pointer still over the closed island keeps it from reopening until it leaves"
                : "closing away from a pointer that has not moved lets its next approach open the island")
        }
        NSEvent.mouseLocation = .zero

        let service = Service()
        var contentSize = service.surfaceSize
        service.windowHost?.targetSize = contentSize
        var invalidations = 0
        let subscription = service.objectWillChange.sink {
            invalidations += 1
            contentSize = service.surfaceSize
        }
        defer { subscription.cancel() }
        var mismatches = 0
        service.windowHost?.onPresent = { size in
            if contentSize != size { mismatches += 1 }
        }
        // The timer and the stopwatch share one height, so only a change
        // that resizes the island may publish.
        var resizes = 0
        for mode in [NotchTimerMode.pomodoro, .timer, .stopwatch, .pomodoro, .stopwatch, .timer] {
            let before = service.surfaceSize
            service.mode = mode
            service.refreshPresentation(animated: false)
            if service.surfaceSize != before { resizes += 1 }
            suite.expect(contentSize == service.surfaceSize,
                   "switching Timer, Pomodoro and Stopwatch updates the content height without reopening the island")
        }
        suite.expect(mismatches == 0, "content is invalidated before the native window receives its new size")
        suite.expect(resizes == 4 && invalidations == resizes,
               "each mode change with a new size publishes it, and one keeping the size stays quiet")
        for _ in 0..<1000 { service.refreshPresentation() }
        suite.expect(invalidations == resizes, "unchanged presentations do not repeatedly invalidate SwiftUI layout")

        service.session.start(mode: .timer, minutes: 15, now: 0)
        service.refreshPresentation()
        let activeSize = contentSize
        let beforeModeChange = invalidations
        service.mode = .pomodoro
        service.refreshPresentation()
        suite.expect(contentSize == activeSize && invalidations == beforeModeChange,
               "changing the saved setup mode preserves an active timer's layout")
        service.session.cancel()
        service.refreshPresentation()
        suite.expect(contentSize == service.surfaceSize && contentSize.height > activeSize.height && mismatches == 0,
               "canceling returns to the newly selected setup with synchronized content and window sizes")

        let captureID = UUID()
        service.selected = .captures
        service.captureID = captureID
        service.captureContent = true
        service.captureContentHeight = 210
        service.refreshPresentation()
        let previewSize = contentSize
        service.updateCaptureHeight(id: captureID, height: 268)
        suite.expect(contentSize.height == previewSize.height + 58 && service.windowHost?.targetSize == contentSize,
               "an embedded shared link expands both the capture content and its native window")
        service.updateCaptureHeight(id: captureID, height: 210)
        suite.expect(contentSize == previewSize, "removing a shared link restores the original preview height")
        service.updateCaptureHeight(id: UUID(), height: 268)
        suite.expect(contentSize == previewSize, "a replaced capture cannot resize its successor")
        service.selected = .timer
        service.refreshPresentation()
        let timerSize = contentSize
        service.updateCaptureHeight(id: captureID, height: 268)
        suite.expect(contentSize == timerSize, "sharing completion in a hidden preview does not resize the visible timer")
        service.selected = .captures
        service.refreshPresentation()
        service.pinned = true
        service.removeCapture(id: captureID)
        suite.expect(service.expanded && service.captureContentHeight == nil && service.captureContent == nil
               && contentSize == service.geometry.expandedSize(module: .captures)
               && service.windowHost?.targetSize == contentSize,
               "dismissing a pinned capture clears the preview size and restores the full recent-captures area")

        let simulated = Service()
        simulated.expanded = false
        simulated.panel?.isVisible = false
        simulated.geometry = NotchGeometry(screen: CGRect(x: -1440, y: 900, width: 1440, height: 900),
                                          safeAreaTop: 0, cameraWidth: 0)
        simulated.refreshPresentation(animated: false)
        suite.expect(simulated.panel?.isVisible == false && !simulated.edgeClicksEnabled,
               "an unmeasured simulated cutout does not cover a menu or receive screen-edge clicks")
        simulated.applyMenuSpace(0)
        suite.expect(simulated.panel?.isVisible == true && simulated.edgeClicksEnabled
               && simulated.windowHost?.frame == simulated.geometry.frame(for: simulated.surfaceSize),
               "a confirmed free center can show the simulated cutout without side room")
        let bareSize = simulated.surfaceSize
        let occupied = [CGRect(x: simulated.geometry.screen.midX - 15, y: simulated.geometry.screen.maxY - 24,
                               width: 90, height: 24)]
        let blocked = NotchMenuBarLayout.sideRoom(screen: simulated.geometry.screen, cameraWidth: simulated.geometry.cameraWidth,
                                                 barHeight: simulated.geometry.menuBarHeight, occupied: occupied)
        suite.expect(blocked == nil, "a real center collision is distinct from zero-width free wings")
        simulated.applyMenuSpace(blocked)
        suite.expect(simulated.surfaceSize == bareSize && simulated.panel?.isVisible == false && !simulated.edgeClicksEnabled,
               "a center collision hides even an unchanged bare simulated cutout")
        for active in [false, true] {
            simulated.compactActivityIsVisible = active
            simulated.applyMenuSpace(64)
            suite.expect(simulated.panel?.isVisible == true && simulated.edgeClicksEnabled,
                   "free menu space restores idle and active simulated content")
            simulated.applyMenuSpace(nil)
            suite.expect(simulated.panel?.isVisible == false && !simulated.edgeClicksEnabled,
                   "idle and active simulated content both release menus when clearance is lost")
            simulated.refreshPresentation(animated: false)
            suite.expect(simulated.panel?.isVisible == false,
                   "a later refresh cannot redisplay compact activity over an occupied center")
        }
        simulated.expanded = true
        simulated.refreshPresentation()
        suite.expect(simulated.panel?.isVisible == true && simulated.windowHost?.frame.maxY == simulated.geometry.screen.maxY,
               "explicitly opening tools remains available without a menu measurement")
        suite.expect(simulated.windowHost?.revealFromHidden == false,
               "ordinary openings keep their existing presentation behavior")
        simulated.expanded = false
        simulated.refreshPresentation()
        suite.expect(simulated.windowHost?.hideAnimations.last == true,
               "closing an expanded island without safe menu space animates its withdrawal")
        suite.expect(simulated.panel?.isVisible == false,
               "closing tools withdraws their simulated cutout if the center is still unverified")
        simulated.expanded = true
        simulated.revealingFromAppFullscreen = true
        simulated.refreshPresentation()
        suite.expect(simulated.windowHost?.revealFromHidden == true,
               "an app's own full screen ending reveals the withdrawn island from the screen edge")
        simulated.revealingFromAppFullscreen = false
        simulated.expanded = false
        simulated.refreshPresentation()

        UserDefaults.standard.hides = true
        for isPhysical in [false, true] {
            let hidden = Service()
            if !isPhysical { hidden.geometry = simulated.geometry }
            hidden.expanded = false
            hidden.compactActivityIsVisible = true
            hidden.notice = volume
            hidden.refreshPresentation()
            suite.expect(hidden.panel?.isVisible == false && !hidden.edgeClicksEnabled && !hidden.showsSystemFeedback,
                   "hidden mode withdraws the entire window, including compact activity and an existing notice")
            suite.expect(hidden.windowHost?.hideAnimations.last == true,
                   "closing a hidden-until-hover island requests an animated withdrawal")
            hidden.refreshPresentation(animated: false)
            suite.expect(hidden.windowHost?.hideAnimations.last == false,
                   "a nonanimated refresh preserves immediate withdrawal")
            hidden.expanded = true
            hidden.refreshPresentation()
            suite.expect(hidden.panel?.isVisible == true && hidden.showsSystemFeedback, "explicit openings remain visible in hidden mode")
            suite.expect(hidden.windowHost?.revealFromHidden == true,
                   "opening a hidden island requests a reveal from the screen edge")
            hidden.expanded = false
            hidden.captureControls = CaptureOptions()
            hidden.refreshPresentation()
            suite.expect(hidden.panel?.isVisible == true, "capture controls remain visible until dismissed")
            suite.expect(hidden.windowHost?.revealFromHidden == false,
                   "capture controls keep their own presentation in hidden-until-hover mode")
            hidden.captureControls = nil
            hidden.dragPlaceholder = true
            hidden.refreshPresentation()
            suite.expect(hidden.panel?.isVisible == true, "an explicit file drag can still reveal its destination")
            hidden.dragPlaceholder = false
            hidden.refreshPresentation()
            suite.expect(hidden.panel?.isVisible == false, "ending the interaction hides the window again")
        }
        // Set to show activity, the hidden island takes notices while it
        // waits, comes into view while an activity runs or a notice shows,
        // and hides again once it ends. Otherwise it stays out of sight.
        for showsActivity in [false, true] {
            let waiting = Service()
            waiting.hiddenShowsActivity = showsActivity
            waiting.expanded = false
            waiting.refreshPresentation()
            suite.expect(waiting.panel?.isVisible == false && waiting.showsSystemFeedback == showsActivity,
                   "a hidden island takes notices while it waits only when set to show activity")
            waiting.compactActivityIsVisible = true
            waiting.refreshPresentation()
            suite.expect(waiting.panel?.isVisible == showsActivity,
                   "an activity brings a hidden island into view only when it is set to show activity")
            waiting.compactActivityIsVisible = false
            waiting.refreshPresentation()
            suite.expect(waiting.panel?.isVisible == false, "a hidden island goes out of sight again once the activity ends")
            waiting.notice = volume
            waiting.refreshPresentation()
            suite.expect(waiting.panel?.isVisible == showsActivity,
                   "a notice brings a hidden island into view only when it is set to show activity")
            waiting.notice = nil
            waiting.refreshPresentation()
            suite.expect(waiting.panel?.isVisible == false, "a hidden island goes out of sight again once the notice ends")
        }
        // Out of sight, it shows no companion: an activity bringing it into
        // view has none to fade out, and no visit comes while it waits, even
        // as it still fades away.
        let unseen = Service()
        unseen.hiddenShowsActivity = true
        unseen.expanded = false
        suite.expect(unseen.panel?.isVisible == true && !unseen.canHostMascotVisit(),
                     "a hidden island set to show activity hosts no companion visit with nothing to show")
        unseen.mascotRestsInView = true
        unseen.refreshPresentation()
        unseen.mascotRestsInView = false
        unseen.compactActivityIsVisible = true
        NotificationCenter.default.restYields = 0
        unseen.refreshPresentation()
        suite.expect(unseen.panel?.isVisible == true && NotificationCenter.default.restYields == 0,
                     "an activity bringing a hidden island into view finds no companion there to fade out")
        suite.expect(unseen.canHostMascotVisit(), "an activity in view leaves the companion room to visit")
        // Beside a simulated cutout it draws the activity only once the menus
        // leave it room, and waits out of sight for the pointer again when
        // they take that room back.
        let roomless = Service()
        roomless.hiddenShowsActivity = true
        roomless.expanded = false
        roomless.geometry = NotchGeometry(screen: roomless.geometry.screen, safeAreaTop: 0, cameraWidth: 0)
        roomless.compactActivityIsVisible = true
        roomless.refreshPresentation()
        suite.expect(roomless.panel?.isVisible == false && roomless.hiddenUntilHover,
                     "with no room beside a simulated cutout, a hidden island set to show activity waits for the pointer")
        roomless.applyMenuSpace(64)
        suite.expect(roomless.panel?.isVisible == true && !roomless.hiddenUntilHover,
                     "room from the menus brings a waiting activity into view")
        roomless.applyMenuSpace(nil)
        suite.expect(roomless.panel?.isVisible == false && roomless.hiddenUntilHover,
                     "losing that room hides the activity and waits for the pointer again")
        UserDefaults.standard.hides = false
        let physical = Service()
        physical.expanded = false
        physical.compactActivityIsVisible = true
        physical.refreshPresentation(animated: false)
        suite.expect(physical.panel?.isVisible == true && !physical.compactActivityGeometry.compactActivityUsesFooter
               && physical.compactActivityGeometry.compactActivityWingWidth == 0
               && physical.windowHost?.targetSize.height == physical.geometry.menuBarHeight,
               "an active timer on a physical camera retracts its wings and stays at menu-bar height without a menu measurement")
    }

    private static func mascotYieldChecks(_ suite: TestSuite) {
        func arrival(lingers: Bool = false, reduceMotion: Bool = false, activity: Bool = true) -> (first: Int, again: Int) {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = reduceMotion
            defer { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false }
            let service = Service()
            service.expanded = false
            service.mascotRestedInView = true
            service.mascotLingers = lingers
            service.compactActivityIsVisible = activity
            NotificationCenter.default.restYields = 0
            service.refreshPresentation()
            let first = NotificationCenter.default.restYields
            service.refreshPresentation()
            return (first, NotificationCenter.default.restYields - first)
        }
        let arrived = arrival()
        suite.expect(arrived.first == 1 && arrived.again == 0,
                     "an activity taking the resting companion's place tells it once to fade out ahead of the strip")
        suite.expect(arrival(lingers: true).first == 0 && arrival(reduceMotion: true).first == 0
                     && arrival(activity: false).first == 0,
                     "a companion staying to react, Reduce Motion or nothing arriving leaves it where it rests")
        let bridged = Service()
        bridged.expanded = false
        bridged.mascotBridging = true
        bridged.refreshPresentation()
        let kept = bridged.bridgeEnds.isEmpty && bridged.mascotBridging
        bridged.mascotBridgeTargetShows = false
        bridged.refreshPresentation()
        bridged.refreshPresentation()
        suite.expect(kept && bridged.bridgeEnds == [true] && !bridged.mascotBridging,
                     "a stand-in still headed for its place stays, and one whose place went to something else fades out once")
    }

    private static func compactMusicDepartureChecks(_ suite: TestSuite) {
        let changed = Service()
        changed.expanded = false
        changed.compactActivity = .music
        changed.compactActivityIsVisible = true
        let oldCover = NSImage(size: NSSize(width: 1, height: 1))
        let newCover = NSImage(size: NSSize(width: 2, height: 2))
        changed.rememberPresentedMusic(playback: NotchPlayback(track: 1), artwork: oldCover, tint: nil)
        changed.rememberPresentedMusic(playback: NotchPlayback(track: 2), artwork: oldCover, tint: nil)
        changed.rememberPresentedMusic(playback: NotchPlayback(track: 2), artwork: newCover,
                                       tint: NotchArtworkTint(value: 2))
        changed.compactActivity = nil
        changed.compactActivityIsVisible = false
        suite.expect(changed.compactMusicTransition(.none, animated: true) == .depart
                     && changed.departingMusic?.track == 2 && changed.departingMusic?.artwork === newCover
                     && changed.departingMusic?.tint?.value == 2,
                     "a track and cover changed during playback remain current through departure")

        let stopped = Service()
        stopped.expanded = false
        stopped.presentedMusic = NotchCompactMusicSnapshot(track: 3)
        suite.expect(stopped.lingeringMusic?.track == 3,
                     "music that just stopped stays drawn until the refresh that lets it depart")
        _ = stopped.compactMusicTransition(.none, animated: true)
        suite.expect(stopped.departingMusic?.track == 3 && stopped.lingeringMusic == nil,
                     "its departure takes over the same track, with nothing drawn in between")
        stopped.departingMusic = nil
        stopped.compactActivity = .music
        stopped.compactActivityIsVisible = true
        suite.expect(stopped.lingeringMusic == nil, "live music is drawn as itself, never as a lingering copy")
        stopped.compactActivity = nil
        stopped.compactActivityIsVisible = false
        stopped.expanded = true
        suite.expect(stopped.lingeringMusic == nil, "an open island draws its page, not a lingering song")

        let resting = Service()
        resting.expanded = false
        resting.mascotRestsInView = true
        resting.refreshPresentation(animated: false)
        suite.expect(resting.mascotRestedInView,
                     "a refresh remembers the companion resting in view, so what arrives over it can crossfade from it")
        resting.expanded = true
        resting.refreshPresentation(animated: false)
        suite.expect(!resting.mascotRestedInView,
                     "the open island hides the closed one, so nothing crossfades from a companion it does not show")

        let closing = Service()
        closing.expanded = false
        closing.presentedMusic = NotchCompactMusicSnapshot(track: 1)
        suite.expect(closing.compactMusicTransition(.none, animated: true) == .depart
                     && closing.departingMusic?.track == 1,
                     "closing the last playing source keeps its compact track for the departure")
        closing.compactActivity = .music
        closing.compactActivityIsVisible = true
        suite.expect(closing.compactMusicTransition(.none, animated: true) == .reveal
                     && closing.departingMusic == nil,
                     "new playback interrupts a departing track and reveals its replacement")

        let held = Service()
        held.expanded = false
        held.presentedMusic = NotchCompactMusicSnapshot(track: 2)
        held.heldMusic = NotchCompactMusicSnapshot(track: 1)
        suite.expect(held.compactMusicTransition(.none, animated: true) == .depart && held.departingMusic?.track == 1,
                     "music that stops before a new song's notice departs as the song still on screen")
        held.rememberPresentedMusic(playback: NotchPlayback(track: 2), artwork: nil, tint: nil)
        suite.expect(held.heldMusic == nil && held.presentedMusic == nil,
                     "a strip hidden for another reason ends the hold, so it returns with the live song")
        let holding = Service()
        holding.expanded = false
        holding.compactActivity = .music
        holding.compactActivityIsVisible = true
        holding.heldMusic = NotchCompactMusicSnapshot(track: 1)
        holding.rememberPresentedMusic(playback: NotchPlayback(track: 2), artwork: nil, tint: nil)
        suite.expect(holding.heldMusic?.track == 1 && holding.presentedMusic?.track == 2,
                     "while the strip stays on screen, a new reading keeps the song it shows")
        // A song held as it ended is released by the refresh that follows,
        // even one that hides the island before it reads the strip again.
        UserDefaults.standard.hides = true
        let hiding = Service()
        hiding.expanded = false
        hiding.presentedMusic = NotchCompactMusicSnapshot(track: 1)
        hiding.heldMusic = NotchCompactMusicSnapshot(track: 1)
        hiding.refreshPresentation(animated: false)
        UserDefaults.standard.hides = false
        let unmeasured = Service()
        unmeasured.expanded = false
        unmeasured.geometry = NotchGeometry(screen: CGRect(x: -1440, y: 900, width: 1440, height: 900),
                                            safeAreaTop: 0, cameraWidth: 0)
        unmeasured.presentedMusic = NotchCompactMusicSnapshot(track: 1)
        unmeasured.heldMusic = NotchCompactMusicSnapshot(track: 1)
        unmeasured.refreshPresentation(animated: false)
        suite.expect([hiding, unmeasured].allSatisfy { $0.heldMusic == nil && $0.presentedMusic == nil
                                                       && $0.panel?.isVisible == false },
                     "hiding the island ends a hold, so the strip comes back with the live song")

        let replacement = Service()
        replacement.expanded = false
        replacement.presentedMusic = NotchCompactMusicSnapshot(track: 2)
        replacement.compactActivity = .timer
        replacement.compactActivityIsVisible = true
        suite.expect(replacement.compactMusicTransition(.none, animated: true) == .replace,
                     "a compact timer replaces the disappearing music with a fade")

        // The picker changes the strip inside its surface, so the song chosen
        // away is no departure for the host to fade through every choice.
        let chosen = Service()
        chosen.expanded = false
        chosen.showsCompactActivityPicker = true
        chosen.compactActivity = .music
        chosen.compactActivityIsVisible = true
        chosen.presentedMusic = NotchCompactMusicSnapshot(track: 2)
        chosen.switchCompactSelection { chosen.compactActivity = .timer }
        suite.expect(chosen.windowHost?.transitions == [NotchContentTransition.none],
                     "choosing another activity over a song changes the strip in place, without the host's fade")

        let reduced = Service()
        reduced.expanded = false
        reduced.presentedMusic = NotchCompactMusicSnapshot(track: 3)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = true
        suite.expect(reduced.compactMusicTransition(.none, animated: true) == .none
                     && reduced.departingMusic == nil,
                     "Reduce Motion removes the music strip immediately")
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
    }
}
