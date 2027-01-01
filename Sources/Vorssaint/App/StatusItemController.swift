// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// Owns the menu bar presence: the black hole glyph, the optional countdown
/// title and the tooltip. Click handling is delegated back to the AppDelegate.
final class StatusItemController {
    var onLeftClick: (() -> Void)?
    /// Receives the button that was clicked, so a menu can open from it
    /// while the main item is out of the bar.
    var onRightClick: ((NSStatusBarButton?) -> Void)?
    /// The rect is the clicked reading's span in the button, or the whole
    /// button for a separate metric item, so the panel opens under it.
    var onMetricClick: ((MenuBarMetric, NSStatusBarButton, NSRect) -> Void)?
    var onClipboardPreviewClick: (() -> Void)?

    private(set) var statusItem: NSStatusItem!
    /// The optional "show latest copy" item: same shape as a metric item —
    /// independent, opt-in and separately clickable — but not itself a
    /// MenuBarMetric, since its content comes from ClipboardHistoryService
    /// rather than a SystemSnapshot reading.
    private var clipboardPreviewStatusItem: NSStatusItem?
    private var metricStatusItems: [String: NSStatusItem] = [:]
    private var metricStatusItemFocus: [String: MenuBarMetric] = [:]
    /// Ranges of the readings combined into the main item's title. Only
    /// populated while the separate-items option is off.
    private var combinedMetricHitRuns: [CombinedMetricHitRun] = []
    /// The glyph alone, as updateIconAppearance last resolved it (active,
    /// attention, mic-muted…), kept separately from button.image: once the
    /// main item has metric ink too, button.image is the whole composed
    /// picture, and reading the glyph back out of it would compose over an
    /// already-composed image, each tick — the growth-loop bug (confirmed
    /// by direct experiment) this avoids.
    private var mainGlyphImage: NSImage?
    /// Each visible metric group's rect inside the composed main item's
    /// image, in button-local coordinates, for click hit-testing — set only
    /// while the main item's ink is composed into button.image instead of
    /// drawn in attributedTitle (see combinedMetric(at:in:)).
    private var combinedMetricHitRects: [(metric: MenuBarMetric, rect: NSRect)] = []
    /// The glyph's own width inside the composed main image (0 when the main
    /// item isn't composed, or has no glyph), for clipping mainItemAnchorRect
    /// to just the glyph instead of the whole combined picture.
    private var mainGlyphWidthInComposedImage: CGFloat = 0
    /// What recomposeMainImage last actually built from, so a tick with
    /// nothing new to show doesn't re-bake the same bitmap.
    private var mainComposedLastTitle: NSAttributedString?
    private var mainComposedLastGlyph: NSImage?
    /// True while button.image holds the composeMainImage picture instead of
    /// the plain glyph updateIconAppearance would otherwise keep it as.
    /// updateIconAppearance only rewrites button.image when its own state
    /// changes, so falling back out of composed mode (e.g. switching to
    /// separateMetrics) must undo this explicitly, or the stale composed
    /// picture keeps showing alongside the new separate items.
    private var mainImageIsComposed = false
    private var cancellables = Set<AnyCancellable>()
    private var titleTimer: Timer?
    private var defaultsObserver: NSObjectProtocol?
    /// Last combination applied by updateIconAppearance, so refresh ticks
    /// don't re-render an unchanged icon every 2 seconds.
    private var lastIconStateKey = ""
    /// Mirrors only the island's fullscreen presentation state. A notification
    /// avoids loading NotchService when its feature was never installed.
    private(set) var islandHiddenInFullscreen = false
    /// True while the app itself keeps the main item out of the bar, for
    /// Dynamic Island or for separate metrics, as opposed to macOS dropping
    /// it. Recovery leaves such an item alone.
    private(set) var mainItemHiddenByChoice = false
    private var heldMicBadgeActive: Bool?
    private var heldKeepAwakeSignal: Bool?
    /// A settings reply already waiting for the next turn of the run loop.
    private var settingsSyncScheduled = false
    /// How many readings in a row each metric has failed to render, so an
    /// item is kept through a hiccup but not forever.
    private var metricEmptyRenders: [String: Int] = [:]
    // Keyed by group id: the real title (with visible ink), to detect
    // changes against — button.attributedTitle itself holds the ink-hidden
    // copy once composeInkOnlyImage owns drawing the ink, so it can't be
    // compared against the next real title directly.
    private var metricStatusItemLastTitle: [String: NSAttributedString] = [:]
    /// How many metric items are actually showing a reading. An item kept
    /// through a hiccup shows nothing, so it must not be what makes the main
    /// item step aside: that would leave the menu bar with nothing to click.
    private var renderedMetricItemCount = 0
    /// True while a refresh is running. Anything the menu bar announces back
    /// to us in the middle of one is a consequence of that same work, so it
    /// is answered once afterwards rather than on top of it.
    private var isRefreshing = false
    private var refreshRequestedWhileRunning = false
    /// True once the clipboard preview's own subscriptions are wired up.
    /// Merely referencing ClipboardHistoryService.shared brings the whole
    /// service to life — its saved history file and image folder included —
    /// so bind() only touches it once the feature is actually available,
    /// rather than for every launch regardless of whether anyone uses it.
    private var clipboardBindingsInstalled = false
    private static let mainAutosaveName = "VorssaintMenuBarItem"
    private static let metricAutosavePrefix = "VorssaintMetric"
    private static let clipboardPreviewAutosaveName = "VorssaintClipboardPreview"
    private static let emptyStatusImage = NSImage()

    /// One separate menu bar item: a metric, or a metric with its temperature
    /// when the two are combined.
    struct MetricStatusGroup {
        let id: String
        let metrics: [MenuBarMetric]
        let focusMetric: MenuBarMetric
        let title: String
    }

    /// One reading drawn inside the combined menu bar item, as a character
    /// range in the main button's title. With reading clicks on, a click
    /// landing in the range opens that reading's detail instead of the panel.
    private struct CombinedMetricHitRun {
        let metric: MenuBarMetric
        let range: NSRange
    }

