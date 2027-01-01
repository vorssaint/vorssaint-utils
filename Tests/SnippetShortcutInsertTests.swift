// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Runs the production snippet insertion choice against recorded effects.
/// No synthetic keys reach the system and preferences live in a disposable
/// domain. The real TransientPaste checks its own modifier wait and clipboard
/// restoration in TransientPasteTests.
enum SnippetShortcutInsertTests {
    enum UserDefaults {
        static var standard = Foundation.UserDefaults.standard
    }

    enum CGEventSource {
        static var held: CGEventFlags = []
        static func flagsState(_ state: CGEventSourceStateID) -> CGEventFlags { held }
    }

    final class NSRunningApplication {
        let processIdentifier: pid_t
        var isTerminated = false

        init(processIdentifier: pid_t) {
            self.processIdentifier = processIdentifier
        }
    }

    enum NSWorkspace {
        static let shared = Workspace()

        final class Workspace {
            var frontmostApplication: NSRunningApplication?
        }
    }

    final class Permissions {
        static let shared = Permissions()
        var accessibility = true
        var requests = 0
        func requestAccessibility() { requests += 1 }
    }

    struct CommandBarFeatureStrings {
        let kindSnippet = "Snippet"
    }

    enum AppFeature {
        struct Feature {
            var isAvailable = true
        }

        static var textSnippets = Feature()
        static var commandBar = Feature()
    }

    struct CommandBarEntry {
        enum Icon { case symbol(String) }
        enum Trouble { case needsPermission }

        let id: String
        let title: String
        let subtitle: String
        let keywords: String
        let icon: Icon
        let trouble: Trouble?
        let shortcutRun: (() -> Void)?
        let run: (Int?) -> Void

