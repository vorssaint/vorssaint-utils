// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import CoreGraphics

/// Temporarily places plain text on the general pasteboard, pastes it, then
/// restores the previous content if the user did not copy something else.
/// All pasteboard reads share the app's serial lane because promised data can
/// block while its owning process renders it.
final class TransientPaste {
    static let shared = TransientPaste()

    private static let restoreDelay: TimeInterval = 0.5

    private var pendingRestore: (snapshot: [NSPasteboardItem], changeCount: Int)?
    private var restoreWork: DispatchWorkItem?
    private var isPerforming = false
    private let historyRestores = DispatchGroup()
    private static let historyGate = MainThreadGate(
        schedule: MainThreadGate.runLoopScheduler,
        limits: .init(start: 0.05, startAfterStall: 0.01, run: 0.05)
    )

    /// A history pick never takes over another paste's pending restore. Wait
    /// with the user's clipboard intact, then use the panel's directed keys.
    func pasteHistoryText(_ text: String, targetPID: pid_t, expectedChangeCount: Int,
                          request: ClipboardHistoryPasteRequest,
                          isCurrent: @escaping () -> Bool, didFail: @escaping () -> Void) {
        guard Thread.isMainThread, !text.isEmpty, targetPID > 0, !isPerforming,
              pendingRestore == nil, request.isValid
        else { didFail(); return }
        if Self.modifiersHeld {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
                self.pasteHistoryText(text, targetPID: targetPID, expectedChangeCount: expectedChangeCount,
                                      request: request, isCurrent: isCurrent, didFail: didFail)
            }
            return
        }

