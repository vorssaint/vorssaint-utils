// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import SwiftUI

/// The bar that turns a request about the Finder selection into one shell
/// command. Nothing runs in the background: no polling, no cached window and
/// no connection exist until the shortcut is pressed, and the window and its
/// view tree are released when the bar closes.
final class AIBarService: ObservableObject {
    static let shared = AIBarService()

    enum Phase: Equatable {
        case idle
        case generating
        case ready(command: String)
        case running
        case finished(output: String, status: Int32, timedOut: Bool)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var items: [AIBarItem] = []
    @Published private(set) var folder: URL?
    @Published private(set) var prediction: AIBarPrediction?
    @Published private(set) var pressesLeft = 0
    @Published private(set) var shortcutRegistrationFailed = false
    @Published private(set) var detectedModels: [String] = []
    @Published private(set) var isDetectingModels = false
    @Published private(set) var layout: AIBarLayout = .popup
    @Published var request = ""

    private let hotkey = QuickToolHotkey(id: 90)
    private var panel: NSPanel?
    private var tracker: AIBarWindowTracker?
    /// The Finder window the strip hangs from, as last reported.
    private var stripWindow: NSRect?
    private var activationObserver: NSObjectProtocol?
    private var resizeObserver: NSObjectProtocol?
    private var generation: Task<Void, Never>?
    private var resignObserver: NSObjectProtocol?

    private static let outputLimit = 64 * 1024
    private static let runTimeout: TimeInterval = 120

    private init() {}

    var isVisible: Bool { panel?.isVisible == true }

    // MARK: Lifecycle

    func syncWithPreferences() {
        retireSharedKey()
        let available = AppFeature.aiBar.isAvailable
        let enabled = available && UserDefaults.standard.bool(forKey: DefaultsKey.aiBarShortcutEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.aiBarShortcut, fallback: .aiBarDefault)
        hotkey.onPress = { [weak self] in self?.toggle() }
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut,
                                                  storageKey: DefaultsKey.aiBarShortcut)
        if !available { hide() }
    }

    private static var sharedKeyRetired = false

    /// Earlier builds kept one key for every endpoint. It is never read, so it
    /// is removed once per launch rather than left until settings is opened.
    private func retireSharedKey() {
        guard !Self.sharedKeyRetired else { return }
        Self.sharedKeyRetired = true
        AIBarKeychainStore().discardSharedKey()
    }

    func setLayout(_ next: AIBarLayout) {
        if layout != next { layout = next }
    }

    func toggle() { isVisible ? hide() : show() }

