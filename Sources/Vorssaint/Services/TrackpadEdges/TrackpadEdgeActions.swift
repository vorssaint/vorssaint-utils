// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Runs what a section's double tap was given. Main thread only.
enum TrackpadEdgeActions {
    static func run(_ action: TrackpadSectionAction, display: TrackpadLevelDisplay) {
        guard action.isRunnable else { return }
        switch action.kind {
        case .none: break
        case .mute: TrackpadEdgeTarget.toggleMute(display: display)
        case .playPause: press(.playPause)
        case .missionControl: overview([])
        // The argument the Dock's own Show Desktop passes.
        case .showDesktop: overview(["1"])
        case .controlCenter: openControlCenter()
        case .macShortcut:
            launch("/usr/bin/shortcuts", ["run", action.payload.trimmingCharacters(in: .whitespacesAndNewlines)])
        case .command: launch("/bin/zsh", ["-lc", action.payload])
        case .timer: TrackpadEdgeTimer.shared.toggle(minutes: action.minutes)
        case .item:
            guard let item = item(in: action) else { NSSound.beep(); return }
            RadialMenuService.shared.perform(item)
        }
    }

    static func item(in action: TrackpadSectionAction) -> RadialMenuItem? {
        guard action.kind == .item, let data = action.item,
              let item = try? JSONDecoder().decode(RadialMenuItem.self, from: data),
              item.kind != .submenu, RadialMenuSupport.isValidPayload(item) else { return nil }
        return item
    }

    static func changeTrack(forward: Bool) { press(forward ? .nextTrack : .previousTrack) }

    /// Globe-C, the system's own shortcut. It opens and closes it, in full
    /// screen as well. The Globe key has to go down as a key of its own: the
    /// system ignores a C that only carries its flag.
    static func openControlCenter() {
        guard AXIsProcessTrusted() else { Permissions.shared.requestAccessibility(); return }
        let source = CGEventSource(stateID: .hidSystemState)
        let globe: CGKeyCode = 63
        let c: CGKeyCode = 8
        for (key, down, flags) in [(globe, true, CGEventFlags.maskSecondaryFn), (c, true, .maskSecondaryFn),
                                   (c, false, .maskSecondaryFn), (globe, false, [])] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func press(_ key: RadialMenuMediaKey) {
        RadialMenuService.shared.perform(RadialMenuItem(kind: .media, payload: key.rawValue))
    }

    /// Opened by the system: macOS kills it when an app runs it directly.
    private static func overview(_ arguments: [String]) {
        launch("/usr/bin/open", ["-b", "com.apple.exposelauncher", "--args"] + arguments)
    }

    /// The person's own command may run for as long as it likes, so nothing
    /// waits for it. Only a failure says anything.
    private static func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { finished in
            if finished.terminationStatus != 0 { DispatchQueue.main.async { NSSound.beep() } }
        }
        do { try process.run() } catch { NSSound.beep() }
    }
}

/// The timer a section starts, and cancels with the next double tap. The
/// Dynamic Island's own timer does the job wherever it is on.
final class TrackpadEdgeTimer {
    static let shared = TrackpadEdgeTimer()

    private var countdown: DispatchSourceTimer?
    private var alarm: NonModalAlert?
    private let ringer = NotchTimerAlert()

    private init() {}

    func toggle(minutes: Int) {
        let text = FeatureStrings.trackpadEdges(L10n.shared.language)
        let length = Self.length(minutes)
        if let alarm {
            alarm.dismiss(with: .alertFirstButtonReturn)
        } else if countdown != nil {
            cancel()
            QuickToolHUD.show(icon: "timer", message: text.timerCancelled)
        } else if NotchTimerSupport.isEnabled() {
            let timer = NotchTimerService.shared
            if !timer.session.hasSession {
                timer.start(mode: .timer, minutes: minutes)
                QuickToolHUD.show(icon: "timer", message: length)
            } else if timer.session.mode == .timer {
                timer.cancel()
            } else {
                // A stopwatch or a pomodoro is not this section's to end.
                NSSound.beep()
            }
        } else {
            // The wall clock keeps going while the Mac sleeps.
            let source = DispatchSource.makeTimerSource(queue: .main)
            source.schedule(wallDeadline: .now() + .seconds(minutes * 60))
            source.setEventHandler { [weak self] in self?.finish(length) }
            source.resume()
            countdown = source
            QuickToolHUD.show(icon: "timer", message: length)
        }
    }

    func cancel() {
        countdown?.cancel()
        countdown = nil
        ringer.stop()
    }

    private func finish(_ length: String) {
        countdown?.cancel()
        countdown = nil
        ringer.start(enabled: true)
        let alert = NSAlert()
        alert.messageText = FeatureStrings.notchActivities(L10n.shared.language).finished
        alert.informativeText = length
        alarm = NonModalAlert.present(alert) { [weak self] _ in
            self?.ringer.stop()
            self?.alarm = nil
        }
    }

    static func length(_ minutes: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .short
        formatter.allowedUnits = [.hour, .minute]
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: L10n.shared.language.rawValue)
        formatter.calendar = calendar
        return formatter.string(from: TimeInterval(minutes * 60)) ?? "\(minutes)"
    }
}
