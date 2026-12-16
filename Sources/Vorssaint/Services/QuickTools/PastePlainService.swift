// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import UniformTypeIdentifiers

/// Pastes the clipboard as plain text on a global shortcut: strips fonts,
/// colors and links, pastes, and quietly puts the original rich content back so
/// later normal pastes keep their formatting. Requires Accessibility for the
/// synthesized ⌘V.
///
/// A second, explicit opt-in (`pastePlainKeepClipboardPlain`) goes further and
/// keeps the clipboard plain at all times: every rich text copy is rewritten
/// to its plain text as it happens, so the system-wide ⌘V — and the paste
/// command of any app — pastes plain without depending on a "Paste and Match
/// Style" menu item. That opt-in also flips the shortcut: with plain text
/// already on the clipboard, the shortcut restores the formatting the last
/// strip set aside, pastes it, and lets the watcher strip the clipboard again
/// afterwards. Files, images, video, audio, PDFs and marked secrets are never
/// touched.
final class PastePlainService: ObservableObject {
    static let shared = PastePlainService()

    @Published private(set) var shortcutRegistrationFailed = false

    private let hotkey = QuickToolHotkey(id: 10)

    /// The permission prompt fires at most once per launch, so a shortcut
    /// mashed without Accessibility nags once instead of five times.
    private var promptedForAccessibility = false

    // MARK: - Clipboard watching

    /// Pure Paste's cadence: a copy is noticed almost immediately, while
    /// staying cheap enough to run beside the clipboard history's own poll.
    private static let pollInterval: TimeInterval = 0.12
    private static let pollTolerance: TimeInterval = 0.05
    /// How long a promise to render pasteboard content may hold the lane
    /// before the transaction is abandoned. A wedged provider delays the
    /// strip, it never wedges the watcher.
    private static let pasteboardTimeout: TimeInterval = 5
    /// How long the original of the last strip stays restorable on the
    /// shortcut. A strip's plain text lives on the clipboard, so an original
    /// nobody pastes for ten minutes is memory kept for nothing.
    private static let snapshotLifetime: TimeInterval = 600
    /// How long after a rich paste was posted the clipboard is stripped
    /// again: long enough for the destination to have read the restored
    /// content, short enough that a following copy still owns the clipboard.
    private static let repasteRestripDelay: TimeInterval = 0.5
    /// How long a failed strip waits before the same copy is attempted again.
    private static let retryBackoff: TimeInterval = 2

