// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreGraphics
import Foundation

final class AutoClickerService: ObservableObject {

    static let shared = AutoClickerService()

    private static let screenLockNotification = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlockNotification = Notification.Name("com.apple.screenIsUnlocked")

    @Published private(set) var isRunning: Bool = false
    @Published private(set) var clickCount: Int = 0
    @Published private(set) var currentMacroStepIndex: Int?
    @Published var macros: [AutoClickerMacro] = []
    @Published var selectedMacroId: UUID?

    private let hotkey = QuickToolHotkey(id: 90)
    private var globalEscapeMonitor: Any?
    private var localEscapeMonitor: Any?
    private let monitorLock = NSLock()
    private let sessionLock = NSLock()
    private var screenLocked: Bool
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private lazy var runner: AutoClickerRunner = {
        AutoClickerRunner(
            sessionActive: { [weak self] in
                self?.isSessionActiveForClicking() ?? false
            },
            clickExecutor: { point, warpCursor, button, clickCount in
                AutoClickerService.postClick(
                    at: point,
                    warpCursor: warpCursor,
                    button: button,
                    clickCount: clickCount
                )
            },
            onStateChange: { [weak self] state in
                guard let self else { return }
                self.isRunning = state.isRunning
                self.clickCount = state.clickCount
                self.currentMacroStepIndex = state.currentMacroStepIndex
                if !state.isRunning {
                    self.removeEscapeMonitors()
                }
            }
        )
    }()

