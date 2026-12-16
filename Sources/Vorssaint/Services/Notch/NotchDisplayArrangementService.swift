// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Watches for new display connections and drives the island's draggable
/// arrangement map. All identity, diffing, layout and countdown decisions
/// are pure functions in `DisplayArrangementSupport`; this service is thin
/// wiring around them, the same shape as `NotchAccessoryService`.
final class NotchDisplayArrangementService: ObservableObject {
    static let shared = NotchDisplayArrangementService()

    @Published private(set) var tiles: [DisplayArrangementSupport.ArrangementTile] = []

    /// Fixed box the map lays tiles into, sized for the island's expanded
    /// width, matching other modules' `pageSize` in `NotchView.swift`.
    private let mapBoxSize = CGSize(width: 360, height: 180)
    private let mapPadding: CGFloat = 16

    private var running = false
    private var screenObserver: NSObjectProtocol?
    private var knownIdentities = Set<DisplayArrangementSupport.DisplayIdentity>()
    private var visibleScreens: [DisplayArrangementSupport.ScreenInfo] = []
    private var screenNames: [DisplayArrangementSupport.DisplayIdentity: String] = [:]
    private var screenDisplayIDs: [DisplayArrangementSupport.DisplayIdentity: CGDirectDisplayID] = [:]
    private var dismissWork: DispatchWorkItem?
    private var hovering = false
    private var dragging = false
    private var draggingID: DisplayArrangementSupport.DisplayIdentity?
    private var pendingDragPoint: CGPoint?

    private init() {}

    // MARK: - Lifecycle