    private final class PollToken {
        private let lock = NSLock()
        private var cancelled = false
        /// Main-thread only: this transaction already handed its admission
        /// back, whichever answer came first.
        var hasFinished = false

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }
    }

    /// What one lane transaction decided and did. `stripped` is nil when the
    /// clipboard was left alone or the transaction expired; `aborted` marks a
    /// copy that could not be read back and must be retried, not consumed.
    /// The watcher never rewrites a copy whose original does not fit the
    /// snapshot budget: without that original the formatting could never be
    /// pasted again, so the copy stays whole.
    struct StripTransaction {
        let changeCount: Int
        let stripped: (originalItems: [NSPasteboardItem]?, plainText: String)?
        let aborted: Bool
    }

    private var timer: Timer?
    private var pollInFlight = false
    private var pollToken: PollToken?
    private var lastChangeCount = 0
    /// The change count of the write this service made last, so its own plain
    /// text is never stripped again and the shortcut knows the clipboard is
    /// still the stripped one.
    private var lastStrippedChangeCount = 0
    /// The copy the last strip could not read back, with when it was last
    /// attempted: the change stays unconsumed so a later poll retries it,
    /// but no more often than one attempt per backoff window.
    private var lastFailedChangeCount: Int?
    private var lastFailedAt = Date.distantPast
    /// The rich content the last strip set aside, restorable on the shortcut
    /// while the clipboard still holds the plain text that replaced it.
    private var originalItems: [NSPasteboardItem]?
    private var originalCapturedAt = Date.distantPast
    /// True while a rich paste is under way: the restored snapshot must reach
    /// the destination before the watcher is allowed to strip it again.
    private var isRichPasteInFlight = false
    /// Set when a re-strip is owed after a rich paste, and consumed as soon
    /// as the lane admission is free.
    private var pendingRestripe = false
    /// The change count of the snapshot written back for a rich paste, so the
    /// re-strip that follows only takes what this paste restored: a copy made
    /// in the meantime belongs to the next poll, which strips it like any
    /// other copy.
    private var restoredChangeCount: Int?
    private var repasteWork: DispatchWorkItem?

    private init() {
        hotkey.onPress = { [weak self] in self?.performPastePlain() }
    }

    func syncWithPreferences() {
        let enabled = AppFeature.pastePlain.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.pastePlainEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.pastePlainShortcut,
                                            fallback: .pastePlainDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut,
                                                  storageKey: DefaultsKey.pastePlainShortcut)
        // The watcher is the feature's second opt-in, never a side effect of
        // enabling the shortcut: rewriting ordinary copies is a different
        // promise from pasting one copy plain on request.
        if PastePlainSupport.rewritesClipboard() {
            startWatching()
        } else {
            stopWatching()
        }
    }

    func suspend() {
        hotkey.unregister()
        stopWatching()
    }

    // MARK: - The shortcut

    func performPastePlain() {
        // Without Accessibility the synthesized ⌘V can never be posted: say so
        // (system prompt once, a beep after) instead of silently swallowing the
        // shortcut, which reads as "the feature does nothing" (issue #186).
        guard AXIsProcessTrusted() else {
            if promptedForAccessibility {
                NSSound.beep()
            } else {
                promptedForAccessibility = true
                Permissions.shared.requestAccessibility()
            }
            return
        }
        guard !isRichPasteInFlight else { return }
        // Without the rewrite the shortcut is the feature: it pastes this one
        // copy plain, exactly as before that opt-in existed.
        guard PastePlainSupport.rewritesClipboard() else {
            pastePlainText()
            return
        }
        // With the clipboard kept plain, plain text is what ⌘V already gets,
        // so the shortcut answers with the formatting the last strip set
        // aside. The lane answers back on main: a promised read must never hold
        // the main thread (issue #887).
        GeneralPasteboardAccess.shared.async({ NSPasteboard.general.changeCount },
                                            then: { [weak self] changeCount in
            guard let self, !self.isRichPasteInFlight else { return }
            if changeCount == self.lastStrippedChangeCount,
               let original = self.originalItems,
               Date().timeIntervalSince(self.originalCapturedAt) <= Self.snapshotLifetime {
                self.pasteRich(original: original, changeCount: changeCount)
            } else {
                self.forwardPaste()
            }
        })
    }

    // MARK: - The shortcut without the rewrite: paste this copy plain

    /// The clipboard is read on the lane and the plain text pasted instead of
    /// the formatting; the original is put back by the transient paste.
    private func pastePlainText() {
        GeneralPasteboardAccess.shared.async({ Self.plainText(from: .general) }) { [weak self] plain in
            self?.pastePlain(plain?.isEmpty == false ? plain : nil)
        }
    }

    private func pastePlain(_ plain: String?) {
        // An app that ships its own matching-style paste does this better
        // than any synthesized ⌘V: the destination decides the typing
        // attributes (a stripped string pasted normally can leave the
        // insertion point stuck with the styling of what it landed in,
        // issue #349), the pasteboard keeps the original formatting for
        // later pastes, and held modifier keys don't matter to a menu
        // press. The strip-and-restore dance below stays as the fallback
        // for every app without that command.
        if plain != nil, pressNativeMatchStyleItem() { return }

        var releasedHotkey = false
        let willPostShortcut = { [weak self] in
            releasedHotkey = self?.releaseForStandardPaste() ?? false
        }
        let didPostShortcut = { [weak self] in
            if releasedHotkey { self?.syncWithPreferences() }
        }
        if let plain {
            _ = TransientPaste.shared.paste(plain, willPostShortcut: willPostShortcut,
                                           didPostShortcut: didPostShortcut)
        } else {
            // A global ⌘V registration already consumed the original press.
            // Forward the paste without reading or replacing media payloads.
            _ = TransientPaste.shared.pasteCurrentContents(willPostShortcut: willPostShortcut,
                                                          didPostShortcut: didPostShortcut)
        }
    }

    /// Lets a synthesized standard paste reach the app in front. When this
    /// shortcut is that same command, its registration takes the paste for a
    /// press of the shortcut. True when the hotkey was released, and the
    /// caller then calls `syncWithPreferences` once the paste has gone out.
    func releaseForStandardPaste() -> Bool {
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.pastePlainShortcut,
                                            fallback: .pastePlainDefault)
        guard shortcut.isStandardPasteCommand else { return false }
        hotkey.unregister()
        return true
    }

    /// Presses the frontmost app's own matching-style paste when its menus
    /// carry the universal ⌥⇧⌘V equivalent. Found by key equivalent, never by
    /// localized title, same as the mouse navigation menu press. Returns
    /// false when the app has no such command (or refuses the press) so the
    /// caller falls back to the synthesized paste.
    /// Bundles known to carry no ⌥⇧⌘V menu item, so their menu bar is not
    /// re-walked on every single press. An app gets another chance after a
    /// relaunch (the pid changes) — menus rarely grow the item mid-run, and
    /// the synthesized fallback covers it if they do.
    private var noMatchStyleItem: [pid_t: Bool] = [:]

    private func pressNativeMatchStyleItem() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        let pid = app.processIdentifier
        if noMatchStyleItem[pid] == true { return false }
        let application = AXUIElementCreateApplication(pid)
        // A busy target must not hold the main thread for AX's default
        // multi-second timeout; every traversed element gets the same bound.
        AXUIElementSetMessagingTimeout(application, 0.35)
        guard let menuBar: AXUIElement = Self.attribute(kAXMenuBarAttribute, from: application) else {
            return false
        }
        var visited = 0
        guard let item = Self.findMatchStyleItem(in: menuBar, depth: 0, visited: &visited) else {
            noMatchStyleItem[pid] = true
            if noMatchStyleItem.count > 64 { noMatchStyleItem.removeAll() }
            return false
        }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    /// Depth 3 is a direct item of a top level menu (bar, bar item, menu,
    /// item), where every app keeps its paste commands; anything deeper is
    /// out of reach on purpose, and the visited cap keeps a pathological
    /// menu bar from stalling the press.
    private static func findMatchStyleItem(in element: AXUIElement,
                                           depth: Int,
                                           visited: inout Int) -> AXUIElement? {
        guard depth <= 3, visited < 600 else { return nil }
        visited += 1
        AXUIElementSetMessagingTimeout(element, 0.35)

        let command: String? = attribute(kAXMenuItemCmdCharAttribute, from: element)
        let modifiers: NSNumber? = attribute(kAXMenuItemCmdModifiersAttribute, from: element)
        let enabled: NSNumber? = attribute(kAXEnabledAttribute, from: element)
        if QuickToolsSupport.isMatchStyleEquivalent(commandCharacter: command,
                                                    modifierMask: modifiers?.uint32Value,
                                                    isEnabled: enabled?.boolValue != false) {
            return element
        }

        guard depth < 3 else { return nil }
        let children: [AXUIElement] = attribute(kAXChildrenAttribute, from: element) ?? []
        for child in children {
            if let match = findMatchStyleItem(in: child, depth: depth + 1, visited: &visited) {
                return match
            }
        }
        return nil
    }

    private static func attribute<T>(_ name: String, from element: AXUIElement) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value as? T
    }

    /// The clipboard's text without any formatting: the plain string when
    /// present, else the text of its RTF or HTML content.
    static func plainText(from pasteboard: NSPasteboard) -> String? {
        // File copies advertise their name or path as text, and reading
        // anything from a promise can make the source render its files.
        let fileTypes: Set<String> = [
            "NSFilenamesPboardType", "NSFileContentsPboardType",
            "com.apple.NSFilePromiseItemMetaData", "Apple files promise pasteboard type",
            "com.apple.pasteboard.promised-file-url",
        ]
        let types = pasteboard.types ?? []
        guard !types.contains(where: { raw in
            fileTypes.contains(raw.rawValue) || UTType(raw.rawValue)?.conforms(to: .fileURL) == true
        }) else { return nil }
        let carriesMedia = types.contains { raw in
            guard let type = UTType(raw.rawValue) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .video)
                || type.conforms(to: .audio) || type.conforms(to: .pdf)
        }
        if carriesMedia {
            // A picture or clip copied on its own may name its link or file
            // as text, which is not text the user asked us to strip. Cells,
            // slides and documents also carry a picture or PDF of what was
            // copied, often with their rich text, and their text still
            // pastes plain.
            guard let plain = pasteboard.string(forType: .string),
                  !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let carriesRichText = types.contains { raw in
                guard let type = UTType(raw.rawValue) else { return false }
                return type.conforms(to: .rtf) || type.conforms(to: .rtfd) || type.conforms(to: .flatRTFD)
            }
            return carriesRichText || !PastePlainSupport.isMediaTextFallback(plain) ? plain : nil
        }
        if let plain = pasteboard.string(forType: .string) {
            return plain
        }
        if let rtf = pasteboard.data(forType: .rtf),
           let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            return attributed.string
        }
        if let html = pasteboard.data(forType: .html),
           let attributed = NSAttributedString(html: html, documentAttributes: nil) {
            return attributed.string
        }
        return nil
    }

    // MARK: - The shortcut with the rewrite: paste the original formatting

    /// No original to restore: the clipboard already holds what the user
    /// wants — plain text after a strip, a picture, a file, or a copy from an
    /// excluded app — so the paste is only forwarded, without reading or
    /// replacing anything.
    private func forwardPaste(attempt: Int = 0) {
        var releaseHotkey = false
        let willPostShortcut = { [weak self] in
            guard let self else { return }
            let shortcut = GlobalShortcut.saved(for: DefaultsKey.pastePlainShortcut,
                                                fallback: .pastePlainDefault)
            releaseHotkey = shortcut.isStandardPasteCommand
            if releaseHotkey { self.hotkey.unregister() }
        }
        let didPostShortcut = { [weak self] in
            if releaseHotkey { self?.syncWithPreferences() }
        }
        let posted = TransientPaste.shared.pasteCurrentContents(willPostShortcut: willPostShortcut,
                                                                didPostShortcut: didPostShortcut)
        // A transient paste of our own — a snippet, a history entry — can be
        // between its write and its key-up. It clears in a fraction of a
        // second, so the press is tried again instead of being swallowed.
        guard !posted, attempt < 2 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.forwardPaste(attempt: attempt + 1)
        }
    }

    /// Restores the original the last strip set aside, pastes it, and lets
    /// the watcher strip the clipboard again once the paste can have landed.
    private func pasteRich(original items: [NSPasteboardItem], changeCount: Int) {
        isRichPasteInFlight = true
        var releaseHotkey = false
        let willPostShortcut = { [weak self] in
            guard let self else { return }
            let shortcut = GlobalShortcut.saved(for: DefaultsKey.pastePlainShortcut,
                                                fallback: .pastePlainDefault)
            releaseHotkey = shortcut.isStandardPasteCommand
            if releaseHotkey { self.hotkey.unregister() }
        }
        let didPostShortcut = { [weak self] in
            if releaseHotkey { self?.syncWithPreferences() }
            self?.scheduleRestripe()
        }
        let didFail = { [weak self] in
            self?.pendingRestripe = false
            self?.isRichPasteInFlight = false
        }
        GeneralPasteboardAccess.shared.async({ () -> Bool in
            let pasteboard = NSPasteboard.general
            guard pasteboard.changeCount == changeCount else { return false }
            pasteboard.clearContents()
            pasteboard.writeObjects(items)
            let restoredCount = pasteboard.changeCount
            DispatchQueue.main.async { [weak self] in
                // The history already holds the plain copy this strip
                // produced; the restored content is that same copy coming
                // back with its formatting, not a new one.
                ClipboardHistoryService.shared.ignoreNextChange(upTo: restoredCount)
                self?.restoredChangeCount = restoredCount
            }
            return true
        }, then: { (restored: Bool) in
            guard restored else {
                didFail()
                return
            }
            let posted = TransientPaste.shared.pasteCurrentContents(willPostShortcut: willPostShortcut,
                                                                   didPostShortcut: didPostShortcut,
                                                                   didFail: didFail)
            // Another transient paste holds the lane right now. The restored
            // content stays on the clipboard, so releasing the guard is the
            // whole fix: the watcher strips it again on its next look.
            guard posted else {
                didFail()
                return
            }
        })
    }

    /// The destination reads the restored content as it processes the
    /// synthesized ⌘V, so the re-strip waits until that paste can have
    /// landed before taking the formatting away again.
    private func scheduleRestripe() {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.repasteWork = nil
            self.restripeAfterPaste()
        }
        repasteWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.repasteRestripDelay, execute: work)
    }

    private func restripeAfterPaste() {
        pendingRestripe = true
        // Runs now when the lane admission is free; otherwise the poll that is
        // in flight hands over when it finishes.
        runPendingRestripe()
    }

    private func runPendingRestripe() {
        guard pendingRestripe, !pollInFlight else { return }
        pendingRestripe = false
        stripOnce(sinceChangeCount: nil, onlyIfChangeCount: restoredChangeCount,
                  requiresRestorableOriginal: true) { [weak self] in
            self?.isRichPasteInFlight = false
        }
    }

    // MARK: - Stripping

    /// Command Bar action: takes the formatting out of the current clipboard
    /// without pasting. A clipboard the watcher already stripped is plain
    /// only, so the decision leaves it alone and this does nothing.
    func clearFormattingNow(attempt: Int = 0) {
        guard AppFeature.pastePlain.isAvailable else { return }
        // A poll in flight owns the lane for a moment; a press that lands in
        // that window is retried rather than dropped in silence.
        guard !pollInFlight else {
            guard attempt < 4 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.clearFormattingNow(attempt: attempt + 1)
            }
            return
        }
        // Clear formatting is the explicit request for exactly that, and it
        // never promises the original back, so it may drop the formatting of
        // a copy too large to keep an original for.
        stripOnce(sinceChangeCount: nil, requiresRestorableOriginal: false)
    }

    /// Runs one strip transaction on the lane. `sinceChangeCount` nil makes
    /// the strip run regardless of whether anything changed since the last
    /// look ("Clear formatting now", the re-strip after a rich paste).
    /// `requiresRestorableOriginal` keeps the copy whole when its original
    /// would not fit the snapshot budget, which is the watcher's rule: an
    /// ordinary copy is only rewritten when the shortcut can put it back.
    private func stripOnce(sinceChangeCount: Int?,
                           onlyIfChangeCount: Int? = nil,
                           requiresRestorableOriginal: Bool,
                           then: (() -> Void)? = nil) {
        guard !pollInFlight else { return }
        pollInFlight = true
        let token = PollToken()
        pollToken = token
        // Read on main, before the transaction: these are either cheap or
        // AppKit calls that belong on the main thread.
        let ownWrite = lastStrippedChangeCount
        let excluded = Set(Defaults.sanitizedBundleIdentifierList(
            UserDefaults.standard.stringArray(forKey: DefaultsKey.pastePlainExcludedApps) ?? []))
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let transforms = Self.readTransformOptions()
        let failedCount = lastFailedChangeCount
        let failedAt = lastFailedAt
        // Admission is released exactly once per transaction, whichever
        // arrives first: the lane's own finish, or the deadline when a
        // provider that never renders holds it. A lane held for good would
        // otherwise stop every later strip until the app is relaunched.
        let finish = { [weak self] in
            guard let self, !token.hasFinished else { return }
            token.hasFinished = true
            self.pollToken = nil
            self.pollInFlight = false
            then?()
            if self.pendingRestripe { self.runPendingRestripe() }
        }
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { isExpired in
            guard !token.isCancelled, !isExpired() else { return nil }
            return Self.stripPasteboard(NSPasteboard.general,
                                        sinceChangeCount: sinceChangeCount,
                                        onlyIfChangeCount: onlyIfChangeCount,
                                        ownLastWriteCount: ownWrite,
                                        ownBundleID: ownBundleID,
                                        excludedApps: excluded,
                                        frontmostBundleID: frontmost,
                                        failedChangeCount: failedCount,
                                        failedAt: failedAt,
                                        transforms: transforms,
                                        requiresRestorableOriginal: requiresRestorableOriginal,
                                        isExpired: isExpired)
        }, then: { [weak self] (result: StripTransaction?) in
            guard let self, !token.isCancelled else { return }
            self.applyStrip(result)
            // Nil is the deadline's answer, or a transaction that had
            // nothing to do and left without touching anything: either way
            // the lane is owed no more waiting.
            if result == nil { finish() }
        }, didFinish: { [weak self] (_: StripTransaction?) in
            // Only the transaction that still owns the admission releases it:
            // a fallback may already have handed it to a newer one.
            guard let self, self.pollToken === token else { return }
            finish()
        })
        // A provider that never renders keeps the lane busy past the
        // deadline, and the deadline only stops the answer, not the work.
        // Without this the admission would stay taken and every later strip
        // would be dropped until the app was relaunched.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pasteboardTimeout + 1) { [weak self] in
            guard let self, self.pollToken === token else { return }
            token.cancel()
            finish()
        }
    }

    /// Applies a finished transaction on the main thread: remembers the write
    /// the watcher must ignore, keeps the original restorable while the
    /// clipboard still holds the plain text that replaced it, and forgets the
    /// original when someone else copied since.
    private func applyStrip(_ result: StripTransaction?) {
        guard let result else { return }
        if result.aborted {
            // The copy could not be read back and stays rich on the
            // clipboard. The change is deliberately not consumed, so a later
            // poll retries it; `failedAt` keeps that retry bounded to one
            // attempt per backoff window until the copy is replaced.
            lastFailedChangeCount = result.changeCount
            lastFailedAt = Date()
            return
        }
        lastFailedChangeCount = nil
        lastChangeCount = max(lastChangeCount, result.changeCount)
        if let stripped = result.stripped {
            lastStrippedChangeCount = result.changeCount
            originalItems = stripped.originalItems
            originalCapturedAt = Date()
            restoredChangeCount = nil
        } else if result.changeCount != lastStrippedChangeCount {
            originalItems = nil
        }
        if originalItems != nil,
           Date().timeIntervalSince(originalCapturedAt) > Self.snapshotLifetime {
            originalItems = nil
        }
    }

    /// Runs only on GeneralPasteboardAccess. The change count, the types and
    /// the rewrite are one serialized transaction, and the types decide
    /// before any content is read: a file copy is never fetched only to be
    /// left alone, and a media copy is asked about its text before its
    /// picture is fetched.
    private static func stripPasteboard(_ pasteboard: NSPasteboard,
                                        sinceChangeCount: Int?,
                                        onlyIfChangeCount: Int?,
                                        ownLastWriteCount: Int,
                                        ownBundleID: String?,
                                        excludedApps: Set<String>,
                                        frontmostBundleID: String?,
                                        failedChangeCount: Int?,
                                        failedAt: Date,
                                        transforms: PastePlainSupport.TransformOptions,
                                        requiresRestorableOriginal: Bool,
                                        isExpired: () -> Bool) -> StripTransaction? {
        let changeCount = pasteboard.changeCount
        guard !isExpired() else { return nil }
        // A re-strip after a rich paste only takes back what that paste put
        // there. Anything copied since is left for the poll, which would
        // otherwise read it as already seen and leave it formatted.
        if let onlyIfChangeCount, changeCount != onlyIfChangeCount { return nil }
        if let sinceChangeCount, changeCount == sinceChangeCount {
            return StripTransaction(changeCount: changeCount, stripped: nil, aborted: false)
        }
        // A copy that failed to read back is retried, but no more often than
        // one attempt per backoff window: a provider that never answers must
        // not turn the poll into a read loop.
        if changeCount == failedChangeCount,
           Date().timeIntervalSince(failedAt) < Self.retryBackoff {
            return nil
        }
        let rawTypes = (pasteboard.types ?? []).map(\.rawValue)
        let decision = PastePlainSupport.decision(
            types: rawTypes,
            itemCount: pasteboard.pasteboardItems?.count ?? 0,
            declaredSource: pasteboard.string(forType: .source),
            ownBundleID: ownBundleID,
            frontmostBundleID: frontmostBundleID,
            excludedApps: excludedApps,
            isOwnLastWrite: changeCount == ownLastWriteCount)
        guard !isExpired() else { return nil }
        // A picture beside its text is confirmed against the copy's plain
        // string before anything is read: real text means the picture is a
        // preview of it and the copy strips; a link or file name means the
        // picture is the copy and it stays whole.
        if case .stripWhenTextIsReal = decision {
            let strings = (pasteboard.pasteboardItems ?? [])
                .compactMap { $0.string(forType: .string) }
            guard PastePlainSupport.mediaCopyStrips(plain: strings.joined(separator: "\n")),
                  !isExpired() else {
                return StripTransaction(changeCount: changeCount, stripped: nil, aborted: false)
            }
        } else if case .strip = decision {
            // Formatting the copy can lose: proceed to the snapshot and write.
        } else {
            return StripTransaction(changeCount: changeCount, stripped: nil, aborted: false)
        }
        // Text comes before the snapshot: every item must have a usable text
        // representation of its own, or the rewrite would silently drop that
        // item. A copy of "caption" beside a separate picture passes the
        // combined media check above, but a plain rewrite keeps only the
        // caption and the picture is lost, so that copy stays whole.
        guard let items = pasteboard.pasteboardItems, !items.isEmpty else {
            return StripTransaction(changeCount: changeCount, stripped: nil, aborted: true)
        }
        var texts: [String] = []
        for item in items {
            guard !isExpired() else { return nil }
            guard let text = plainText(of: item) else {
                return StripTransaction(changeCount: changeCount, stripped: nil, aborted: false)
            }
            texts.append(text)
        }
        let plain = texts.joined(separator: "\n")
        guard !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            // Nothing to write: the copy is left as it is and the change
            // counts as seen. Retrying could not produce text either.
            return StripTransaction(changeCount: changeCount, stripped: nil, aborted: false)
        }
        // Snapshot the original next: the shortcut restores this content
        // later. A flavor the item cannot produce — a synthesized stand-in
        // like the external UTF-16 form of a string — is skipped, because a
        // restore never needs it; an item that yields no readable flavor at
        // all aborts the strip, which is retried on a later poll instead of
        // clearing incomplete user data. The read also stops at the snapshot
        // budget and at the transaction deadline: a spreadsheet's full-size
        // preview must not be materialized representation by representation on
        // the shared lane, nor held for the snapshot's lifetime.
        var snapshot: [NSPasteboardItem] = []
        var snapshotBytes = 0
        var snapshotFits = true
        itemLoop: for item in items {
            let copy = NSPasteboardItem()
            for type in item.types {
                guard !isExpired() else { return nil }
                guard let data = item.data(forType: type) else { continue }
                guard snapshotBytes + data.count <= PastePlainSupport.snapshotByteLimit else {
                    snapshotFits = false
                    break itemLoop
                }
                snapshotBytes += data.count
                copy.setData(data, forType: type)
            }
            guard !copy.types.isEmpty else {
                return StripTransaction(changeCount: changeCount, stripped: nil, aborted: true)
            }
            snapshot.append(copy)
        }
        // Over the budget the watcher leaves the copy exactly as it is. The
        // original it would have set aside is what makes a strip reversible;
        // without it the formatting is gone for good, even when the shortcut
        // is pressed right after the copy (a large spreadsheet selection is
        // the case that matters). The change counts as seen: retrying could
        // not fit the same copy either.
        guard snapshotFits || !requiresRestorableOriginal else {
            return StripTransaction(changeCount: changeCount, stripped: nil, aborted: false)
        }
        // "Clear formatting now" asks for the strip itself and never restores,
        // so there an original over the budget may go unkept.
        let original = snapshotFits ? snapshot : nil
        let transformed = PastePlainSupport.applyTransforms(plain, options: transforms)
        // Another app may have copied since the read. Nothing compares and
        // swaps across processes, so this narrows the window, not closes it.
        guard pasteboard.changeCount == changeCount, !isExpired() else {
            return StripTransaction(changeCount: pasteboard.changeCount, stripped: nil, aborted: false)
        }
        let source = pasteboard.string(forType: .source)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(transformed, forType: .string)
        pasteboard.writeObjects([item])
        // The app the copy named as its source stays named, and a copy from
        // another device stays marked as one, so the history does not credit
        // the stripped text to the app in front.
        if let source, !source.isEmpty { pasteboard.setString(source, forType: .source) }
        if rawTypes.contains("com.apple.is-remote-clipboard") {
            pasteboard.setData(Data(), forType: .remoteClipboard)
        }
        pasteboard.setData(Data(), forType: .init(PastePlainSupport.modifiedTypeMarker))
        pasteboard.setData(Data(), forType: .init(PastePlainSupport.hasRunMarker))
        return StripTransaction(changeCount: pasteboard.changeCount, stripped: (original, transformed),
                                aborted: false)
    }

    /// The text one item carries without formatting: its plain string when
    /// present, else the text of its RTF or HTML content.
    private static func plainText(of item: NSPasteboardItem) -> String? {
        if let plain = item.string(forType: .string) { return plain }
        if let rtf = item.data(forType: .rtf),
           let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            return attributed.string
        }
        if let html = item.data(forType: .html),
           let attributed = NSAttributedString(html: html, documentAttributes: nil) {
            return attributed.string
        }
        return nil
    }

    private static func readTransformOptions() -> PastePlainSupport.TransformOptions {
        let defaults = UserDefaults.standard
        return PastePlainSupport.TransformOptions(
            cleanInvisible: defaults.bool(forKey: DefaultsKey.pastePlainCleanInvisible),
            trimWhitespace: defaults.bool(forKey: DefaultsKey.pastePlainTrimWhitespace),
            cleanLinks: defaults.bool(forKey: DefaultsKey.pastePlainCleanLinks))
    }

    // MARK: - Watching lifecycle

    private func startWatching() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        timer.tolerance = Self.pollTolerance
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // The clipboard as found at startup belongs to whoever copied before
        // the app launched; only changes from here on are stripped, so
        // nothing is rewritten before the watcher has even looked once.
        pollInFlight = true
        let token = PollToken()
        pollToken = token
        GeneralPasteboardAccess.shared.async { [weak self] in
            let changeCount = NSPasteboard.general.changeCount
            DispatchQueue.main.async {
                guard let self, self.pollToken === token else { return }
                self.pollToken = nil
                self.pollInFlight = false
                self.lastChangeCount = changeCount
            }
        }
    }

    private func poll() {
        guard !isRichPasteInFlight, !pollInFlight else { return }
        // The change count alone decides whether there is anything to strip,
        // and it is read on the lane instead of the main thread. Asking first
        // keeps an idle poll to one cheap pasteboard query: the context a
        // strip needs — the app in front through LaunchServices, the excluded
        // list, the transforms — is gathered only for a copy that actually
        // arrived, not eight times a second for an answer that is thrown away.
        pollInFlight = true
        let token = PollToken()
        pollToken = token
        GeneralPasteboardAccess.shared.async { [weak self] in
            let changeCount = NSPasteboard.general.changeCount
            DispatchQueue.main.async {
                guard let self, self.pollToken === token else { return }
                // The watcher stopped since this query was queued, and the
                // answer belongs to the session that closed.
                self.pollToken = nil
                self.pollInFlight = false
                guard self.clipboardNeedsStrip(changeCount: changeCount) else { return }
                self.stripOnce(sinceChangeCount: self.lastChangeCount,
                               requiresRestorableOriginal: true)
            }
        }
    }

    /// True when the clipboard holds something the watcher has not settled: a
    /// copy it has not seen yet, or one the last attempt could not read back
    /// and whose backoff window has passed. A copy that stayed unreadable is
    /// not asked about on every tick: the retry it deserves is the one
    /// `retryBackoff` schedules, and the lane is left free in between.
    private func clipboardNeedsStrip(changeCount: Int) -> Bool {
        guard changeCount != lastChangeCount else { return false }
        if changeCount == lastFailedChangeCount,
           Date().timeIntervalSince(lastFailedAt) < Self.retryBackoff {
            return false
        }
        return true
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        repasteWork?.cancel()
        repasteWork = nil
        pollToken?.cancel()
        pollToken = nil
        pollInFlight = false
        pendingRestripe = false
        isRichPasteInFlight = false
        restoredChangeCount = nil
        originalItems = nil
        lastStrippedChangeCount = 0
        lastFailedChangeCount = nil
        lastFailedAt = .distantPast
    }
}

