// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Shows every keyboard shortcut of the app in front while the chosen
/// modifiers are held on their own, and puts the list away on release.
///
/// Modifier changes are the only events observed at rest. Whether a key or the
/// mouse was used during the hold comes from the system's event counters, so
/// what is typed never passes through here.
final class CheatSheetService {
    static let shared = CheatSheetService()

    private static let interruptions: [CGEventType] = [
        .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
    ]

    private var modifierMonitors: [Any] = []
    private var clickMonitor: Any?
    private var hold = CheatSheetHold()
    private var delayTimer: Timer?
    private var watchTimer: Timer?
    private var inputAtStart: [UInt32] = []
    private var target: NSRunningApplication?
    private var reading: Reading?
    private var commands: [Int: AXUIElement] = [:]
    private let panel = CheatSheetPanel()
    private let queue = DispatchQueue(label: "com.vorssaint.cheat-sheet", qos: .userInitiated)

    /// Lets the walk on the background queue notice that nobody waits for it.
    private final class Reading {
        private let lock = NSLock()
        private var cancelled = false
        var isCancelled: Bool { lock.withLock { cancelled } }
        func cancel() { lock.withLock { cancelled = true } }
    }

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    func syncWithPreferences() {
        let wanted = AppFeature.shortcutCheatSheet.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.cheatSheetEnabled)
        if SessionActivitySupport.tapShouldRun(featureWanted: wanted,
                                               accessibilityGranted: AXIsProcessTrusted(),
                                               sessionIsActive: SessionActivity.shared.isActive) {
            start()
        } else {
            suspend()
        }
    }

    func suspend() {
        dismiss()
        hold = CheatSheetHold()
        modifierMonitors.forEach(NSEvent.removeMonitor)
        modifierMonitors = []
    }

    private func start() {
        guard modifierMonitors.isEmpty else { return }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            self?.modifiersChanged(event.modifierFlags)
        }) { modifierMonitors.append(monitor) }
        // Settings and other panels of this app: a hold has to end there too.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            self?.modifiersChanged(event.modifierFlags)
            return event
        }) { modifierMonitors.append(monitor) }
    }

    // MARK: - Holding

    private func modifiersChanged(_ flags: NSEvent.ModifierFlags) {
        let before = hold.phase
        let trigger = CheatSheetTrigger.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.cheatSheetTrigger))
        hold.update(Self.modifiers(flags), trigger: trigger.modifiers)
        guard hold.phase != before else { return }
        if hold.phase == .holding {
            beginHold()
        } else {
            dismiss()
        }
    }

    private func beginHold() {
        dismiss()
        // Modifiers pressed during a drag belong to the drag.
        guard NSEvent.pressedMouseButtons == 0 else {
            hold.spend()
            return
        }
        inputAtStart = Self.inputCounts()
        let delay = CheatSheetSupport.sanitizedDelay(
            UserDefaults.standard.double(forKey: DefaultsKey.cheatSheetDelayMs))
        let timer = Timer(timeInterval: delay / 1_000, repeats: false) { [weak self] _ in
            self?.delayElapsed()
        }
        RunLoop.main.add(timer, forMode: .common)
        delayTimer = timer
    }

    private func delayElapsed() {
        delayTimer = nil
        // Reading this app's own menus from a background thread would run
        // AppKit there, so its windows have no cheat sheet.
        guard hold.phase == .holding, Self.inputCounts() == inputAtStart,
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid() else {
            hold.spend()
            return
        }
        target = app
        let reading = Reading()
        self.reading = reading
        startWatching()
        let pid = app.processIdentifier
        queue.async { [weak self] in
            let result = CheatSheetMenuReader.read(pid: pid, isCancelled: { reading.isCancelled })
            DispatchQueue.main.async {
                guard let self, self.reading === reading, !reading.isCancelled else { return }
                self.show(result, for: app)
            }
        }
    }

    /// A release can slip past the monitors, for example while a secure field
    /// has the keyboard, and a key press is never observed. Both are read here,
    /// only for as long as the list is up or on its way.
    private func startWatching() {
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.watch() }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
    }

    private func watch() {
        modifiersChanged(NSEvent.ModifierFlags(
            rawValue: UInt(CGEventSource.flagsState(.combinedSessionState).rawValue)))
        guard hold.phase == .holding else { return }
        // Once the list is up, the mouse may scroll it or pick from it.
        let input = Self.inputCounts()
        let interrupted = panel.isVisible ? input.first != inputAtStart.first : input != inputAtStart
        if interrupted || NSWorkspace.shared.frontmostApplication != target {
            hold.spend()
            dismiss()
        }
    }

    private func show(_ result: CheatSheetMenuReader.Result, for app: NSRunningApplication) {
        // The keys may have come up since the last look.
        watch()
        guard hold.phase == .holding, reading != nil else { return }
        commands = result.commands
        panel.show(groups: result.groups, app: app) { [weak self] in self?.run($0) }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                self?.hold.spend()
                self?.dismiss()
            }
    }

    private func run(_ item: CheatSheetItem) {
        guard let command = commands[item.id] else { return }
        hold.spend()
        dismiss()
        // A command that opens a dialog can keep the call waiting.
        queue.async { CheatSheetMenuReader.press(command) }
    }

    private func dismiss() {
        delayTimer?.invalidate()
        delayTimer = nil
        watchTimer?.invalidate()
        watchTimer = nil
        reading?.cancel()
        reading = nil
        target = nil
        commands = [:]
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        panel.hide()
    }

    private static func inputCounts() -> [UInt32] {
        interruptions.map { CGEventSource.counterForEventType(.hidSystemState, eventType: $0) }
    }

    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> CheatSheetModifiers {
        var held: CheatSheetModifiers = []
        if flags.contains(.command) { held.insert(.command) }
        if flags.contains(.option) { held.insert(.option) }
        if flags.contains(.control) { held.insert(.control) }
        if flags.contains(.shift) { held.insert(.shift) }
        if flags.contains(.function) { held.insert(.function) }
        return held
    }
}
