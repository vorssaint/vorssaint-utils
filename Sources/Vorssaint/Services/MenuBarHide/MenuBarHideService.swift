// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine
import MenuBarNativeHide

/// Menu bar icon hiding feature inside Vorssaint:
/// - macOS 27+: native `MenuBarClientCore` visibility restrictions with
///   Accessibility inventory, presentation mode, and mic/camera auto-expand.
/// - macOS <= 26: expandable `|` separator status item that pushes icons to its
///   left off-screen.
/// - Shared across all macOS versions: auto-hide timer, `QuickToolHotkey`
///   global shortcut, reveal gestures (scroll, empty-click, shake), arrow
///   styles, and stealth fade.
final class MenuBarHideService: ObservableObject {
    static let shared = MenuBarHideService()

    @Published private(set) var isEnabled = false
    @Published private(set) var isCollapsed = false
    @Published private(set) var isPresenting = false
    @Published private(set) var statusNotice: String?

    var usesNativeHiding: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
            && VSMenuBarNativeHideIsAvailable()
    }

    // Status items
    private var toggleItem: NSStatusItem?
    private var separatorItem: NSStatusItem?

    // Observers & timers
    private var screenObserver: NSObjectProtocol?
    private var terminationObserver: NSObjectProtocol?
    private var autoHideTimer: Timer?
    private var isDebouncingToggle = false
    private var isShowingOwnMenu = false
    private var launchCollapseGeneration = 0

    // Reveal gesture monitors
    private var mouseMoveMonitor: Any?
    private var scrollMonitor: Any?
    private var clickMonitor: Any?
    private var shakeDetector = MenuBarHideShakeDetector()
    private var revealedByGesture = false

    // Shared Vorssaint global hotkey infrastructure (participates in
    // QuickToolHotkey.unregisterAll and SystemShortcutTakeover).
    private let hotKey = QuickToolHotkey(id: 64)

    // macOS 27 native hiding state
    private let inventory = MenuBarHideInventory()
    private var captureMonitor: MenuBarHideCaptureMonitor?
    private var wasCaptureActive = false
    private var nativeAssertion: AnyObject?
    private var nativeGeneration = 0
    private var isActivatingNative = false
    private var lastKnownSections: [String: MenuBarHideSection] = [:]
    private var presentationStartedByMirror = false

    private static let toggleAutosaveName = "VorssaintHiddenBarToggle"
    private static let separatorAutosaveName = "VorssaintHiddenBarSeparator"

    private var isLeftToRight: Bool {
        NSApp?.userInterfaceLayoutDirection != .rightToLeft
    }

    private var defaults: UserDefaults { .standard }
    private var strings: MenuBarHideStrings { FeatureStrings.menuBarHide(L10n.shared.language) }

    private init() {
        hotKey.onPress = { [weak self] in
            self?.toggle()
        }
    }

    // MARK: - Public Sync & Controls

    func syncWithPreferences() {
        let wanted = AppFeature.menuBarHide.isAvailable
            && defaults.bool(forKey: DefaultsKey.menuBarHideEnabled)
        if wanted {
            installIfNeeded()
            syncHotKey()
            syncRevealMonitors()
            syncCaptureMonitor()
            syncPresentationMirror()
            updateToggleIcon()
            if statusNotice != nil, AXIsProcessTrusted(),
               MenuBarHideSupport.isInApplicationsFolder(Bundle.main.bundleURL) {
                statusNotice = nil
            }
            if !isCollapsed {
                scheduleAutoHideIfNeeded()
            }
        } else {
            teardown()
        }
    }

    func toggle() {
        guard isEnabled, !isDebouncingToggle else { return }
        isDebouncingToggle = true
        revealedByGesture = false
        if isCollapsed || isActivatingNative {
            expand()
        } else {
            collapse()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.isDebouncingToggle = false
        }
    }

    @discardableResult
    func collapse() -> Bool {
        guard isEnabled else { return false }
        cancelAutoHideTimer()
        revealedByGesture = false
        if usesNativeHiding {
            collapseNative()
            return true
        }
        return collapseLegacy()
    }

    func expand() {
        guard isEnabled else { return }
        statusNotice = nil
        if usesNativeHiding {
            expandNative()
        } else {
            expandLegacy()
        }
        scheduleAutoHideIfNeeded()
    }

    func togglePresentationMode() {
        guard usesNativeHiding, isEnabled else { return }
        if isPresenting {
            stopPresentationMode()
        } else {
            startPresentationMode(automatic: false)
        }
    }

    func startPresentationMode(automatic: Bool) {
        guard usesNativeHiding, isEnabled else { return }
        isPresenting = true
        presentationStartedByMirror = automatic
        cancelAutoHideTimer()
        syncRevealMonitors()
        applyPresentationRestriction(peeking: false)
    }

    func stopPresentationMode() {
        guard isPresenting else { return }
        isPresenting = false
        presentationStartedByMirror = false
        syncRevealMonitors()
        expandNative()
    }

    // MARK: - Lifecycle

    private func installIfNeeded() {
        guard toggleItem == nil else {
            isEnabled = true
            return
        }

        let native = usesNativeHiding

        let toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        toggle.autosaveName = Self.toggleAutosaveName
        toggle.isVisible = true
        if let button = toggle.button {
            button.target = self
            button.action = #selector(handleToggleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = strings.title
        }
        toggleItem = toggle

        if !native {
            let separator = NSStatusBar.system.statusItem(withLength: MenuBarHideSupport.expandedSeparatorLength)
            separator.autosaveName = Self.separatorAutosaveName
            separator.isVisible = true
            if let button = separator.button {
                button.image = Self.makeSeparatorImage()
                button.toolTip = strings.subtitleLegacy
            }
            separatorItem = separator
        }

        isEnabled = true
        isCollapsed = false
        statusNotice = nil
        updateToggleIcon()

        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleScreenParametersChanged()
            }
        }

        if terminationObserver == nil {
            terminationObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.invalidateNativeAssertion()
            }
        }

        scheduleLaunchCollapse()
    }

    private func teardown() {
        launchCollapseGeneration += 1
        cancelAutoHideTimer()
        teardownRevealMonitors()
        hotKey.unregister()
        captureMonitor = nil
        invalidateNativeAssertion()
        isPresenting = false
        presentationStartedByMirror = false

        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }
        if let observer = terminationObserver {
            NotificationCenter.default.removeObserver(observer)
            terminationObserver = nil
        }
        if let separator = separatorItem {
            separator.length = MenuBarHideSupport.expandedSeparatorLength
            NSStatusBar.system.removeStatusItem(separator)
            separatorItem = nil
        }
        if let toggle = toggleItem {
            NSStatusBar.system.removeStatusItem(toggle)
            toggleItem = nil
        }
        isCollapsed = false
        isEnabled = false
        statusNotice = nil
    }

    // MARK: - macOS 27+ Native Hiding

    private func collapseNative() {
        guard !isActivatingNative, let toggle = toggleItem else { return }
        if isPresenting {
            applyPresentationRestriction(peeking: false)
            return
        }
        guard !isCollapsed else { return }
        guard checkNativePrerequisites() else { return }

        guard let boundaryFrame = toggle.button?.window?.frame,
              MenuBarHideSupport.isPlaced(boundaryFrame.origin) else {
            return
        }

        statusNotice = nil
        isActivatingNative = true
        nativeGeneration += 1
        let generation = nativeGeneration
        let displays = MenuBarHideDisplay.displays(screenFrames: NSScreen.screens.map(\.frame))
        let isLTR = isLeftToRight
        let ownBundle = Bundle.main.bundleIdentifier

        inventory.snapshot { [weak self] items in
            guard let self, generation == self.nativeGeneration, self.isEnabled else { return }
            let sections = MenuBarHideSupport.resolveSections(
                inventory: items,
                boundaryFrame: boundaryFrame,
                displays: displays,
                isLTR: isLTR,
                ownBundleIdentifier: ownBundle
            )
            self.lastKnownSections = sections
            let allowed = self.allowedBundles(from: sections)
            self.activateNative(allowedBundles: allowed, collapsedAfter: true, existingGeneration: generation)
        }
    }

    private func expandNative() {
        if isPresenting {
            applyPresentationRestriction(peeking: true)
            return
        }
        invalidateNativeAssertion()
        isCollapsed = false
        updateToggleIcon()
    }

    private func applyPresentationRestriction(peeking: Bool) {
        guard checkNativePrerequisites() else {
            isPresenting = false
            return
        }
        let sensitive = MenuBarHideSupport.parseBundleSet(
            defaults.string(forKey: DefaultsKey.menuBarHidePresentationSensitiveApps)
        )
        var allowed: [String] = []
        if peeking {
            let nonSensitive = lastKnownSections.keys.filter { !sensitive.contains($0) }
            allowed.append(contentsOf: nonSensitive)
        }
        if let own = Bundle.main.bundleIdentifier, !allowed.contains(own) {
            allowed.append(own)
        }
        activateNative(allowedBundles: allowed.sorted(), collapsedAfter: !peeking)
    }

    private func allowedBundles(from sections: [String: MenuBarHideSection]) -> [String] {
        var set = Set(sections.filter { $0.value == .visible }.map(\.key))
        if let own = Bundle.main.bundleIdentifier {
            set.insert(own)
        }
        return set.sorted()
    }

    private func activateNative(allowedBundles: [String], collapsedAfter: Bool, existingGeneration: Int? = nil) {
        let generation: Int
        if let existingGeneration {
            generation = existingGeneration
        } else {
            nativeGeneration += 1
            generation = nativeGeneration
        }
        isActivatingNative = true
        let systemItems = MenuBarHideSupport.nativeSystemItemsToKeep.map { NSNumber(value: $0) }
        VSMenuBarNativeHideActivate(systemItems, allowedBundles) { [weak self] assertion, error in
            guard let self else {
                if let assertion { VSMenuBarNativeHideInvalidate(assertion) }
                return
            }
            guard generation == self.nativeGeneration, self.isEnabled else {
                if let assertion { VSMenuBarNativeHideInvalidate(assertion) }
                return
            }
            self.isActivatingNative = false
            if let assertion = assertion as AnyObject? {
                if let previous = self.nativeAssertion {
                    VSMenuBarNativeHideInvalidate(previous)
                }
                self.nativeAssertion = assertion
                self.isCollapsed = collapsedAfter
                self.statusNotice = nil
                self.updateToggleIcon()
            } else {
                self.isCollapsed = false
                self.statusNotice = error?.localizedDescription
                self.updateToggleIcon()
            }
        }
    }

    private func checkNativePrerequisites() -> Bool {
        guard MenuBarHideSupport.isInApplicationsFolder(Bundle.main.bundleURL) else {
            statusNotice = strings.noticeInstallInApplications
            return false
        }
        guard AXIsProcessTrusted() else {
            statusNotice = strings.noticeGrantAccessibility
            Permissions.shared.requestAccessibility()
            return false
        }
        return true
    }

    private func invalidateNativeAssertion() {
        nativeGeneration += 1
        isActivatingNative = false
        if let assertion = nativeAssertion {
            nativeAssertion = nil
            VSMenuBarNativeHideInvalidate(assertion)
        }
    }

    // MARK: - macOS <= 26 Legacy Separator Hiding

    private func collapseLegacy() -> Bool {
        guard let separator = separatorItem, let toggle = toggleItem else { return false }
        guard !isCollapsed else { return true }
        guard isArrangementValid(separator: separator, toggle: toggle) else { return false }

        separator.length = currentCollapsedLength()
        isCollapsed = true
        updateToggleIcon()
        return true
    }

    private func expandLegacy() {
        guard let separator = separatorItem else { return }
        separator.length = MenuBarHideSupport.expandedSeparatorLength
        isCollapsed = false
        updateToggleIcon()
    }

    private func currentCollapsedLength() -> CGFloat {
        MenuBarHideSupport.collapsedLength(screenWidths: NSScreen.screens.map { $0.frame.width })
    }

    private func isArrangementValid(separator: NSStatusItem, toggle: NSStatusItem) -> Bool {
        MenuBarHideSupport.isItem(
            separator.button?.window?.frame.origin,
            onHiddenSideOf: toggle.button?.window?.frame.origin,
            leftToRight: isLeftToRight
        )
    }

    // MARK: - Auto-Hide Timer

    private func scheduleAutoHideIfNeeded() {
        cancelAutoHideTimer()
        let seconds = defaults.integer(forKey: DefaultsKey.menuBarHideAutoHideSeconds)
        guard isEnabled, !isCollapsed, !isPresenting, seconds > 0 else { return }

        autoHideTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { [weak self] _ in
            guard let self, self.isEnabled, !self.isCollapsed else { return }
            if self.isMouseInMenuBar || self.isShowingOwnMenu {
                self.scheduleAutoHideIfNeeded()
                return
            }
            self.collapse()
        }
    }

    private func cancelAutoHideTimer() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
    }

    private var isMouseInMenuBar: Bool {
        let barHeight = toggleItem?.button?.window?.frame.height ?? 32
        return MenuBarHideSupport.isPointInMenuBar(
            NSEvent.mouseLocation,
            screenFrames: NSScreen.screens.map(\.frame),
            barHeight: barHeight
        )
    }

    // MARK: - Reveal Gestures

    private func syncRevealMonitors() {
        teardownRevealMonitors()
        guard isEnabled, !isPresenting else { return }

        let scroll = defaults.bool(forKey: DefaultsKey.menuBarHideRevealOnScroll)
        let emptyClick = defaults.bool(forKey: DefaultsKey.menuBarHideRevealOnEmptyClick)
        let shake = defaults.bool(forKey: DefaultsKey.menuBarHideRevealOnShake)

        if shake {
            mouseMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                self?.handleGlobalMouseMovedForShake()
            }
        }

        if scroll {
            scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.handleGlobalScroll(event)
            }
        }

        if emptyClick || scroll || shake {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                self?.handleGlobalLeftClick(emptyClickEnabled: emptyClick)
            }
        }
    }

    private func teardownRevealMonitors() {
        shakeDetector.reset()
        if let monitor = mouseMoveMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMoveMonitor = nil
        }
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
        if let monitor = clickMonitor {
            NSEvent.removeMonitor(monitor)
            clickMonitor = nil
        }
    }

    private func handleGlobalMouseMovedForShake() {
        guard isCollapsed, isMouseInMenuBar else {
            if !isMouseInMenuBar { shakeDetector.reset() }
            return
        }
        if shakeDetector.record(x: NSEvent.mouseLocation.x, at: ProcessInfo.processInfo.systemUptime) {
            revealedByGesture = true
            expand()
        }
    }

    private func handleGlobalScroll(_ event: NSEvent) {
        guard isMouseInMenuBar else { return }
        let dy = event.scrollingDeltaY
        guard abs(dy) > 1.5 else { return }
        if dy < 0 && isCollapsed {
            revealedByGesture = true
            expand()
        } else if dy > 0 && !isCollapsed {
            collapse()
        }
    }

    private func handleGlobalLeftClick(emptyClickEnabled: Bool) {
        if isMouseInMenuBar {
            if emptyClickEnabled && isCollapsed {
                revealedByGesture = true
                expand()
            }
        } else if revealedByGesture && !isCollapsed && !isShowingOwnMenu {
            collapse()
        }
    }

    // MARK: - Mic/Camera Capture Monitor (macOS 27)

    private func syncCaptureMonitor() {
        let wanted = usesNativeHiding && isEnabled && defaults.bool(forKey: DefaultsKey.menuBarHideShowOnCapture)
        if wanted {
            if captureMonitor == nil {
                let monitor = MenuBarHideCaptureMonitor()
                wasCaptureActive = monitor.isActive
                monitor.onChange = { [weak self] in
                    self?.handleCaptureActivityChanged()
                }
                captureMonitor = monitor
            }
        } else {
            captureMonitor = nil
            wasCaptureActive = false
        }
    }

    private func handleCaptureActivityChanged() {
        guard let monitor = captureMonitor else { return }
        let active = monitor.isActive
        let started = active && !wasCaptureActive
        wasCaptureActive = active
        if started && (isCollapsed || isPresenting) {
            invalidateNativeAssertion()
            isCollapsed = false
            updateToggleIcon()
        } else if !active && isPresenting && !isCollapsed {
            applyPresentationRestriction(peeking: false)
        }
    }

    // MARK: - Display Changes & Auto-Mirror Presentation

    private func handleScreenParametersChanged() {
        if !usesNativeHiding && isCollapsed, let separator = separatorItem {
            separator.length = currentCollapsedLength()
        }
        syncPresentationMirror()
    }

    private func syncPresentationMirror() {
        guard usesNativeHiding, isEnabled else { return }
        let autoMirror = defaults.bool(forKey: DefaultsKey.menuBarHidePresentationAutoMirror)
        let mirrored = Self.isAnyDisplayMirrored()
        if autoMirror && mirrored && !isPresenting {
            startPresentationMode(automatic: true)
        } else if isPresenting && presentationStartedByMirror && (!autoMirror || !mirrored) {
            stopPresentationMode()
        }
    }

    private static func isAnyDisplayMirrored() -> Bool {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsInMirrorSet($0) != 0 }
    }

    // MARK: - Global Keyboard Shortcut

    private func syncHotKey() {
        guard isEnabled,
              let raw = defaults.string(forKey: DefaultsKey.menuBarHideToggleShortcut),
              !raw.isEmpty,
              let shortcut = GlobalShortcut(storageValue: raw) else {
            hotKey.unregister()
            return
        }
        hotKey.sync(enabled: true, shortcut: shortcut, storageKey: DefaultsKey.menuBarHideToggleShortcut)
    }

    // MARK: - Status Item Click & Context Menu

    @objc private func handleToggleClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu(from: sender)
            return
        }
        toggle()
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let s = strings
        let menu = NSMenu()
        let toggleTitle = isCollapsed ? s.showHiddenIconsButton : s.hideIconsButton
        let toggleMenuItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleAction), keyEquivalent: "")
        toggleMenuItem.target = self
        menu.addItem(toggleMenuItem)

        if usesNativeHiding {
            menu.addItem(.separator())
            let presTitle = isPresenting ? s.menuStopPresentation : s.menuStartPresentation
            let presItem = NSMenuItem(title: presTitle, action: #selector(menuPresentationAction), keyEquivalent: "")
            presItem.target = self
            menu.addItem(presItem)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: s.menuSettings, action: #selector(menuOpenSettingsAction), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        isShowingOwnMenu = true
        defer { isShowingOwnMenu = false }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func menuToggleAction() {
        toggle()
    }

    @objc private func menuPresentationAction() {
        togglePresentationMode()
    }

    @objc private func menuOpenSettingsAction() {
        SettingsRouter.shared.request(FeatureSettingsDestination(.menuBarHide))
        appDelegate()?.openSettingsWindow()
    }

    // MARK: - Launch Collapse & Appearance

    private func scheduleLaunchCollapse() {
        launchCollapseGeneration += 1
        let generation = launchCollapseGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.attemptLaunchCollapse(generation: generation, retriesLeft: 12)
        }
    }

    private func attemptLaunchCollapse(generation: Int, retriesLeft: Int) {
        guard generation == launchCollapseGeneration, let toggle = toggleItem else { return }

        let togglePlaced = MenuBarHideSupport.isPlaced(toggle.button?.window?.frame.origin)
        let separatorPlaced = usesNativeHiding
            || MenuBarHideSupport.isPlaced(separatorItem?.button?.window?.frame.origin)

        if !(togglePlaced && separatorPlaced) && retriesLeft > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.attemptLaunchCollapse(generation: generation, retriesLeft: retriesLeft - 1)
            }
            return
        }
        _ = collapse()
    }

    private func updateToggleIcon() {
        guard let button = toggleItem?.button else { return }
        let style = MenuBarHideArrowStyle.sanitized(defaults.string(forKey: DefaultsKey.menuBarHideArrowStyle))
        let symbolName = isPresenting
            ? "rectangle.on.rectangle.slash"
            : style.symbolName(isCollapsed: isCollapsed, isLTR: isLeftToRight)
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        let image = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: isCollapsed ? strings.showHiddenIconsButton : strings.hideIconsButton
        )?.withSymbolConfiguration(config)
        image?.isTemplate = true
        button.image = image

        let stealth = defaults.bool(forKey: DefaultsKey.menuBarHideStealthArrow)
        button.alphaValue = (isCollapsed && stealth && !isPresenting) ? 0.22 : 1.0
    }

    private static func makeSeparatorImage() -> NSImage {
        let size = NSSize(width: 8, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.withAlphaComponent(0.45).setFill()
            let lineRect = NSRect(x: floor(rect.midX), y: 2, width: 1, height: rect.height - 4)
            lineRect.fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