        guard isCurrent() else { didFail(); return }
        isPerforming = true
        GeneralPasteboardAccess.shared.async(timeout: 5, { expired -> [NSPasteboardItem]? in
            let board = NSPasteboard.general
            guard request.isValid, board.changeCount == expectedChangeCount,
                  Self.canReadForHistory(board) else { return nil }
            return Self.snapshot(of: board, forHistory: true) {
                !expired() && request.isValid && board.changeCount == expectedChangeCount
            }
        }, then: { snapshot in
            guard let snapshot, request.isValid, isCurrent(), !Self.modifiersHeld else {
                self.isPerforming = false
                didFail()
                return
            }
            self.deliverHistoryText(text, targetPID: targetPID, expected: expectedChangeCount,
                                    snapshot: snapshot, request: request, isCurrent: isCurrent, didFail: didFail)
        })
    }

    /// Register cleanup before claiming the board. Even if the main thread
    /// starts quitting during writeObjects, cancellation queues the restore
    /// directly behind the write. Only the pasteboard queue touches owned.
    private func deliverHistoryText(_ text: String, targetPID: pid_t, expected: Int,
                                    snapshot: [NSPasteboardItem], request: ClipboardHistoryPasteRequest,
                                    isCurrent: @escaping () -> Bool, didFail: @escaping () -> Void) {
        var owned: Int?
        historyRestores.enter()
        request.onCancel = {
            GeneralPasteboardAccess.shared.async({ () -> Int? in
                defer { self.historyRestores.leave() }
                guard let owned else { return nil }
                return Self.restoreHistoryClipboard(snapshot, ifOwned: owned)
            }) { restored in
                if let restored { ClipboardHistoryService.shared.ignoreNextChange(upTo: restored) }
                self.isPerforming = false
            }
        }
        GeneralPasteboardAccess.shared.async({ () -> ClipboardHistoryWriteResult? in
            guard request.isValid, Self.confirmOnMain(isCurrent), !Self.modifiersHeld else { return nil }
            let result = Self.writeHistoryText(text, expected: expected, request: request)
            owned = result?.changeCount
            return result
        }) { result in
            guard let result, result.succeeded, request.isValid, isCurrent(),
                  let post = ClipboardHistoryService.preparePasteShortcut(to: targetPID)
            else { request.cancel(); didFail(); return }
            ClipboardHistoryService.shared.ignoreNextChange(upTo: result.changeCount)
            let deadline = DispatchTime.now() + 0.15
            GeneralPasteboardAccess.shared.async({
                // Main checks the panel, entry, login session and app instance.
                // Never return a stale count to a queued main-thread key post.
                guard request.isValid, DispatchTime.now() < deadline,
                      Self.confirmOnMain(isCurrent),
                      NSPasteboard.general.changeCount == result.changeCount,
                      request.isValid, DispatchTime.now() < deadline, !Self.modifiersHeld
                else { return false }
                post()
                return true
            }) { sent in
                guard sent else { request.cancel(); didFail(); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.restoreDelay) { request.cancel() }
            }
        }
    }

    private static func confirmOnMain(_ check: @escaping () -> Bool) -> Bool {
        if Thread.isMainThread { return check() }
        guard case .completed(true) = historyGate.run(check) else { return false }
        return true
    }

    /// Called only on quit, after cancellation. Never wait for a promised
    /// snapshot or a main-queue callback, and cap even a stalled pboard.
    func finishHistoryRestoreBeforeTermination() {
        _ = historyRestores.wait(timeout: .now() + 0.25)
    }

    private static var modifiersHeld: Bool {
        !CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl]).isEmpty
    }

    private static func canReadForHistory(_ board: NSPasteboard) -> Bool {
        #if compiler(>=6.1)
        if #available(macOS 15.4, *) {
            switch board.accessBehavior {
            case .alwaysAllow, .default: break
            default: return false
            }
        }
        #endif
        return safeToSnapshot(board.types ?? [])
    }

    private static func safeToSnapshot(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        let names = types.map(\.rawValue)
        return !types.contains(.remoteClipboard) && !ClipboardHistorySensitiveText.isConcealed(names)
            && !ClipboardHistorySensitiveText.isTransient(names)
    }

    /// The count returned when claiming the board identifies our write. Never
    /// adopt a count read after writing, which could already be someone else's.
    private static func writeHistoryText(_ text: String, expected: Int,
                                         request: ClipboardHistoryPasteRequest) -> ClipboardHistoryWriteResult? {
        let item = NSPasteboardItem()
        guard item.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
              item.setString(text, forType: .string) else { return nil }
        let board = NSPasteboard.general
        guard board.changeCount == expected, canReadForHistory(board),
              board.changeCount == expected, request.isValid else { return nil }
        let owned = board.prepareForNewContents(with: .currentHostOnly)
        guard board.changeCount == owned else { return nil }
        let wrote = request.isValid && board.writeObjects([item])
        guard board.changeCount == owned else { return nil }
        return ClipboardHistoryWriteResult(succeeded: wrote, changeCount: owned)
    }

    private static func restoreHistoryClipboard(_ snapshot: [NSPasteboardItem], ifOwned count: Int) -> Int? {
        let board = NSPasteboard.general
        guard board.changeCount == count else { return nil }
        let restored = board.prepareForNewContents(with: .currentHostOnly)
        guard board.changeCount == restored, snapshot.isEmpty || board.writeObjects(snapshot) else { return nil }
        return restored
    }

    /// Forwards a paste of non-text content without reading promised data,
    /// taking a snapshot or changing the clipboard. It shares the modifier
    /// wait and shortcut handoff used by a temporary text paste.
    @discardableResult
    func pasteCurrentContents(willPostShortcut: (() -> Void)? = nil,
                              didPostShortcut: (() -> Void)? = nil,
                              didFail: (() -> Void)? = nil) -> Bool {
        guard Thread.isMainThread, !isPerforming else { return false }
        isPerforming = true
        GeneralPasteboardAccess.shared.async({ NSPasteboard.general.changeCount }) { changeCount in
            Self.postPasteWhenModifiersReleased(attempt: 0,
                                                expectedChangeCount: changeCount,
                                                willPost: willPostShortcut,
                                                didPost: didPostShortcut,
                                                didFail: didFail) {
                self.isPerforming = false
            }
        }
        return true
    }

    /// A snippet claims its key only when the lane can accept it. Preparation
    /// can then read the selection, and validation can veto the shortcut both
    /// before and after the trigger's backspaces.
    @discardableResult
    func paste(_ text: String,
               expectedChangeCount: Int? = nil,
               admit: () -> Bool = { true },
               prepareShortcut: (() -> Bool)? = nil,
               refreshSelectionIfNeeded: (() -> Bool)? = nil,
               canPostShortcut: (() -> Bool)? = nil,
               willPostShortcut: (() -> Void)? = nil,
               didPostShortcut: (() -> Void)? = nil,
               didFail: (() -> Void)? = nil) -> Bool {
        guard Thread.isMainThread, !isPerforming else { return false }
        // Admission can read the pasteboard and reenter this service.
        isPerforming = true
        guard admit() else { isPerforming = false; return false }

        let previous = pendingRestore
        pendingRestore = nil
        restoreWork?.cancel()
        restoreWork = nil

        GeneralPasteboardAccess.shared.async {
            let pasteboard = NSPasteboard.general
            let originalChangeCount = pasteboard.changeCount
            if let expectedChangeCount, originalChangeCount != expectedChangeCount {
                DispatchQueue.main.async {
                    self.isPerforming = false
                    didFail?()
                }
                return
            }
            let snapshot: [NSPasteboardItem]?
            if let previous, pasteboard.changeCount == previous.changeCount {
                snapshot = previous.snapshot
            } else {
                snapshot = Self.snapshot(of: pasteboard)
            }
            guard let snapshot else {
                DispatchQueue.main.async {
                    self.isPerforming = false
                    didFail?()
                }
                return
            }
            guard pasteboard.changeCount == originalChangeCount else {
                DispatchQueue.main.async {
                    self.isPerforming = false
                    didFail?()
                }
                return
            }

            // Do not adopt a newer owner's count after writing the payload.
            let changeCount = pasteboard.clearContents()
            guard pasteboard.changeCount == changeCount,
                  pasteboard.setString(text, forType: .string),
                  pasteboard.changeCount == changeCount else {
                if pasteboard.changeCount == changeCount, !snapshot.isEmpty {
                    pasteboard.writeObjects(snapshot)
                }
                DispatchQueue.main.async {
                    self.isPerforming = false
                    didFail?()
                }
                return
            }
            DispatchQueue.main.async {
                ClipboardHistoryService.shared.ignoreNextChange(upTo: changeCount)
                self.pendingRestore = (snapshot, changeCount)
                Self.postPasteWhenModifiersReleased(
                    attempt: 0,
                    expectedChangeCount: changeCount,
                    prepare: prepareShortcut,
                    refreshSelection: refreshSelectionIfNeeded,
                    canPost: canPostShortcut,
                    willPost: willPostShortcut,
                    didPost: didPostShortcut,
                    didFail: didFail
                ) {
                    self.isPerforming = false
                    self.scheduleRestore(snapshot: snapshot, changeCount: changeCount)
                }
            }
        }
        return true
    }

    private func scheduleRestore(snapshot: [NSPasteboardItem], changeCount: Int) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.restoreWork = nil
            self.pendingRestore = nil
            GeneralPasteboardAccess.shared.async {
                let pasteboard = NSPasteboard.general
                guard pasteboard.changeCount == changeCount else { return }
                pasteboard.clearContents()
                if !snapshot.isEmpty { pasteboard.writeObjects(snapshot) }
                let restoredCount = pasteboard.changeCount
                DispatchQueue.main.async {
                    ClipboardHistoryService.shared.ignoreNextChange(upTo: restoredCount)
                }
            }
        }
        restoreWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restoreDelay, execute: work)
    }

    /// Nil means at least one advertised flavor could not be preserved, so the
    /// transient paste fails open instead of clearing incomplete user data.
    private static func snapshot(of pasteboard: NSPasteboard, forHistory: Bool = false,
                                 isCurrent: () -> Bool = { true }) -> [NSPasteboardItem]? {
        guard let items = pasteboard.pasteboardItems else {
            return pasteboard.types?.isEmpty == false ? nil : []
        }
        // A separate marker can come after an item that promises expensive
        // data. Inspect every item's types before asking any provider for bytes.
        if forHistory && !items.allSatisfy({ safeToSnapshot($0.types) }) { return nil }
        var snapshot: [NSPasteboardItem] = []
        for item in items {
            let copy = NSPasteboardItem()
            for type in item.types {
                guard isCurrent(), let data = item.data(forType: type) else { return nil }
                if !copy.setData(data, forType: type) && forHistory { return nil }
            }
            snapshot.append(copy)
        }
        return snapshot
    }

    private static func postPasteWhenModifiersReleased(attempt: Int,
                                                       expectedChangeCount: Int,
                                                       prepare: (() -> Bool)? = nil,
                                                       refreshSelection: (() -> Bool)? = nil,
                                                       canPost: (() -> Bool)? = nil,
                                                       willPost: (() -> Void)?,
                                                       didPost: (() -> Void)?,
                                                       didFail: (() -> Void)?,
                                                       completion: @escaping () -> Void) {
        let held = CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl])
        if held.isEmpty || attempt >= 100 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                func send(_ owned: Bool) {
                    guard owned else {
                        didFail?()
                        completion()
                        return
                    }
                    postPasteShortcut(canPost: canPost, willPost: willPost) { succeeded in
                        if succeeded {
                            didPost?()
                        } else {
                            didFail?()
                        }
                        completion()
                    }
                }
                // Drain the shared lane before asking the field. A completion
                // can disappear while an older pasteboard read is blocked.
                GeneralPasteboardAccess.shared.async({
                    NSPasteboard.general.changeCount == expectedChangeCount
                }) { owned in
                    guard let prepare else { send(owned); return }
                    guard owned, !modifiersHeld, prepare() else { send(false); return }
                    // An inline completion may need a second field read. Check
                    // ownership after every read, sharing one short deadline.
                    let deadline = ProcessInfo.processInfo.systemUptime + 0.05
                    func confirm(_ refresh: (() -> Bool)?) {
                        let remaining = deadline - ProcessInfo.processInfo.systemUptime
                        guard remaining > 0 else { send(false); return }
                        GeneralPasteboardAccess.shared.async(timeout: remaining, { _ in
                            NSPasteboard.general.changeCount == expectedChangeCount
                        }, then: { confirmed in
                            guard confirmed == true, !modifiersHeld else { send(false); return }
                            if refresh?() == true { confirm(nil) } else { send(true) }
                        })
                    }
                    confirm(refreshSelection)
                }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
            postPasteWhenModifiersReleased(attempt: attempt + 1,
                                           expectedChangeCount: expectedChangeCount,
                                           prepare: prepare,
                                           refreshSelection: refreshSelection,
                                           canPost: canPost,
                                           willPost: willPost,
                                           didPost: didPost,
                                           didFail: didFail,
                                           completion: completion)
        }
    }

    private static func postPasteShortcut(canPost: (() -> Bool)?,
                                          willPost: (() -> Void)?,
                                          completion: @escaping (Bool) -> Void) {
        // The key that is ⌘V on the current keyboard. The QWERTY V key is
        // another shortcut on some: ⌘K on Dvorak, ⌘C on Turkish F.
        let paste = GlobalShortcut.pasteKeyCode
        guard let keyDown = CGEvent(keyboardEventSource: nil,
                                    virtualKey: paste,
                                    keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: nil,
                                  virtualKey: paste,
                                  keyDown: false)
        else {
            completion(false)
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        if let canPost, !canPost() || modifiersHeld || GlobalShortcut.pasteKeyCode != paste {
            completion(false)
            return
        }
        willPost?()
        // A different layout can make that key ⌘C. A cancelled snippet
        // takes the normal failure and restore path without posting either key.
        if let canPost, !canPost() || modifiersHeld || GlobalShortcut.pasteKeyCode != paste {
            completion(false)
            return
        }
        keyDown.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            keyUp.post(tap: .cghidEventTap)
            completion(true)
        }
    }
}