    /// Cached so the countdown tooltip doesn't allocate a DateFormatter (expensive)
    /// on every refresh while a keep-awake session is active.
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter
    }()

    var button: NSStatusBarButton? { statusItem.button }

    /// The glyph's span in the main item, so the normal panel opens under the
    /// icon instead of the middle of the combined readings. Falls back to the
    /// whole item while the glyph is hidden or not laid out yet.
    func mainItemAnchorRect() -> NSRect? {
        guard let button = statusItem?.button else { return nil }
        guard let image = button.image,
              image !== Self.emptyStatusImage,
              image.size.width > 0,
              let cell = button.cell as? NSButtonCell else { return button.bounds }
        let imageRect = cell.imageRect(forBounds: button.bounds)
        guard imageRect.minX.isFinite, imageRect.maxX.isFinite else { return button.bounds }
        let minX = max(button.bounds.minX, imageRect.minX)
        var maxX = min(button.bounds.maxX, imageRect.maxX)
        // The main item's image may be the glyph composed together with
        // every reading's ink (see composeMainImage): clip to just the
        // glyph's own span, so the panel still opens under it rather than
        // under the whole combined picture.
        if mainGlyphWidthInComposedImage > 0, image.size.width > 0 {
            let scale = (maxX - minX) / image.size.width
            maxX = min(maxX, minX + mainGlyphWidthInComposedImage * scale)
        }
        guard maxX > minX else { return button.bounds }
        return NSRect(x: minX,
                      y: button.bounds.minY,
                      width: maxX - minX,
                      height: button.bounds.height)
    }

    func containsStatusItem(at screenPoint: NSPoint) -> Bool {
        let items = [statusItem, clipboardPreviewStatusItem].compactMap { $0 } + Array(metricStatusItems.values)
        // A hidden item keeps its last frame, which another app's item may
        // occupy by now.
        let buttons = items.filter(\.isVisible).compactMap(\.button)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(screenPoint) }) else { return false }
        return buttons.contains { localPoint(screenPoint, on: screen, in: $0) != nil }
    }

    func localPoint(_ point: NSPoint, on screen: NSScreen, in button: NSStatusBarButton) -> NSPoint? {
        let reported = button.window?.convertToScreen(button.convert(button.bounds, to: nil))
        return StatusItemAnchorSupport.statusItemPoint(point, on: screen.frame,
                                                      accessibilityFrame: button.accessibilityFrame(),
                                                      reportedFrame: reported, bounds: button.bounds,
                                                      flipped: button.isFlipped)
    }

    init() {
        installStatusItem()
        bind()
    }

    /// Creates the status item and configures its button. The menu bar item is the
    /// app's entry point unless the person lets Dynamic Island stand in for it, so
    /// an empty behavior set keeps it from being dragged off the bar (reordering
    /// still works), and forcing isVisible undoes any hidden state macOS may have
    /// persisted. If it ever goes missing, re-opening the app recovers access (see
    /// applicationShouldHandleReopen) and the "Show menu bar icon" button in
    /// Settings rebuilds it.
    private func installStatusItem() {
        // Nothing here may touch the saved placement. 3.3.3 retired a legacy
        // 64pt offset on every launch and took working coordinates with it;
        // giving up a spot is now something only an explicit recovery does.
        //
        // A fresh NSStatusItem starts blank; the memoized icon state belongs
        // to the previous instance and must not suppress the first apply.
        lastIconStateKey = ""
        // Recovery must place the full content from the start. A square slot
        // can fit while its expanded title is dropped, leaving a stale frame
        // that incorrectly makes the recovery look successful.
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // A stable identity so macOS remembers the item's position across launches
        // and across rebuilds, instead of re-placing it at the crowded default spot.
        statusItem.autosaveName = StatusItemPlacementSupport.mainAutosaveName(in: .standard)
        statusItem.behavior = []
        statusItem.isVisible = true
        if let button = statusItem.button {
            button.image = BlackHoleGlyph.image(active: false)
            button.font = MenuBarRenderer.statusFont(stacked: false)
            button.alignment = .left
            button.cell?.lineBreakMode = .byClipping
            button.cell?.usesSingleLineMode = false
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        refresh()
        syncMonitorMode()
        updateIconAppearance()
    }

    /// Tears the status item down and builds a fresh one, dropping the hidden state
    /// macOS remembered for it so the rebuilt one is not put straight back out of
    /// sight — while keeping the spot the person arranged, which a brand new
    /// identity would throw away.
    func recreateStatusItem() {
        // The item goes away first: AppKit writes its placement and remembered
        // visibility back under its own name as it is removed, which would put
        // back whatever was cleared a moment earlier.
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        StatusItemPlacementSupport.clearRememberedVisibility(in: .standard)
        installStatusItem()
    }

    /// Starts the item over under a brand new identity, giving up the saved
    /// position along with everything else macOS remembered about it. Last
    /// resort: the item lands wherever macOS puts a first-time item, which on
    /// a crowded bar can be a worse place than the one it came from, so this
    /// is only for an icon that stayed away after keeping its spot.
    func resetStatusItemPlacementIdentity() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        StatusItemPlacementSupport.bumpPlacementGeneration(in: .standard)
        installStatusItem()
    }

    private func bind() {
        KeepAwakeManager.shared.$isActive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateIconAppearance()
                self?.refresh()
            }
            .store(in: &cancellables)

        UpdateService.shared.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateIconAppearance() }
            .store(in: &cancellables)

        let micMute = MicMuteService.shared
        micMute.$isMuted.combineLatest(micMute.$warning)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        let awake = KeepAwakeManager.shared
        awake.$endDate.combineLatest(awake.$activeAutomationConditions, awake.$waitingForPower)
            .removeDuplicates { $0 == $1 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        L10n.shared.$language
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        SystemMonitor.shared.$snapshot
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard MenuBarMetric.anyEnabled(in: .standard) else { return }
                self?.refresh()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NotchService.fullscreenVisibilityDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self, let hidden = notification.userInfo?["hidden"] as? Bool,
                      hidden != self.islandHiddenInFullscreen else { return }
                self.islandHiddenInFullscreen = hidden
                self.refresh()
            }
            .store(in: &cancellables)

        bindClipboardPreviewIfAvailable()

        // A preference written away from the main thread must not wait for
        // it here (see `DefaultsChangeObserver`).
        defaultsObserver = DefaultsChangeObserver.observe { [weak self] in
            // Showing a status item writes its own remembered position into
            // this same domain and announces it right there on the stack, so
            // reacting immediately would call back into the work that is
            // still running. The reply waits for the next turn of the run
            // loop, and a burst of writes collapses into one.
            self?.scheduleSettingsSync()
        }
    }

    private func scheduleSettingsSync() {
        guard !settingsSyncScheduled else { return }
        settingsSyncScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.settingsSyncScheduled = false
            self.syncMonitorMode()
            self.updateIconAppearance()
            self.refresh()
            self.bindClipboardPreviewIfAvailable()
            self.syncClipboardPreviewItem()
        }
    }

    /// Wires up the clipboard preview's own subscriptions the first time the
    /// feature is actually available — at launch if it already is, or the
    /// moment a settings change (installing it from the hub, included) makes
    /// it so. Referencing ClipboardHistoryService.shared any earlier would
    /// bring the service to life for every launch, reading its saved history
    /// file and scanning its image folder even for someone who never turned
    /// the feature on.
    private func bindClipboardPreviewIfAvailable() {
        guard !clipboardBindingsInstalled, AppFeature.clipboardHistory.isAvailable else { return }
        clipboardBindingsInstalled = true
        ClipboardHistoryService.shared.$latestPasteboardEntry
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncClipboardPreviewItem() }
            .store(in: &cancellables)

        ClipboardHistoryService.shared.$isRunning
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncClipboardPreviewItem() }
            .store(in: &cancellables)
    }

    deinit {
        // The controller lives for the whole process today, but tear down cleanly
        // so a future "recreate the status item" path can't leak a firing timer or
        // a block observer that outlives this instance.
        titleTimer?.invalidate()
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        for item in metricStatusItems.values {
            NSStatusBar.system.removeStatusItem(item)
        }
        if let clipboardPreviewStatusItem {
            NSStatusBar.system.removeStatusItem(clipboardPreviewStatusItem)
        }
    }

    /// Keeps the background sampler in step with the menu bar settings: it runs
    /// continuously only while at least one metric is pinned to the menu bar.
    private func syncMonitorMode() {
        let defaults = UserDefaults.standard
        let interval = Defaults.sanitizedMonitorInterval(defaults.integer(forKey: DefaultsKey.monitorInterval))
        SystemMonitor.shared.setInterval(seconds: interval)
        SystemMonitor.shared.setMenuBarActive(MenuBarMetric.anyEnabled(in: defaults))
    }

    private func syncTitleTimer(keepAwakeActive: Bool,
                                showsCountdown: Bool,
                                endDate: Date?) {
        let shouldRun = MenuBarSpacingSupport.needsTitleRefreshTimer(
            keepAwakeActive: keepAwakeActive,
            showsCountdown: showsCountdown,
            hasEndDate: endDate != nil)
        guard shouldRun else {
            titleTimer?.invalidate()
            titleTimer = nil
            return
        }
        guard titleTimer == nil else { return }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        titleTimer = timer
    }

    private var currentMicBadgeActive: Bool {
        MicMuteService.shared.isMuted
            && UserDefaults.standard.bool(forKey: DefaultsKey.micMuteMenuBarIndicator)
    }

    private var renderedMicBadgeActive: Bool {
        heldMicBadgeActive ?? currentMicBadgeActive
    }

    private var currentKeepAwakeSignal: Bool {
        MenuBarSpacingSupport.keepAwakeSignals(active: KeepAwakeManager.shared.isActive,
                                               tint: .current, style: .current)
    }

    /// Whether a running Keep Awake session brings back the glyph the
    /// metrics option hides. Held with the mic badge while a panel is open.
    private var keepAwakeSignal: Bool {
        heldKeepAwakeSignal ?? currentKeepAwakeSignal
    }

    /// Keeps the variable-width mic badge, and whether Keep Awake brings the
    /// hidden glyph back, unchanged while any status item is anchoring an
    /// open panel: either one would resize or show an item and move the
    /// panel with it. The current state is rendered after it closes.
    func setMicBadgeHeld(_ held: Bool) {
        if held {
            guard heldMicBadgeActive == nil else { return }
            heldMicBadgeActive = currentMicBadgeActive
            heldKeepAwakeSignal = currentKeepAwakeSignal
            return
        }
        guard heldMicBadgeActive != nil else { return }
        heldMicBadgeActive = nil
        heldKeepAwakeSignal = nil
        // The title's leading space follows the glyph, so the whole refresh
        // runs, not just the icon; refresh() ends with updateIconAppearance().
        refresh()
    }

    /// Reflects keep-awake state and an available update in the icon. Updates
    /// keep the blue attention glyph; an active session uses the chosen icon.
    /// With the mute indicator option on, a red slashed mic joins the glyph
    /// while Mic Mute is on, whatever the underlying state. The
    /// glyph can also hide entirely while metrics render in the title (user
    /// option); the decision reads the button's actual title, so it must run
    /// AFTER refresh() writes it — refresh() calls this at its end.
    private func updateIconAppearance() {
        guard let button = statusItem?.button else { return }
        let defaults = UserDefaults.standard
        let updateAvailable: Bool
        if case .available = UpdateService.shared.state {
            updateAvailable = true
        } else {
            updateAvailable = false
        }
        let micBadgeActive = renderedMicBadgeActive
        let optionEnabled = defaults.bool(forKey: DefaultsKey.menuBarHideIconWithMetrics)
        let separateMetrics = defaults.bool(forKey: DefaultsKey.menuBarSeparateMetrics)
        let signal = updateAvailable || micBadgeActive
        let islandHides = MenuBarSpacingSupport.islandHidesStatusIcon(
            in: defaults, hiddenInFullscreen: islandHiddenInFullscreen) && !signal
        let hidden = islandHides || MenuBarSpacingSupport.shouldHideStatusIcon(
            optionEnabled: optionEnabled,
            separateMetrics: separateMetrics,
            metricsEnabled: MenuBarMetric.anyEnabled(in: defaults),
            renderedTitleLength: button.attributedTitle.length,
            mustShowForSignal: signal || keepAwakeSignal)
        // In the separate-items mode the metrics are their own clickable
        // items, so hiding means the whole main item steps aside instead of
        // just its image (which is all that item has). With Dynamic Island
        // standing in, the item goes whenever it has no text of its own.
        let mainItemHidden = (islandHides && button.attributedTitle.length == 0)
            || MenuBarSpacingSupport.shouldHideMainStatusItem(
                optionEnabled: optionEnabled,
                separateMetrics: separateMetrics,
                metricItemsShown: renderedMetricItemCount,
                renderedTitleLength: button.attributedTitle.length,
                mustShowForSignal: signal || keepAwakeSignal)
        mainItemHiddenByChoice = mainItemHidden
        let keepAwakeActive = KeepAwakeManager.shared.isActive

        // refresh() runs on every monitor tick and lands here; re-rendering
        // the same image every 2 seconds would be wasted composition, so the
        // image is only touched when some ingredient actually changed.
        let stateKey = [String(hidden), String(mainItemHidden), String(updateAvailable),
                        String(keepAwakeActive), KeepAwakeIconTint.current.rawValue,
                        KeepAwakeActiveIcon.current.rawValue, BlackHoleGlyph.chosenSymbolName,
                        String(micBadgeActive)].joined(separator: "|")
        guard stateKey != lastIconStateKey else { return }
        lastIconStateKey = stateKey

        statusItem.isVisible = !mainItemHidden

        guard !hidden else {
            // A non-nil image lets macOS apply the inactive-display appearance
            // to the title while keeping the glyph visually absent.
            button.image = Self.emptyStatusImage
            mainGlyphImage = nil
            return
        }
        let stateImage: NSImage?
        if updateAvailable {
            stateImage = BlackHoleGlyph.attentionImage()
        } else {
            stateImage = BlackHoleGlyph.image(active: keepAwakeActive)
        }
        let resolved = micBadgeActive ? (BlackHoleGlyph.micMutedImage(over: stateImage) ?? stateImage) : stateImage
        button.image = resolved
        mainGlyphImage = resolved
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            onRightClick?(statusItem.button)
            return
        }
        // Readings take their own clicks only when asked to. Otherwise the
        // whole combined item opens the panel, which is the only way to reach
        // it once the glyph is hidden (issues #4777, #4825, #4838).
        if UserDefaults.standard.bool(forKey: DefaultsKey.menuBarReadingClicks),
           !combinedMetricHitRuns.isEmpty || !combinedMetricHitRects.isEmpty,
           let event, event.type == .leftMouseUp, let button = statusItem.button {
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) }
            let drawnPoint = screen.flatMap { localPoint(mouse, on: $0, in: button) }
            // With a replicated menu bar, neither system frame may describe
            // this display. A mouse-up delivered to this button's own window
            // still carries a local position even if its screen origin is stale.
            let eventPoint = event.window != nil && event.window === button.window
                ? button.convert(event.locationInWindow, from: nil) : nil
            if let point = drawnPoint ?? eventPoint, let hit = combinedMetric(at: point, in: button) {
                onMetricClick?(hit.metric, button, hit.rect)
                return
            }
        }
        onLeftClick?()
    }

    /// Maps a click inside the combined title to the reading drawn under it.
    /// The glyph, the countdown and the gaps between readings are not runs, so
    /// clicking them keeps the item's normal panel behavior. The returned rect
    /// is the reading's span in the button, so the panel can open under it.
    private func combinedMetric(at point: NSPoint,
                                in button: NSStatusBarButton) -> (metric: MenuBarMetric, rect: NSRect)? {
        // The main item's readings are composed into button.image instead of
        // drawn in attributedTitle (see composeMainImage); their rects were
        // recorded in that image's own coordinates, so scale them to the
        // button's actual (imageScaling = .scaleNone) on-screen size.
        if !combinedMetricHitRects.isEmpty {
            guard let image = button.image, image.size.width > 0 else { return nil }
            let scale = button.bounds.width / image.size.width
            for entry in combinedMetricHitRects {
                let minX = max(button.bounds.minX, button.bounds.minX + entry.rect.minX * scale)
                let maxX = min(button.bounds.maxX, button.bounds.minX + entry.rect.maxX * scale)
                guard point.x >= minX, point.x <= maxX, maxX > minX else { continue }
                return (entry.metric, NSRect(x: minX, y: button.bounds.minY,
                                             width: maxX - minX, height: button.bounds.height))
            }
            return nil
        }
        guard !combinedMetricHitRuns.isEmpty,
              let cell = button.cell as? NSButtonCell else { return nil }
        let title = button.attributedTitle
        let titleRect = cell.titleRect(forBounds: button.bounds)
        guard titleRect.width > 0, titleRect.height > 0,
              point.x >= titleRect.minX, point.x <= titleRect.maxX,
              point.y >= button.bounds.minY, point.y <= button.bounds.maxY else { return nil }

        let storage = NSTextStorage(attributedString: title)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: ceil(title.size().width) + 8,
                                                     height: titleRect.height))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = 1
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)

        for run in combinedMetricHitRuns where NSMaxRange(run.range) <= title.length {
            let glyphs = layout.glyphRange(forCharacterRange: run.range, actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            if point.x >= titleRect.minX + rect.minX,
               point.x <= titleRect.minX + rect.maxX {
                // AppKit intersects the popover's anchoring rect with the
                // button's bounds, so clamp a reading clipped by a crowded bar.
                let minX = max(button.bounds.minX, titleRect.minX + rect.minX)
                let maxX = min(button.bounds.maxX, titleRect.minX + rect.maxX)
                guard maxX > minX else { break }
                let anchor = NSRect(x: minX,
                                    y: button.bounds.minY,
                                    width: maxX - minX,
                                    height: button.bounds.height)
                return (run.metric, anchor)
            }
        }
        return nil
    }

    /// The item a right-click menu opens from: the main one while it is in
    /// the bar, otherwise the item that was clicked. A menu set on an item
    /// that is out of the bar has nowhere on screen to open from.
    func menuHost(for button: NSStatusBarButton?) -> NSStatusItem {
        guard !statusItem.isVisible, let button else { return statusItem }
        let others = [clipboardPreviewStatusItem].compactMap { $0 } + Array(metricStatusItems.values)
        return others.first { $0.button === button } ?? statusItem
    }

    /// Updates the countdown title and tooltip from the current session state.
    func refresh() {
        guard !isRefreshing else {
            refreshRequestedWhileRunning = true
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            if refreshRequestedWhileRunning {
                refreshRequestedWhileRunning = false
                DispatchQueue.main.async { [weak self] in self?.refresh() }
            }
        }
        performRefresh()
    }

    private func performRefresh() {
        guard let button = statusItem?.button else { return }
        let manager = KeepAwakeManager.shared
        let strings = L10n.shared.s
        let defaults = UserDefaults.standard
        let snapshot = SystemMonitor.shared.snapshot
        let metrics = MenuBarMetric.enabled(in: defaults)
        let separateMetrics = defaults.bool(forKey: DefaultsKey.menuBarSeparateMetrics)

        syncTitleTimer(keepAwakeActive: manager.isActive,
                       showsCountdown: defaults.bool(forKey: DefaultsKey.showCountdown),
                       endDate: manager.endDate)

        // Compose the title from the keep-awake countdown (when shown) followed by
        // the pinned live metrics. Built attributed so the memory pressure dot can
        // carry its green/yellow/red color; all other runs stay adaptive.
        let title = NSMutableAttributedString()
        var includesCountdown = false
        if manager.isActive, defaults.bool(forKey: DefaultsKey.showCountdown) {
            let countdown: String
            if let end = manager.endDate {
                let remaining = max(0, Int(end.timeIntervalSinceNow))
                let hours = remaining / 3600
                let minutes = (remaining % 3600) / 60
                countdown = hours > 0 ? String(format: "%d:%02d", hours, minutes) : "\(max(minutes, 1)) min"
            } else {
                countdown = "∞"
            }
            title.append(NSAttributedString(string: countdown))
            includesCountdown = true
        }
        var metricHitRuns: [CombinedMetricHitRun] = []
        if separateMetrics {
            refreshMetricStatusItems(metrics: metrics, snapshot: snapshot, strings: strings)
        } else {
            removeMetricStatusItems(except: Set<String>())
            renderedMetricItemCount = 0
            if !metrics.isEmpty {
                let combined = Self.combinedMetricTitle(for: metrics,
                                                        snapshot: snapshot,
                                                        strings: strings,
                                                        allowStacked: !includesCountdown,
                                                        linePrefix: " ")
                if combined.title.length > 0 {
                    if title.length > 0 { title.append(NSAttributedString(string: "  ")) }
                    let metricsStart = title.length
                    title.append(combined.title)
                    metricHitRuns = combined.runs.map {
                        CombinedMetricHitRun(metric: $0.metric,
                                             range: NSRange(location: $0.range.location + metricsStart,
                                                            length: $0.range.length))
                    }
                }
            }
        }

        // Every write below invalidates the button's layout and redraws the
        // status window even when the value is identical — and this runs on
        // every monitor tick and defaults change. Rounded metric strings
        // repeat most ticks, so skipping no-op writes skips that churn.
        if statusItem.length != NSStatusItem.variableLength {
            statusItem.length = NSStatusItem.variableLength
        }

        if title.length == 0 {
            if button.attributedTitle.length != 0 {
                button.attributedTitle = NSAttributedString(string: "")
            }
            if button.imagePosition != .imageOnly {
                button.imagePosition = .imageOnly
            }
            combinedMetricHitRuns = []
            combinedMetricHitRects = []
            mainGlyphWidthInComposedImage = 0
            resetMainImageIfComposed()
        } else {
            // The leading space separates the glyph from the text; with the
            // glyph hidden by the metrics-only option or by Dynamic Island it
            // would be pure dead padding on the item's left edge. Same
            // decision inputs as updateIconAppearance, with a sentinel length:
            // the title is known non-empty on this branch.
            let updateAvailable: Bool
            if case .available = UpdateService.shared.state {
                updateAvailable = true
            } else {
                updateAvailable = false
            }
            let signal = updateAvailable || renderedMicBadgeActive
            let glyphHidden = (MenuBarSpacingSupport.islandHidesStatusIcon(
                in: defaults, hiddenInFullscreen: islandHiddenInFullscreen) && !signal)
                || MenuBarSpacingSupport.shouldHideStatusIcon(
                    optionEnabled: defaults.bool(forKey: DefaultsKey.menuBarHideIconWithMetrics),
                    separateMetrics: separateMetrics,
                    metricsEnabled: !metrics.isEmpty,
                    renderedTitleLength: 1,
                    mustShowForSignal: signal || keepAwakeSignal)

            // Metric blocks are only ever added to `title` via metricHitRuns
            // (the separateMetrics branch above never touches it), so their
            // presence means it holds ink attachments — the only ones that
            // never dim on their own (see MenuBarRenderer.InkAttachment) and
            // so need composing into button.image instead.
            if !metricHitRuns.isEmpty {
                let stacked = title.string.contains("\n")
                let font = MenuBarRenderer.statusFont(stacked: stacked)
                title.addAttribute(.font, value: font, range: NSRange(location: 0, length: title.length))
                if button.font?.isEqual(font) != true {
                    button.font = font
                }
                recomposeMainImage(glyphHidden: glyphHidden, title: title, metricHitRuns: metricHitRuns)
                combinedMetricHitRuns = []
            } else {
                let full = NSMutableAttributedString(string: glyphHidden ? "" : " ")
                full.append(title)
                let stacked = full.string.contains("\n")
                let font = MenuBarRenderer.statusFont(stacked: stacked)
                full.addAttribute(.font, value: font, range: NSRange(location: 0, length: full.length))
                if stacked {
                    let paragraph = NSMutableParagraphStyle()
                    paragraph.alignment = .left
                    paragraph.lineBreakMode = .byClipping
                    paragraph.minimumLineHeight = MenuBarRenderer.statusLineHeight(stacked: true)
                    paragraph.maximumLineHeight = MenuBarRenderer.statusLineHeight(stacked: true)
                    full.addAttribute(.paragraphStyle,
                                      value: paragraph,
                                      range: NSRange(location: 0, length: full.length))
                    full.addAttribute(.baselineOffset,
                                      value: -0.4,
                                      range: NSRange(location: 0, length: full.length))
                }
                if button.font?.isEqual(font) != true {
                    button.font = font
                }
                if !MenuBarSpacingSupport.metricTitleMatches(full, current: button.attributedTitle) {
                    button.attributedTitle = full
                }
                if button.imagePosition != .imageLeading {
                    button.imagePosition = .imageLeading
                }
                // The runs were measured against the countdown-and-metrics title;
                // the button prepends its glyph space, so move them into the
                // title's final coordinates.
                let prefixLength = full.length - title.length
                combinedMetricHitRuns = metricHitRuns.map {
                    CombinedMetricHitRun(metric: $0.metric,
                                         range: NSRange(location: $0.range.location + prefixLength,
                                                        length: $0.range.length))
                }
                combinedMetricHitRects = []
                mainGlyphWidthInComposedImage = 0
                resetMainImageIfComposed()
            }
        }

        var toolTip: String
        if manager.isActive {
            if manager.sessionTrigger == .automation || manager.waitingForPower {
                toolTip = FeatureStrings.keepAwakeAutomation(L10n.shared.language)
                    .activeStatus(for: manager.activeAutomationConditions,
                                  waitingForPower: manager.waitingForPower)
            } else if let end = manager.endDate {
                toolTip = "\(strings.statusActiveUntil) \(Self.timeFormatter.string(from: end))"
            } else {
                toolTip = strings.statusActiveIndefinite
            }
        } else {
            toolTip = strings.statusIdleTooltip
        }
        if UserDefaults.standard.bool(forKey: DefaultsKey.micMuteMenuBarIndicator), let warning = MicMuteService.shared.warning {
            toolTip += "\n" + warning.message
        }
        if button.toolTip != toolTip {
            button.toolTip = toolTip
        }

        // The icon decision depends on the title just written (the glyph may
        // hide only while metrics actually render), so it re-runs here — the
        // one place where title and icon can never get out of step.
        updateIconAppearance()
    }

    private func refreshMetricStatusItems(metrics: [MenuBarMetric],
                                          snapshot: SystemSnapshot,
                                          strings: Strings) {
        let groups = Self.metricStatusGroups(for: metrics, strings: strings)
        let wanted = Set(groups.map(\.id))
        removeMetricStatusItems(except: wanted)
        var rendered = 0
        defer { renderedMetricItemCount = rendered }

        for group in groups {
            let title = MenuBarRenderer.attributed(for: snapshot,
                                                   metrics: group.metrics,
                                                   allowStacked: false)
            let empties = title.length > 0 ? 0 : (metricEmptyRenders[group.id] ?? 0) + 1
            metricEmptyRenders[group.id] = empties
            guard MenuBarSpacingSupport.keepsMetricStatusItem(
                hasRenderedTitle: title.length > 0,
                itemExists: metricStatusItems[group.id] != nil,
                consecutiveEmptyRenders: empties) else {
                // The reading has been gone long enough to call it gone.
                removeMetricStatusItem(for: group.id)
                continue
            }
            if title.length > 0 { rendered += 1 }

            metricStatusItemFocus[group.id] = group.focusMetric
            let item = metricStatusItems[group.id] ?? installMetricStatusItem(for: group)
            if item.length != NSStatusItem.variableLength {
                item.length = NSStatusItem.variableLength
            }
            guard let button = item.button else { continue }

            let full = NSMutableAttributedString(attributedString: title)
            let font = MenuBarRenderer.statusFont(stacked: false)
            full.addAttribute(.font,
                              value: font,
                              range: NSRange(location: 0, length: full.length))
            if button.font?.isEqual(font) != true {
                button.font = font
            }
            let titleChanged = !MenuBarSpacingSupport.metricTitleMatches(full, current: metricStatusItemLastTitle[group.id] ?? NSAttributedString())
            if titleChanged {
                metricStatusItemLastTitle[group.id] = full
                // This item has no glyph of its own, just this one metric's
                // ink: composed into button.image, the only place it can pick
                // up AppKit's per-display dim tint on an inactive menu bar
                // (confirmed by direct experiment, issue #3886) — a plain
                // attachment image in attributedTitle never does, template or
                // not (see InkAttachment). The title itself keeps its ink
                // blanked out, so it doesn't paint that same picture,
                // undimmed, on top of the composed (dimmable) one.
                button.attributedTitle = MenuBarRenderer.titleHidingInk(full)
                button.image = Self.composeInkOnlyImage(title: full)
            }
            // ponytail: .imageOnly drops the title layer entirely, so a
            // group with a color overlay (memory pressure dot, battery
            // warning) loses it here — composeInkOnlyImage only draws ink.
            // Revisit once plain ink-only groups are confirmed dimming
            // correctly; bake the overlay into its own non-template layer
            // then.
            if button.imagePosition != .imageOnly {
                button.imagePosition = .imageOnly
            }
            if button.toolTip != group.title {
                button.toolTip = group.title
            }
        }
    }

    /// A concrete bitmap, not a drawing-closure NSImage: AppKit's per-display
    /// dim tint for a template button.image only takes for a real
    /// NSBitmapImageRep (confirmed by direct experiment — the closure-backed
    /// version never dimmed, even with isTemplate true).
    private static func bakeBitmap(size: NSSize, draw: () -> Void) -> NSImage {
        // One pixel per point renders blurry on a Retina menu bar: bake at
        // the screen's own backing scale, keep rep.size in points so the
        // image's logical size (and every caller's layout math) is unchanged.
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        guard size.width >= 1, size.height >= 1,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: max(1, Int((size.width * scale).rounded())),
                                         pixelsHigh: max(1, Int((size.height * scale).rounded())),
                                         bitsPerSample: 8,
                                         samplesPerPixel: 4,
                                         hasAlpha: true,
                                         isPlanar: false,
                                         colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0,
                                         bitsPerPixel: 0) else {
            return NSImage(size: NSSize(width: 1, height: 1))
        }
        // rep.size (points) vs its pixel dimensions already tells this
        // context how to map points to pixels: scaling the CTM again here
        // on top of that would double it — exactly the bug that once made
        // every reading draw roughly twice too big.
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw()
        NSGraphicsContext.current?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }

    /// Paints every ink placeholder's image (MenuBarRenderer.InkAttachment) in
    /// `title` into one canvas, for a status item with no glyph of its own.
    /// The canvas is sized from `title`'s own measured size, never from
    /// button.bounds: button.bounds is itself derived from button.image once
    /// .imageOverlaps is set, so sizing the image from it would close a
    /// feedback loop (confirmed by direct experiment: the item's width grew
    /// without bound, tick after tick).
    private static func composeInkOnlyImage(title: NSAttributedString) -> NSImage {
        let measured = title.size()
        let canvasSize = NSSize(width: max(1, ceil(measured.width)), height: max(1, ceil(measured.height)))
        guard canvasSize.width > 1 else { return NSImage(size: NSSize(width: 1, height: 1)) }

        let storage = NSTextStorage(attributedString: title)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: canvasSize.width + 4, height: canvasSize.height))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = 1
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)

        let pieces: [(ink: NSImage, rect: NSRect)] = MenuBarRenderer.inkPlaceholders(in: title)
            .compactMap { range, ink in
                guard NSMaxRange(range) <= title.length else { return nil }
                let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
                let origin = NSPoint(x: rect.minX, y: canvasSize.height - rect.minY - rect.height)
                return (ink, NSRect(origin: origin, size: rect.size))
            }

        return bakeBitmap(size: canvasSize) {
            for (ink, rect) in pieces {
                ink.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            }
        }
    }

    /// `text` rendered as its own small bitmap (same baking as
    /// composeInkOnlyImage), for the plain-text stretches (the keep-awake
    /// countdown, the glue between readings) that sit between ink groups
    /// when the main item composes everything into one image.
    private static func renderPlainText(_ text: NSAttributedString) -> NSImage {
        guard text.length > 0 else { return NSImage(size: NSSize(width: 0.01, height: 0.01)) }
        let measured = text.size()
        let canvasSize = NSSize(width: max(1, ceil(measured.width)), height: max(1, ceil(measured.height)))
        return bakeBitmap(size: canvasSize) { text.draw(at: .zero) }
    }

    /// Lays the glyph and every reading out left to right into one composed
    /// button.image, so the readings' ink can dim the same way the glyph
    /// already does. Each reading's own ink is built with composeInkOnlyImage
    /// (so, same known limitation: a color mark inside a reading, like the
    /// memory pressure dot or a battery warning, is dropped rather than
    /// drawn undimmed on top — revisit together with the separate-item path).
    /// Every piece keeps its own natural size; none is read from
    /// button.bounds, so nothing here can close the sizing feedback loop
    /// that once made the item grow without bound.
    private static func composeMainImage(glyphImage: NSImage?,
                                         title: NSAttributedString,
                                         metricHitRuns: [CombinedMetricHitRun])
        -> (image: NSImage, metricRects: [(metric: MenuBarMetric, rect: NSRect)]) {
        var pieces: [NSImage] = []
        if let glyphImage, glyphImage.size.width > 0 { pieces.append(glyphImage) }

        let sortedRuns = metricHitRuns.sorted { $0.range.location < $1.range.location }
        var metricPieceIndices: [Int] = []
        var cursor = 0
        for run in sortedRuns {
            guard run.range.location >= cursor, NSMaxRange(run.range) <= title.length else { continue }
            if run.range.location > cursor {
                let prefix = title.attributedSubstring(from: NSRange(location: cursor,
                                                                      length: run.range.location - cursor))
                pieces.append(renderPlainText(prefix))
            }
            pieces.append(composeInkOnlyImage(title: title.attributedSubstring(from: run.range)))
            metricPieceIndices.append(pieces.count - 1)
            cursor = NSMaxRange(run.range)
        }
        if cursor < title.length {
            pieces.append(renderPlainText(title.attributedSubstring(from: NSRange(location: cursor,
                                                                                   length: title.length - cursor))))
        }
        guard !pieces.isEmpty else { return (NSImage(size: NSSize(width: 1, height: 1)), []) }

        let gap: CGFloat = 2
        let widths = pieces.map { max(0.01, ceil($0.size.width)) }
        let canvasWidth = max(1, widths.reduce(0, +) + gap * CGFloat(pieces.count - 1))
        let canvasHeight = max(1, pieces.map { ceil($0.size.height) }.max() ?? 1)
        let canvasSize = NSSize(width: canvasWidth, height: canvasHeight)

        var rects: [NSRect] = []
        var x: CGFloat = 0
        for (piece, width) in zip(pieces, widths) {
            let height = max(0.01, ceil(piece.size.height))
            rects.append(NSRect(x: x, y: (canvasHeight - height) / 2, width: width, height: height))
            x += width + gap
        }

        let image = bakeBitmap(size: canvasSize) {
            for (piece, rect) in zip(pieces, rects) {
                piece.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            }
        }
        let metricRects = zip(sortedRuns, metricPieceIndices).map { run, index in
            (metric: run.metric, rect: rects[index])
        }
        return (image, metricRects)
    }

    /// Rebuilds the main item's composed image (see composeMainImage) only
    /// when the glyph or the readings actually changed, so a monitor tick
    /// with an unchanged reading doesn't re-bake the same bitmap.
    private func recomposeMainImage(glyphHidden: Bool,
                                    title: NSAttributedString,
                                    metricHitRuns: [CombinedMetricHitRun]) {
        guard let button = statusItem?.button else { return }
        let glyph = glyphHidden ? nil : mainGlyphImage
        let unchanged = button.image != nil && glyph === mainComposedLastGlyph
            && mainComposedLastTitle.map { MenuBarSpacingSupport.metricTitleMatches(title, current: $0) } == true
        mainComposedLastTitle = title
        mainComposedLastGlyph = glyph
        guard !unchanged else { return }

        let composed = Self.composeMainImage(glyphImage: glyph, title: title, metricHitRuns: metricHitRuns)
        button.image = composed.image
        if button.attributedTitle.length != 0 {
            button.attributedTitle = NSAttributedString(string: "")
        }
        if button.imagePosition != .imageOnly {
            button.imagePosition = .imageOnly
        }
        if button.imageScaling != .scaleNone {
            button.imageScaling = .scaleNone
        }
        mainGlyphWidthInComposedImage = glyph.map { ceil($0.size.width) } ?? 0
        combinedMetricHitRects = composed.metricRects
        mainImageIsComposed = true
    }

    /// Undoes recomposeMainImage's button.image once there is no longer any
    /// ink to compose it with, so the plain glyph (updateIconAppearance's to
    /// manage again from here) replaces the stale composed picture instead
    /// of sitting there alongside separate items or a bare countdown.
    private func resetMainImageIfComposed() {
        guard mainImageIsComposed, let button = statusItem?.button else { return }
        button.image = mainGlyphImage
        mainImageIsComposed = false
        mainComposedLastTitle = nil
        mainComposedLastGlyph = nil
    }

    /// How the enabled metrics split into separate items. Static so the
    /// Settings preview draws the same split the bar does.
    static func metricStatusGroups(for metrics: [MenuBarMetric], strings: Strings) -> [MetricStatusGroup] {
        guard MenuBarMetricAppearance.current.allowsCombinedTemperatures,
              UserDefaults.standard.bool(forKey: DefaultsKey.menuBarCombineTemperatures) else {
            return metrics.map {
                MetricStatusGroup(id: $0.rawValue, metrics: [$0], focusMetric: $0, title: $0.title(strings))
            }
        }

        let enabled = Set(metrics)
        var emittedIDs = Set<String>()
        var groups: [MetricStatusGroup] = []

        func appendComponentGroup(id: String,
                                  primary: MenuBarMetric,
                                  temperature: MenuBarMetric,
                                  primaryTitle: String) {
            guard emittedIDs.insert(id).inserted else { return }
            var groupedMetrics: [MenuBarMetric] = []
            if enabled.contains(primary) { groupedMetrics.append(primary) }
            if enabled.contains(temperature) { groupedMetrics.append(temperature) }
            guard let focusMetric = groupedMetrics.first else { return }
            let title = groupedMetrics.count > 1 ? primaryTitle : focusMetric.title(strings)
            groups.append(MetricStatusGroup(id: id,
                                            metrics: groupedMetrics,
                                            focusMetric: focusMetric,
                                            title: title))
        }

        for metric in metrics {
            switch metric {
            case .cpu, .cpuTemperature:
                appendComponentGroup(id: "cpu",
                                     primary: .cpu,
                                     temperature: .cpuTemperature,
                                     primaryTitle: strings.monitorShowCPU)
            case .gpu, .gpuTemperature:
                appendComponentGroup(id: "gpu",
                                     primary: .gpu,
                                     temperature: .gpuTemperature,
                                     primaryTitle: strings.monitorShowGPU)
            case .battery, .batteryTemperature:
                appendComponentGroup(id: "battery",
                                     primary: .battery,
                                     temperature: .batteryTemperature,
                                     primaryTitle: strings.batteryLabel)
            case .memory, .network, .diskUsage, .diskActivity, .batteryTime, .peripheralBattery, .power,
                 .fanSpeed, .connectedDevices:
                let id = metric.rawValue
                guard emittedIDs.insert(id).inserted else { continue }
                groups.append(MetricStatusGroup(id: id,
                                                metrics: [metric],
                                                focusMetric: metric,
                                                title: metric.title(strings)))
            }
        }

        return groups
    }

    /// Builds the combined title one reading group at a time so each run's
    /// character range is known. The title shown by the item comes from the
    /// same groups that produce the runs, so a future renderer or grouping
    /// change cannot hand a click to the wrong reading.
    private static func combinedMetricTitle(for metrics: [MenuBarMetric],
                                            snapshot: SystemSnapshot,
                                            strings: Strings,
                                            allowStacked: Bool,
                                            linePrefix: String) -> (title: NSAttributedString,
                                                                    runs: [CombinedMetricHitRun]) {
        let groups = metricStatusGroups(for: metrics, strings: strings)
        let glue = MenuBarSpacingSupport.blockGlue(readableStyle: false,
                                                   spacing: MenuBarMetricSpacing.current)
        let title = NSMutableAttributedString()
        var runs: [CombinedMetricHitRun] = []
        for group in groups {
            let part = MenuBarRenderer.attributed(for: snapshot,
                                                  metrics: group.metrics,
                                                  allowStacked: allowStacked,
                                                  linePrefix: linePrefix)
            guard part.length > 0 else { continue }
            if title.length > 0 {
                title.append(NSAttributedString(string: glue))
            }
            runs.append(CombinedMetricHitRun(metric: group.focusMetric,
                                             range: NSRange(location: title.length,
                                                            length: part.length)))
            title.append(part)
        }
        return (title, runs)
    }

    private func installMetricStatusItem(for group: MetricStatusGroup) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "\(Self.metricAutosavePrefix).\(group.id)"
        item.behavior = []
        // Registered before it is shown: showing it writes its remembered
        // position and announces that write while this call is still on the
        // stack, and an unregistered item would be built all over again by
        // whoever answers that announcement.
        metricStatusItems[group.id] = item
        metricStatusItemFocus[group.id] = group.focusMetric
        item.isVisible = true
        if let button = item.button {
            button.font = MenuBarRenderer.statusFont(stacked: false)
            button.alignment = .left
            button.cell?.lineBreakMode = .byClipping
            button.cell?.usesSingleLineMode = true
            button.imageScaling = .scaleNone
            button.target = self
            button.action = #selector(metricClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.identifier = NSUserInterfaceItemIdentifier("\(Self.metricAutosavePrefix).\(group.id)")
        }
        return item
    }

    @objc private func metricClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            onRightClick?(sender)
            return
        }
        guard let metric = focusMetric(from: sender) else {
            onLeftClick?()
            return
        }
        onMetricClick?(metric, sender, sender.bounds)
    }

    private func focusMetric(from button: NSStatusBarButton) -> MenuBarMetric? {
        let prefix = "\(Self.metricAutosavePrefix)."
        guard let identifier = button.identifier?.rawValue,
              identifier.hasPrefix(prefix) else { return nil }
        return metricStatusItemFocus[String(identifier.dropFirst(prefix.count))]
    }

    private func removeMetricStatusItems(except wanted: Set<String>) {
        let staleMetrics = metricStatusItems.keys.filter { !wanted.contains($0) }
        for id in staleMetrics {
            removeMetricStatusItem(for: id)
        }
    }

    private func removeMetricStatusItem(for id: String) {
        metricStatusItemFocus.removeValue(forKey: id)
        metricEmptyRenders.removeValue(forKey: id)
        guard let item = metricStatusItems.removeValue(forKey: id) else { return }
        NSStatusBar.system.removeStatusItem(item)
    }

    // MARK: - Clipboard preview item

    /// Creates or removes the clipboard preview item for the feature itself
    /// being on or off, and keeps its text current while it exists — hidden
    /// rather than removed when there is simply nothing to show, so it never
    /// sits in the bar as a bare empty gap.
    /// Runs on every entries/isRunning change and on every settings sync, so
    /// toggling the option or the character limit takes effect immediately.
    private func syncClipboardPreviewItem() {
        let defaults = UserDefaults.standard
        // Checked before ever touching ClipboardHistoryService.shared: merely
        // referencing it brings the whole service to life — its saved history
        // file and image folder included — and this runs on every settings
        // change, not just clipboard ones.
        guard AppFeature.clipboardHistory.isAvailable,
              defaults.bool(forKey: DefaultsKey.clipboardHistoryEnabled),
              defaults.bool(forKey: DefaultsKey.clipboardHistoryMenuBarPreview)
        else {
            removeClipboardPreviewStatusItem()
            return
        }
        let history = ClipboardHistoryService.shared
        guard history.isRunning else {
            removeClipboardPreviewStatusItem()
            return
        }

        // The feature itself is on; keep the item itself alive even with
        // nothing to show right now (e.g. right after Clear All) rather than
        // removing it — macOS does not reliably restore a dragged position
        // for an item recreated later, so removing it would land it back at
        // the default spot the next time something is copied. Hidden rather
        // than shown blank, though: an empty title would otherwise sit in
        // the bar as a bare gap.
        //
        // No fallback to recentEntries here: latestPasteboardEntry is
        // matched against the pasteboard's real content as soon as history
        // starts watching (at launch, and whenever the feature is toggled
        // back on) and kept correct from then on (nil means the pasteboard
        // was actually cleared, or the last change was deliberately not
        // recorded), so falling back to history would undo exactly that —
        // e.g. auto clear wiping the pasteboard while the entry stays in
        // history.
        let entry = history.latestPasteboardEntry
        let maxCharacters = Defaults.sanitizedClipboardMenuBarPreviewLength(
            defaults.integer(forKey: DefaultsKey.clipboardHistoryMenuBarPreviewLength))
        let text = entry?.menuBarText(maxCharacters: maxCharacters) ?? ""

        let item = clipboardPreviewStatusItem ?? installClipboardPreviewStatusItem()
        if item.length != NSStatusItem.variableLength {
            item.length = NSStatusItem.variableLength
        }
        if item.isVisible != (entry != nil) {
            item.isVisible = entry != nil
        }
        guard let button = item.button else { return }
        // A non-nil empty image, not the metric items' actual glyph: same
        // reasoning as their own emptyStatusImage use, so this text also
        // dims correctly on an inactive display instead of staying full
        // strength beside metrics that do.
        if button.image !== Self.emptyStatusImage {
            button.image = Self.emptyStatusImage
        }
        if button.imagePosition != .noImage {
            button.imagePosition = .noImage
        }
        let font = MenuBarRenderer.statusFont(stacked: false)
        if button.font?.isEqual(font) != true {
            button.font = font
        }
        if button.title != text {
            button.title = text
        }
        // menuBarText again rather than entry.preview directly: preview's
        // .files case joins every file name with no bound of its own, so a
        // large batch of files would otherwise make an unbounded tooltip.
        // tooltipCharacters, not previewCharacters: previewCharacters is
        // sized for a list row's three lines, which would still let a whole
        // page of copied prose through as a hover tooltip.
        let tooltip = entry?.menuBarText(maxCharacters: ClipboardHistoryEditing.tooltipCharacters) ?? ""
        if button.toolTip != tooltip {
            button.toolTip = tooltip
        }
    }

    private func installClipboardPreviewStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = Self.clipboardPreviewAutosaveName
        item.behavior = []
        // Registered before it is shown, for the same reason as
        // installMetricStatusItem: showing it writes and announces its
        // remembered position while this call is still on the stack.
        clipboardPreviewStatusItem = item
        item.isVisible = true
        if let button = item.button {
            button.font = MenuBarRenderer.statusFont(stacked: false)
            button.alignment = .left
            button.cell?.lineBreakMode = .byClipping
            button.cell?.usesSingleLineMode = true
            button.target = self
            button.action = #selector(clipboardPreviewClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        return item
    }

    @objc private func clipboardPreviewClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            onRightClick?(clipboardPreviewStatusItem?.button)
            return
        }
        onClipboardPreviewClick?()
    }

    private func removeClipboardPreviewStatusItem() {
        guard let item = clipboardPreviewStatusItem else { return }
        clipboardPreviewStatusItem = nil
        NSStatusBar.system.removeStatusItem(item)
    }
}

