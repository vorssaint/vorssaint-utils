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
    /// Mirrors the `notchDisplayArrangementQuietList` default. Published so
    /// the view's quiet-list toggle actually redraws — `isQuiet` used to
    /// re-read `UserDefaults` on every call with no observable change.
    @Published private(set) var quietKeys: Set<String> = []
    /// Mirrors `notchDisplayArrangementNicknames`. A display's own name
    /// (`screenNames`) already comes from the system; this is the second
    /// line the person adds themselves.
    @Published private(set) var nicknames: [String: String] = [:]
    /// Mirrors `notchDisplayArrangementProfiles`. Checked on every
    /// connection change so a known desk's displays snap into place without
    /// the island ever opening.
    @Published private(set) var profiles: [DisplayArrangementSupport.DisplayProfile] = []

    /// Set by the view's `onAppear`/`onDisappear`, the same shape as
    /// `NotchWatchService.pageVisible` — true exactly while `.displays` is
    /// the selected, expanded module. Drives the countdown on every way the
    /// page can become visible (not just the auto-open-on-connect path) and
    /// clears stuck hover/drag state when the page goes away without a
    /// matching `onHover(false)`/drag-end (e.g. switching modules).
    var pageVisible = false {
        didSet {
            guard pageVisible != oldValue else { return }
            if pageVisible {
                applyCountdown()
            } else {
                hovering = false
                dragging = false
                draggingID = nil
                pendingDragPoint = nil
                dismissWork?.cancel(); dismissWork = nil
            }
        }
    }

    /// The page area the island is actually handing this module right now,
    /// set by the view from its own `size`. Replaces a guessed fixed cap, so
    /// the map uses exactly the room it has instead of leaving it empty
    /// under a roomier layout or overflowing a tighter one.
    var pageSize: CGSize = CGSize(width: 360, height: 180) {
        didSet {
            guard pageSize != oldValue else { return }
            tiles = DisplayArrangementSupport.layout(visibleScreens, fitting: mapBoxSize, padding: mapPadding)
        }
    }

    /// The box the map lays tiles into. Square, and sized by how many
    /// screens are connected rather than fixed, so two displays stacked one
    /// above the other have as much room to be dragged apart as two placed
    /// side by side would. Clamped to the smaller side of `pageSize` so it
    /// never exceeds the room the island actually has. Exposed so the view
    /// can center this (usually smaller) box within whatever page area the
    /// island actually hands it, instead of the two disagreeing about how
    /// much space the tiles occupy.
    var mapBoxSize: CGSize {
        let available = min(pageSize.width, pageSize.height)
        let desired = CGFloat(max(visibleScreens.count, 1)) * 130
        let side = max(120, min(available, desired))
        return CGSize(width: side, height: side)
    }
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
        quietKeys = DisplayArrangementSupport.parseQuietList(
            UserDefaults.standard.string(forKey: DefaultsKey.notchDisplayArrangementQuietList) ?? "")
        nicknames = DisplayArrangementSupport.decodeNicknames(
            UserDefaults.standard.string(forKey: DefaultsKey.notchDisplayArrangementNicknames))
        profiles = DisplayArrangementSupport.decodeProfiles(
            UserDefaults.standard.string(forKey: DefaultsKey.notchDisplayArrangementProfiles))
    }

    func stop() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        running = false
        dismissWork?.cancel(); dismissWork = nil
        hovering = false
        dragging = false
        draggingID = nil
        pendingDragPoint = nil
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
            // `screen.frame` is AppKit space (origin bottom-left, y up);
            // `CGConfigureDisplayOrigin` below expects CoreGraphics space
            // (origin top-left, y down). Using `CGDisplayBounds` here keeps
            // the whole feature in CG space end to end, so `layout()` and
            // `unlayout()` never need their own conversion.
            return DisplayArrangementSupport.ScreenInfo(
                id: id, bounds: CGDisplayBounds(number), isMirrored: CGDisplayMirrorsDisplay(number) != 0)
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
        let setChanged = current != knownIdentities
        let newOnes = DisplayArrangementSupport.newlyConnected(previous: knownIdentities, current: current)
        knownIdentities = current
        // Only on an actual connection/disconnection, never on a drag's own
        // commit (same displays, new positions) — otherwise a manual drag
        // made after a matching setup connects would keep snapping back.
        if setChanged, let profile = DisplayArrangementSupport.matchingProfile(profiles, connected: Set(current.map(\.key))) {
            applyProfile(profile)
            let text = FeatureStrings.notchDisplayArrangement(L10n.shared.language)
            NotchService.shared.show(NotchNotice(event: .displays, title: text.setupApplied, detail: profile.name, symbol: "display.2"))
            return
        }
        guard newOnes.contains(where: { !DisplayArrangementSupport.isQuiet($0, quietList: quietKeys) }) else { return }
        let service = NotchService.shared
        guard DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: service.acceptsUserInteraction,
                                                        expanded: service.expanded, currentModule: service.selected) else { return }
        service.open(.displays, pinned: true, takeFocus: false)
        rescheduleDismiss()
    }

    // MARK: - Naming / quiet list

    /// The displays currently connected and visible — what Settings lists
    /// nickname fields for, and what a new setup gets saved from.
    var visibleIdentities: [DisplayArrangementSupport.DisplayIdentity] { visibleScreens.map(\.id) }

    func name(for id: DisplayArrangementSupport.DisplayIdentity) -> String {
        screenNames[id] ?? id.key
    }

    func nickname(for id: DisplayArrangementSupport.DisplayIdentity) -> String? {
        nicknames[id.key]
    }

    func setNickname(_ nickname: String, for id: DisplayArrangementSupport.DisplayIdentity) {
        var updated = nicknames
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { updated.removeValue(forKey: id.key) } else { updated[id.key] = trimmed }
        nicknames = updated
        UserDefaults.standard.set(DisplayArrangementSupport.encodeNicknames(updated),
                                   forKey: DefaultsKey.notchDisplayArrangementNicknames)
    }

    // MARK: - Setups

    /// Saves the live arrangement — every visible display's real
    /// CoreGraphics origin — under `name`, replacing any existing setup of
    /// the same name.
    func saveProfile(named name: String) {
        let origins = Dictionary(uniqueKeysWithValues: visibleScreens.map { ($0.id.key, $0.bounds.origin) })
        let profile = DisplayArrangementSupport.DisplayProfile(name: name, origins: origins)
        var updated = profiles.filter { $0.name != name }
        updated.append(profile)
        profiles = updated
        persistProfiles()
    }

    func deleteProfile(named name: String) {
        profiles.removeAll { $0.name == name }
        persistProfiles()
    }

    private func persistProfiles() {
        UserDefaults.standard.set(DisplayArrangementSupport.encodeProfiles(profiles),
                                   forKey: DefaultsKey.notchDisplayArrangementProfiles)
    }

    /// Reapplies a saved setup's origins in one transaction, the same way
    /// `commitDrag`/`setMain` configure displays — a display's saved origin
    /// being (0, 0) is what puts it back as the main screen, no separate
    /// step needed.
    private func applyProfile(_ profile: DisplayArrangementSupport.DisplayProfile) {
        var reference: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&reference) == .success, let configuration = reference else { return }
        for (key, origin) in profile.origins {
            guard let displayID = screenDisplayIDs[DisplayArrangementSupport.DisplayIdentity(key: key)] else { continue }
            guard CGConfigureDisplayOrigin(configuration, displayID, Int32(origin.x.rounded()), Int32(origin.y.rounded())) == .success else {
                CGCancelDisplayConfiguration(configuration)
                return
            }
        }
        CGCompleteDisplayConfiguration(configuration, .forSession)
    }

    func isQuiet(_ id: DisplayArrangementSupport.DisplayIdentity) -> Bool {
        DisplayArrangementSupport.isQuiet(id, quietList: quietKeys)
    }

    func toggleQuiet(_ id: DisplayArrangementSupport.DisplayIdentity) {
        var quiet = quietKeys
        if quiet.contains(id.key) { quiet.remove(id.key) } else { quiet.insert(id.key) }
        quietKeys = quiet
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
            // Guarded again when the timer actually fires: by then the user
            // may have navigated away from `.displays` (or closed the
            // island) without ever triggering `pointerExited`/`endDrag`, and
            // this must not collapse an unrelated module out from under them.
            let work = DispatchWorkItem {
                let notch = NotchService.shared
                guard notch.expanded, notch.selected == .displays else { return }
                notch.collapse()
            }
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
            return DisplayArrangementSupport.ArrangementTile(id: tile.id, frame: CGRect(origin: point, size: size), isMain: tile.isMain)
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

    /// Moves the menu bar to `id`'s display: every connected display's
    /// origin shifts by the same amount, via `DisplayArrangementSupport
    /// .originsSettingMain`, so `id` lands at (0, 0) and everyone else keeps
    /// their position relative to it. One transaction configures every
    /// display at once, the same way System Settings' own Arrangement pane
    /// does it, rather than one transaction per display.
    func setMain(_ id: DisplayArrangementSupport.DisplayIdentity) {
        defer { screensChanged() }
        guard let origins = DisplayArrangementSupport.originsSettingMain(visibleScreens, mainID: id) else { return }
        var reference: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&reference) == .success, let configuration = reference else { return }
        for (screenID, origin) in origins {
            guard let displayID = screenDisplayIDs[screenID] else { continue }
            guard CGConfigureDisplayOrigin(configuration, displayID, Int32(origin.x.rounded()), Int32(origin.y.rounded())) == .success else {
                CGCancelDisplayConfiguration(configuration)
                return
            }
        }
        CGCompleteDisplayConfiguration(configuration, .forSession)
    }
}
