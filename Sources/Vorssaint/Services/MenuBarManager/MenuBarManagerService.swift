// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import os

/// Hides the menu bar items the user places left of a divider.
///
/// A thin divider marks where hidden items start. The user decides what is
/// hidden by Command-dragging items across it, as macOS allows for any status
/// item; the manager never moves another app's item, never captures the
/// screen and needs no permission.
///
/// Up to macOS 26 the hidden divider pushes the items past the left edge of
/// the display, and a chevron of our own reveals them. On macOS 27 they move
/// into the system « overflow instead, and that « reveals them: opening it
/// collapses the divider, so the items come back in place and, where the bar
/// has room, the « goes away. The shown divider reads » and hides them again.
final class MenuBarManagerService: ObservableObject {
    static let shared = MenuBarManagerService()

    @Published private(set) var isHidden = false
    /// True while hiding is refused because the app's own icon sits left of
    /// the divider and would disappear with the other items.
    @Published private(set) var ownIconBlocksHiding = false
    /// True while hiding is refused because our arrow sits left of the
    /// divider, where nothing would be left to bring the items back.
    @Published private(set) var arrowBlocksHiding = false

    /// The main icon's window frame, provided by the app delegate so hiding
    /// can refuse to take the way back into the app with it.
    var mainItemFrame: () -> NSRect? = { nil }
    /// Narrows the main icon to its glyph while hidden icons are shown, so
    /// they find room beside the arrow instead of staying in the system «.
    var setMainItemCompact: (Bool) -> Void = { _ in }
    /// Whether macOS draws the main icon: an item left in the system
    /// overflow keeps its frame but is drawn only while that overflow is open.
    var mainItemIsDrawn: () -> Bool = { true }