/// The official mark, bundled as a template image so the idle state adapts to
/// light and dark menu bars. Active states can use real colors for attention.
/// A system symbol named in the menu bar settings can take the mark's place.
enum BlackHoleGlyph {
    /// Logical size of the glyph in the menu bar, in points. Wide because the
    /// mark is ~1.97:1 and sized from its height. Tools/MakeIcon.swift writes
    /// the bundled PNGs at this size; `--selftest` checks the two still agree.
    static let pointSize = NSSize(width: 26, height: 20)

    /// Requested ink height for the active states' system symbols. A compact
    /// symbol has to stand taller than the wide mark to read as the same size,
    /// matching the menu bar's other compact icons at ~15 pt. Antialiasing
    /// costs about a point of what is asked for here.
    private static let symbolHeight: CGFloat = 16

    /// Both scale representations go into one NSImage — loading the 1x file
    /// alone would render blurry on Retina menu bars.
    private static let base: NSImage? = {
        let image = NSImage(size: pointSize)
        for resource in ["MenuBarIcon", "MenuBarIcon@2x"] {
            guard let url = Bundle.main.url(forResource: resource, withExtension: "png"),
                  let data = try? Data(contentsOf: url),
                  let rep = NSBitmapImageRep(data: data)
            else { continue }
            rep.size = pointSize
            image.addRepresentation(rep)
        }
        guard !image.representations.isEmpty else { return nil }
        image.isTemplate = true
        return image
    }()

