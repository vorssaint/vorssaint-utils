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
    /// A text paste from admission until `pendingRestore` takes over on
    /// main. A quit in that window still finds the write through it.
    private var inFlightPaste: InFlightPaste?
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
        let deadline = DispatchTime.now() + 0.15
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

    /// `marksTransient` also tags the temporary item with the
    /// nspasteboard.org transient marker, so other clipboard managers skip
    /// text that was never the user's copy (Dictation's transcripts), and
    /// keeps it on this Mac: Universal Clipboard does not offer it to the
    /// user's other devices.
    @discardableResult
    func paste(_ text: String,
               marksTransient: Bool = false,
               willPostShortcut: (() -> Void)? = nil,
               didPostShortcut: (() -> Void)? = nil,
               didFail: (() -> Void)? = nil) -> Bool {
        guard Thread.isMainThread else { return false }
        guard !isPerforming else { return false }
        isPerforming = true

        let previous = pendingRestore
        restoreWork?.cancel()
        restoreWork = nil
        let flight = InFlightPaste()
        inFlightPaste = flight
        let fail = {
            DispatchQueue.main.async {
                if self.inFlightPaste === flight { self.inFlightPaste = nil }
                self.isPerforming = false
                didFail?()
            }
        }

        GeneralPasteboardAccess.shared.async {
            let pasteboard = NSPasteboard.general
            let originalChangeCount = pasteboard.changeCount
            let snapshot: [NSPasteboardItem]?
            if let previous, pasteboard.changeCount == previous.changeCount {
                snapshot = previous.snapshot
            } else {
                snapshot = Self.snapshot(of: pasteboard)
            }
            guard let snapshot, pasteboard.changeCount == originalChangeCount,
                  // A quit that came first restores instead; write nothing.
                  flight.mayWrite() else {
                fail()
                return
            }

            if marksTransient {
                pasteboard.prepareForNewContents(with: .currentHostOnly)
            } else {
                pasteboard.clearContents()
            }
            guard Self.write(text, to: pasteboard, marksTransient: marksTransient) else {
                if !snapshot.isEmpty { pasteboard.writeObjects(snapshot) }
                fail()
                return
            }
            let changeCount = pasteboard.changeCount
            // Recorded on the lane before any restore queued behind it runs.
            flight.didWrite(snapshot: snapshot, changeCount: changeCount)

            DispatchQueue.main.async {
                if self.inFlightPaste === flight { self.inFlightPaste = nil }
                // A quit took the clipboard back meanwhile: paste nothing.
                guard !flight.isAbandoned else {
                    self.isPerforming = false
                    didFail?()
                    return
                }
                ClipboardHistoryService.shared.ignoreNextChange(upTo: changeCount)
                self.pendingRestore = (snapshot, changeCount)
                Self.postPasteWhenModifiersReleased(
                    attempt: 0,
                    expectedChangeCount: changeCount,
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

    private static func write(_ text: String, to board: NSPasteboard, marksTransient: Bool) -> Bool {
        guard marksTransient else { return board.setString(text, forType: .string) }
        let item = NSPasteboardItem()
        guard item.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
              item.setString(text, forType: .string) else { return false }
        return board.writeObjects([item])
    }

    /// Puts the user's clipboard back now instead of after the usual delay,
    /// for a quit that would otherwise leave the temporary text behind. A
    /// paste still on its way to the clipboard is stopped before it writes,
    /// or undone right after: the restore is queued behind it on the lane.
    /// Waits briefly on the pasteboard lane; never longer than a quarter
    /// second, even when the lane is stalled.
    func restorePendingClipboardNow() {
        guard Thread.isMainThread else { return }
        let pending = pendingRestore
        let flight = inFlightPaste
        guard pending != nil || flight != nil else { return }
        restoreWork?.cancel()
        restoreWork = nil
        pendingRestore = nil
        inFlightPaste = nil
        flight?.abandon()
        let done = DispatchGroup()
        let restoredCount = RestoredChangeCount()
        done.enter()
        GeneralPasteboardAccess.shared.async {
            defer { done.leave() }
            let pasteboard = NSPasteboard.general
            // The newest write wins: a paste in flight replaced the text an
            // earlier one left, and carries the same user snapshot.
            guard let target = flight?.written ?? pending,
                  pasteboard.changeCount == target.changeCount else { return }
            pasteboard.clearContents()
            if !target.snapshot.isEmpty { pasteboard.writeObjects(target.snapshot) }
            restoredCount.set(pasteboard.changeCount)
        }
        guard done.wait(timeout: .now() + 0.25) == .success, let count = restoredCount.value else { return }
        ClipboardHistoryService.shared.ignoreNextChange(upTo: count)
    }

    /// Shared by main and the pasteboard lane for one paste: whether a quit
    /// gave it up, and what it wrote.
    private final class InFlightPaste: @unchecked Sendable {
        private let lock = NSLock()
        private var abandoned = false
        private var write: (snapshot: [NSPasteboardItem], changeCount: Int)?

        var isAbandoned: Bool { lock.withLock { abandoned } }
        var written: (snapshot: [NSPasteboardItem], changeCount: Int)? { lock.withLock { write } }

        func abandon() { lock.withLock { abandoned = true } }
        /// False once abandoned. The lane writes only after asking.
        func mayWrite() -> Bool { lock.withLock { !abandoned } }
        func didWrite(snapshot: [NSPasteboardItem], changeCount: Int) {
            lock.withLock { write = (snapshot, changeCount) }
        }
    }

    private final class RestoredChangeCount: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Int?
        var value: Int? { lock.withLock { stored } }
        func set(_ count: Int) { lock.withLock { stored = count } }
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
                                                       willPost: (() -> Void)?,
                                                       didPost: (() -> Void)?,
                                                       didFail: (() -> Void)?,
                                                       completion: @escaping () -> Void) {
        let held = CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl])
        if held.isEmpty || attempt >= 100 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                // A copy made while waiting belongs to the user, not this
                // operation. Do not paste it or delete a snippet's trigger.
                // Read on the shared lane: pboard can block even for its count.
                GeneralPasteboardAccess.shared.async({
                    NSPasteboard.general.changeCount == expectedChangeCount
                }) { isCurrent in
                    guard isCurrent else {
                        didFail?()
                        completion()
                        return
                    }
                    postPasteShortcut(willPost: willPost) { succeeded in
                        if succeeded {
                            didPost?()
                        } else {
                            didFail?()
                        }
                        completion()
                    }
                }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
            postPasteWhenModifiersReleased(attempt: attempt + 1,
                                           expectedChangeCount: expectedChangeCount,
                                           willPost: willPost,
                                           didPost: didPost,
                                           didFail: didFail,
                                           completion: completion)
        }
    }

    private static func postPasteShortcut(willPost: (() -> Void)?,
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
        willPost?()
        keyDown.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            keyUp.post(tap: .cghidEventTap)
            completion(true)
        }
    }
}
