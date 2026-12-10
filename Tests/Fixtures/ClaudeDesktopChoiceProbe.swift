// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#if VORSSAINT_DEVELOPMENT
import AppKit
import ApplicationServices

/// Drives the production reader against the companion test app. The fixture
/// factory only resolves the private test bundle. This probe does not connect
/// to Claude Desktop or activate either application.
enum ClaudeDesktopChoiceProbe {
    private static let sessionID = "desktop/Chat/204c3d51-d035-45b0-9925-6df15f99b429"

    private struct Failure: Error { let message: String }

    static func run() -> Int32 {
        guard AXIsProcessTrusted() else {
            fputs("The Developer app needs its existing Accessibility grant for this GUI test.\n", stderr)
            return 2
        }
        let targets = NSRunningApplication.runningApplications(withBundleIdentifier: "com.vorssaint.tests.claude-desktop-form")
        guard targets.count == 1, let target = targets.first,
              NSWorkspace.shared.frontmostApplication?.processIdentifier != target.processIdentifier else {
            fputs("Expected exactly one background instance of the local fixture.\n", stderr)
            return 2
        }

        var snapshot: ClaudeDesktopSession?
        let client = ClaudeDesktopSessions.fixture(simulateLostReplies: true) { observed, complete in
            if let matching = observed.first(where: { $0.id == sessionID }) { snapshot = matching }
            else if complete { snapshot = nil }
        }
        defer { client.stop() }

        func awaitForm(_ question: String) throws -> ClaudeDesktopChoiceForm {
            try wait("actionable fixture form: " + question) { snapshot?.choiceForm?.question == question }
            guard let form = snapshot?.choiceForm else { throw Failure(message: "Missing choice form") }
            return form
        }

        // An acknowledgement from the companion avoids racing the OS hide
        // notification against the first press on a non-enumerable web area.
        func receiverDid(_ action: String) -> Bool {
            guard let file = target.bundleURL?.deletingLastPathComponent().appendingPathComponent("events.json"),
                  let bytes = try? Data(contentsOf: file),
                  let events = (try? JSONSerialization.jsonObject(with: bytes)) as? [[String: Any]] else { return false }
            return events.contains { $0["action"] as? String == action }
        }

        func respond(_ form: ClaudeDesktopChoiceForm, _ response: ClaudeDesktopFormResponse, stale: Bool = false,
                     pendingPageAllowed: Bool = false) throws {
            var result: ClaudeDesktopAnswerResult?
            let clipboardChanges = NSPasteboard.general.changeCount
            client.answer(sessionID: sessionID, form: form, response: response) { result = $0 }
            try wait("native choice confirmation") { result != nil }
            if case .custom = response, NSPasteboard.general.changeCount != clipboardChanges {
                throw Failure(message: "The clipboard changed during custom text delivery")
            }
            switch (result, stale) {
            case (.accepted?, false), (.unavailable?, true): break
            case (.awaitingNextPage?, false) where pendingPageAllowed: break
            default:
                throw Failure(message: "Unexpected delivery result: " + String(describing: result))
            }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier != target.processIdentifier else {
                throw Failure(message: "Background fixture became the frontmost app")
            }
        }

        do {
            let first = try awaitForm("Quel bootloader pour un hyperviseur PVE 9 en UEFI ?")
            guard first.options == ["systemd-boot", "GRUB", "UKI direct (EFI stub)", "Peu importe"],
                  !first.multiSelect, first.page == .init(number: 1, total: 7) else {
                throw Failure(message: "The fixture choices include navigation or have the wrong selection mode")
            }
            _ = target.hide()
            try wait("fixture to hide and omit its AX children") { target.isHidden && receiverDid("tree unavailable") }
            try respond(first, .choices(["systemd-boot"]), pendingPageAllowed: true)
            try wait("new numbered heading while answer controls are absent") {
                snapshot?.questionPage == .init(number: 2, total: 7)
                    && snapshot?.question == "Which test environment?" && snapshot?.choiceForm == nil
            }
            guard let directory = target.bundleURL?.deletingLastPathComponent() else { throw Failure(message: "Missing test receiver") }
            try Data().write(to: directory.appendingPathComponent("publish-choices"))
            let second = try awaitForm("Which test environment?")
            guard target.isHidden, second.page == .init(number: 2, total: 7), second.customText == "An earlier custom draft" else {
                throw Failure(message: "Expected page two with an existing Other draft before revealing the target")
            }
            try respond(first, .choices(["GRUB"]), stale: true)
            try Data().write(to: directory.appendingPathComponent("switch-conversation"))
            try wait("receiver window to switch conversations") { receiverDid("different conversation") }
            try respond(second, .choices(["Local"]), stale: true)
            try Data().write(to: directory.appendingPathComponent("restore-conversation"))
            try wait("restored conversation to publish a fresh question") {
                snapshot?.choiceForm?.question == second.question && snapshot?.choiceForm?.customText == "Restored native draft"
            }
            let restored = try awaitForm(second.question)
            try respond(restored, .choices(["Staging"]), pendingPageAllowed: true)
            let explicit = try awaitForm("Which test channel?")
            guard target.isHidden, explicit.selected.isEmpty else {
                throw Failure(message: "Expected hidden page three with an empty draft")
            }
            try Data().write(to: directory.appendingPathComponent("select-beta"))
            try wait("receiver-side draft to change") { receiverDid("native draft selected") }
            try respond(explicit, .choices(["Stable"]), stale: true)
            try respond(explicit, .choices(["Beta"]))
            let skippable = try awaitForm("Which test question can be skipped?")
            guard skippable.canSkip else { throw Failure(message: "Missing native Skip control") }
            try respond(skippable, .skip, pendingPageAllowed: true)
            let custom = try awaitForm("Which other test answer?")
            guard custom.allowsCustomAnswer, custom.canSkip, !custom.multiSelect, custom.selected == ["Tea"] else {
                throw Failure(message: "Expected a custom field with a previously selected choice")
            }
            let draft = "Autre réponse : été — test 🧪"
            let customResponse = ClaudeDesktopFormResponse.custom(choices: [], text: draft)
            var progress: [ClaudeDesktopAnswerResult] = []
            client.answer(sessionID: sessionID, form: custom, response: customResponse) { progress.append($0) }
            try wait("stalled Next to become actionable again") { progress.last == .retryable }
            guard progress.first == .awaitingNextPage, let persisted = snapshot?.choiceForm,
                  persisted.id == custom.id, persisted.customText == draft, persisted.selected.isEmpty, !persisted.canSkip else {
                throw Failure(message: "The pending draft was lost or its intermediate page was not re-enabled")
            }
            try respond(persisted, customResponse)
            let combined = try awaitForm("Which test colors also need a note?")
            guard combined.allowsCustomAnswer, combined.multiSelect else {
                throw Failure(message: "Missing multiple-choice custom field")
            }
            try respond(combined, .custom(choices: ["Red", "Green"], text: "Vert d’eau, s’il vous plaît"), pendingPageAllowed: true)
            let final = try awaitForm("Which final test colors?")
            guard final.multiSelect, final.options == ["Red", "Blue", "Green"] else {
                throw Failure(message: "The final multiple-choice form has the wrong selection mode")
            }
            var finalResult: ClaudeDesktopAnswerResult?
            client.answer(sessionID: sessionID, form: final, response: .choices(["Red", "Green"])) { finalResult = $0 }
            try wait("final send with missing acknowledgement") { finalResult != nil }
            guard finalResult == .unconfirmed, let pendingFinal = snapshot?.choiceForm, pendingFinal.id == final.id else {
                throw Failure(message: "Expected a locked final send while the original page was still present")
            }
            finalResult = nil
            client.answer(sessionID: sessionID, form: pendingFinal, response: .choices(["Red", "Green"])) { finalResult = $0 }
            try wait("duplicate final send rejection") { finalResult != nil }
            guard finalResult == .unconfirmed else { throw Failure(message: "Final submit became replayable") }
            try wait("completed form") { snapshot != nil && snapshot?.choiceForm == nil }
            guard target.isHidden else { throw Failure(message: "Fixture was revealed during delivery") }
            print("AX fixture: hidden choices, skip, custom answers, delayed page changes, stale request, and auto-advance OK")
            return 0
        } catch {
            fputs("AX fixture: \((error as? Failure)?.message ?? "unexpected error")\n", stderr)
            return 1
        }
    }