    /// The symbol named in the menu bar settings, empty for the mark.
    static var chosenSymbolName: String {
        Defaults.sanitizedMenuBarIconSymbol(
            UserDefaults.standard.string(forKey: DefaultsKey.menuBarIconSymbol))
    }

    /// What every state starts from: the chosen symbol, or the bundled mark
    /// when none is chosen or this Mac has no symbol by that name.
    static func mark(symbolName: String = BlackHoleGlyph.chosenSymbolName) -> NSImage? {
        customMark(named: symbolName) ?? base
    }

    /// A system symbol on the canvas the active symbols use, or nil when
    /// this Mac has no symbol by that name: a typo, or a name from a newer
    /// macOS that came with a settings backup.
    static func customMark(named name: String) -> NSImage? {
        guard !name.isEmpty else { return nil }
        return fixedSizeSymbol(named: name)
    }

    static func image(active: Bool) -> NSImage? {
        let tint = KeepAwakeIconTint.current
        guard active else { return mark() ?? fallback(active: false) }
        return activeImage(style: .current, tint: tint)
    }

    static func activeImage(style: KeepAwakeActiveIcon,
                            tint: KeepAwakeIconTint = .orange) -> NSImage? {
        let source: NSImage?
        if let symbolName = style.systemSymbolName {
            source = fixedSizeSymbol(named: symbolName, drop: style.menuBarDrop)
        } else {
            source = mark()
        }
        guard let source else { return fallback(active: tint != .none) }
        guard let color = color(for: tint) else {
            source.isTemplate = true
            return source
        }
        return tintedImage(source, color: color) ?? fallback(active: true)
    }