    func show() {
        guard AppFeature.aiBar.isAvailable else { return }
        reset()
        let panel = ensurePanel()
        let style = AIBarStyle.resolved(UserDefaults.standard.string(forKey: DefaultsKey.aiBarStyle))
        // The strip hooks itself to the front Finder window; when it cannot
        // (no Accessibility, no standard window) the popup is used instead.
        let attached = style == .strip && attachStrip(to: panel)
        if !attached {
            setLayout(.popup)
            position(panel, dockedBelow: nil)
        }
        let slides = attached && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if slides { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        panel.makeKey()
        if slides { slideIn(panel) }
        // The Finder is asked off the main thread: a busy Finder must not
        // hold the keystroke that opened the bar.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let urls = FinderBridge.selectionURLs()
            let folder = FinderBridge.insertionLocationPath().map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? urls.first?.deletingLastPathComponent()
            // Only the popup docks by the AppleScript bounds; the strip follows
            // the window through Accessibility instead.
            let bounds = attached ? nil : Self.frontFinderWindowFrame()
            let items = urls.map {
                AIBarItem(url: $0, isDirectory: (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false)
            }
            DispatchQueue.main.async {
                guard let self, self.isVisible else { return }
                self.items = items
                self.folder = folder
                if let bounds, let panel = self.panel, self.layout == .popup {
                    self.position(panel, dockedBelow: bounds)
                }
            }
        }
    }

    /// Starts following the Finder window and places the panel under it.
    private func attachStrip(to panel: NSPanel) -> Bool {
        let tracker = AIBarWindowTracker { [weak self] frame in self?.follow(frame) }
        self.tracker = tracker
        guard tracker.start() else {
            self.tracker = nil
            return false
        }
        // Working in the Finder window leaves the panel unfocused without
        // closing it; coming forward in any other app does.
        let own = Bundle.main.bundleIdentifier
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let self, self.phase != .running,
                  AIBarFocusPolicy.closesOnActivation(of: app?.bundleIdentifier, own: own) else { return }
            self.hide()
        }
        // The strip grows with its content; it is kept on screen as it does.
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
            self?.keepStripOnScreen()
        }
        return true
    }

    /// The window moved, resized, or went away.
    private func follow(_ window: NSRect?) {
        guard let panel else { return }
        guard let window else {
            stripWindow = nil
            if AIBarFocusPolicy.closesOnWindowLoss(panelIsKey: panel.isKeyWindow) {
                hide()
                return
            }
            // Being typed in: the bar stays, as the popup. The tracker keeps
            // watching, so the next Finder window to come forward takes the
            // strip back.
            setLayout(.popup)
            position(panel, dockedBelow: nil)
            return
        }
        stripWindow = window
        // The width goes in first so the height is measured at the width the
        // strip will have.
        let width = AIBarPlacement.stripFrame(window: window, height: 0, screens: Self.visibleScreens).width
        setLayout(.strip(width: width))
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        keepStripOnScreen()
    }

    private static var visibleScreens: [NSRect] { NSScreen.screens.map(\.visibleFrame) }

    /// Places the strip under the last known window at the panel's current
    /// height. With no room below, the strip rises over the window's bottom
    /// instead of leaving the screen.
    private func keepStripOnScreen() {
        guard let panel, let window = stripWindow, layout != .popup else { return }
        let height = panel.contentViewController?.view.fittingSize.height ?? panel.frame.height
        let frame = AIBarPlacement.stripFrame(window: window, height: height, screens: Self.visibleScreens)
        if frame != panel.frame { panel.setFrame(frame, display: true) }
    }

    /// The strip comes out from the window's edge: a short slide and fade.
    private func slideIn(_ panel: NSPanel) {
        let final = panel.frame
        panel.setFrame(final.offsetBy(dx: 0, dy: 16), display: false)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(final, display: true)
        }
    }

    func hide() {
        tracker?.stop()
        tracker = nil
        stripWindow = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
        activationObserver = nil
        resizeObserver = nil
        layout = .popup
        generation?.cancel()
        generation = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        panel?.orderOut(nil)
        // Released with the window: a closed bar holds no view tree.
        panel?.contentViewController = nil
        panel = nil
        reset()
    }

    private func reset() {
        phase = .idle
        prediction = nil
        pressesLeft = 0
        items = []
        folder = nil
        request = ""
    }

    // MARK: Generating

    func submit() {
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, phase != .generating, phase != .running else { return }
        let defaults = UserDefaults.standard
        let endpoint = defaults.string(forKey: DefaultsKey.aiBarEndpoint) ?? ""
        let model = defaults.string(forKey: DefaultsKey.aiBarModel) ?? ""
        let local = AIBarContextLevel(rawValue: defaults.string(forKey: DefaultsKey.aiBarLocalContext) ?? "") ?? .fullPaths
        let remote = AIBarContextLevel(rawValue: defaults.string(forKey: DefaultsKey.aiBarRemoteContext) ?? "") ?? .namesOnly
        let level = AIBarPrompt.level(baseURL: endpoint, local: local, remote: remote)
        let lines = AIBarPrompt.contextLines(items: items, folder: folder, level: level)
        let message = AIBarPrompt.userMessage(request: text, contextLines: lines, level: level)
        let key = AIBarKeychain.read(for: endpoint)
        let strings = FeatureStrings.aiBar(L10n.shared.language)

        prediction = nil
        phase = .generating
        generation?.cancel()
        generation = Task { @MainActor [weak self] in
            do {
                let reply = try await AIBarClient.complete(endpoint: endpoint, model: model, key: key,
                                                           system: AIBarPrompt.systemPrompt, user: message)
                guard !Task.isCancelled else { return }
                self?.accept(reply: reply, strings: strings)
            } catch {
                guard !Task.isCancelled else { return }
                let text: String
                switch error as? AIBarClient.Failure {
                case .notConfigured: text = strings.notConfigured
                case .insecureEndpoint: text = strings.insecureEndpoint
                case .status(let code), .redirected(let code, nil):
                    text = String(format: strings.unreachableFormat, "HTTP \(code)")
                case .redirected(_, let target?):
                    text = String(format: strings.endpointMovedFormat, target)
                case .network(let detail): text = String(format: strings.unreachableFormat, detail)
                default: text = strings.cannot
                }
                self?.phase = .failed(text)
            }
        }
    }

    private func accept(reply: String, strings: AIBarFeatureStrings) {
        guard phase == .generating else { return }
        guard let command = AIBarPrompt.extractCommand(from: reply) else {
            phase = .failed(strings.cannot)
            return
        }
        let predicted = AIBarSafety.predict(command)
        prediction = predicted
        pressesLeft = AIBarSafety.pressesToRun(predicted)
        phase = .ready(command: command)
    }

    /// Lets the person correct a command before it runs; the prediction is
    /// taken again so an edit cannot keep an earlier, milder verdict.
    func edit(command: String) {
        guard case .ready = phase else { return }
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let predicted = AIBarSafety.predict(trimmed)
        prediction = predicted
        pressesLeft = AIBarSafety.pressesToRun(predicted)
        phase = .ready(command: trimmed)
    }

    // MARK: Running

    /// The command starts on the last required press. A dangerous one needs two.
    func confirmOrRun() {
        guard case .ready(let command) = phase else { return }
        pressesLeft -= 1
        if pressesLeft > 0 { return }
        run(command)
    }

    private func run(_ command: String) {
        phase = .running
        let directory = (folder ?? FileManager.default.homeDirectoryForCurrentUser).path
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = BoundedProcessRunner.runInNewSession(
                "/bin/zsh", ["-f", "-c", "cd -- \"$AIBAR_DIR\" || exit 1; eval \"$AIBAR_CMD\""],
                timeout: Self.runTimeout, maxOutputBytes: Self.outputLimit,
                environment: Self.environment(directory: directory, command: command))
            let output = String(decoding: result.output, as: UTF8.self)
            DispatchQueue.main.async {
                guard let self, self.panel != nil else { return }
                self.phase = .finished(output: output, status: result.status, timedOut: result.timedOut)
            }
        }
    }

    static func environment(directory: String, command: String) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let extra = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin"
        environment["PATH"] = extra + ":" + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        environment["AIBAR_DIR"] = directory
        environment["AIBAR_CMD"] = command
        return environment
    }

    func copy(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }

    /// Back to the field with the request kept, to ask again or refine.
    func backToRequest() {
        generation?.cancel()
        phase = .idle
        prediction = nil
        pressesLeft = 0
    }

    // MARK: Models

    func detectModels(endpoint: String) {
        guard !isDetectingModels else { return }
        isDetectingModels = true
        let key = AIBarKeychain.read(for: endpoint)
        Task { @MainActor [weak self] in
            let names = (try? await AIBarClient.listModels(endpoint: endpoint, key: key)) ?? []
            self?.detectedModels = names
            self?.isDetectingModels = false
        }
    }

    // MARK: Panel

    private final class KeyablePanel: OverlayPanel {
        override var canBecomeKey: Bool { true }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: 580, height: 120),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.title = "Vorssaint"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingController(rootView: AIBarView())
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            // Clicking away closes the bar, except while a command is running.
            guard let self else { return }
            let finderIsFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == AIBarFocusPolicy.finderBundleID
            guard AIBarFocusPolicy.closesOnResignKey(running: self.phase == .running,
                                                     attachedToFinder: self.tracker != nil && self.layout != .popup,
                                                     finderIsFront: finderIsFront) else { return }
            self.hide()
        }
        self.panel = panel
        return panel
    }

    /// The popup: under the given Finder window when there is one, otherwise a
    /// little above the middle of the screen the pointer is on.
    private func position(_ panel: NSPanel, dockedBelow window: NSRect?) {
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        // The popup is always its own width, whatever the strip's was a moment ago.
        let height = panel.contentViewController?.view.fittingSize.height ?? 120
        let size = NSSize(width: AIBarLayout.popupWidth, height: height)
        let frame = AIBarPlacement.popupFrame(window: window, size: size, screen: NSScreen.pointerVisibleFrame)
        panel.setFrame(frame, display: true)
    }

    /// The front Finder window in AppKit coordinates. Finder reports it from
    /// the top left of the primary display, so it is flipped here.
    private static func frontFinderWindowFrame() -> NSRect? {
        let result = AppleScriptRunner.run("tell application \"Finder\" to get bounds of front Finder window")
        guard result.ok else { return nil }
        let numbers = result.output.split(separator: ",").compactMap {
            Double($0.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard numbers.count == 4, let primary = NSScreen.screens.first?.frame.height else { return nil }
        let (left, top, right, bottom) = (numbers[0], numbers[1], numbers[2], numbers[3])
        guard right > left, bottom > top else { return nil }
        return NSRect(x: left, y: primary - bottom, width: right - left, height: bottom - top)
    }
}
