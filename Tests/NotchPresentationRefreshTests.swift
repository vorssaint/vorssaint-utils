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
    enum NSEvent {
        static var mouseLocation = CGPoint.zero
        static var monitorRemovals = 0
        static func removeMonitor(_ token: Any) { monitorRemovals += 1 }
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
        var frame: CGRect = .zero { didSet { panel.frame = frame } }
        var isAnimating: Bool { animatingFrame != nil }
        var animationGeneration = 0
        var settledActions: [() -> Void] = []
        func whenSettled(_ action: @escaping () -> Void) {
            settledActions.append(action)
            if !isAnimating { runSettledActions() }
        }
        private func runSettledActions() {
            let actions = settledActions
            settledActions.removeAll()
            for action in actions { action() }
        }
        func settle() {
            animatingFrame = nil
            panel.frame = frame
            runSettledActions()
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
            let nextFrame = geometry.frame(for: size)
            if nextFrame != frame { animationGeneration += 1 }
            if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                && panel.isVisible && frame != .zero && nextFrame != frame {
                animatingFrame = frame.union(nextFrame)
                frame = nextFrame
                panel.frame = animatingFrame!
            } else {
                animatingFrame = nil
                frame = nextFrame
                runSettledActions()
            }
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
        var surfaceSize: CGSize {
            if fullscreenCompact { return geometry.restingSize(showsContent: false) }
            if captureControls != nil { return captureControlsCollapsed ? geometry.collapsed : geometry.peek }
            if !expanded, compactActivityIsVisible { return compactActivityGeometry.compactActivitySize }
            if !expanded { return geometry.collapsed }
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
        func syncScreenEdgeClicks() { edgeClicksEnabled = true }
        func removeScreenEdgeClickMonitors() { edgeClicksEnabled = false }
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
        suite.expect(fullscreenSimulated.panel?.isVisible == false && !fullscreenSimulated.edgeClicksEnabled
                     && fullscreenSimulated.acceptsUserInteraction,
                     "a simulated cutout with no camera to cover stays out of full-screen content")
        fullscreenSimulated.expanded = true
        fullscreenSimulated.refreshPresentation(animated: false)
        suite.expect(fullscreenSimulated.panel?.isVisible == true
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
        suite.expect(resting.panel?.isVisible == true && resting.panel?.ignoresMouseEvents == true,
                     "a physical cutout that stays visible gives hosted status items their original mouse gestures")
        resting.expanded = true
        resting.refreshPresentation(animated: false)
        suite.expect(resting.panel?.level == NotchPanel.normalLevel && resting.panel?.ignoresMouseEvents == false,
                     "the expanded panel regains normal interaction over a hosted status item")

        let expandedFrame = resting.panel?.frame ?? .zero
        let restingFrame = resting.geometry.frame(for: resting.geometry.collapsed)
        let besideResting = CGRect(x: restingFrame.maxX + 24, y: expandedFrame.maxY - 24, width: 24, height: 24)
        let onRestingWing = CGRect(x: restingFrame.maxX - 24, y: restingFrame.maxY - 24, width: 24, height: 24)
        suite.expect(expandedFrame.intersects(besideResting) && !restingFrame.intersects(besideResting)
                     && restingFrame.intersects(onRestingWing)
                     && resting.geometry.physicalCamera?.contains(onRestingWing) != true,
                     "the hosted status item fixtures match the expanded envelope and resting wing outside the camera")
        resting.hostedStatusFrames = [1: [besideResting]]
        resting.expanded = false
        resting.refreshPresentation(animated: true, transitionContent: .dismiss)
        suite.expect(resting.windowHost?.isAnimating == true && resting.panel?.ignoresMouseEvents == true,
                     "closing over a hosted status item outside the resting notch keeps the close animation running and lets clicks pass through")
        resting.windowHost?.settle()
        suite.expect(resting.windowHost?.isAnimating == false && resting.panel?.frame == restingFrame
                     && resting.panel?.ignoresMouseEvents == false,
                     "after the close animation settles off the hosted status item, the resting notch accepts clicks again")

        resting.hostedStatusFrames = [1: [onRestingWing]]
        resting.expanded = true
        resting.refreshPresentation(animated: false)
        resting.expanded = false
        resting.refreshPresentation(animated: true, transitionContent: .dismiss)
        suite.expect(resting.windowHost?.isAnimating == true && resting.panel?.ignoresMouseEvents == true,
                     "closing over a hosted status item inside the resting notch keeps the close animation running and yields clicks")
        resting.windowHost?.settle()
        suite.expect(resting.windowHost?.isAnimating == false && resting.panel?.ignoresMouseEvents == true,
                     "after settling over a hosted status item inside the resting notch, clicks stay yielded")

        resting.hostedStatusFrames = [1: [besideResting]]
        resting.expanded = true
        resting.refreshPresentation(animated: false)
        resting.expanded = false
        resting.refreshPresentation(animated: true, transitionContent: .dismiss)
        suite.expect(resting.windowHost?.isAnimating == true && resting.panel?.ignoresMouseEvents == true,
                     "reopening test starts with an animated close yielding to the hosted item")
        resting.expanded = true
        resting.refreshPresentation(animated: true)
        suite.expect(resting.panel?.ignoresMouseEvents == false,
                     "reopening mid-close restores mouse events immediately")
        resting.windowHost?.settle()
        suite.expect(resting.panel?.ignoresMouseEvents == false,
                     "settling after reopening mid-close does not re-ignore mouse events")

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
