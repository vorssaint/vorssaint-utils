// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// A Dock for the displays macOS leaves without one. It stays hidden until the
/// pointer rests at the bottom of such a display, so a pointer only crossing
/// to a display below does not open it. Needs no permission.
final class SecondDockService: ObservableObject {
    static let shared = SecondDockService()

    @Published private(set) var items: [SecondDockSupport.Item] = []
    @Published private(set) var tileSize: CGFloat = 48

    private static let revealDelay: TimeInterval = 0.2
    private static let visibleCheckInterval: TimeInterval = 0.3

    private var isRunning = false
    private var screenObserver: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pointerMonitors: [Any] = []
    private var pendingReveal: DispatchWorkItem?
    private var visibleTimer: Timer?
    private var panel: NSPanel?
    private var shownScreen: NSScreen?

    private init() {}

    func syncWithPreferences() {
        let enabled = AppFeature.secondDock.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.secondDockEnabled)
        guard enabled != isRunning else { return }
        enabled ? start() : stop()
    }

    func open(_ item: SecondDockSupport.Item) {
        // The menu bar panel does not see clicks in this app's own windows.
        if !PanelInteractionState.shared.preventsPopoverDismissal {
            appDelegate()?.closePopover(preservingNotch: true, reason: .outsideClick)
        }
        // The same request the Dock makes: it launches, or brings the app
        // forward and lets it reopen a window.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: item.app.url, configuration: configuration) { _, error in
            if error != nil { DispatchQueue.main.async { NSSound.beep() } }
        }
    }

    /// Whether the open bar, down to the display's edge, owns a top-left-origin
    /// global point. The macOS Dock on a display below reaches a little over
    /// the shared edge, and a click here must not count as one on its icons.
    func covers(axPoint: CGPoint) -> Bool {
        guard let screen = shownScreen, let panel, let primary = NSScreen.screens.first else { return false }
        let point = CGPoint(x: axPoint.x, y: primary.frame.maxY - axPoint.y)
        return SecondDockSupport.isInBand(point, screen: screen.frame, top: panel.frame.maxY)
    }

    // MARK: - Lifecycle

    private func start() {
        isRunning = true
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.hide()
            self?.syncPointerMonitors()
        }
        workspaceObservers = [NSWorkspace.didLaunchApplicationNotification,
                              NSWorkspace.didTerminateApplicationNotification].map {
            NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                guard let self, let screen = self.shownScreen else { return }
                self.layOut(on: screen)
            }
        }
        syncPointerMonitors()
    }

    private func stop() {
        isRunning = false
        hide()
        panel?.close()
        panel = nil
        screenObserver.map(NotificationCenter.default.removeObserver)
        screenObserver = nil
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers = []
        syncPointerMonitors()
    }

    /// One display always has the macOS Dock, so nothing is watched there.
    private func syncPointerMonitors() {
        let needed = isRunning && NSScreen.screens.count > 1
        guard needed == pointerMonitors.isEmpty else { return }
        pointerMonitors.forEach(NSEvent.removeMonitor)
        pointerMonitors = []
        guard needed else { return }
        let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.pointerMoved()
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.pointerMoved()
            return event
        }
        pointerMonitors = [global, local].compactMap { $0 }
    }

    // MARK: - Showing and hiding

    private func pointerMoved() {
        guard shownScreen == nil else { return }
        guard screenWithPointerAtBottom() != nil else {
            pendingReveal?.cancel()
            pendingReveal = nil
            return
        }
        guard pendingReveal == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingReveal = nil
            guard let screen = self.screenWithPointerAtBottom(), !Self.hostsSystemDock(screen) else { return }
            self.show(on: screen)
        }
        pendingReveal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealDelay, execute: work)
    }

    private func screenWithPointerAtBottom() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { SecondDockSupport.isInRevealStrip(point, screen: $0.frame) }
    }

    private func show(on screen: NSScreen) {
        shownScreen = screen
        layOut(on: screen)
        panel?.orderFrontRegardless()
        let timer = Timer(timeInterval: Self.visibleCheckInterval, repeats: true) { [weak self] _ in
            self?.hideIfDone()
        }
        RunLoop.main.add(timer, forMode: .common)
        visibleTimer = timer
    }

    private func hideIfDone() {
        guard let screen = shownScreen, let panel else { return }
        let pointerStays = SecondDockSupport.keepsOpen(NSEvent.mouseLocation, screen: screen.frame, bar: panel.frame)
        // Pushing against the edge can bring the macOS Dock here as well.
        guard !pointerStays || Self.hostsSystemDock(screen) else { return }
        hide()
        // The pointer may already rest on another display, where no move follows.
        pointerMoved()
    }

    private func hide() {
        pendingReveal?.cancel()
        pendingReveal = nil
        visibleTimer?.invalidate()
        visibleTimer = nil
        shownScreen = nil
        panel?.orderOut(nil)
    }

    private func layOut(on screen: NSScreen) {
        let dock = UserDefaults.standard.persistentDomain(forName: "com.apple.dock") ?? [:]
        let finder = SecondDockSupport.App(
            url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        let pinned = SecondDockSupport.pinnedApps(in: dock).filter {
            FileManager.default.fileExists(atPath: $0.url.path)
        }
        let running = NSWorkspace.shared.runningApplications.compactMap { app -> SecondDockSupport.App? in
            guard app.activationPolicy == .regular, !app.isTerminated, let url = app.bundleURL else { return nil }
            return .init(url: url)
        }
        items = SecondDockSupport.items(pinned: [finder] + pinned, running: running)
        tileSize = SecondDockSupport.tileSize(preferred: (dock["tilesize"] as? NSNumber)?.doubleValue,
                                              count: items.count, screenWidth: screen.frame.width)

        let panel = ensurePanel()
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = content.fittingSize
        panel.setFrame(CGRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.minY + 4,
                              width: size.width, height: size.height), display: true)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = SecondDockHostingView(rootView: SecondDockView(service: self))
        self.panel = panel
        return panel
    }

    /// The macOS Dock keeps one window over the whole display it lives on,
    /// even while it is hidden.
    private static func hostsSystemDock(_ screen: NSScreen) -> Bool {
        let dockPIDs = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
            .map(\.processIdentifier))
        let level = Int(CGWindowLevelForKey(.dockWindow))
        let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
        let dockFrames = windows.compactMap { window -> CGRect? in
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, dockPIDs.contains(pid),
                  window[kCGWindowLayer as String] as? Int == level,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary
            else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        return SecondDockSupport.hostsSystemDock(display: CGDisplayBounds(screen.displayID),
                                                 isMain: screen.displayID == CGMainDisplayID(),
                                                 displays: NSScreen.screens.map { CGDisplayBounds($0.displayID) },
                                                 dockFrames: dockFrames)
    }
}

/// The panel never becomes key, so the first click must already count.
private final class SecondDockHostingView: NSHostingView<SecondDockView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