    static func runJump() -> Int32 {
        let uuid = "204c3d51-d035-45b0-9925-6df15f99b421"
        let chat = URL(string: "https://claude.ai/chat/" + uuid)!
        let cowork = URL(string: "https://claude.ai/cowork/local_" + uuid)!
        guard ClaudeDesktopSession(url: chat, title: "")?.chatLink?.absoluteString == "claude://claude.ai/chat/" + uuid,
              ClaudeDesktopSession(url: cowork, title: "")?.chatLink == nil else { return 2 }
        let fixtures = NSRunningApplication.runningApplications(withBundleIdentifier: "com.vorssaint.tests.claude-desktop-form")
        guard AXIsProcessTrusted(), fixtures.count == 1, let app = fixtures.first,
              let folder = app.bundleURL?.deletingLastPathComponent() else { return 2 }
        let target = "desktop/Chat/204c3d51-d035-45b0-9925-6df15f99b421"
        var seen = false
        let client = ClaudeDesktopSessions.fixture { sessions, _ in
            seen = sessions.contains { $0.id == target }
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
            try wait("two test conversations") { seen && focused("Session fixture 2") }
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

    static func runChromium(pid: pid_t, port: UInt16, mode: String) -> Int32 {
        guard AXIsProcessTrusted(), let target = NSRunningApplication(processIdentifier: pid),
              target.bundleIdentifier == "com.google.chrome.for.testing" else { return 2 }
        guard ["background", "occluded", "refresh"].contains(mode),
              let directory = ProcessInfo.processInfo.environment["VORSSAINT_CHROMIUM_FIXTURE"] else { return 2 }
        let fixtureDirectory = URL(fileURLWithPath: directory)
        func visibility() -> String? { try? String(contentsOf: fixtureDirectory.appendingPathComponent("visibility"), encoding: .utf8) }
        guard let originPID = ProcessInfo.processInfo.environment["VORSSAINT_FOCUS_FIXTURE_PID"].flatMap(Int32.init),
              let origin = NSRunningApplication(processIdentifier: originPID),
              origin.bundleIdentifier == "com.vorssaint.tests.claude-desktop-form" else { return 2 }
        func originHasFocus() -> Bool {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == originPID,
                  let window = ClaudeDesktopSessions.attribute(AXUIElementCreateApplication(originPID), "AXFocusedWindow"),
                  CFGetTypeID(window) == AXUIElementGetTypeID() else { return false }
            return ClaudeDesktopSessions.name(window as! AXUIElement) == "Vorssaint focus fixture"
        }

        var snapshot: ClaudeDesktopSession?
        let expectedID = "desktop/Chat/204c3d51-d035-4d06-9324-5940372abc09"
        guard let client = ClaudeDesktopSessions.chromiumFixture(pid: pid, port: port, report: { observed, _ in
            snapshot = observed.first { $0.id == expectedID }
        }) else { return 2 }
        defer { client.stop() }
        do {
            try wait("original test window active and key") { originHasFocus() }
            try wait("Chromium background form") { snapshot?.choiceForm?.page?.number == 1 }
            guard let first = snapshot?.choiceForm, first.allowsCustomAnswer,
                  first.question == "Which test bootloader?", first.customText == "existing draft", first.page?.hasNextPage == true else {
                throw Failure(message: "Chromium did not expose a custom input on the expected page")
            }
            if mode != "background" {
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
                // Chrome also owns thin menu surfaces on this display. Only
                // the fixture's content window can contain our 480×320 form.
                let bounds = windows.compactMap { info -> CGRect? in
                    guard info[kCGWindowOwnerPID as String] as? Int32 == pid,
                          info[kCGWindowLayer as String] as? Int == 0,
                          let frame = info[kCGWindowBounds as String] as? [String: Any],
                          let rect = CGRect(dictionaryRepresentation: frame as CFDictionary),
                          rect.width >= 400, rect.height >= 250 else { return nil }
                    return rect
                }
                guard let rect = bounds.first, let display = NSScreen.screens.first else {
                    throw Failure(message: "Cannot locate the synthetic Chromium window")
                }
                let cover = NSRect(x: rect.minX - 48, y: display.frame.maxY - rect.maxY - 48,
                                   width: rect.width + 96, height: rect.height + 96)
                try NSStringFromRect(cover).write(to: fixtureDirectory.appendingPathComponent("cover"), atomically: true, encoding: .utf8)
                try wait("fully occluded renderer") { visibility() == "hidden" }
            }
            var outcome: ClaudeDesktopAnswerResult?
            let answer = ClaudeDesktopFormResponse.custom(choices: [], text: "je dirais systemd")
            if mode == "refresh" {
                try wait("native page two in hidden DOM") {
                    FileManager.default.fileExists(atPath: fixtureDirectory.appendingPathComponent("renderer-advanced").path)
                }
                client.withVisibleQuestion(sessionID: expectedID, form: nil, response: nil) { outcome = $0 }
            } else {
                client.answer(sessionID: expectedID, form: first, response: answer) { outcome = $0 }
                try wait("background response or visible recovery action") {
                    snapshot?.choiceForm?.page?.number == 2 || outcome == .retryable || outcome == .unavailable
                }
                if mode == "occluded", snapshot?.choiceForm?.page?.number != 2 {
                    guard outcome == .retryable else {
                        throw Failure(message: "Expected a stalled draft, observed \(String(describing: outcome))")
                    }
                    guard originHasFocus() else { throw Failure(message: "Another window took focus before the test click") }
                    print("Observed a stale first page after sending the draft to the occluded renderer")
                    outcome = nil
                    client.withVisibleQuestion(sessionID: expectedID, form: first, response: answer) { outcome = $0 }
                }
            }
            try wait("page two and completed response") { outcome != nil && snapshot?.choiceForm?.page?.number == 2 }
            try wait("restore original key window") { originHasFocus() }
            print("Chromium confirmed page two and returned to the test window")
            return 0
        } catch {
            fputs("Chromium fixture: \((error as? Failure)?.message ?? "unexpected error")\n", stderr)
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