    private var divider: NSStatusItem?
    private var toggle: NSStatusItem?
    private var shownMaxX: CGFloat?
    /// The shown divider's right edge as a distance from the display's right
    /// edge, which macOS keeps when the active menu bar moves to another
    /// display.
    private var shownFromRight: CGFloat?
    /// The display the hidden length was worked out for.
    private var hiddenOnScreenFrame: CGRect?
    private var followCheck: DispatchWorkItem?
    private var rehideTimer: Timer?
    /// Runs only while the divider is off a bar without room beside the
    /// camera, to bring it back once there is room again.
    private var roomWatch: Timer?
    private var pendingWork: DispatchWorkItem?
    /// A second look at the divider once the bar has settled, kept apart
    /// from `pendingWork` so a hide or show does not cancel it.
    private var revealCheck: DispatchWorkItem?
    /// Until then the bar may still be moving after a change of ours or of
    /// the active display, and a drawn divider proves nothing.
    private var layoutSettlesAt = Date.distantPast
    /// The click that opened the « can land on the divider that replaces it.
    private var clicksIgnoredUntil = Date.distantPast
    /// Reveals made without a click in a row; a bar where the hidden divider
    /// stays drawn would otherwise show and hide forever.
    private var unclickedReveals = 0
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var mainItemCompact = false
    /// Set while a hide waits for the system overflow to close.
    private var hidesWhenOverflowCloses = false
    /// The items are made again in order once per start; if the arrow lands
    /// left of the divider again, hiding is refused with a note instead.
    private var remadeItems = false
    private let osMajor = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "menubar-manager")

    private init() {}

    var isActive: Bool {
        AppFeature.menuBarManager.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.menuBarManagerEnabled)
    }

    func syncWithPreferences() {
        if isActive {
            start()
        } else {
            stop()
        }
    }

    // MARK: - Lifecycle

    private func start() {
        guard divider == nil else { return }
        seedPlacementOnce()
        makeItems()
        applyShownAppearance()
        observe()
        // The items need a layout pass before their frames can be read.
        schedule(after: 0.6) { [weak self] in self?.hide() }
    }

    private func stop() {
        stopRoomWatch()
        pendingWork?.cancel()
        pendingWork = nil
        revealCheck?.cancel()
        revealCheck = nil
        followCheck?.cancel()
        followCheck = nil
        unclickedReveals = 0
        cancelRehide()
        for (center, token) in observers {
            center.removeObserver(token)
        }
        observers = []
        for item in [divider, toggle].compactMap({ $0 }) {
            removeKeepingPosition(item)
        }
        divider = nil
        toggle = nil
        shownMaxX = nil
        shownFromRight = nil
        hidesWhenOverflowCloses = false
        remadeItems = false
        if mainItemCompact {
            mainItemCompact = false
            setMainItemCompact(false)
        }
        isHidden = false
        ownIconBlocksHiding = false
        arrowBlocksHiding = false
    }

    /// The saved names of the arrow and the divider. macOS keeps each item's
    /// place under its name, so trading them trades the places.
    private var autosaveNames: (toggle: String, divider: String) {
        UserDefaults.standard.bool(forKey: DefaultsKey.menuBarManagerItemsSwapped)
            ? (MenuBarManagerSupport.dividerAutosaveName, MenuBarManagerSupport.toggleAutosaveName)
            : (MenuBarManagerSupport.toggleAutosaveName, MenuBarManagerSupport.dividerAutosaveName)
    }

    /// A new item takes the spot left of the others, so the arrow comes
    /// first and the divider lands on its left.
    private func makeItems() {
        let names = autosaveNames
        // On macOS 27 the system « reveals and the divider itself hides, so
        // no arrow of ours is needed.
        if !MenuBarManagerSupport.usesOverflowMenu(osMajor: osMajor) {
            toggle = makeItem(autosaveName: names.toggle, action: #selector(toggleClicked))
        }
        divider = makeItem(autosaveName: names.divider, action: #selector(toggleClicked))
    }

    private func makeItem(autosaveName: String, action: Selector) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: MenuBarManagerSupport.materializationLength)
        item.autosaveName = autosaveName
        // Reordering stays possible; dragging our items off the bar does not.
        item.behavior = []
        item.isVisible = true
        item.length = NSStatusItem.variableLength
        if let button = item.button {
            button.target = self
            button.action = action
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
        }
        return item
    }

    /// The arrow sits left of the divider, as a new arrow does beside a
    /// divider placed before it, and macOS 27 keeps an item's place under its
    /// name whatever position is saved. The two trade names, and with them
    /// places, so the arrow comes back where the divider was and the divider
    /// where the arrow was.
    private func remakeItemsInOrder() {
        remadeItems = true
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        for item in [divider, toggle].compactMap({ $0 }) {
            removeKeepingPosition(item)
        }
        divider = nil
        toggle = nil
        shownMaxX = nil
        shownFromRight = nil
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: DefaultsKey.menuBarManagerItemsSwapped),
                     forKey: DefaultsKey.menuBarManagerItemsSwapped)
        schedule(after: 0.1) { [weak self] in
            guard let self else { return }
            self.makeItems()
            self.applyShownAppearance()
            self.observe()
            Self.log.info("arrow and divider traded places")
            self.schedule(after: 0.6) { [weak self] in self?.hide() }
        }
    }

    /// Removing a status item forgets its saved position, so the value is put
    /// back afterwards and the item returns to the same spot next time.
    private func removeKeepingPosition(_ item: NSStatusItem) {
        let key = item.autosaveName.map { "NSStatusItem Preferred Position \($0)" }
        let saved = key.flatMap { UserDefaults.standard.object(forKey: $0) }
        NSStatusBar.system.removeStatusItem(item)
        if let key, let saved {
            UserDefaults.standard.set(saved, forKey: key)
        }
    }

    /// Places the chevron and then the divider just left of the main icon the
    /// first time the feature runs. Later launches keep wherever the user
    /// dragged them.
    private func seedPlacementOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: DefaultsKey.menuBarManagerPlacementSeeded) else { return }
        // Without the main icon in the bar there is nothing to seed from, so
        // the next start tries again.
        guard let anchor = mainItemFrame(),
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }),
              let togglePosition = MenuBarManagerSupport.seedPosition(
                leftOf: anchor, screenFrame: screen.frame, gap: 2)
        else { return }
        let names = autosaveNames
        defaults.set(togglePosition, forKey: "NSStatusItem Preferred Position \(names.toggle)")
        defaults.set(togglePosition + 30, forKey: "NSStatusItem Preferred Position \(names.divider)")
        defaults.set(true, forKey: DefaultsKey.menuBarManagerPlacementSeeded)
    }

    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        let local = NotificationCenter.default
        let relayout: (Notification) -> Void = { [weak self] _ in
            self?.holdForLayout()
            self?.relayoutIfHidden()
        }
        observers = [
            (local, local.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                      object: nil, queue: .main, using: relayout)),
            (workspace, workspace.addObserver(forName: NSWorkspace.didWakeNotification,
                                              object: nil, queue: .main, using: relayout)),
        ]
        guard let window = divider?.button?.window else { return }
        observers += [
            (local, local.addObserver(forName: NSWindow.didChangeScreenNotification,
                                      object: window, queue: .main) { [weak self] _ in
                                          self?.holdForLayout()
                                          self?.scheduleFollow()
                                      }),
            (local, local.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                      object: window, queue: .main) { [weak self] _ in self?.revealIfOverflowOpened() }),
            (local, local.addObserver(forName: NSWindow.didMoveNotification,
                                      object: window, queue: .main) { [weak self] _ in self?.hideIfOverflowClosed() }),
        ]
    }

    // MARK: - Hiding and revealing

    @objc private func toggleClicked() {
        guard Date() >= clicksIgnoredUntil else { return }
        unclickedReveals = 0
        if isHidden {
            show()
        } else {
            hide()
        }
    }

    func show() {
        guard let divider else { return }
        stopRoomWatch()
        pendingWork?.cancel()
        isHidden = false
        guard MenuBarManagerSupport.usesOverflowMenu(osMajor: osMajor) else {
            setLength(divider, NSStatusItem.variableLength)
            applyShownAppearance()
            scheduleRehide()
            return
        }
        // The bar beside the camera is usually full, so the main icon gives
        // up its text before the items come back.
        if divider.button?.window?.screen?.auxiliaryTopRightArea != nil {
            mainItemCompact = true
            setMainItemCompact(true)
        }
        // A bar without room beside the camera keeps the items in the
        // system overflow anyway, and a divider shrinking in place would
        // first slide them under the pointer, leaving tooltips behind.
        if !barHasRoomBesideCamera() {
            cancelRehide()
            takeDividerOffBar()
            return
        }
        // macOS 27 slides the shrinking divider into place, and an image set
        // now would ride its left edge across the bar. A fixed width keeps
        // the layout from moving again, and the mark appears once it has
        // settled.
        holdForLayout()
        setLength(divider, MenuBarManagerSupport.shownDividerLength)
        schedule(after: MenuBarManagerSupport.revealSettleDelay) { [weak self] in
            self?.finishReveal()
        }
        scheduleRehide()
    }

    /// Without room beside the camera macOS keeps its overflow open and lays
    /// the items out left of it, with its own » to close it. A second » of
    /// ours there would only repeat it.
    private func finishReveal() {
        guard !isHidden else { return }
        guard let window = divider?.button?.window,
              MenuBarManagerSupport.wasCarriedPastCamera(frameMinX: window.frame.minX,
                                                         cameraMinX: window.screen?.auxiliaryTopLeftArea?.maxX)
        else {
            applyShownAppearance()
            return
        }
        cancelRehide()
        takeDividerOffBar()
    }

    /// The items that do not fit beside the camera stay in the system
    /// overflow with or without the divider, and even a point-wide divider
    /// gets a gap of its own among them. So it leaves the bar, the system «
    /// and » do the showing and hiding, and it comes back to hide once there
    /// is room again.
    private func takeDividerOffBar() {
        guard let divider else { return }
        Self.log.info("no room beside the camera: the system « and » show and hide the icons")
        hidesWhenOverflowCloses = false
        divider.button?.image = nil
        divider.button?.toolTip = nil
        divider.isVisible = false
        holdForLayout()
        startRoomWatch()
    }

    private func barHasRoomBesideCamera() -> Bool {
        guard divider?.button?.window?.screen?.auxiliaryTopRightArea != nil else { return true }
        return mainItemHasRoom()
    }

    /// Measured on the display the main icon is on now: the active menu bar
    /// can move to one without a camera while the divider is off the bar.
    private func mainItemHasRoom() -> Bool {
        guard let frame = mainItemFrame(),
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) else { return false }
        return MenuBarManagerSupport.hasRoomBesideCamera(mainFrameMinX: frame.minX, mainIsDrawn: mainItemIsDrawn(),
                                                         cameraMaxX: screen.auxiliaryTopRightArea?.minX)
    }

    private func startRoomWatch() {
        stopRoomWatch()
        var roomyLooks = 0
        roomWatch = Timer.scheduledTimer(withTimeInterval: MenuBarManagerSupport.roomWatchInterval,
                                         repeats: true) { [weak self] _ in
            guard let self else { return }
            // While the divider is off the bar there is no window of ours to
            // say where it would land, only the main icon.
            guard self.layoutSettlesAt.timeIntervalSinceNow <= 0,
                  self.mainItemHasRoom() else {
                roomyLooks = 0
                return
            }
            roomyLooks += 1
            guard roomyLooks >= MenuBarManagerSupport.roomyLooksBeforeHiding else { return }
            Self.log.info("room on the bar again: the divider comes back to hide the icons")
            self.stopRoomWatch()
            self.divider?.isVisible = true
            self.holdForLayout()
            self.schedule(after: MenuBarManagerSupport.layoutSettleDelay) { [weak self] in self?.hide() }
        }
        roomWatch?.tolerance = MenuBarManagerSupport.roomWatchTolerance
    }

    private func stopRoomWatch() {
        roomWatch?.invalidate()
        roomWatch = nil
    }

    func hide() {
        stopRoomWatch()
        guard let divider, let window = divider.button?.window else { return }
        pendingWork?.cancel()
        cancelRehide()
        // The main icon widens back first and the divider is measured once
        // the bar has settled, from where it then stands.
        if mainItemCompact {
            mainItemCompact = false
            setMainItemCompact(false)
            schedule(after: MenuBarManagerSupport.revealSettleDelay) { [weak self] in self?.hide() }
            return
        }
        // A divider measured while the bar still moves gives a wrong length.
        let settling = layoutSettlesAt.timeIntervalSinceNow
        if settling > 0 {
            schedule(after: settling) { [weak self] in self?.hide() }
            return
        }
        if !isHidden {
            shownMaxX = window.frame.maxX
            shownFromRight = window.screen.map { $0.frame.maxX - window.frame.maxX }
        }
        let strings = FeatureStrings.menuBarManager(L10n.shared.language)
        ownIconBlocksHiding = MenuBarManagerSupport.wouldHide(mainItemFrame(), dividerMinX: window.frame.minX)
        arrowBlocksHiding = MenuBarManagerSupport.wouldHide(toggle?.button?.window?.frame,
                                                            dividerMinX: window.frame.minX)
        if arrowBlocksHiding, !ownIconBlocksHiding, !remadeItems {
            remakeItemsInOrder()
            return
        }
        if ownIconBlocksHiding || arrowBlocksHiding {
            // This hide may have cancelled the mark a reveal had queued.
            if !isHidden { applyShownAppearance() }
            Self.log.info("hide refused: \(self.ownIconBlocksHiding ? "the main icon" : "the arrow", privacy: .public) is left of the divider")
            // A click that does nothing reads as a broken button, so a click
            // of the user's own says why; the automatic hide stays quiet.
            if NSApp.currentEvent?.type == .leftMouseUp || NSApp.currentEvent?.type == .rightMouseUp {
                explainRefusal(from: divider,
                               text: ownIconBlocksHiding ? strings.ownIconWarning : strings.arrowWarning)
            }
            return
        }
        guard let shownMaxX else { return }
        let screen = window.screen ?? NSScreen.main
        // Only the open system overflow puts the shown divider left of the
        // camera; a divider grown from there hides nothing.
        if MenuBarManagerSupport.usesOverflowMenu(osMajor: osMajor),
           let cameraMaxX = screen?.auxiliaryTopRightArea?.minX, shownMaxX < cameraMaxX {
            Self.log.info("hide waits: the system overflow holds the divider at \(shownMaxX, privacy: .public)")
            takeDividerOffBar()
            return
        }
        hidesWhenOverflowCloses = false
        isHidden = true
        applyHiddenAppearance()
        applyHiddenLength(shownMaxX: shownMaxX, screen: screen)
    }

    private func applyHiddenLength(shownMaxX: CGFloat, screen: NSScreen?) {
        guard let divider else { return }
        hiddenOnScreenFrame = screen?.frame
        let length = MenuBarManagerSupport.hiddenLength(
            osMajor: osMajor, shownMaxX: shownMaxX, screenFrame: screen?.frame ?? .zero,
            cameraMaxX: screen?.auxiliaryTopRightArea?.minX,
            chrome: MenuBarManagerSupport.windowChrome)
        Self.log.info("hiding with length \(length, privacy: .public) from \(shownMaxX, privacy: .public) on \(screen?.localizedName ?? "-", privacy: .public)")
        holdForLayout()
        setLength(divider, length)
        if MenuBarManagerSupport.usesOverflowMenu(osMajor: osMajor) {
            // A « already open when the hide ran keeps the divider drawn and
            // lays the hidden items out after the app's menus; no occlusion
            // change would report it.
            scheduleRevealCheck(after: MenuBarManagerSupport.layoutSettleDelay)
            // The frame settles once macOS has laid the hidden items out.
            schedule(after: 0.5) { [weak self] in
                guard let self, !self.undoHideIntoSystemOverflow() else { return }
                self.shortenClampedDivider(length: length, triesLeft: 3)
            }
        }
    }

    /// Resizing the divider can itself report a change of screen, before the
    /// resize returns. Following right there would resize it again without
    /// end, so the reports are gathered and answered once.
    private func scheduleFollow() {
        followCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.followActiveMenuBar() }
        followCheck = item
        DispatchQueue.main.asyncAfter(deadline: .now() + MenuBarManagerSupport.followDelay, execute: item)
    }

    /// The active menu bar moved to another display, taking the items with
    /// it. That display has its own room, so the length is worked out again
    /// from the same distance to its right edge.
    private func followActiveMenuBar() {
        guard isHidden, let window = divider?.button?.window, let shownFromRight else { return }
        let screens = NSScreen.screens
        guard let index = MenuBarManagerSupport.displayIndex(ofItem: window.frame, screenFrames: screens.map(\.frame)),
              screens[index].frame != hiddenOnScreenFrame else { return }
        let shownMaxX = screens[index].frame.maxX - shownFromRight
        self.shownMaxX = shownMaxX
        applyHiddenLength(shownMaxX: shownMaxX, screen: screens[index])
    }

    /// While hidden, the divider is only drawn when the system « opens its
    /// overflow; collapsing it then puts the hidden items back in the bar.
    private func revealIfOverflowOpened() {
        guard MenuBarManagerSupport.usesOverflowMenu(osMajor: osMajor), isHidden, dividerIsDrawn else { return }
        // The active display changing, or our own resize, draws it for a
        // moment too; once the bar has settled only an open « keeps it drawn.
        let settling = layoutSettlesAt.timeIntervalSinceNow
        if settling > 0 {
            scheduleRevealCheck(after: settling)
            return
        }
        guard MenuBarManagerSupport.pointerIsOnMenuBar(NSEvent.mouseLocation,
                                                       screenFrames: NSScreen.screens.map(\.frame),
                                                       barHeight: NSStatusBar.system.thickness)
        else {
            scheduleRevealCheck(after: MenuBarManagerSupport.layoutSettleDelay)
            return
        }
        // A click on another display's bar moves the active menu bar there and
        // draws the divider before its window reports the new display.
        revealCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isHidden, self.dividerIsDrawn else { return }
            let settling = self.layoutSettlesAt.timeIntervalSinceNow
            if settling > 0 {
                self.scheduleRevealCheck(after: settling)
                return
            }
            self.unclickedReveals = 0
            self.reveal(reason: "the system « opened")
        }
        revealCheck = item
        DispatchQueue.main.asyncAfter(deadline: .now() + MenuBarManagerSupport.displayChangeGrace, execute: item)
    }

    private var dividerIsDrawn: Bool {
        divider?.button?.window?.occlusionState.contains(.visible) == true
    }

    private func scheduleRevealCheck(after delay: TimeInterval) {
        revealCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isHidden else { return }
            let settling = self.layoutSettlesAt.timeIntervalSinceNow
            if settling > 0 {
                self.scheduleRevealCheck(after: settling)
                return
            }
            guard self.dividerIsDrawn else {
                // The hide stuck, so the next unclicked reveal starts a new run.
                self.unclickedReveals = 0
                return
            }
            guard self.unclickedReveals < MenuBarManagerSupport.maxUnclickedReveals else {
                Self.log.info("the hidden divider stays drawn; leaving it until the next click")
                return
            }
            self.unclickedReveals += 1
            self.reveal(reason: "the divider stayed drawn once the bar settled")
        }
        revealCheck = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func reveal(reason: String) {
        Self.log.info("\(reason, privacy: .public): revealing the hidden icons in place")
        revealCheck?.cancel()
        clicksIgnoredUntil = Date().addingTimeInterval(MenuBarManagerSupport.revealClickGrace)
        show()
    }

    private func holdForLayout() {
        let until = Date().addingTimeInterval(MenuBarManagerSupport.layoutSettleDelay)
        if until > layoutSettlesAt { layoutSettlesAt = until }
    }

    /// The divider moves back right of the camera when the system overflow
    /// closes, which is when a waiting hide can run.
    private func hideIfOverflowClosed() {
        guard hidesWhenOverflowCloses, !isHidden, let window = divider?.button?.window,
              let cameraMaxX = window.screen?.auxiliaryTopRightArea?.minX, window.frame.maxX >= cameraMaxX
        else { return }
        // A layout pass later the shown edge has settled.
        schedule(after: 0.3) { [weak self] in self?.hide() }
    }

    /// While the system « has its own overflow open, macOS 27 lays the hidden
    /// items out left of the camera, after the app's menus, and the divider
    /// follows them there instead of hiding anything. Its left edge then
    /// lands left of the camera, so the hide is undone and waits for the
    /// overflow to close.
    private func undoHideIntoSystemOverflow() -> Bool {
        guard isHidden, let divider, let window = divider.button?.window,
              MenuBarManagerSupport.wasCarriedPastCamera(frameMinX: window.frame.minX,
                                                         cameraMinX: window.screen?.auxiliaryTopLeftArea?.maxX)
        else { return false }
        Self.log.info("hide undone: the divider was carried to \(window.frame.minX, privacy: .public) by the system overflow")
        show()
        cancelRehide()
        hidesWhenOverflowCloses = true
        return true
    }

    /// macOS 27 drops a divider that reaches past its floor, which would put
    /// every hidden item back. A clamped frame shows it went too far, but
    /// not where the floor is: measured on a notched and on a Sidecar
    /// display, the frame stopped near its shown edge. So the divider is
    /// halved and checked again.
    private func shortenClampedDivider(length: CGFloat, triesLeft: Int) {
        guard isHidden, triesLeft > 0, let divider, let window = divider.button?.window, let shownMaxX,
              MenuBarManagerSupport.clampedFloor(frame: window.frame, shownMaxX: shownMaxX) != nil
        else { return }
        let shorter = max(MenuBarManagerSupport.materializationLength, (length / 2).rounded(.down))
        Self.log.info("divider clamped; length \(length, privacy: .public) -> \(shorter, privacy: .public)")
        holdForLayout()
        setLength(divider, shorter)
        schedule(after: 0.5) { [weak self] in self?.shortenClampedDivider(length: shorter, triesLeft: triesLeft - 1) }
    }

    /// A new display arrangement moves the divider's anchor, so it is shown
    /// long enough to measure again and then hidden with a fresh length.
    private func relayoutIfHidden() {
        guard isHidden, let divider else { return }
        isHidden = false
        setLength(divider, NSStatusItem.variableLength)
        applyShownAppearance()
        schedule(after: 0.6) { [weak self] in self?.hide() }
    }

    private func scheduleRehide() {
        cancelRehide()
        let seconds = MenuBarManagerSupport.sanitizedRehideSeconds(
            UserDefaults.standard.integer(forKey: DefaultsKey.menuBarManagerRehideSeconds))
        guard seconds > 0 else { return }
        startRehideTimer(after: TimeInterval(seconds))
    }

    private func startRehideTimer(after interval: TimeInterval) {
        rehideTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self, !self.isHidden else { return }
            let barHeight = NSStatusBar.system.thickness
            if MenuBarManagerSupport.pointerIsOnMenuBar(NSEvent.mouseLocation,
                                                        screenFrames: NSScreen.screens.map(\.frame),
                                                        barHeight: barHeight)
                || Self.anotherAppHasMenuOpen() {
                self.startRehideTimer(after: MenuBarManagerSupport.rehidePostponeSeconds)
            } else {
                self.hide()
            }
        }
    }

    /// A revealed item's menu would be left open over an item that moved
    /// into the «. Window layers and owners need no permission to read.
    private static func anotherAppHasMenuOpen() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return windows.contains { window in
            let bounds = (window[kCGWindowBounds as String] as? NSDictionary)
                .flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
            return MenuBarManagerSupport.isOpenMenu(layer: window[kCGWindowLayer as String] as? Int,
                                                    ownerPID: window[kCGWindowOwnerPID as String] as? Int32,
                                                    ownPID: ownPID,
                                                    alpha: window[kCGWindowAlpha as String] as? Double,
                                                    bounds: bounds)
        }
    }

    private func cancelRehide() {
        rehideTimer?.invalidate()
        rehideTimer = nil
    }

    private func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) {
        pendingWork?.cancel()
        let item = DispatchWorkItem(block: work)
        pendingWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// macOS 26 keeps memory for every status item write until the app
    /// quits, so unchanged values are never written again.
    private func setLength(_ item: NSStatusItem, _ length: CGFloat) {
        guard item.length != length else { return }
        // Items appear and disappear at once rather than sliding or fading.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            item.length = length
            CATransaction.commit()
        }
    }

    /// A small note under the divider, gone at the next click anywhere.
    private func explainRefusal(from item: NSStatusItem, text: String) {
        guard let button = item.button else { return }
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = 260
        label.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            label.widthAnchor.constraint(equalToConstant: 260),
        ])
        let controller = NSViewController()
        controller.view = container
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = controller
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    // MARK: - Appearance

    private func applyShownAppearance() {
        let strings = FeatureStrings.menuBarManager(L10n.shared.language)
        if MenuBarManagerSupport.usesOverflowMenu(osMajor: osMajor) {
            // No tooltip: the » slides away under the pointer when clicked,
            // and a tooltip left behind would float over the next item.
            setImage(divider, symbol: "chevron.right.2", description: strings.hideTooltip)
            divider?.button?.toolTip = nil
            return
        }
        setImage(divider, symbol: "poweron", description: strings.dividerTooltip)
        divider?.button?.toolTip = strings.dividerTooltip
        setImage(toggle, symbol: "chevron.compact.right", description: strings.hideTooltip)
        toggle?.button?.toolTip = strings.hideTooltip
    }

    private func applyHiddenAppearance() {
        let strings = FeatureStrings.menuBarManager(L10n.shared.language)
        divider?.button?.image = nil
        divider?.button?.toolTip = nil
        setImage(toggle, symbol: "chevron.compact.left", description: strings.showTooltip)
        toggle?.button?.toolTip = strings.showTooltip
    }

    private func setImage(_ item: NSStatusItem?, symbol: String, description: String) {
        guard let button = item?.button,
              let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        else { return }
        image.isTemplate = true
        button.image = image
    }
}
