// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Production presentation and consumer methods run against a controlled
/// playback reader. Its last reply deliberately survives stop, so cached music
/// cannot make the assertions pass merely because a test double cleared it.
enum NotchMusicVisibilityTests {
    enum ReviewDefaults { static var current: UserDefaults! }
    final class NotchMusicService {
        static var shared = NotchMusicService()
        struct Track { var appPID: Int32? = nil }
        struct Playback { var isPlaying: Bool; var commandContext: NotchPlaybackContext? = nil; var track = Track() }
        var playback: Playback?
        var running = false
        func start() { running = true }
        func stop() { running = false }
    }
    enum PowerSampler { static var hasInternalBattery = true }
    struct MonitorNeeds {
        var disk = false
        var fanSpeed = false
        var connectedDevices = false
        static let none = Self()
    }
    struct Metric { let monitorNeeds = MonitorNeeds.none }
    final class SystemMonitor {
        static let shared = SystemMonitor()
        var detailNeeds = MonitorNeeds.none
        func setNotchDetailNeeds(_ needs: MonitorNeeds) { detailNeeds = needs }
        func setNotchVisible(_ visible: Bool) {}
    }
    final class CameraPreviewService {
        static let shared = CameraPreviewService()
        func hideEmbedded() {}
    }
    struct CaptureControls {
        struct Tool { let capturesAudio = false }
        let selectedTool = Tool()
        var onSelectionProgressChange: ((Bool) -> Void)?
    }
    enum NotchContentTransition { case none, dismiss }
    struct Host { func containsHover(_ point: CGPoint) -> Bool { false } }
    struct Panel {
        var acceptsKeyFocus = false
        var level = 0
        func resignKey() {}
    }
    enum NotchPanel { static let normalLevel = 0 }
    enum NSEvent { static let mouseLocation = CGPoint.zero }

