// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics

/// Focus Blur keeps the window you are working in sharp and blurs and dims
/// everything behind it. One click-through window per screen sits at the
/// normal level and is ordered directly below the front app's anchor window,
/// so the anchor and anything above it stay untouched while every window
/// behind is covered. The blur is the public behind-window visual effect, with
/// a tint, optional film grain and an optional top-to-bottom fade on top.
///
/// Everything it listens to is installed on `start()` and removed on `stop()`,
/// which a disabled or uninstalled feature always reaches through
/// `syncWithPreferences()`.
final class FocusBlurManager: ObservableObject {
    static let shared = FocusBlurManager()

    @Published private(set) var isRunning = false
    @Published private(set) var shortcutRegistrationFailed = false

    private let hotkey = QuickToolHotkey(id: 82)
    private var overlays: [FocusBlurOverlayWindow] = []
    private var settings = FocusBlurSettings.load()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var screenObserver: NSObjectProtocol?
    private var clickMonitor: Any?
    private var pendingReorder: DispatchWorkItem?
    private var autoColorTimer: Timer?
    /// Follows window switches inside the front app while Accessibility is granted.
    private let windowObserver = FocusBlurWindowObserver()
    /// The fallback without Accessibility: a light look at the front window.
    private var pollTimer: Timer?
    /// The window the overlay was last placed under.
    private var lastAnchor: Int?
    /// An app set to hide the blur is what took the overlay away.
    private var hiddenByRule = false
    /// The overlay was taken away on purpose, by that or for want of a window.
    private var settledHidden = false
    /// A second look once a minimize animation is over.
    private var pendingSettle: DispatchWorkItem?

    private init() {
        hotkey.onPress = { [weak self] in self?.toggle() }
    }

    // MARK: - Preferences

