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
    /// Opening and closing a panel can keep the main thread busy for a moment.
    /// A pick waits that out. The copy count, the app in front and the layout
    /// are checked after the wait, so a late answer can't paste elsewhere.
    private static let historyPatience: TimeInterval = 1
    private static let historyGate = MainThreadGate(
        schedule: MainThreadGate.runLoopScheduler,
        limits: .init(start: historyPatience, startAfterStall: historyPatience, run: historyPatience)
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
            let result = Self.writeHistoryText(text, expected: expected, request: request, isCurrent: isCurrent)
            owned = result?.changeCount
            return result
        }) { result in
            guard let result, result.succeeded else { request.cancel(); didFail(); return }
            ClipboardHistoryService.shared.ignoreNextChange(upTo: result.changeCount)
            Self.postHistoryShortcut(to: targetPID, changeCount: result.changeCount,
                                     request: request, isCurrent: isCurrent) { sent in
                guard sent else { request.cancel(); didFail(); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.restoreDelay) { request.cancel() }
            }
        }
    }

    /// Both history surfaces prepare events on main. Bracket the main-thread
    /// checks with ownership reads on the pasteboard lane. Its last read may
    /// itself stall, so check the cached layout and keyboard again before posting.
    static func postHistoryShortcut(to pid: pid_t, changeCount: Int, request: ClipboardHistoryPasteRequest,
                                    isCurrent: @escaping () -> Bool, completion: @escaping (Bool) -> Void) {
        guard request.isValid, isCurrent() else { completion(false); return }
        let key = GlobalShortcut.pasteKeyCode
        guard let post = ClipboardHistoryService.preparePasteShortcut(to: pid, key: key) else {
            completion(false)
            return
        }
        let deadline = DispatchTime.now() + historyPatience
        GeneralPasteboardAccess.shared.async({
            let board = NSPasteboard.general
            guard request.isValid, DispatchTime.now() < deadline,
                  board.changeCount == changeCount,
                  confirmOnMain({ isCurrent() && !IsSecureEventInputEnabled() }),
                  board.changeCount == changeCount, GlobalShortcut.pasteKeyCode == key,
                  !modifiersHeld, request.isValid, DispatchTime.now() < deadline
            else { return false }
            post()
            return true
        }, then: completion)
    }

    static func confirmOnMain(_ check: @escaping () -> Bool) -> Bool {
        if Thread.isMainThread { return check() }
        guard case .completed(true) = historyGate.run(check) else { return false }
        return true
    }

    /// Called only on quit, after cancellation. Never wait for a promised
    /// snapshot or a main-queue callback, and cap even a stalled pboard.
    func finishHistoryRestoreBeforeTermination() {
        _ = historyRestores.wait(timeout: .now() + 0.25)
    }

    static var modifiersHeld: Bool {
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
                                         request: ClipboardHistoryPasteRequest,
                                         isCurrent: @escaping () -> Bool) -> ClipboardHistoryWriteResult? {
        let item = NSPasteboardItem()
        guard item.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
              item.setString(text, forType: .string) else { return nil }
        let board = NSPasteboard.general
        guard request.isValid, board.changeCount == expected, canReadForHistory(board),
              confirmOnMain(isCurrent), board.changeCount == expected,
              !modifiersHeld, request.isValid else { return nil }
        let owned = board.prepareForNewContents(with: .currentHostOnly)
        guard board.changeCount == owned else { return nil }
        let wrote = request.isValid && !modifiersHeld && board.writeObjects([item])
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
        forwardShortcut(keyCode: kVK_ANSI_V, targetProcessID: nil, willPost: willPostShortcut,
                        didPost: didPostShortcut, didFail: didFail)
    }

    /// Sends the copy shortcut to the app in front, after the same modifier
    /// wait. The app copies its own content, with its formatting, so the
    /// clipboard and its history get a real copy. `processID` is the app the
    /// selection came from: when another app is in front by the time the
    /// shortcut would go out, nothing is sent, so its selection cannot
    /// replace the clipboard.
    @discardableResult
    func forwardCopy(to processID: pid_t, didFail: (() -> Void)? = nil) -> Bool {
        forwardShortcut(keyCode: kVK_ANSI_C, targetProcessID: processID, willPost: nil, didPost: nil,
                        didFail: didFail)
    }

    /// Sends one Command shortcut to the app in front, after the modifier
    /// wait. One shortcut at a time: false while another one is in progress.
    private func forwardShortcut(keyCode: Int,
                                 targetProcessID: pid_t?,
                                 willPost: (() -> Void)?,
                                 didPost: (() -> Void)?,
                                 didFail: (() -> Void)?) -> Bool {
        guard Thread.isMainThread, !isPerforming else { return false }
        isPerforming = true
        GeneralPasteboardAccess.shared.async({ NSPasteboard.general.changeCount }) { changeCount in
            Self.postShortcutWhenModifiersReleased(keyCode: keyCode,
                                                   targetProcessID: targetProcessID,
                                                   attempt: 0,
                                                   expectedChangeCount: changeCount,
                                                   willPost: willPost,
                                                   didPost: didPost,
                                                   didFail: didFail) {
                self.isPerforming = false
            }
        }
        return true
    }

    @discardableResult
    func paste(_ text: String,
               admit: () -> Bool = { true },
               prepareShortcut: (() -> Bool)? = nil,
               willPostShortcut: (() -> Void)? = nil,
               didPostShortcut: (() -> Void)? = nil,
               didFail: (() -> Void)? = nil) -> Bool {
        guard Thread.isMainThread else { return false }
        guard !isPerforming else { return false }
        isPerforming = true
        // A snippet can claim its key only once the lane is available.
        // A refusal leaves the previous paste's restore untouched.
        guard admit() else { isPerforming = false; return false }

        let previous = pendingRestore
        restoreWork?.cancel()
        restoreWork = nil

        GeneralPasteboardAccess.shared.async {
            let pasteboard = NSPasteboard.general
            let originalChangeCount = pasteboard.changeCount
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

            pasteboard.clearContents()
            guard pasteboard.setString(text, forType: .string) else {
                if !snapshot.isEmpty { pasteboard.writeObjects(snapshot) }
                DispatchQueue.main.async {
                    self.isPerforming = false
                    didFail?()
                }
                return
            }
            let changeCount = pasteboard.changeCount

            DispatchQueue.main.async {
                ClipboardHistoryService.shared.ignoreNextChange(upTo: changeCount)
                self.pendingRestore = (snapshot, changeCount)
                Self.postShortcutWhenModifiersReleased(
                    keyCode: kVK_ANSI_V,
                    targetProcessID: nil,
                    attempt: 0,
                    expectedChangeCount: changeCount,
                    prepare: prepareShortcut,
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

    /// True when the shortcut has no target app, or that app is still the
    /// one in front.
    static func isTargetInFront(_ target: pid_t?, frontmost: pid_t?) -> Bool {
        guard let target else { return true }
        return target == frontmost
    }

    private static func postShortcutWhenModifiersReleased(keyCode: Int,
                                                          targetProcessID: pid_t?,
                                                          attempt: Int,
                                                          expectedChangeCount: Int,
                                                          prepare: (() -> Bool)? = nil,
                                                          willPost: (() -> Void)?,
                                                          didPost: (() -> Void)?,
                                                          didFail: (() -> Void)?,
                                                          completion: @escaping () -> Void) {
        let held = CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl])
        if held.isEmpty || attempt >= 100 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                // A copy made while waiting belongs to the user, not this
                // operation. Do not send the shortcut: a paste would paste
                // that copy or delete a snippet's trigger.
                // Read on the shared lane: pboard can block even for its count.
                GeneralPasteboardAccess.shared.async({
                    NSPasteboard.general.changeCount == expectedChangeCount
                }) { isCurrent in
                    // Checked last, right before the post: the wait above can
                    // outlast an app switch.
                    let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
                    guard isCurrent, isTargetInFront(targetProcessID, frontmost: frontmost) else {
                        didFail?()
                        completion()
                        return
                    }
                    postShortcut(keyCode: keyCode, prepare: prepare, willPost: willPost,
                                 didPost: didPost, didFail: didFail, completion: completion)
                }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
            postShortcutWhenModifiersReleased(keyCode: keyCode,
                                              targetProcessID: targetProcessID,
                                              attempt: attempt + 1,
                                              expectedChangeCount: expectedChangeCount,
                                              prepare: prepare,
                                              willPost: willPost,
                                              didPost: didPost,
                                              didFail: didFail,
                                              completion: completion)
        }
    }

    /// The key that types `ansiKeyCode`'s letter under Command on the current
    /// keyboard. The QWERTY V key is ⌘K on Dvorak and ⌘C on Turkish F, and
    /// the QWERTY C key is another shortcut on some layouts too.
    static func layoutKeyCode(forANSI ansiKeyCode: Int) -> CGKeyCode {
        let letters = [kVK_ANSI_V: "V", kVK_ANSI_C: "C"]
        guard let letter = letters[ansiKeyCode] else { return CGKeyCode(ansiKeyCode) }
        return CGKeyCode(GlobalShortcut.commandKeyCode(typing: letter, ansiKeyCode: Int64(ansiKeyCode)))
    }

    private static func postShortcut(keyCode: Int,
                                     prepare: (() -> Bool)?,
                                     willPost: (() -> Void)?,
                                     didPost: (() -> Void)?,
                                     didFail: (() -> Void)?,
                                     completion: @escaping () -> Void) {
        let key = layoutKeyCode(forANSI: keyCode)
        guard let keyDown = CGEvent(keyboardEventSource: nil,
                                    virtualKey: key,
                                    keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: nil,
                                  virtualKey: key,
                                  keyDown: false)
        else {
            didFail?()
            completion()
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        // A cancelled snippet must restore the clipboard without sending
        // either the shortcut or a fallback key to another app.
        guard prepare?() != false else { completion(); return }
        willPost?()
        keyDown.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            keyUp.post(tap: .cghidEventTap)
            didPost?()
            completion()
        }
    }
}