    func start() {
        guard !running else { return }
        running = true
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.screensChanged()
        }
        // Seeds `knownIdentities`/`tiles` from the current topology without
        // treating every already-connected display as a new connection.
        seedKnownIdentities()
    }

    func stop() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        running = false
        dismissWork?.cancel(); dismissWork = nil
        hovering = false
        dragging = false
    }

    func syncWithPreferences() {
        if AppFeature.notchDisplayArrangement.isAvailable,
           UserDefaults.standard.bool(forKey: DefaultsKey.notchDisplayArrangementEnabled) {
            start()
        } else {
            stop()
        }
    }

    // MARK: - Screen snapshotting

    /// Mirrors `BrightnessOSD`'s `NSScreenNumber` lookup to recover each
    /// screen's `CGDirectDisplayID`, then its vendor/model/serial identity.
    private func currentScreens() -> [DisplayArrangementSupport.ScreenInfo] {
        var names: [DisplayArrangementSupport.DisplayIdentity: String] = [:]
        var displayIDs: [DisplayArrangementSupport.DisplayIdentity: CGDirectDisplayID] = [:]
        let screens: [DisplayArrangementSupport.ScreenInfo] = NSScreen.screens.compactMap { screen in
            guard let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            else { return nil }
            let id = DisplayArrangementSupport.identity(
                vendor: CGDisplayVendorNumber(number), model: CGDisplayModelNumber(number),
                serial: CGDisplaySerialNumber(number), name: screen.localizedName)
            names[id] = screen.localizedName
            displayIDs[id] = number
            return DisplayArrangementSupport.ScreenInfo(
                id: id, bounds: screen.frame, isMirrored: CGDisplayMirrorsDisplay(number) != 0)
        }
        screenNames = names
        screenDisplayIDs = displayIDs
        return screens
    }

    private func seedKnownIdentities() {
        let visible = DisplayArrangementSupport.visibleTiles(currentScreens())
        visibleScreens = visible
        tiles = DisplayArrangementSupport.layout(visible, fitting: mapBoxSize, padding: mapPadding)
        knownIdentities = Set(visible.map(\.id))
    }

    private func screensChanged() {
        let screens = currentScreens()
        let visible = DisplayArrangementSupport.visibleTiles(screens)
        visibleScreens = visible
        tiles = DisplayArrangementSupport.layout(visible, fitting: mapBoxSize, padding: mapPadding)
        let current = Set(visible.map(\.id))
        let newOnes = DisplayArrangementSupport.newlyConnected(previous: knownIdentities, current: current)
        knownIdentities = current
        let quiet = DisplayArrangementSupport.parseQuietList(
            UserDefaults.standard.string(forKey: DefaultsKey.notchDisplayArrangementQuietList) ?? "")
        guard newOnes.contains(where: { !DisplayArrangementSupport.isQuiet($0, quietList: quiet) }) else { return }
        let service = NotchService.shared
        guard DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: service.acceptsUserInteraction,
                                                        expanded: service.expanded, currentModule: service.selected) else { return }
        service.open(.displays, pinned: true, takeFocus: false)
        rescheduleDismiss()
    }

    // MARK: - Naming / quiet list

    func name(for id: DisplayArrangementSupport.DisplayIdentity) -> String {
        screenNames[id] ?? id.key
    }

    func isQuiet(_ id: DisplayArrangementSupport.DisplayIdentity) -> Bool {
        let quiet = DisplayArrangementSupport.parseQuietList(
            UserDefaults.standard.string(forKey: DefaultsKey.notchDisplayArrangementQuietList) ?? "")
        return DisplayArrangementSupport.isQuiet(id, quietList: quiet)
    }

    func toggleQuiet(_ id: DisplayArrangementSupport.DisplayIdentity) {
        var quiet = DisplayArrangementSupport.parseQuietList(
            UserDefaults.standard.string(forKey: DefaultsKey.notchDisplayArrangementQuietList) ?? "")
        if quiet.contains(id.key) { quiet.remove(id.key) } else { quiet.insert(id.key) }
        UserDefaults.standard.set(DisplayArrangementSupport.encodeQuietList(quiet),
                                   forKey: DefaultsKey.notchDisplayArrangementQuietList)
    }

    // MARK: - Hover / drag / countdown

    func pointerEntered() {
        hovering = true
        applyCountdown()
    }

    func pointerExited() {
        hovering = false
        applyCountdown()
    }

    func beginDrag(_ id: DisplayArrangementSupport.DisplayIdentity) {
        dragging = true
        draggingID = id
        pendingDragPoint = nil
        applyCountdown()
    }

    func endDrag(_ id: DisplayArrangementSupport.DisplayIdentity) {
        dragging = false
        if draggingID == id, let point = pendingDragPoint {
            commitDrag(id, to: point)
        }
        draggingID = nil
        pendingDragPoint = nil
        applyCountdown()
    }

    private func applyCountdown() {
        let duration = UserDefaults.standard.double(forKey: DefaultsKey.notchDisplayArrangementDismissDelay)
        guard let action = DisplayArrangementSupport.countdownAction(duration: duration, hovering: hovering, dragging: dragging) else {
            dismissWork?.cancel(); dismissWork = nil
            return
        }
        switch action {
        case .cancel:
            dismissWork?.cancel(); dismissWork = nil
        case let .schedule(delay):
            dismissWork?.cancel()
            let work = DispatchWorkItem { NotchService.shared.collapse() }
            dismissWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    /// Called right after an open or a fold-in, to (re)start the countdown
    /// from the full duration under the current hover/drag state.
    private func rescheduleDismiss() { applyCountdown() }

    // MARK: - Live repositioning

    /// Each drag frame only moves the in-memory tile for live visual
    /// feedback and caches the latest map-space point; no real display
    /// moves yet. Committing on every frame risked an actual monitor
    /// snapping position on every mouse-move (flicker, and redundant
    /// `screensChanged()` calls both explicit and from the OS's own
    /// screen-parameters notification firing in response). The real move
    /// happens once, in `endDrag`, via `commitDrag`.
    func updateDrag(_ id: DisplayArrangementSupport.DisplayIdentity, to point: CGPoint) {
        guard draggingID == id, let size = tiles.first(where: { $0.id == id })?.frame.size else { return }
        pendingDragPoint = point
        tiles = tiles.map { tile in
            guard tile.id == id else { return tile }
            return DisplayArrangementSupport.ArrangementTile(id: tile.id, frame: CGRect(origin: point, size: size))
        }
    }

    /// Maps the dropped map-space point back to a screen-space origin via
    /// `DisplayArrangementSupport.unlayout` — the tested inverse of
    /// `layout`'s scale/translate — and applies it with the same
    /// `CGBeginDisplayConfiguration`/`CGConfigureDisplayOrigin`/
    /// `CGCompleteDisplayConfiguration` transaction `BrightnessService`
    /// already uses for display reconfiguration. `screensChanged()`
    /// afterward refreshes `tiles` from the new live layout, correcting any
    /// tentative frame `updateDrag` drew during the drag.
    private func commitDrag(_ id: DisplayArrangementSupport.DisplayIdentity, to point: CGPoint) {
        defer { screensChanged() }
        guard let displayID = screenDisplayIDs[id] else { return }
        let origin = DisplayArrangementSupport.unlayout(point, screens: visibleScreens, fitting: mapBoxSize, padding: mapPadding)

        var reference: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&reference) == .success, let configuration = reference else { return }
        let configured = CGConfigureDisplayOrigin(configuration, displayID, Int32(origin.x.rounded()), Int32(origin.y.rounded()))
        guard configured == .success else {
            CGCancelDisplayConfiguration(configuration)
            return
        }
        CGCompleteDisplayConfiguration(configuration, .forSession)
    }
}