    /// Brings the overlay and the shortcut in line with the saved choices.
    /// Safe to call as often as a setting changes.
    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let available = AppFeature.focusBlur.isAvailable
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.focusBlurShortcut,
                                            fallback: .focusBlurDefault)
        shortcutRegistrationFailed = !hotkey.sync(
            // The minute timer lands here too, and must not take the keys back
            // while a shortcut is being recorded.
            enabled: available && defaults.bool(forKey: DefaultsKey.focusBlurShortcutEnabled)
                && !ShortcutCapture.isCapturing,
            shortcut: shortcut,
            storageKey: DefaultsKey.focusBlurShortcut)

        guard available, defaults.bool(forKey: DefaultsKey.focusBlurEnabled) else {
            stop()
            return
        }
        let loaded = FocusBlurSettings.load(from: defaults)
        if isRunning {
            guard loaded != settings else { return }
            let movesOverlay = FocusBlurSupport.movesOverlay(from: settings, to: loaded)
            settings = loaded
            // A slider drag lands here on every tick, so the windows stay and
            // only their content is replaced.
            overlays.forEach { $0.apply(settings) }
            if movesOverlay { reorder(settingsChanged: true) }
        } else {
            settings = loaded
            start()
        }
        syncAutoColorTimer()
    }

    /// Flips the saved switch, the way the Command Bar row and the shortcut do.
    func toggle() {
        guard AppFeature.focusBlur.isAvailable else { return }
        let defaults = UserDefaults.standard
        let turnOn = !defaults.bool(forKey: DefaultsKey.focusBlurEnabled)
        defaults.set(turnOn, forKey: DefaultsKey.focusBlurEnabled)
        syncWithPreferences()
        QuickToolHUD.show(icon: AppFeature.focusBlur.symbolName,
                          message: FocusBlurStrings.localized(L10n.shared.language).title)
    }

    // MARK: - Lifecycle

    private func start() {
        guard !isRunning else { return }
        isRunning = true
        installObservers()
        windowObserver.onChange = { [weak self] in
            self?.scheduleReorder(after: 0.05)
            self?.scheduleSettleCheck()
        }
        rebuildOverlays()
    }

    /// Removes every observer and window. Idempotent.
    func stop() {
        autoColorTimer?.invalidate()
        autoColorTimer = nil
        pendingReorder?.cancel()
        pendingReorder = nil
        pendingSettle?.cancel()
        pendingSettle = nil
        stopPolling()
        windowObserver.detach()
        lastAnchor = nil
        hiddenByRule = false
        settledHidden = false
        removeObservers()
        tearDownOverlays()
        if isRunning { isRunning = false }
    }

    /// The day/night tint is re-read once a minute, and only while Focus Blur
    /// and the automatic colour are on.
    private func syncAutoColorTimer() {
        guard isRunning, settings.autoColor else {
            autoColorTimer?.invalidate()
            autoColorTimer = nil
            return
        }
        guard autoColorTimer == nil else { return }
        autoColorTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.syncWithPreferences()
        }
    }

    private func installObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                  object: nil, queue: .main) { [weak self] _ in
                self?.windowObserver.forgetFailure()
                self?.scheduleReorder(after: 0.05)
            },
            // Each Space has its own windows, so the anchor changes with it.
            workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                  object: nil, queue: .main) { [weak self] _ in
                self?.scheduleReorder(after: 0.15)
            },
            // Reduce Transparency decides whether there is a blur at all.
            workspace.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                  object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.overlays.forEach { $0.apply(self.settings) }
            },
        ]
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            // Also posted for changes that move no screen, such as the Dock's.
            guard let self, self.overlays.map(\.frame) != NSScreen.screens.map(\.frame) else { return }
            self.rebuildOverlays()
        }
        // Clicking another window of the same app raises it without any
        // application change. Mouse-down monitors need no extra permission.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.scheduleReorder(after: 0.12)
        }
    }

    private func removeObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { workspace.removeObserver($0) }
        workspaceObservers.removeAll()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = nil
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
        }
        clickMonitor = nil
    }

    // MARK: - Overlays

    private func tearDownOverlays() {
        for overlay in overlays {
            overlay.orderOut(nil)
            overlay.contentView = nil
        }
        overlays.removeAll()
    }

    private func rebuildOverlays() {
        guard isRunning else { return }
        tearDownOverlays()
        overlays = NSScreen.screens.map { FocusBlurOverlayWindow(screen: $0, settings: settings) }
        reorder()
    }

    private func scheduleReorder(after delay: TimeInterval) {
        pendingReorder?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reorder() }
        pendingReorder = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleSettleCheck() {
        pendingSettle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reorder(onlyIfAnchorChanged: true) }
        pendingSettle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// Places every overlay directly below the anchor window, or hides them
    /// when the front app has no window on screen.
    private func reorder(onlyIfAnchorChanged: Bool = false, settingsChanged: Bool = false) {
        guard isRunning else { return }
        defer { syncWindowFollowing() }
        let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = entries.compactMap(FocusBlurWindowInfo.init(dictionary:))
        let ownNumbers = Set(overlays.map(\.windowNumber).filter { $0 > 0 })
        let frontApp = NSWorkspace.shared.frontmostApplication
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let anchorPID = FocusBlurSupport.anchorPID(frontmostPID: frontApp?.processIdentifier, ownPID: ownPID,
                                                   in: windows.filter { !ownNumbers.contains($0.number) })
        let behindApp = frontApp?.processIdentifier == ownPID
            ? anchorPID.flatMap { NSRunningApplication(processIdentifier: $0) } : nil
        let decision = FocusBlurSupport.frontDecision(frontBundleID: frontApp?.bundleIdentifier,
                                                      ownBundleID: Bundle.main.bundleIdentifier,
                                                      behindBundleID: behindApp?.bundleIdentifier,
                                                      rules: settings.ignoredApps)
        let anchor = FocusBlurSupport.anchorWindowNumber(in: windows,
                                                         frontmostPID: anchorPID,
                                                         mode: settings.mode,
                                                         excluding: ownNumbers,
                                                         recentCount: settings.recentCount,
                                                         ownPID: ownPID)
        let placement = FocusBlurSupport.placement(
            decision: decision,
            anchor: anchor,
            lastAnchor: windows.contains { $0.number == lastAnchor } ? lastAnchor : nil,
            isVisible: overlays.contains { $0.isVisible },
            settledHidden: settledHidden,
            settingsChanged: settingsChanged,
            onlyIfChanged: onlyIfAnchorChanged)
        switch placement {
        case .stay:
            break
        case .hide:
            hiddenByRule = decision == .hide
            settledHidden = decision != .keepInPlace
            lastAnchor = nil
            overlays.forEach { $0.orderOut(nil) }
        case .place(let window):
            hiddenByRule = false
            settledHidden = false
            lastAnchor = window
            overlays.forEach { $0.order(.below, relativeTo: window) }
        }
    }

    // MARK: - Following windows of the same app

    /// Watches the front app through Accessibility when it is granted; without
    /// it, polls the front window. Never both.
    private func syncWindowFollowing() {
        guard isRunning else { return }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var observing = false
        // A direct trust check, so a grant made while the blur is up counts at
        // the next re-anchor; the feature does not depend on the permission.
        if let front, AXIsProcessTrusted() {
            let wasAttached = windowObserver.attachedPID == front
            observing = windowObserver.attach(to: front)
            // A window that opened between the last look and the observer going
            // in was reported to nobody.
            if observing, !wasAttached { scheduleSettleCheck() }
        } else {
            windowObserver.detach()
        }
        if FocusBlurSupport.shouldPoll(isObserving: observing, hiddenByRule: hiddenByRule) {
            startPolling()
        } else {
            stopPolling()
        }
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: FocusBlurSupport.pollInterval, repeats: true) { [weak self] _ in
            self?.reorder(onlyIfAnchorChanged: true)
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}