    /// System symbols have different natural widths. Center them inside the
    /// same canvas as the app glyph so activation never shifts nearby items.
    ///
    /// Sized by the symbol's ink rather than its bounding box: SF Symbols pad
    /// their box by different amounts, so fitting the box leaves each style a
    /// different, smaller size than asked for.
    private static func fixedSizeSymbol(named name: String, drop: CGFloat = 0) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold)),
              symbol.size.width > 0,
              symbol.size.height > 0,
              let ink = inkBounds(of: symbol),
              ink.width > 0, ink.height > 0 else { return nil }
        let scale = min(symbolHeight / ink.height, (pointSize.width - 2) / ink.width)
        let drawSize = NSSize(width: symbol.size.width * scale,
                              height: symbol.size.height * scale)
        // Offsets used to center the ink rather than the padded box.
        let inkOrigin = NSPoint(x: ink.minX * scale, y: ink.minY * scale)
        let inkSize = NSSize(width: ink.width * scale, height: ink.height * scale)
        let image = NSImage(size: pointSize, flipped: false) { rect in
            let target = NSRect(x: rect.midX - inkOrigin.x - inkSize.width / 2,
                                y: rect.midY - inkOrigin.y - inkSize.height / 2 - drop,
                                width: drawSize.width,
                                height: drawSize.height)
            symbol.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Bounding box of an image's visible pixels, in its own (bottom-up) point
    /// space. Only runs when the menu bar icon changes, so rasterizing is cheap.
    private static func inkBounds(of image: NSImage) -> NSRect? {
        let sampling = 2
        let wide = Int(ceil(image.size.width)) * sampling
        let high = Int(ceil(image.size.height)) * sampling
        guard wide > 0, high > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        // The context comes from the rep's pixel dimensions, so it draws in
        // pixels; fill the whole bitmap and scale the bounds back down. A
        // point-sized rect here would only cover a corner of it.
        image.draw(in: NSRect(x: 0, y: 0, width: CGFloat(wide), height: CGFloat(high)))
        NSGraphicsContext.restoreGraphicsState()

        var minX = wide, minY = high, maxX = -1, maxY = -1
        for y in 0..<high {
            for x in 0..<wide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // colorAt() reads top-down; NSImage coordinates run bottom-up.
        let unit = CGFloat(sampling)
        return NSRect(x: CGFloat(minX) / unit,
                      y: CGFloat(high - 1 - maxY) / unit,
                      width: CGFloat(maxX - minX + 1) / unit,
                      height: CGFloat(maxY - minY + 1) / unit)
    }

    /// A blue, full-strength glyph used to flag an available update. Non-template
    /// (a real color), drawn by masking blue into the glyph's shape.
    static func attentionImage() -> NSImage? {
        guard let glyph = mark() else { return fallback(active: true) }
        return tintedImage(glyph, color: .systemBlue) ?? fallback(active: true)
    }

    /// The given state image with a red slashed microphone beside it, shown
    /// while the mute indicator option is on and Mic Mute is active. The badge
    /// is a real color, so the composite can't stay a template image; the
    /// drawing handler runs against the destination appearance, which keeps a
    /// template underlying glyph legible on both light and dark menu bars.
    static func micMutedImage(over underlying: NSImage?) -> NSImage? {
        guard let underlying else { return nil }
        guard let badge = NSImage(systemSymbolName: "mic.slash.fill",
                                  accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold)) else { return nil }
        let gap: CGFloat = 2
        let badgeSize = badge.size
        let height = max(underlying.size.height, badgeSize.height)
        let size = NSSize(width: underlying.size.width + gap + badgeSize.width, height: height)
        let composed = NSImage(size: size, flipped: false) { _ in
            let glyphRect = NSRect(x: 0, y: (height - underlying.size.height) / 2,
                                   width: underlying.size.width, height: underlying.size.height)
            underlying.draw(in: glyphRect, from: .zero, operation: .sourceOver, fraction: 1)
            if underlying.isTemplate {
                // Template pixels carry no usable color of their own.
                NSColor.labelColor.setFill()
                glyphRect.fill(using: .sourceAtop)
            }
            let badgeRect = NSRect(x: underlying.size.width + gap,
                                   y: (height - badgeSize.height) / 2,
                                   width: badgeSize.width, height: badgeSize.height)
            badge.draw(in: badgeRect, from: .zero, operation: .sourceOver, fraction: 1)
            NSColor.systemRed.setFill()
            badgeRect.fill(using: .sourceAtop)
            return true
        }
        composed.isTemplate = false
        return composed
    }

    private static func tintedImage(_ source: NSImage, color: NSColor) -> NSImage? {
        let tinted = NSImage(size: source.size, flipped: false) { rect in
            source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            color.setFill()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.isTemplate = false
        return tinted
    }

    private static func color(for tint: KeepAwakeIconTint) -> NSColor? {
        switch tint {
        case .orange: return .systemOrange
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .none: return nil
        }
    }

    /// Keeps a recognizable presence if the bundled asset is ever missing
    /// (e.g. running the bare binary from build/).
    private static func fallback(active: Bool) -> NSImage? {
        if let symbol = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: AppInfo.name)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: active ? .bold : .regular)) {
            symbol.isTemplate = true
            return symbol
        }
        // Guaranteed last resort: draw a filled circle so the button always has a
        // visible, clickable image and can never become a zero-width, invisible item.
        let drawn = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2)).fill()
            return true
        }
        drawn.isTemplate = true
        return drawn
    }
}