/// The apps whose copies keep their formatting instead of being stripped.
/// Kept like the clipboard history's ignored-apps list: the pasteboard says
/// what was copied, never who copied it, so the decision matches the app that
/// named itself on the pasteboard and falls back to the app in front when
/// none did.
final class PastePlainExcludedApps: ObservableObject {
    static let shared = PastePlainExcludedApps()

    @Published private(set) var apps: [String] = []

    private init() {
        reload()
    }

    func reload() {
        let defaults = UserDefaults.standard
        let raw = defaults.stringArray(forKey: DefaultsKey.pastePlainExcludedApps) ?? []
        let sanitized = Defaults.sanitizedBundleIdentifierList(raw)
        if raw != sanitized {
            defaults.set(sanitized, forKey: DefaultsKey.pastePlainExcludedApps)
        }
        apps = sanitized
    }

    func add(_ bundleID: String) {
        let bundleID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty, !apps.contains(bundleID) else { return }
        UserDefaults.standard.set(apps + [bundleID], forKey: DefaultsKey.pastePlainExcludedApps)
        reload()
    }

    func remove(_ bundleID: String) {
        guard apps.contains(bundleID) else { return }
        UserDefaults.standard.set(apps.filter { $0 != bundleID },
                                  forKey: DefaultsKey.pastePlainExcludedApps)
        reload()
    }
}