    private init() {
        let initialSession = CGSessionCopyCurrentDictionary() as? [String: Any]
        self.screenLocked = KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: initialSession)
        loadMacros()
        observeSessionLifecycle()
    }

    deinit {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { workspaceCenter.removeObserver(observer) }
        let distributedCenter = DistributedNotificationCenter.default()
        for observer in distributedObservers { distributedCenter.removeObserver(observer) }
        removeEscapeMonitors()
    }

    // MARK: - Session Lifecycle

    private func observeSessionLifecycle() {
        SessionActivity.shared.onChange { [weak self] _ in
            self?.stop()
        }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            workspaceCenter.addObserver(
                forName: NSWorkspace.sessionDidResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.stop()
            },
            workspaceCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.stop()
            },
            workspaceCenter.addObserver(
                forName: NSWorkspace.screensDidSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.stop()
            },
        ]

        let distributedCenter = DistributedNotificationCenter.default()
        distributedObservers = [
            distributedCenter.addObserver(
                forName: Self.screenLockNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.sessionLock.withLock { self.screenLocked = true }
                self.stop()
            },
            distributedCenter.addObserver(
                forName: Self.screenUnlockNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.sessionLock.withLock { self.screenLocked = false }
            },
        ]
    }

    private func isSessionActiveForStart() -> Bool {
        let locked = sessionLock.withLock { screenLocked }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return AutoClickerSessionState.isSessionActive(
            sessionDictionary: session,
            consoleActive: SessionActivity.shared.isActive,
            screenLocked: locked
        )
    }

    private func isSessionActiveForClicking() -> Bool {
        let locked = sessionLock.withLock { screenLocked }
        return SessionActivity.shared.isActive && !locked
    }

    // MARK: - Macro Persistence & CRUD

    var selectedMacro: AutoClickerMacro? {
        guard let selectedMacroId else { return macros.first }
        return macros.first(where: { $0.id == selectedMacroId }) ?? macros.first
    }

    private func loadMacros() {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.autoClickerMacros) ?? ""
        macros = AutoClickerMacroStore.decode(raw)

        if let idString = UserDefaults.standard.string(forKey: DefaultsKey.autoClickerSelectedMacroId),
           let uuid = UUID(uuidString: idString),
           macros.contains(where: { $0.id == uuid }) {
            selectedMacroId = uuid
        } else {
            selectedMacroId = macros.first?.id
        }
    }

    private func saveMacros() {
        let encoded = AutoClickerMacroStore.encode(macros)
        UserDefaults.standard.set(encoded, forKey: DefaultsKey.autoClickerMacros)
        UserDefaults.standard.set(selectedMacroId?.uuidString ?? "", forKey: DefaultsKey.autoClickerSelectedMacroId)
    }

    @discardableResult
    func createMacro(name: String) -> AutoClickerMacro {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let macro = AutoClickerMacro(
            name: trimmed.isEmpty ? "Macro \(macros.count + 1)" : trimmed,
            steps: [],
            repeatCount: 1
        )
        macros.append(macro)
        selectedMacroId = macro.id
        saveMacros()
        return macro
    }

    func selectMacro(id: UUID) {
        guard macros.contains(where: { $0.id == id }) else { return }
        selectedMacroId = id
        saveMacros()
    }

    func updateMacro(_ updated: AutoClickerMacro) {
        guard let idx = macros.firstIndex(where: { $0.id == updated.id }) else { return }
        macros[idx] = updated
        saveMacros()
    }

    func deleteMacro(id: UUID) {
        macros.removeAll(where: { $0.id == id })
        if selectedMacroId == id {
            selectedMacroId = macros.first?.id
        }
        saveMacros()
    }

    func appendSteps(_ newSteps: [AutoClickerMacroStep], to macroId: UUID) {
        guard !newSteps.isEmpty,
              let idx = macros.firstIndex(where: { $0.id == macroId }) else { return }
        macros[idx].steps.append(contentsOf: newSteps)
        saveMacros()
    }

    func removeStep(stepId: UUID, from macroId: UUID) {
        guard let idx = macros.firstIndex(where: { $0.id == macroId }) else { return }
        macros[idx].steps.removeAll(where: { $0.id == stepId })
        saveMacros()
    }

    // MARK: - Preferences Sync

    func syncWithPreferences() {
        guard AppFeature.autoClicker.isAvailable else {
            stop()
            hotkey.unregister()
            return
        }

        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.autoClickerEnabled)
        guard enabled else {
            stop()
            hotkey.unregister()
            return
        }

        hotkey.onPress = { [weak self] in
            self?.toggle()
        }
        hotkey.sync(
            enabled: true,
            shortcut: GlobalShortcutRole.autoClicker.savedShortcut,
            storageKey: DefaultsKey.autoClickerShortcut
        )
    }

    // MARK: - Toggle

    func toggle() {
        if isRunning || runner.isRunning {
            stop()
        } else {
            start()
        }
    }

    // MARK: - Start / Stop

    func start() {
        if Thread.isMainThread {
            startInternal()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.startInternal()
            }
        }
    }

    private func startInternal() {
        guard !isRunning, !runner.isRunning else { return }
        guard isSessionActiveForStart() else { return }

        guard Permissions.shared.accessibility else {
            Permissions.shared.requestAccessibility()
            return
        }

        removeEscapeMonitors()

        let mode = AutoClickerMode(
            rawValue: UserDefaults.standard.string(forKey: DefaultsKey.autoClickerMode) ?? "single"
        ) ?? .single

        let started: Bool
        switch mode {
        case .single:
            let rawInterval = UserDefaults.standard.integer(forKey: DefaultsKey.autoClickerIntervalMs)
            let interval = AutoClickerCoordinates.clampedDelayMs(rawInterval == 0 ? 100 : rawInterval)
            let button = AutoClickerButton(
                rawValue: UserDefaults.standard.string(forKey: DefaultsKey.autoClickerButton) ?? "left"
            ) ?? .left
            let repeatLimit = UserDefaults.standard.integer(forKey: DefaultsKey.autoClickerRepeatLimit)
            let targetMode = AutoClickerTargetMode(
                rawValue: UserDefaults.standard.string(forKey: DefaultsKey.autoClickerTargetMode) ?? "cursor"
            ) ?? .cursor
            let fixedPoint = CGPoint(
                x: UserDefaults.standard.double(forKey: DefaultsKey.autoClickerTargetX),
                y: UserDefaults.standard.double(forKey: DefaultsKey.autoClickerTargetY)
            )
            started = runner.startSingle(
                intervalMs: interval,
                button: button,
                repeatLimit: repeatLimit,
                targetMode: targetMode,
                fixedPoint: fixedPoint
            )
        case .macro:
            guard let macro = selectedMacro, !macro.steps.isEmpty else { return }
            started = runner.startMacro(steps: macro.steps, repeatCount: macro.repeatCount)
        }

        if started && runner.isRunning {
            installEscapeMonitors()
        }
    }

    func stop() {
        removeEscapeMonitors()
        runner.stop()
    }

    // MARK: - Click Performance

    private static func postClick(
        at point: CGPoint,
        warpCursor: Bool,
        button: AutoClickerButton,
        clickCount: Int
    ) -> Bool {
        guard AutoClickerCoordinates.isValidPoint(point) else { return false }

        if warpCursor {
            CGWarpMouseCursorPosition(point)
        }

        guard let source = CGEventSource(stateID: .hidSystemState) else { return false }

        let count = max(1, min(clickCount, 2))
        for clickState in 1...count {
            guard let down = CGEvent(
                mouseEventSource: source,
                mouseType: button.cgEventTypeDown,
                mouseCursorPosition: point,
                mouseButton: button.cgMouseButton
            ) else { return false }

            guard let up = CGEvent(
                mouseEventSource: source,
                mouseType: button.cgEventTypeUp,
                mouseCursorPosition: point,
                mouseButton: button.cgMouseButton
            ) else { return false }

            down.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
            up.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))

            if button == .middle {
                down.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                up.setIntegerValueField(.mouseEventButtonNumber, value: 2)
            }

            down.post(tap: .cghidEventTap)
            usleep(5_000)
            up.post(tap: .cghidEventTap)
            if clickState < count {
                usleep(15_000)
            }
        }

        return true
    }

    // MARK: - Escape Monitors

    private func installEscapeMonitors() {
        removeEscapeMonitors()

        let globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                self?.stop()
            }
        }

        let localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                self?.stop()
            }
            return event
        }

        monitorLock.withLock {
            globalEscapeMonitor = globalMonitor
            localEscapeMonitor = localMonitor
        }
    }

    private func removeEscapeMonitors() {
        let (globalMonitor, localMonitor) = monitorLock.withLock { () -> (Any?, Any?) in
            let monitors = (globalEscapeMonitor, localEscapeMonitor)
            globalEscapeMonitor = nil
            localEscapeMonitor = nil
            return monitors
        }

        let remove = {
            if let globalMonitor {
                NSEvent.removeMonitor(globalMonitor)
            }
            if let localMonitor {
                NSEvent.removeMonitor(localMonitor)
            }
        }

        if Thread.isMainThread {
            remove()
        } else {
            DispatchQueue.main.async(execute: remove)
        }
    }
}
