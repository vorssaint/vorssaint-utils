// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum ClipboardPlainPasteTests {
    typealias Host = ClipboardFeatureTests.QuickPasteHost

    // The actual row menu builds recorded buttons, without presenting a window.
    struct Item {
        let title: String
        var enabled = true
        let perform: () -> Void
        func disabled(_ value: Bool) -> Self {
            Item(title: title, enabled: !value, perform: perform)
        }
    }
    @resultBuilder enum MenuBuilder {
        static func buildExpression(_ item: Item) -> [Item] { [item] }
        static func buildOptional(_ items: [Item]?) -> [Item] { items ?? [] }
        static func buildBlock(_ groups: [Item]...) -> [Item] { groups.flatMap { $0 } }
    }
    struct Menu {
        enum Role { case destructive }
        enum Move { case up, down }
        let history: Host
        let presentationID: UUID
        let language: AppLanguage
        var l10n: Menu { self }
        var s: Strings { Strings.localized(language) }
        var text: ClipboardFeatureStrings { FeatureStrings.clipboard(language) }
        let canReorderEntries = true
        func Button(_ title: String, role: Role? = nil, action: @escaping () -> Void) -> Item {
            Item(title: title, perform: action)
        }
        func Divider() -> Item { Item(title: "", perform: {}) }
    }

    static func run(_ suite: TestSuite) {
        let entry = ClipboardHistoryEntry(text: "Chosen row\n")
        func opened() -> Host {
            let host = Host()
            let app = Host.App(isTerminated: false, processIdentifier: 872)
            host.frontmost = app
            host.pasteTargetApp = app
            host.plainPasteTargetPID = app.processIdentifier
            host.entries = [entry]
            host.captureState.didBaseline()
            host.panel?.isVisible = true
            return host
        }
        func menu(_ host: Host, _ language: AppLanguage = .enUS) -> Menu {
            Menu(history: host, presentationID: host.quickWindowPresentationID, language: language)
        }
        func close(_ host: Host) {
            host.panel?.isVisible = false
            host.shelfDidLeave()
        }
        for language in AppLanguage.allCases {
            let host = opened()
            let view = menu(host, language)
            let actions = view.entryActions(entry)
            let labels = Strings.localized(language)
            suite.expect(Array(actions.prefix(3).map(\.title)) == [labels.menuPaste, labels.pastePlainName, view.text.copy]
                         && !labels.pastePlainName.isEmpty && labels.menuPaste != labels.pastePlainName,
                         "plain paste directly follows Paste in \(language)")
            guard let action = actions.first(where: { $0.title == labels.pastePlainName }) else { continue }
            action.perform()
            suite.expect(action.enabled && host.events == ["hide"] && host.finishPlainPaste == nil,
                         "wait for the shelf in \(language)")
            close(host)
            host.finishPlainPaste?()
            suite.expect(host.pastedText == entry.text && host.pasteTargetPIDs == [872]
                         && host.copiedCardIDs.isEmpty && host.clipboardCount == 12,
                         "only the chosen text reaches the original process in \(language)")
        }
        suite.expect(Strings.localized(.nl).pastePlainName == "Plak als platte tekst", "use the Dutch label")
        let regular = opened()
        menu(regular).entryActions(entry).first?.perform()
        close(regular)
        suite.expect(regular.copiedCardIDs == [entry.id] && regular.clipboardCount == 13
                     && regular.pasteTargetPIDs == [872], "ordinary Paste still makes the selection the current copy")

        for invalid in [ClipboardHistoryEntry(text: ""), ClipboardHistoryEntry(text: "image", kind: .image),
                        ClipboardHistoryEntry(text: "path", kind: .files)] {
            let host = opened()
            host.entries = [invalid]
            let actions = menu(host).entryActions(invalid)
            let action = actions.first { $0.title == Strings.enUS.pastePlainName }
            action?.perform()
            suite.expect(action?.enabled == false && host.events == ["beep"] && host.copiedCardIDs.isEmpty,
                         "no history text action for an empty or non-text entry")
            let qrAction = actions.first { $0.title == ClipboardQRCodeStrings.enUS.showAction }
            if invalid.kind == .text {
                suite.expect(qrAction?.enabled == false, "empty text disables the QR code menu action")
            } else {
                suite.expect(qrAction == nil, "non-text entries omit the QR code menu action")
            }
        }
        let oversized = ClipboardHistoryEntry(text: String(repeating: "a",
                                                           count: ClipboardQRCodeSupport.maxUTF8Bytes + 1))
        let oversizedHost = opened()
        oversizedHost.entries = [oversized]
        let oversizedQR = menu(oversizedHost).entryActions(oversized).first {
            $0.title == ClipboardQRCodeStrings.enUS.showAction
        }
        suite.expect(oversizedQR?.enabled == false, "oversized text disables the QR code menu action")
        let validQR = menu(opened()).entryActions(entry).first {
            $0.title == ClipboardQRCodeStrings.enUS.showAction
        }
        suite.expect(validQR?.enabled == true, "normal text enables the QR code menu action")
        for target in [nil, Host.App(isTerminated: true), Host.App(isTerminated: false, processIdentifier: -1),
                       Host.App(isTerminated: false, bundleIdentifier: "com.microsoft.rdc.macos"),
                       Host.App(isTerminated: false, bundleIdentifier: "com.microsoft.rdc.mac")] {
            let host = opened()
            host.frontmost = target
            host.pasteTargetApp = target
            host.plainPasteTargetPID = target?.processIdentifier
            let action = menu(host).entryActions(entry).first { $0.title == Strings.enUS.pastePlainName }
            action?.perform()
            suite.expect(action?.enabled == false && host.events == ["beep"] && host.copiedCardIDs.isEmpty,
                         "an unavailable or remote destination never becomes a persistent copy")
        }
        let stale = opened()
        let old = menu(stale).entryActions(entry)
        stale.quickWindowPresentationID = UUID()
        old.first { $0.title == Strings.enUS.pastePlainName }?.perform()
        suite.expect(stale.events == ["beep"] && stale.panel?.isVisible == true && stale.copiedCardIDs.isEmpty,
                     "a callback from an old row neither closes nor uses a reopened panel")
        let denied = opened()
        denied.trusted = false
        denied.pasteQuickEntryAsPlainText(entry, presentation: denied.quickWindowPresentationID)
        suite.expect(denied.events == ["beep"] && denied.panel?.isVisible == true,
                     "a missing grant does not prompt, hide or copy")

        let picked = opened()
        suite.expect(!picked.canCopyFromCommandBar, "an open history panel keeps the Command Bar from copying")
        close(picked)
        picked.secureInput = true
        suite.expect(picked.canCopyFromCommandBar, "secure input stops the paste, not the copy from the Command Bar")
        picked.session?["CGSSessionScreenIsLocked"] = true
        suite.expect(!picked.canCopyFromCommandBar, "a locked screen stops the copy too")

        let protected = opened()
        protected.filterSecrets = true
        let secret = ClipboardHistoryEntry(text: "password=fixture")
        protected.entries = [secret]
        protected.pasteQuickEntryAsPlainText(secret, presentation: protected.quickWindowPresentationID)
        suite.expect(protected.events == ["beep"], "respect the current secret filter for previously saved text")

        let changes: [(String, (Host) -> Void)] = [
            ("termination", { $0.frontmost?.isTerminated = true }),
            ("same PID, new instance", { $0.frontmost = Host.App(isTerminated: false, processIdentifier: 872) }),
            ("focus lost", { $0.frontmost = nil }),
            ("secure input", { $0.secureInput = true }),
            ("capture preference disabled", { $0.captureEnabled = false }),
            ("secret filter changed", { $0.filterSecrets = true }),
            ("history removed", { $0.historyAvailable = false }),
            ("permission revoked", { $0.trusted = false }),
            ("suspension", { $0.invalidatePlainPaste() }),
            ("panel reopened", { $0.quickWindowPresentationID = UUID() }),
            ("panel visible", { $0.panel?.isVisible = true }),
            ("session ended", { $0.activeSession = false }),
            ("screen locked", { $0.session?["CGSSessionScreenIsLocked"] = true }),
            ("unknown console", { $0.session = nil }),
            ("another login", { $0.session = [kCGSessionOnConsoleKey as String: false] }),
            ("recording a shortcut", { $0.recording = true }),
            ("cleaning mode", { $0.cleaning = true }),
            ("modal alert", { $0.modalWindow = Host.Panel() }),
            ("history disabled", { $0.isRunning = false }),
            ("item removed", { $0.entries = [] }),
            ("item edited", { $0.entries[0].text = "edited" }),
            ("overlay", {
                let overlay = Host.Panel()
                overlay.isKeyWindow = true
                overlay.isVisible = true
                $0.keyWindow = overlay
            }),
            ("new copy", { $0.clipboardCount += 1 }),
        ]
        for (reason, change) in changes {
            for afterDelay in [false, true] {
                let host = opened()
                host.holdsDelayedWork = true
                host.pasteQuickEntryAsPlainText(entry, presentation: host.quickWindowPresentationID)
                close(host)
                if afterDelay { host.runDelayedWork() }
                change(host)
                host.runDelayedWork()
                host.finishPlainPaste?()
                suite.expect(host.events.last == "beep" && host.pastedText == nil && host.copiedCardIDs.isEmpty
                             && host.pasteTargetPIDs.isEmpty, "cancel on \(reason) after delay = \(afterDelay)")
            }
        }
    }
}

extension ClipboardFeatureTests.QuickPasteHost {
    var historyWindow: NSWindow? { nil }
    func copyOnlyQuickEntry(_ entry: ClipboardHistoryEntry) {}
    func showQRCode(_ entry: ClipboardHistoryEntry) {}
    func previewQuickEntry(_ entry: ClipboardHistoryEntry) {}
    func togglePin(_ entry: ClipboardHistoryEntry) {}
    func promptNote(for entry: ClipboardHistoryEntry, in window: () -> NSWindow?) {}
    func canMove(_ entry: ClipboardHistoryEntry, _ direction: ClipboardPlainPasteTests.Menu.Move) -> Bool { true }
    func move(_ entry: ClipboardHistoryEntry, _ direction: ClipboardPlainPasteTests.Menu.Move) {}
    func remove(_ entry: ClipboardHistoryEntry) {}
}