// MARK: - Overlay window

/// A borderless, click-through window that covers one screen.
final class FocusBlurOverlayWindow: NSWindow {
    init(screen: NSScreen, settings: FocusBlurSettings) {
        super.init(contentRect: screen.frame, styleMask: .borderless,
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .normal
        ignoresMouseEvents = true
        // Follows every Space, stays out of Mission Control and window cycling.
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenNone]
        setFrame(screen.frame, display: false)
        contentView = Self.makeContentView(size: screen.frame.size, settings: settings)
    }

    func apply(_ settings: FocusBlurSettings) {
        contentView = Self.makeContentView(size: frame.size, settings: settings)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Tiling window managers leave undescribed borderless overlays alone.
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .unknown }

    /// Keep the exact screen frame instead of letting AppKit nudge it below
    /// the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    private static func makeContentView(size: NSSize, settings: FocusBlurSettings) -> NSView {
        let bounds = NSRect(origin: .zero, size: size)
        // A plain container, so the blur's own opacity never fades the tint.
        let root = NSView(frame: bounds)
        root.wantsLayer = true
        // Under Reduce Transparency the effect is drawn as a solid fill, which
        // would hide the windows behind instead of blurring them.
        if settings.blurEnabled, !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            let effect = NSVisualEffectView(frame: bounds)
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.material = .hudWindow
            // The public API has no blur radius, so strength fades the blur in.
            effect.alphaValue = CGFloat(settings.blurStrength)
            effect.autoresizingMask = [.width, .height]
            root.addSubview(effect)
        }
        root.autoresizingMask = [.width, .height]

        let tint = NSColor(srgbRed: settings.tint.red, green: settings.tint.green,
                           blue: settings.tint.blue, alpha: 1)
        let tintView = NSView(frame: bounds)
        tintView.autoresizingMask = [.width, .height]
        if settings.fadeEnabled {
            // Clear at the top edge, full tint from the end of the fade down.
            let gradient = CAGradientLayer()
            gradient.colors = [tint.withAlphaComponent(0).cgColor,
                               tint.withAlphaComponent(settings.tintOpacity).cgColor]
            gradient.locations = [0, 1]
            gradient.startPoint = CGPoint(x: 0.5, y: 1)
            gradient.endPoint = CGPoint(x: 0.5, y: 1 - FocusBlurSupport.fadeLength(height: settings.fadeHeight))
            // A layer-hosting view: the layer goes in before layers are switched on.
            tintView.layer = gradient
            tintView.wantsLayer = true
        } else {
            tintView.wantsLayer = true
            tintView.layer?.backgroundColor = tint.withAlphaComponent(settings.tintOpacity).cgColor
        }
        root.addSubview(tintView)

        if settings.grainLevel > 0, let tile = FocusBlurSupport.grainTile {
            let side = CGFloat(FocusBlurSupport.grainTileSide) * CGFloat(settings.grainSize)
            let pattern = NSImage(cgImage: tile, size: NSSize(width: side, height: side))
            let grainView = NSView(frame: bounds)
            grainView.autoresizingMask = [.width, .height]
            grainView.wantsLayer = true
            grainView.layer?.backgroundColor = NSColor(patternImage: pattern).cgColor
            grainView.layer?.opacity = Float(settings.grainLevel)
            root.addSubview(grainView)
        }
        return root
    }
}
