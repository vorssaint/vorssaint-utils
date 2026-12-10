// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import EventKit
import UserNotifications

/// One walk through every permission the app can use, so each system prompt
/// appears now rather than the first time a feature needs it. Prompts the
/// system can show come one at a time; the ones that only exist as a switch in
/// System Settings open that pane at the end, with a list of what is left.
extension Permissions {
    /// Launch with `--grant-permissions` to run the walk once at startup.
    static var launchRequestsEverything: Bool {
        CommandLine.arguments.contains("--grant-permissions")
    }

    /// Launch with `--dump-permissions` to write what is allowed to
    /// /tmp/vorssaint-permissions.txt, then quit. Never prompts, so it does not
    /// list protected folders: Full Disk Access reads as off unless the system's
    /// own database can be read.
    static var launchDumpsPermissions: Bool {
        CommandLine.arguments.contains("--dump-permissions")
    }

    func dumpPermissions() {
        refresh(listsProtectedFolders: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            DispatchQueue.global(qos: .userInitiated).async {
                let finder = Self.automationStatus(for: .finder)
                DispatchQueue.main.async {
                    let lines = [
                        "accessibility: \(self.accessibility)",
                        "screenRecording: \(self.screenRecording)",
                        "fullDiskAccess: \(self.fullDiskAccess)",
                        "microphone: \(self.microphone)",
                        "camera: \(self.camera)",
                        "notifications: \(self.notifications)",
                        "calendar: \(self.calendarAccess == .fullAccess ? "fullAccess" : "\(self.calendarAccess.map { String($0.rawValue) } ?? "unknown")")",
                        "automationFinder: \(finder)",
                    ]
                    try? lines.joined(separator: "\n").write(toFile: "/tmp/vorssaint-permissions.txt", atomically: true, encoding: .utf8)
                    NSApp.terminate(nil)
                }
            }
        }
    }

    func requestEverything() {
        guard !Self.walkingThroughPermissions else { return }
        Self.walkingThroughPermissions = true
        NSApp.activate(ignoringOtherApps: true)
        let steps: [(@escaping () -> Void) -> Void] = [
            { done in
                self.requestAccessibility()
                Self.awaitSettingsRoundTrip(until: { AXIsProcessTrusted() }, then: done)
            },
            { done in
                self.requestScreenRecording()
                Self.awaitSettingsRoundTrip(until: { CGPreflightScreenCaptureAccess() }, then: done)
            },
            { done in self.requestMicrophone { _ in done() } },
            { done in self.requestCamera(completion: done) },
            { done in self.requestCalendar(completion: done) },
            { done in
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
                    DispatchQueue.main.async(execute: done)
                }
            },
            { done in Self.touchProtectedFolders(then: done) },
            { done in Self.askAutomation(then: done) },
        ]
        runStep(0, of: steps)
    }

    /// Starts each step only after the previous one reports it is finished, so
    /// a slow reader never has later prompts queued behind the first.
    private func runStep(_ index: Int, of steps: [(@escaping () -> Void) -> Void]) {
        guard index < steps.count else {
            finishWalk()
            return
        }
        let step = steps[index]
        step { [weak self] in
            self?.runStep(index + 1, of: steps)
        }
    }

    /// Accessibility and Screen Recording give no completion: the answer is
    /// made in System Settings. Continue once access is on, or once the user
    /// has left this app and come back, or after a minute.
    private static func awaitSettingsRoundTrip(until granted: @escaping () -> Bool, then done: @escaping () -> Void) {
        let deadline = Date().addingTimeInterval(60)
        var leftApp = false
        func poll() {
            if !NSApp.isActive { leftApp = true }
            if granted() || (leftApp && NSApp.isActive) || Date() >= deadline {
                done()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: poll)
            }
        }
        poll()
    }

    private static var walkingThroughPermissions = false

    /// Reading these folders makes macOS ask for Files & Folders access.
    private static func touchProtectedFolders(then done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let home = NSHomeDirectory()
            for folder in ["Desktop", "Documents", "Downloads", "Library/Mobile Documents"] {
                _ = try? FileManager.default.contentsOfDirectory(atPath: (home as NSString).appendingPathComponent(folder))
            }
            for volume in (try? FileManager.default.contentsOfDirectory(atPath: "/Volumes")) ?? [] {
                _ = try? FileManager.default.contentsOfDirectory(atPath: "/Volumes/" + volume)
            }
            DispatchQueue.main.async(execute: done)
        }
    }

    /// Finder and System Events are always running, so they can be asked now.
    /// Music and Spotify are asked only if already open.
    private static func askAutomation(then done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var targets = ["com.apple.finder", "com.apple.systemevents"]
            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            targets += ["com.apple.Music", "com.spotify.client"].filter(running.contains)
            for target in targets { AppleScriptRunner.consentToAutomate(bundleID: target) }
            DispatchQueue.main.async(execute: done)
        }
    }

    private func finishWalk() {
        Self.walkingThroughPermissions = false
        refresh()
        var missing: [String] = []
        if !accessibility { missing.append("Accessibility") }
        if !screenRecording { missing.append("Screen Recording") }
        if !fullDiskAccess { missing.append("Full Disk Access") }
        if microphone != .granted { missing.append("Microphone") }
        if camera != .granted { missing.append("Camera") }
        if notifications != .granted { missing.append("Notifications") }
        if calendarAccess != .fullAccess { missing.append("Calendar") }

        // Full Disk Access, App Management and Audio Capture have no prompt:
        // they are switches in System Settings.
        let alert = NSAlert()
        alert.messageText = missing.isEmpty ? "Permissions are all set" : "Still to allow"
        alert.informativeText = (missing.isEmpty ? "" : missing.joined(separator: ", ") + ".\n\n")
            + "Full Disk Access, App Management and Audio Capture are switches in System Settings. "
            + "Turn Vorssaint on in each so every feature works."
        alert.addButton(withTitle: "Open Full Disk Access")
        alert.addButton(withTitle: "Open App Management")
        alert.addButton(withTitle: "Open Audio Capture")
        alert.addButton(withTitle: "Done")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: requestFullDiskAccess()
        case .alertSecondButtonReturn: openAppManagementSettings()
        case .alertThirdButtonReturn: openAudioCaptureSettings()
        default: break
        }
    }
}