    class State {
        var activitySelection = NotchActivitySelection()
        var timerCompanions: [NotchCompactActivity] = []
        func compactCompanions(of primary: NotchCompactActivity) -> [NotchCompactActivity] {
            primary == .timer ? timerCompanions : []
        }
        var showsCompactActivityPicker = false
        var compactActivityPickerLayout = NotchActivityPickerLayout(
            count: 2, labelWidth: 80, stripSize: CGSize(width: 300, height: 32), screenWidth: 1440)
        var hiddenInFullscreen = false
        var running = true
        var suspended = false
        var expanded = false
        var peeking = false
        var showingAppPanel = false
        var showingSections = false
        var showingCommandBar = false
        var commandBarClosings = 0
        var commandBarSurfaceSize = CGSize(width: 616, height: 132)
        var mascotVisible = false
        func mascotShows(on geometry: NotchGeometry) -> Bool {
            mascotVisible && (geometry.floats || geometry.restingWingWidth > 0)
        }
        func commandBarDidClose() { commandBarClosings += 1 }
        var selected: NotchModule = .controls
        var selectedMetric: Metric?
        var modules: [NotchModule] = []
        var captureControls: CaptureControls?
        var captureControlsCollapsed = false
        var captureSelectionInProgress = false
        var captureControlsWork: DispatchWorkItem?
        var captureControlsSubscription: Bool?
        var captureControlsCancel: (() -> Void)?
        var captureClose: (() -> Void)?
        var captureClosesOnCollapse = false
        var notice: NotchNotice?
        var noticeExpanded = false
        var noticeWork: DispatchWorkItem?
        var dragPlaceholder = false
        var hasTimerActivity = false
        var hasWatchActivity = false
        var hasDownloadActivity = false
        var downloadName: String?
        var hasAgentActivity = false
        var hasKeepAwakeActivity = false
        var awaitsTrackNotice = false
        var timerStripWing: CGFloat = 44
        func timerStripWing(for companion: NotchCompactActivity?, in geometry: NotchGeometry) -> CGFloat { timerStripWing }
        var agentStripWing: CGFloat = 58
        func agentStripWing(in geometry: NotchGeometry) -> CGFloat { agentStripWing }
        var watchStripWing: CGFloat = 60
        func watchStripWing(in geometry: NotchGeometry) -> CGFloat { watchStripWing }
        var calendarStripWing: CGFloat = 120
        var calendarStripShowsJoin = false
        func calendarStripWing(for companion: NotchCompactActivity?, in geometry: NotchGeometry,
                               showsJoin: Bool) -> CGFloat { calendarStripWing }
        var keepAwakeStripWing: CGFloat = 44
        func keepAwakeStripWing(in geometry: NotchGeometry) -> CGFloat { keepAwakeStripWing }
        var notchNeedsMonitor = false
        var heldDrag = false
        var pinned = false
        var clipboardPinnedOnly = false
        var openedByHover = false
        var sectionQuery = ""
        var highlightedSection: NotchModule?
        var sectionRow = 0
        var hoverState = NotchHoverState()
        var hoverEmphasized = false
        var statusItemOverlap = false
        var hoverWork: DispatchWorkItem?
        var windowHost: Host?
        var panel: Panel? = Panel()
        var geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956),
                                     safeAreaTop: 32, cameraWidth: 180, compactSideRoom: 100)
        var expandedSize: CGSize { geometry.expanded }
        var capsuleSurfaceSize: CGSize? { nil }
        var namedMusicWings: NotchNoticeWings?
        var musicStripHeldSong: NotchPlaybackContext?
        var showsCopies = false
        var captureControlsLayout: NotchCaptureControlsLayout {
            NotchCaptureControlsLayout(geometry: geometry, titleWidth: 90, capturesAudio: false)
        }
        func syncMenuSpaceMonitoring() {}
        func removeCaptureControlsClickThrough() {}
        func refreshPresentation() {}
        func removeEventMonitors() {}
        func clearCapture() {
            captureClose = nil
            captureClosesOnCollapse = false
        }
        func mutatePresentation(transitionContent: NotchContentTransition, _ change: () -> Void) { change() }
    }

    static func run(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.notch-music-visibility"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        ReviewDefaults.current = defaults
        defer {
            ReviewDefaults.current = nil
            NotchMusicService.shared = NotchMusicService()
            defaults.removePersistentDomain(forName: domain)
        }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for feature in AppFeature.allCases { defaults.set(true, forKey: feature.availabilityKey) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(false, forKey: DefaultsKey.notchTrackChange)
        let service = Service()
        let reader = NotchMusicService.shared
        service.modules = NotchSupport.modules(in: defaults)

        let devices = Service()
        devices.modules = [.system]
        devices.selected = .system
        defaults.set(false, forKey: DefaultsKey.menuBarConnectedDevices)
        for installed in [true, false] {
            defaults.set(installed, forKey: AppFeature.connectedDevices.availabilityKey)
            for expanded in [true, false] {
                for showingSections in [true, false] {
                    devices.expanded = expanded
                    devices.showingSections = showingSections
                    devices.syncVisibleConsumers()
                    suite.expect(SystemMonitor.shared.detailNeeds.connectedDevices == (installed && expanded && !showingSections),
                                 "USB sampling follows the visible System page and installed feature, independently of its widget")
                }
            }
        }
        defaults.set(true, forKey: AppFeature.connectedDevices.availabilityKey)
        devices.expanded = true
        devices.showingSections = false
        devices.syncVisibleConsumers()
        devices.releaseMonitor()
        suite.expect(!SystemMonitor.shared.detailNeeds.connectedDevices,
                     "releasing the island stops its connected device sampling demand")

        let idleIsland = Service()
        idleIsland.geometry = NotchGeometry(screen: idleIsland.geometry.screen, safeAreaTop: 32, cameraWidth: 185)
        defaults.set(NotchIdleContent.none.rawValue, forKey: DefaultsKey.notchIdleContent)
        for room: CGFloat? in [nil, 0, 100] {
            idleIsland.geometry.compactSideRoom = room
            let idle = idleIsland.surfaceSize
            idleIsland.hoverEmphasized = true
            let pulse = idleIsland.surfaceSize
            let outline = NotchShape.island(height: pulse.height, geometry: idleIsland.geometry)
                .path(in: CGRect(origin: .zero, size: pulse))
            let edge = (pulse.width - idle.width) / 2
            let motion = NotchMotion.frames(from: idle, to: pulse)
            suite.expect(motion.sizes.contains { $0.width > idle.width && $0.width < pulse.width && $0.height > idle.height },
                         "the hover animation grows in width and height together")
            suite.expect(idle.width == idleIsland.geometry.restingCutoutWidth && pulse.height == 37 && edge == 10
                         && [edge - 1, pulse.width - edge + 1].allSatisfy {
                             outline.contains(CGPoint(x: $0, y: 16))
                         }, "the bare notch grows visibly on both sides with or without menu measurements")
            idleIsland.statusItemOverlap = true
            idleIsland.geometry.compactSideRoom = nil
            suite.expect(idleIsland.surfaceSize == idle, "a menu item under the pointer retracts the hover pulse")
            idleIsland.statusItemOverlap = false
            idleIsland.hoverEmphasized = false
        }

        let persistentCapture = Service()
        var persistentCloseCount = 0
        persistentCapture.expanded = true
        persistentCapture.captureClose = { persistentCloseCount += 1 }
        persistentCapture.captureClosesOnCollapse = true
        persistentCapture.collapse()
        persistentCapture.collapse()
        suite.expect(persistentCloseCount == 1 && persistentCapture.captureClose == nil
                     && !persistentCapture.captureClosesOnCollapse,
                     "collapsing a persistent capture closes and detaches it exactly once")

        let timedCapture = Service()
        var timedCloseCount = 0
        timedCapture.expanded = true
        timedCapture.captureClose = { timedCloseCount += 1 }
        timedCapture.collapse()
        suite.expect(timedCloseCount == 0 && timedCapture.captureClose != nil,
                     "collapsing a timed capture leaves its timer-owned close path intact")

        // The clipboard's pinned filter sits in the header now, which shows
        // it only under the pointer; like the page that kept it, it lasts one opening.
        let clipboard = Service()
        clipboard.expanded = true
        clipboard.selected = .clipboard
        clipboard.clipboardPinnedOnly = true
        clipboard.collapse()
        suite.expect(!clipboard.clipboardPinnedOnly, "closing the island turns the clipboard's pinned filter off")

        for physical in [true, false] {
            service.geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956),
                                            safeAreaTop: physical ? 32 : 0, cameraWidth: physical ? 180 : 0,
                                            menuBarHeight: 32, compactSideRoom: 100)
            let closed = service.geometry.restingSize(showsContent: false)
            let cutout = service.geometry.bareCutout
            defaults.set(NotchIdleContent.music.rawValue, forKey: DefaultsKey.notchIdleContent)
            defaults.set(true, forKey: DefaultsKey.notchShowPlayingMusic)
            reader.playback = .init(isPlaying: true)
            service.syncVisibleConsumers()
            suite.expect(reader.running && service.compactActivity == .music && service.surfaceSize.width > closed.width,
                   "enabled playback first appears beside both physical and simulated cameras")

            service.hiddenInFullscreen = true
            service.syncVisibleConsumers()
            suite.expect(!reader.running && service.surfaceSize == cutout,
                         "fullscreen keeps a black cutout and stops the automatic playback reader")
            let plain = service.geometry
            service.geometry = NotchGeometry(screen: plain.screen, safeAreaTop: physical ? 32 : 0,
                                             cameraWidth: physical ? 180 : 0, menuBarHeight: 32,
                                             compactSideRoom: 100, outline: true)
            suite.expect(service.surfaceSize == cutout,
                         "fullscreen draws no outline, so its cutout keeps to the camera without the outline's room")
            service.geometry = plain
            service.showsCopies = true
            service.syncVisibleConsumers()
            suite.expect(reader.running, "copies on other displays keep the song while the island rests in fullscreen")
            service.showsCopies = false
            service.syncVisibleConsumers()
            suite.expect(!reader.running, "without copies fullscreen stops the reader again")
            service.expanded = true
            service.selected = .music
            service.syncVisibleConsumers()
            suite.expect(reader.running && service.surfaceSize == service.expandedSize,
                         "manually opening Music in fullscreen starts its reader")
            service.collapse()
            suite.expect(!reader.running && service.surfaceSize == cutout,
                         "closing Music in fullscreen stops its reader and restores the black cutout")
            service.hiddenInFullscreen = false
            service.syncVisibleConsumers()
            suite.expect(reader.running, "leaving fullscreen restarts the playback reader when music is enabled")

            defaults.set(NotchIdleContent.none.rawValue, forKey: DefaultsKey.notchIdleContent)
            service.syncVisibleConsumers()
            suite.expect(!reader.running && service.compactActivity == nil && service.idleContent == .none
                   && service.surfaceSize == closed,
                   "selecting Nothing retracts already visible music and stops its reader with cached playback still present")
            let reopened = Service()
            reopened.modules = service.modules
            reopened.geometry = service.geometry
            reopened.syncVisibleConsumers()
            suite.expect(!reader.running && reopened.compactActivity == nil && reopened.surfaceSize == closed,
                   "a fresh island honors saved Nothing while playback metadata is still available")
            defaults.set(true, forKey: DefaultsKey.notchTrackChange)
            service.syncVisibleConsumers()
            suite.expect(reader.running && service.compactActivity == nil && service.surfaceSize == closed,
                   "announcing new songs keeps the reader on with Nothing at rest, without a music strip")
            defaults.set(false, forKey: DefaultsKey.notchTrackChange)
            service.syncVisibleConsumers()
            suite.expect(!reader.running, "turning new song notices off stops that reader again")
            for automatic in [false, true] {
                defaults.set(automatic, forKey: DefaultsKey.notchShowPlayingMusic)
                for module in [NotchModule.music, .controls] {
                    service.selected = module
                    service.expanded = true
                    service.syncVisibleConsumers()
                    suite.expect(reader.running && service.surfaceSize == service.expandedSize,
                           "Nothing still starts the music reader when its explicit controls open")
                    for playing in [true, false, true] {
                        reader.playback = .init(isPlaying: playing)
                        service.syncVisibleConsumers()
                        suite.expect(reader.running && service.compactActivity == nil,
                               "playback updates keep manually opened controls usable without enabling automatic music")
                    }
                    service.collapse()
                    suite.expect(!reader.running && !service.expanded && service.surfaceSize == closed,
                           "closing manually opened controls stops the reader and never leaves a music strip behind")
                }
            }

            defaults.set(NotchIdleContent.music.rawValue, forKey: DefaultsKey.notchIdleContent)
            defaults.set(false, forKey: DefaultsKey.notchShowPlayingMusic)
            service.syncVisibleConsumers()
            suite.expect(!reader.running && service.idleContent == .none && service.compactActivity == nil
                   && service.surfaceSize == closed,
                   "disabled automatic music stops the reader even when resting content is Music")
            defaults.set(true, forKey: DefaultsKey.notchShowPlayingMusic)
            for playing in [true, false, true] {
                reader.playback = .init(isPlaying: playing)
                service.syncVisibleConsumers()
                suite.expect(reader.running && (service.compactActivity == .music) == playing
                       && (service.surfaceSize == closed) == !playing,
                       "re-enabling music detects resume while paused playback occupies no wings")
            }
            service.awaitsTrackNotice = true
            suite.expect(service.compactActivity == nil && service.idleContent == .none && service.surfaceSize == closed,
                   "a new song waiting for its notice leaves the closed island at rest, cover included")
            service.awaitsTrackNotice = false
            suite.expect(service.compactActivity == .music, "once released, the playing song takes the strip")
            defaults.set(true, forKey: DefaultsKey.notchOpenOnHover)
            defaults.set(true, forKey: DefaultsKey.notchHideUntilHover)
            service.syncVisibleConsumers()
            suite.expect(!reader.running && service.hiddenUntilHover,
                   "hidden mode stops the resting music reader even with cached playing metadata")
            // Set to show activity, it shows the song's strip, and paused it
            // keeps reading so the next song can bring it into view.
            defaults.set(true, forKey: DefaultsKey.notchHiddenShowsActivity)
            service.syncVisibleConsumers()
            suite.expect(reader.running && service.compactActivity == .music && !service.hiddenUntilHover,
                   "a hidden island set to show activity reads the song and shows its strip")
            reader.playback = .init(isPlaying: false)
            service.syncVisibleConsumers()
            suite.expect(reader.running && service.compactActivity == nil && service.hiddenUntilHover,
                   "paused and out of sight, a hidden island set to show activity keeps reading for the next song")
            defaults.set(false, forKey: DefaultsKey.notchHiddenShowsActivity)
            service.syncVisibleConsumers()
            suite.expect(!reader.running, "turning that choice off stops the hidden island's music reader again")
            reader.playback = .init(isPlaying: true)
            service.selected = .music
            service.expanded = true
            service.syncVisibleConsumers()
            suite.expect(reader.running, "revealing hidden music controls starts their reader on demand")
            service.collapse()
            suite.expect(!reader.running && service.hiddenUntilHover,
                   "closing hidden music controls releases their reader again")
            // The capture presenter sets this state and synchronizes consumers;
            // cancellation below executes the production teardown method.
            service.captureControls = CaptureControls()
            service.syncVisibleConsumers()
            suite.expect(reader.running, "visible capture controls can retain enabled resting music")
            service.endCaptureControls()
            suite.expect(service.captureControls == nil && service.hiddenUntilHover && !reader.running,
                   "canceling capture returns hidden mode to rest without retaining the music reader")
            service.endCaptureControls()
            suite.expect(!reader.running, "a repeated capture cleanup cannot restart hidden music")
            defaults.set(false, forKey: DefaultsKey.notchHideUntilHover)
            service.syncVisibleConsumers()
            suite.expect(reader.running, "returning to a visible mode resumes the resting music reader")
            service.captureControls = CaptureControls()
            service.syncVisibleConsumers()
            service.endCaptureControls()
            suite.expect(reader.running, "ending capture in a visible mode preserves enabled resting music")
            defaults.set(NotchIdleContent.battery.rawValue, forKey: DefaultsKey.notchIdleContent)
            defaults.set(false, forKey: DefaultsKey.notchShowPlayingMusic)
            service.syncVisibleConsumers()
            suite.expect(!reader.running && service.idleContent == .battery && service.compactActivity == nil
                   && service.surfaceSize == service.geometry.restingSize(showsContent: true),
                   "hiding music preserves the chosen battery indicator during active playback")
            PowerSampler.hasInternalBattery = false
            service.syncVisibleConsumers()
            suite.expect(service.idleContent == .none && service.compactActivity == nil && service.surfaceSize == closed,
                   "a Mac without a battery rests empty instead of showing a battery without its charge")
            defaults.set(true, forKey: DefaultsKey.notchShowPlayingMusic)
            service.syncVisibleConsumers()
            suite.expect(reader.running && service.compactActivity == .music,
                   "a saved battery choice keeps showing playing music on a Mac without a battery")
            PowerSampler.hasInternalBattery = true
        }

        defaults.set(NotchIdleContent.none.rawValue, forKey: DefaultsKey.notchIdleContent)
        service.selected = .music
        service.expanded = true
        for surface in ["sections", "appPanel", "unrelated", "hiddenModule", "hiddenControl"] {
            service.showingSections = surface == "sections"
            service.showingAppPanel = surface == "appPanel"
            service.selected = surface == "unrelated" ? .files : surface == "hiddenControl" ? .controls : .music
            defaults.set(surface == "hiddenModule" ? "music" : "", forKey: DefaultsKey.notchHiddenModules)
            defaults.set(surface == "hiddenControl" ? "music" : "", forKey: DefaultsKey.notchHiddenControls)
            service.modules = NotchSupport.modules(in: defaults)
            service.syncVisibleConsumers()
            suite.expect(!reader.running, "\(surface) cannot retain an invisible on-demand music reader")
        }
        defaults.set("", forKey: DefaultsKey.notchHiddenModules)
        defaults.set("", forKey: DefaultsKey.notchHiddenControls)
        service.modules = NotchSupport.modules(in: defaults)
        service.collapse()
        service.hasTimerActivity = true
        service.hasDownloadActivity = true
        suite.expect(service.compactActivity == .timer, "Nothing for resting music preserves a running timer")
        service.timerCompanions = [.downloads]
        service.activitySelection.select(.timer, available: service.compactActivities)
        suite.expect(service.compactCompanion == nil,
                     "the production Timer selection does not borrow the active download wing")
        service.activitySelection.select(.timer, companion: .downloads,
                                         available: service.compactActivities, companions: [.downloads])
        suite.expect(service.compactCompanion == .downloads,
                     "the production strip shows only the explicitly selected companion")
        service.activitySelection.select(.timer, available: service.compactActivities)
        suite.expect(service.compactCompanion == nil,
                     "choosing Timer again removes the explicit pair in the production strip")
        service.activitySelection = NotchActivitySelection()
        service.hasTimerActivity = false
        suite.expect(service.compactActivity == .downloads, "Nothing for resting music preserves active downloads")
        let notice = NotchNotice(event: .accessory, title: "Wireless Headphones", detail: "Connected", symbol: "headphones")
        service.notice = notice
        suite.expect(service.surfaceSize == service.geometry.noticeSize(wings: notice.wings(in: service.geometry))
               && service.surfaceSize.width > service.geometry.notice.width
               && service.surfaceShift == service.geometry.noticeShift(notice.wings(in: service.geometry))
               && service.surfaceShift < 0,
               "a device notice widens the actual presentation toward its longer name")
        service.notice = nil
        suite.expect(service.surfaceShift == 0, "the island returns to the camera's centre once the notice ends")
        suite.expect(service.surfaceSize == service.compactActivityGeometry.compactActivitySize,
               "dismissing a device notice restores the underlying activity's width")
        service.hasKeepAwakeActivity = true
        suite.expect(service.compactActivity == .downloads, "a download outranks a running Keep Awake session")
        service.hasDownloadActivity = false
        suite.expect(service.compactActivity == .keepAwake
                     && service.compactActivityGeometry == service.geometry.compactTimerGeometry(
                        showsDownloads: false, wing: service.keepAwakeStripWing)
                     && service.surfaceSize == service.compactActivityGeometry.compactActivitySize,
                     "a running Keep Awake session takes the timer's wings in the closed island")
        service.geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956), safeAreaTop: 32,
                                         cameraWidth: 180, menuBarHeight: 32, compactSideRoom: 100)
        service.calendarStripWing = 66
        suite.expect(service.compactGeometry(for: .calendar, companion: .music).compactActivityWingWidth == 66
                     && service.compactGeometry(for: .calendar).compactActivityWingWidth == 72,
                     "an event beside music takes the wings its pair needs, and alone keeps room for its title")

        service.geometry.compactSideRoom = 160
        service.calendarStripWing = 180
        suite.expect(service.compactGeometry(for: .calendar).compactActivityWingWidth == 120,
                     "a long title keeps the original wing limit without a Join button")
        service.calendarStripShowsJoin = true
        suite.expect(service.compactGeometry(for: .calendar).compactActivityWingWidth == 140,
                     "the Join button can use the extra wing width")

        // The music strip naming its song reaches further on its cover's side
        // only, and the camera keeps the gap between its sides.
        let naming = Service()
        naming.geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956), safeAreaTop: 32,
                                        cameraWidth: 180, menuBarHeight: 32, compactSideRoom: 100)
        naming.modules = NotchSupport.modules(in: defaults)
        defaults.set(NotchIdleContent.music.rawValue, forKey: DefaultsKey.notchIdleContent)
        defaults.set(true, forKey: DefaultsKey.notchShowPlayingMusic)
        reader.playback = .init(isPlaying: true)
        let plainStrip = naming.surfaceSize
        let musicWing = naming.compactActivityGeometry.compactActivityWingWidth
        suite.expect(naming.compactActivity == .music && musicWing > 0 && naming.surfaceShift == 0,
                     "precondition: the music strip rests beside the camera with even wings")
        naming.namedMusicWings = NotchNoticeWings(leading: musicWing + 120, trailing: musicWing)
        suite.expect(naming.surfaceSize == CGSize(width: plainStrip.width + 120, height: plainStrip.height)
                     && naming.surfaceShift == -60,
                     "a strip naming its song grows only toward its cover, and its centre moves half as far")
        naming.hoverEmphasized = true
        suite.expect(naming.surfaceSize == NotchHoverEmphasis.size(
                        from: CGSize(width: plainStrip.width + 120, height: plainStrip.height), geometry: naming.geometry,
                        reach: 60)
                     && naming.surfaceShift == -60,
                     "the hover emphasis grows around the named strip without moving its centre")
        // Four points short of the menus on the named side, the pulse grows by those four.
        let room = naming.geometry.compactSideRoom!
        naming.namedMusicWings = NotchNoticeWings(leading: room - 4, trailing: musicWing)
        suite.expect(naming.surfaceSize.width == plainStrip.width + (room - 4 - musicWing) + 8,
                     "its pulse stops at the menus on the named side, the side with the least room")
        naming.namedMusicWings = NotchNoticeWings(leading: musicWing + 120, trailing: musicWing)
        naming.notice = notice
        suite.expect(naming.surfaceShift == naming.geometry.noticeShift(notice.wings(in: naming.geometry)),
                     "a notice over the strip keeps its own sides")
        naming.notice = nil
        naming.expanded = true
        suite.expect(naming.surfaceShift == 0, "the open island stays on the camera's centre")
        naming.expanded = false
        naming.hoverEmphasized = false
        naming.namedMusicWings = nil
        suite.expect(naming.surfaceSize == plainStrip && naming.surfaceShift == 0,
                     "taking the name back restores the even strip on the camera's centre")
        // A song paused from the strip's button stays while the pointer does.
        let pausedSong = NotchPlaybackContext(pid: 42, revision: UUID())
        reader.playback = .init(isPlaying: false, commandContext: pausedSong)
        suite.expect(naming.compactActivity == nil, "a paused song leaves the closed island as before")
        naming.musicStripHeldSong = pausedSong
        suite.expect(naming.compactActivity == .music && naming.surfaceSize == plainStrip,
                     "a song paused from the strip's button keeps its strip for the button to play it again")
        reader.playback = .init(isPlaying: false, track: .init(appPID: 42))
        suite.expect(naming.compactActivity == .music,
                     "a reading from the held song's player without its name keeps the strip")
        reader.playback = .init(isPlaying: false, commandContext: NotchPlaybackContext(pid: 43, revision: UUID()))
        suite.expect(naming.compactActivity == nil,
                     "another player's paused song, taking over as the held one's player quits, is not held")
        reader.playback = .init(isPlaying: false, track: .init(appPID: 43))
        suite.expect(naming.compactActivity == nil, "nor is a reading without a name from another player")
        reader.playback = nil
        suite.expect(naming.compactActivity == nil, "a player that quits takes its held song with it")
        naming.musicStripHeldSong = nil
        reader.playback = .init(isPlaying: true)

        // The companion takes the wings beside the camera only at rest.
        let resting = Service()
        resting.geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956), safeAreaTop: 32,
                                         cameraWidth: 180, menuBarHeight: 32, compactSideRoom: 100)
        defaults.set(NotchIdleContent.none.rawValue, forKey: DefaultsKey.notchIdleContent)
        let bare = resting.geometry.restingSize(showsContent: false)
        suite.expect(resting.surfaceSize == bare, "without the companion the bare island keeps to the camera")
        resting.mascotVisible = true
        suite.expect(resting.surfaceSize == resting.geometry.collapsed && resting.surfaceSize.width > bare.width,
                     "the resting companion opens both wings, so it sits beside the camera and never under it")
        resting.hasTimerActivity = true
        suite.expect(resting.surfaceSize == resting.compactActivityGeometry.compactActivitySize,
                     "an activity takes the island's room from the companion")
        resting.hasTimerActivity = false
        resting.geometry.compactSideRoom = 20
        suite.expect(resting.surfaceSize == resting.geometry.restingSize(showsContent: false),
                     "menus that leave no wings keep the companion out instead of under the camera")

        // The Command Bar inside the island takes its own size and closes with it.
        let bar = Service()
        bar.expanded = true
        bar.showingCommandBar = true
        suite.expect(bar.surfaceSize == bar.commandBarSurfaceSize, "the open island fits the Command Bar inside it")
        bar.collapse()
        suite.expect(!bar.showingCommandBar && !bar.expanded && bar.commandBarClosings == 1,
                     "closing the island closes the Command Bar inside it once")
        bar.collapse()
        suite.expect(bar.commandBarClosings == 1, "closing an island without the bar leaves the bar alone")
        bar.expanded = true
        bar.showingCommandBar = true
        bar.selected = .camera
        bar.modules = [.camera]
        bar.syncVisibleConsumers()
        suite.expect(!reader.running, "the bar covering a page keeps that page's readers stopped")
    }
}