        init(id: String, title: String, subtitle: String, keywords: String, icon: Icon,
             trouble: Trouble? = nil, shortcutRun: (() -> Void)? = nil,
             run: @escaping (Int?) -> Void) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.keywords = keywords
            self.icon = icon
            self.trouble = trouble
            self.shortcutRun = shortcutRun
            self.run = run
        }
    }

    final class SnippetLibraryService {
        static let shared = SnippetLibraryService()

        struct Call {
            let snippet: TextSnippet
            let fromShortcut: Bool
        }

        var calls: [Call] = []

        func insert(_ snippet: TextSnippet, fromShortcut: Bool = false) {
            calls.append(Call(snippet: snippet, fromShortcut: fromShortcut))
        }
    }

    final class CommandBarService {
        static let shared = CommandBarService()
        var releaseResult = false
        var releases = 0
        var restores = 0

        func reset() {
            releaseResult = false
            releases = 0
            restores = 0
        }

        func releaseRowShortcutForStandardPaste() -> Bool {
            releases += 1
            return releaseResult
        }

        func restoreRowShortcutAfterStandardPaste() {
            restores += 1
        }
    }

    final class QuickToolHotkey {
        var isRegistered = true
        var unregisters = 0
        func unregister() {
            unregisters += 1
            isRegistered = false
        }
    }

    enum NSSound {
        static var beeps = 0
        static func beep() { beeps += 1 }
    }

    final class PastePlainService {
        static let shared = PastePlainService()
        var standardPaste = false
        var releases = 0
        var syncs = 0

        func reset() {
            standardPaste = false
            releases = 0
            syncs = 0
        }

        func releaseForStandardPaste() -> Bool {
            releases += 1
            return standardPaste
        }

        func syncWithPreferences() { syncs += 1 }
    }

    enum TextSnippetService {
        struct Expansion: Equatable {
            let text: String
            let deleteCount: Int
            let typedTrigger: String
            let trailingKeyCode: CGKeyCode?
        }

        static var expansions: [Expansion] = []

        @discardableResult
        static func postExpansion(deleteCount: Int,
                                  typedTrigger: String,
                                  text: String,
                                  trailingKeyCode: CGKeyCode?,
                                  trailingFlags: CGEventFlags) -> Bool {
            expansions.append(Expansion(text: text, deleteCount: deleteCount,
                                        typedTrigger: typedTrigger,
                                        trailingKeyCode: trailingKeyCode))
            return true
        }
    }

    final class TransientPaste {
        static let shared = TransientPaste()

        struct Call {
            let text: String
            let waitForModifiersRelease: Bool
        }

        var calls: [Call] = []
        var startResult = true
        var simulateFailure = false
        var beforePrepare: (() -> Void)?
        var prepareCalls = 0
        var willPostCalls = 0
        var didPostCalls = 0
        var didFailCalls = 0

        func reset() {
            calls = []
            startResult = true
            simulateFailure = false
            beforePrepare = nil
            prepareCalls = 0
            willPostCalls = 0
            didPostCalls = 0
            didFailCalls = 0
        }

        func paste(_ text: String,
                   admit: () -> Bool = { true },
                   prepareShortcut: (() -> Bool)? = nil,
                   willPostShortcut: (() -> Void)? = nil,
                   didPostShortcut: (() -> Void)? = nil,
                   didFail: (() -> Void)? = nil,
                   waitForModifiersRelease: Bool = true) -> Bool {
            calls.append(Call(text: text, waitForModifiersRelease: waitForModifiersRelease))
            guard startResult, admit() else { return false }
            beforePrepare?()
            prepareCalls += 1
            if let prepareShortcut, !prepareShortcut() { return true }
            if simulateFailure {
                didFailCalls += 1
                didFail?()
                return true
            }
            willPostCalls += 1
            willPostShortcut?()
            didPostCalls += 1
            didPostShortcut?()
            return true
        }
    }

    class Fixture {
        var promptedForAccessibility = false
        var accessibility = true
        var secureInput = false
        var hideCount = 0
        func hide() { hideCount += 1 }
        func AXIsProcessTrusted() -> Bool { accessibility }
        func IsSecureEventInputEnabled() -> Bool { secureInput }
    }

    private static func pump(until condition: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 3)
        while !condition(), Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
        }
    }

    static func run(_ suite: TestSuite) {
        let domain = "vorss.tests.snippet-shortcut.\(UUID().uuidString)"
        guard let defaults = Foundation.UserDefaults(suiteName: domain) else {
            suite.expect(false, "snippet shortcut preference suite can be created")
            return
        }
        let previous = UserDefaults.standard
        UserDefaults.standard = defaults
        defer {
            UserDefaults.standard = previous
            defaults.removePersistentDomain(forName: domain)
            NSWorkspace.shared.frontmostApplication = nil
            CGEventSource.held = []
            TransientPaste.shared.reset()
            PastePlainService.shared.reset()
            CommandBarService.shared.reset()
            TextSnippetService.expansions = []
            NSSound.beeps = 0
            Permissions.shared.requests = 0
        }

        func reset(immediate: Bool, held: CGEventFlags = []) -> Host {
            defaults.set(immediate, forKey: DefaultsKey.snippetImmediateShortcutInsert)
            let host = Host()
            NSWorkspace.shared.frontmostApplication = NSRunningApplication(
                processIdentifier: ProcessInfo.processInfo.processIdentifier + 1)
            CGEventSource.held = held
            TransientPaste.shared.reset()
            PastePlainService.shared.reset()
            CommandBarService.shared.reset()
            TextSnippetService.expansions = []
            NSSound.beeps = 0
            Permissions.shared.requests = 0
            Permissions.shared.accessibility = true
            AppFeature.textSnippets = AppFeature.Feature()
            AppFeature.commandBar = AppFeature.Feature()
            SnippetLibraryService.shared.calls = []
            return host
        }

        let snippet = TextSnippet(name: "Email", trigger: ";em",
                                  replacement: "me@example.com", expansion: .afterDelimiter)

        // Default behaviour is unchanged: opt-in off waits for the shortcut
        // modifiers before typing, even when the row was invoked by a shortcut.
        var host = reset(immediate: false, held: [.maskCommand, .maskShift])
        host.insert(snippet, fromShortcut: true)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        suite.expect(TransientPaste.shared.calls.isEmpty && TextSnippetService.expansions.isEmpty,
                     "the default shortcut path does not paste or type while modifiers are held")
        CGEventSource.held = []
        pump { TextSnippetService.expansions.count == 1 }
        suite.expect(TextSnippetService.expansions.first?.text == "me@example.com"
                     && TextSnippetService.expansions.first?.deleteCount == 0
                     && TransientPaste.shared.calls.isEmpty,
                     "the default shortcut path types the snippet after the modifiers are released")

        // The opt-in only applies when a shortcut invoked the snippet; picking
        // it from the menu keeps the existing typed path.
        host = reset(immediate: true, held: [.maskCommand])
        host.insert(snippet)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        suite.expect(TransientPaste.shared.calls.isEmpty && TextSnippetService.expansions.isEmpty,
                     "opt-in insertion does not change a snippet picked without its shortcut")
        CGEventSource.held = []
        pump { TextSnippetService.expansions.count == 1 }
        suite.expect(TextSnippetService.expansions.first?.text == "me@example.com",
                     "a snippet picked without its shortcut still types after the modifiers come up")

        // Opt-in shortcut path pastes immediately while the shortcut keys are
        // still held, releasing a Cmd-V plain-text paste shortcut around it.
        host = reset(immediate: true, held: [.maskCommand, .maskShift])
        PastePlainService.shared.standardPaste = true
        CommandBarService.shared.releaseResult = true
        host.insert(snippet, fromShortcut: true)
        suite.expect(TransientPaste.shared.calls.count == 1
                     && TransientPaste.shared.calls.first?.text == "me@example.com"
                     && TransientPaste.shared.calls.first?.waitForModifiersRelease == false
                     && CGEventSource.held == [.maskCommand, .maskShift]
                     && TransientPaste.shared.prepareCalls == 1
                     && TransientPaste.shared.willPostCalls == 1
                     && TransientPaste.shared.didPostCalls == 1
                     && PastePlainService.shared.releases == 1 && PastePlainService.shared.syncs == 1
                     && CommandBarService.shared.releases == 1 && CommandBarService.shared.restores == 1
                     && TextSnippetService.expansions.isEmpty
                     && host.hideCount == 1,
                     "the opt-in shortcut path pastes immediately while modifiers are still held")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        suite.expect(TextSnippetService.expansions.isEmpty && TransientPaste.shared.calls.count == 1,
                     "the immediate path does not also schedule the delayed typed path")

        // Repeated shortcut invocations each ask the paste path immediately.
        host = reset(immediate: true, held: [.maskCommand])
        host.insert(snippet, fromShortcut: true)
        host.insert(snippet, fromShortcut: true)
        suite.expect(TransientPaste.shared.calls.count == 2
                     && TransientPaste.shared.calls.allSatisfy { !$0.waitForModifiersRelease }
                     && TextSnippetService.expansions.isEmpty,
                     "repeated shortcut invocations each take the immediate paste path")

        // A destination that changes before Command-V goes out cancels the
        // immediate paste audibly instead of typing into the other app.
        host = reset(immediate: true, held: [.maskCommand])
        let targetPID = NSWorkspace.shared.frontmostApplication!.processIdentifier
        TransientPaste.shared.beforePrepare = {
            NSWorkspace.shared.frontmostApplication = NSRunningApplication(processIdentifier: targetPID + 1)
        }
        host.insert(snippet, fromShortcut: true)
        suite.expect(TransientPaste.shared.prepareCalls == 1
                     && TransientPaste.shared.willPostCalls == 0
                     && TransientPaste.shared.didPostCalls == 0
                     && NSSound.beeps == 1
                     && TextSnippetService.expansions.isEmpty,
                     "a changed destination cancels the immediate paste audibly without typing elsewhere")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        suite.expect(TextSnippetService.expansions.isEmpty && TransientPaste.shared.calls.count == 1,
                     "a cancelled immediate paste never falls back to typing in another app")

        // Secure input stops the immediate paste before it starts.
        host = reset(immediate: true, held: [.maskCommand])
        host.secureInput = true
        host.insert(snippet, fromShortcut: true)
        suite.expect(TransientPaste.shared.calls.isEmpty && NSSound.beeps == 1
                     && TextSnippetService.expansions.isEmpty,
                     "secure input refuses the immediate shortcut paste before touching the clipboard")

        // Secure input turning on during the async clipboard lane also cancels
        // the paste and beeps instead of pasting into a password field.
        host = reset(immediate: true, held: [.maskCommand])
        TransientPaste.shared.beforePrepare = { host.secureInput = true }
        host.insert(snippet, fromShortcut: true)
        suite.expect(TransientPaste.shared.prepareCalls == 1
                     && TransientPaste.shared.willPostCalls == 0
                     && TransientPaste.shared.didPostCalls == 0
                     && NSSound.beeps == 1
                     && TextSnippetService.expansions.isEmpty,
                     "secure input before Command-V cancels the immediate paste audibly")

        // Once the paste has started, a failure reports it and does not replay
        // the snippet as typed text somewhere else.
        host = reset(immediate: true, held: [.maskCommand])
        TransientPaste.shared.simulateFailure = true
        host.insert(snippet, fromShortcut: true)
        suite.expect(TransientPaste.shared.didFailCalls == 1 && NSSound.beeps == 1
                     && TextSnippetService.expansions.isEmpty,
                     "a failing immediate paste beeps and does not fall back to typing")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        suite.expect(TextSnippetService.expansions.isEmpty,
                     "a failed immediate paste stays silent on the typed path")

        // A busy paste path refuses before taking the clipboard; the snippet
        // keeps its legacy path so the shortcut never silently loses the insert.
        host = reset(immediate: true, held: [.maskCommand])
        TransientPaste.shared.startResult = false
        host.insert(snippet, fromShortcut: true)
        suite.expect(TransientPaste.shared.calls.count == 1
                     && TransientPaste.shared.calls.first?.waitForModifiersRelease == false
                     && TextSnippetService.expansions.isEmpty,
                     "a busy paste path declines the immediate insert")
        CGEventSource.held = []
        pump { TextSnippetService.expansions.count == 1 }
        suite.expect(TextSnippetService.expansions.first?.text == "me@example.com",
                     "a declined immediate insert still reaches the legacy typed path")

        // Accessibility refusal still follows the existing prompt-then-beep path.
        host = reset(immediate: true, held: [.maskCommand])
        host.accessibility = false
        host.insert(snippet, fromShortcut: true)
        suite.expect(Permissions.shared.requests == 1 && NSSound.beeps == 0
                     && TransientPaste.shared.calls.isEmpty
                     && TextSnippetService.expansions.isEmpty,
                     "a first shortcut without Accessibility asks once instead of pasting")
        host.insert(snippet, fromShortcut: true)
        suite.expect(Permissions.shared.requests == 1 && NSSound.beeps == 1
                     && TransientPaste.shared.calls.isEmpty,
                     "later shortcuts without Accessibility beep without prompting again")

        // The catalog's snippet row hands its own global shortcut down as such,
        // while choosing the same row from the bar keeps the ordinary path.
        defaults.set(TextSnippetSupport.encode([snippet]), forKey: DefaultsKey.textSnippets)
        let rows = Catalog.snippetEntries(CommandBarFeatureStrings())
        suite.expect(rows.count == 1 && rows.first?.id.hasPrefix("snippet.") == true
                     && rows.first?.title == "Email",
                     "an enabled named snippet becomes a command bar row")
        rows.first?.shortcutRun?()
        rows.first?.run(nil)
        suite.expect(SnippetLibraryService.shared.calls.count == 2
                     && SnippetLibraryService.shared.calls[0].snippet == snippet
                     && SnippetLibraryService.shared.calls[0].fromShortcut
                     && SnippetLibraryService.shared.calls[1].snippet == snippet
                     && !SnippetLibraryService.shared.calls[1].fromShortcut,
                     "a snippet row shortcut is marked as shortcut-triggered while a bar choice is not")
        defaults.removeObject(forKey: DefaultsKey.textSnippets)

        // A row bound to the standard paste command must not catch the
        // synthesized Command-V again: release its hotkey around the paste
        // and restore it after the key has gone out.
        let pasteHotkeyHost = CommandBarHotkeyHost()
        let pasteShortcut = GlobalShortcut(keyCode: Int64(GlobalShortcut.pasteKeyCode),
                                           modifiers: [.command])
        let pasteRowHotkey = QuickToolHotkey()
        pasteHotkeyHost.rowShortcuts = ["snippet.row": pasteShortcut]
        pasteHotkeyHost.rowHotkeys = ["snippet.row": pasteRowHotkey]
        suite.expect(pasteHotkeyHost.releaseRowShortcutForStandardPaste()
                     && pasteRowHotkey.unregisters == 1 && !pasteRowHotkey.isRegistered
                     && pasteHotkeyHost.releasedStandardPasteRowKey == "snippet.row",
                     "a Command Bar row bound to Command-V releases its hotkey around a synthesized paste")
        suite.expect(!pasteHotkeyHost.releaseRowShortcutForStandardPaste()
                     && pasteRowHotkey.unregisters == 1,
                     "releasing an already released row hotkey does nothing")
        pasteHotkeyHost.restoreRowShortcutAfterStandardPaste()
        suite.expect(pasteHotkeyHost.syncCount == 1 && pasteRowHotkey.isRegistered
                     && pasteHotkeyHost.releasedStandardPasteRowKey == nil,
                     "restoring after a synthesized paste re-registers the released row hotkey")
        pasteHotkeyHost.restoreRowShortcutAfterStandardPaste()
        suite.expect(pasteHotkeyHost.syncCount == 1,
                     "restoring without a release does not resync row hotkeys")
        let otherHotkey = QuickToolHotkey()
        pasteHotkeyHost.rowShortcuts = ["snippet.other": GlobalShortcut(keyCode: Int64(kVK_ANSI_L),
                                                                         modifiers: [.command, .shift])]
        pasteHotkeyHost.rowHotkeys = ["snippet.other": otherHotkey]
        suite.expect(!pasteHotkeyHost.releaseRowShortcutForStandardPaste()
                     && otherHotkey.unregisters == 0,
                     "a row shortcut other than Command-V stays registered for a synthesized paste")
        AppFeature.commandBar.isAvailable = false
        pasteHotkeyHost.rowShortcuts = ["snippet.row": pasteShortcut]
        pasteHotkeyHost.rowHotkeys = ["snippet.row": otherHotkey]
        suite.expect(!pasteHotkeyHost.releaseRowShortcutForStandardPaste()
                     && otherHotkey.unregisters == 0,
                     "an unavailable Command Bar releases no row hotkey")
    }
}
