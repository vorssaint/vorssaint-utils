// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#if VORSSAINT_DEVELOPMENT
import AppKit
import ApplicationServices

/// Exercise discovery and focus against the two windows of the local test app.
enum ClaudeDesktopJumpProbe {
    private struct Failure: Error { let message: String }

    static func run() -> Int32 {
        let uuid = "204c3d51-d035-45b0-9925-6df15f99b421"
        let chat = URL(string: "https://claude.ai/chat/" + uuid)!
        let cowork = URL(string: "https://claude.ai/cowork/local_" + uuid)!
        guard ClaudeDesktopSession(url: chat, title: "")?.chatLink?.absoluteString == "claude://claude.ai/chat/" + uuid,
              ClaudeDesktopSession(url: cowork, title: "")?.chatLink == nil else { return 2 }
        let fixtures = NSRunningApplication.runningApplications(withBundleIdentifier: "com.vorssaint.tests.claude-desktop-jump")
        guard AXIsProcessTrusted(), fixtures.count == 1, let app = fixtures.first,
              let folder = app.bundleURL?.deletingLastPathComponent() else { return 2 }
        let target = "desktop/Chat/204c3d51-d035-45b0-9925-6df15f99b421"
        var statesObserved = false
        let client = ClaudeDesktopSessions.fixture { sessions, _ in
            statesObserved = sessions.contains { $0.id == target && $0.waitingForInput }
                && sessions.contains { $0.id != target && $0.working }
        }
        defer { client.stop() }
        func focused(_ title: String) -> Bool {
            let root = AXUIElementCreateApplication(app.processIdentifier)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  let value = ClaudeDesktopSessions.attribute(root, kAXFocusedWindowAttribute as String),
                  CFGetTypeID(value) == AXUIElementGetTypeID() else { return false }
            return ClaudeDesktopSessions.name(value as! AXUIElement) == title
        }
        do {
            try wait("waiting and working test conversations") { statesObserved && focused("Session fixture 2") }
            var result: Bool?
            client.focus(target) { result = $0 }
            try wait("jump to first session") { result != nil }
            guard result == true, focused("Session fixture 1") else { throw Failure(message: "Wrong session after Jump") }
            try Data().write(to: folder.appendingPathComponent("switch"))
            try wait("replace the first conversation") {
                FileManager.default.fileExists(atPath: folder.appendingPathComponent("switched").path) && focused("Session fixture 2")
            }
            result = nil
            client.focus(target) { result = $0 }
            try wait("reject the obsolete conversation") { result != nil }
            guard result == false, focused("Session fixture 2") else { throw Failure(message: "Jump followed an obsolete window") }
            print("SESSION JUMP OK")
            return 0
        } catch {
            fputs("Jump fixture: \((error as? Failure)?.message ?? "fixture error")\n", stderr)
            return 1
        }
    }

    private static func wait(_ label: String, until condition: () -> Bool) throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 14
        while !condition() {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw Failure(message: "Timed out waiting for " + label) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }
}
#endif
